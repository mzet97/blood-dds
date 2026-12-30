#!/usr/bin/env bash
# Evidence for milestone M2 of BloodDDS: the CycloneDDS laboratory and the interop matrix A–F.
# Run inside WSL with Blood 0.0.26 on PATH and the lab cloned under ~/blooddds-lab:
#   bash docs/evidence/run-m2.sh gate       # check, lint and the four test modes of the four packages
#   bash docs/evidence/run-m2.sh lab        # laboratory facts and configuration files
#   bash docs/evidence/run-m2.sh case-a     # Rust -> Rust control, both configurations
#   bash docs/evidence/run-m2.sh build       # the Blood interop examples, and what they link
#   bash docs/evidence/run-m2.sh case-b     # Blood -> Blood, three times
#   bash docs/evidence/run-m2.sh case-c     # Rust publisher -> Blood subscriber, three times
#   bash docs/evidence/run-m2.sh case-d     # Blood publisher -> Rust subscriber, three times, with a capture
#   bash docs/evidence/run-m2.sh case-e     # what must not match (domain, topic, type, QoS) and a control
#   bash docs/evidence/run-m2.sh case-f     # a restarted peer: lease expiry, a new GUID, a new match
# Writes m2-*.log next to this script. Every section records the command it ran; the exit
# status of each step is printed after it.
set -u
export PATH="$HOME/.local/bin:$PATH"
export BLOOD_TOOLCHAIN_AUTO=1
ROOT=/mnt/d/TI/git
OUT="$(cd "$(dirname "$0")" && pwd)"
LAB="$HOME/blooddds-lab"
BIN="$LAB/bin"
mkdir -p "$BIN" "$LAB/trace"
stamp() { date -u +"%Y-%m-%dT%H:%M:%SZ"; }
run() { echo "\$ $*"; "$@" 2>&1; echo "[exit $?]"; }
load_lab() { . "$LAB/env.sh"; export LD_LIBRARY_PATH="$BLOODDDS_LAB_LIB"; }

# xml <file> <interface address> <Tracing element>
xml() {
  printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' \
    '<CycloneDDS xmlns="https://cdds.io/config">' '  <Domain id="any">' '    <General>' \
    '      <Interfaces>' "        <NetworkInterface address=\"$2\"/>" '      </Interfaces>' \
    '    </General>' "    $3" '  </Domain>' '</CycloneDDS>' > "$LAB/$1"
}

# xml_fixed <file> <Tracing element>: the configuration of every case with CycloneDDS after the
# first attempt — a fixed participant index (otherwise CycloneDDS takes "none" with multicast
# available and listens on a random port, ENV-22) and the Blood subscriber's metatraffic port
# as a peer (index 7: 16660 + 2 x 7, Table 9.8), so each side looks for the other from its start.
xml_fixed() {
  printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' \
    '<CycloneDDS xmlns="https://cdds.io/config">' '  <Domain id="any">' '    <General>' \
    '      <Interfaces>' '        <NetworkInterface address="10.255.255.254"/>' '      </Interfaces>' \
    '    </General>' '    <Discovery>' '      <ParticipantIndex>0</ParticipantIndex>' '      <Peers>' \
    '        <Peer address="udp/10.255.255.254:16674"/>' '      </Peers>' '    </Discovery>' \
    "    $2" '  </Domain>' '</CycloneDDS>' > "$LAB/$1"
}

write_configs() {
  xml cyclonedds-loopback.xml 127.0.0.1 '<Tracing><Verbosity>config</Verbosity></Tracing>'
  xml cyclonedds-trace-127.xml 127.0.0.1 '<Tracing><Verbosity>finest</Verbosity><OutputFile>/home/zet/blooddds-lab/trace/m2-127.log</OutputFile></Tracing>'
  xml cyclonedds-lab.xml 10.255.255.254 '<Tracing><Verbosity>config</Verbosity></Tracing>'
  xml cyclonedds-trace.xml 10.255.255.254 '<Tracing><Verbosity>finest</Verbosity><OutputFile>/home/zet/blooddds-lab/trace/m2.log</OutputFile></Tracing>'
  xml_fixed cyclonedds-lab-fixed.xml ''
  xml_fixed cyclonedds-trace-fixed.xml '<Tracing><Verbosity>finest</Verbosity><OutputFile>/home/zet/blooddds-lab/trace/m2-fixed.log</OutputFile></Tracing>'
  sed -i "s#^BLOODDDS_LAB_URI=.*#BLOODDDS_LAB_URI=file://$LAB/cyclonedds-lab.xml#" "$LAB/env.sh"
}

# pair <label> <subscriber binary> <publisher binary> <seconds before the publisher> [VAR=value ...]
# Subscriber first, publisher second, same contract values in both (§7.1); unique topic per run.
pair() {
  local label="$1" sub="$2" pub="$3" delay="$4"; shift 4
  local topic="lab-$(date +%s)-$RANDOM"
  echo
  echo "## $label — $(stamp)"
  echo "topic=$topic DDS_DOMAIN_ID=37 DDS_PUB_COUNT=10"
  echo "subscriber: $sub"; echo "publisher:  $pub"
  local kv; for kv in "$@"; do echo "env $kv (both processes)"; done
  ( for kv in "$@"; do export "$kv"; done
    DDS_DOMAIN_ID=37 DDS_TOPIC_NAME="$topic" DDS_PUB_COUNT=10 timeout 60 "$sub" > "$BIN/m2_sub.out" 2>&1 ) &
  local sp=$!
  sleep "$delay"
  ( for kv in "$@"; do export "$kv"; done
    DDS_DOMAIN_ID=37 DDS_TOPIC_NAME="$topic" DDS_PUB_COUNT=10 timeout 60 "$pub" > "$BIN/m2_pub.out" 2>&1 ); local pe=$?
  wait "$sp"; local se=$?
  echo "publisher exit=$pe subscriber exit=$se"
  echo "--- publisher stdout/stderr"; cat "$BIN/m2_pub.out"
  echo "--- subscriber stdout/stderr"; cat "$BIN/m2_sub.out"
  rm -f "$BIN/m2_sub.out" "$BIN/m2_pub.out"
}

lab() {
  echo "# M2 laboratory — CycloneDDS through cyclonedds-rust — generated $(stamp)"
  echo "## configuration files written by this script"
  write_configs
  for f in cyclonedds-lab.xml cyclonedds-trace.xml cyclonedds-lab-fixed.xml cyclonedds-trace-fixed.xml; do echo "--- \$LAB/$f"; cat "$LAB/$f"; done
  echo "--- \$LAB/env.sh"; cat "$LAB/env.sh"
  load_lab
  cd "$LAB/cyclonedds-rust" || exit 1
  echo
  echo "## clone"
  echo "commit $(git rev-parse HEAD)  (expected e3d368df1b1f3975f2f280d0b260a7a62c77f48a)"
  echo "vendor/cyclonedds submodule: $(git submodule status 2>&1 | head -2 | tr '\n' ' ')"
  echo "--- C library the examples link (crate cyclonedds-src in Cargo.lock)"
  grep -A1 'name = "cyclonedds-src"' Cargo.lock | head -2
  echo "--- ldd interop_pub | grep ddsc"
  ldd "$BLOODDDS_LAB_EXAMPLES/interop_pub" | grep ddsc
  echo "LD_LIBRARY_PATH=$BLOODDDS_LAB_LIB"
  echo
  echo "## network facts of this WSL2 (mirrored mode)"
  for c in "ip -o -4 addr show lo" "ip -o link show loopback0" \
           "ip route show table 127" "ip route get 127.0.0.1" "ip route get 10.255.255.254" \
           "ip route get 192.168.1.11" "ip route get 239.255.0.1"; do run $c; done
  echo
  echo "## why 127.0.0.1 fails for CycloneDDS on this host (its own source, read-only)"
  src=~/blooddds-lab/cyclonedds-rust/cyclonedds-src/src/cyclonedds/src/core/ddsi/src/ddsi_discovery_spdp.c
  echo "--- $src: handle_spdp_alive"
  grep -n "accept_packet_from_interface (gv, rst)" "$src" | head -1
  echo "--- $src: accept_packet_from_interface"
  n=$(grep -n "^static bool accept_packet_from_interface" "$src" | cut -d: -f1)
  sed -n "${n},$((n + 8))p" "$src"
  echo
  echo "## tshark (independent capture for case D)"
  id -nG
  run tshark -i lo -c 1 -a duration:2
}

case_a() {
  echo "# Case A — Rust -> Rust control — generated $(stamp)"
  load_lab
  cd "$LAB" || exit 1   # CycloneDDS writes its trace file into the working directory
  cd "$LAB" || exit 1   # CycloneDDS writes its trace file into the working directory
  SUB="$BLOODDDS_LAB_EXAMPLES/interop_sub"; PUB="$BLOODDDS_LAB_EXAMPLES/interop_pub"
  pair "A0: interface 127.0.0.1 (expected TIMEOUT: unicast loopback arrives on loopback0)" "$SUB" "$PUB" 1 \
    "CYCLONEDDS_URI=file://$LAB/cyclonedds-trace-127.xml"
  echo "--- CycloneDDS finest trace (both processes), the lines that show the discard"
  grep -E "selected interfaces|participant index|SPDP ST0|data\(builtin" "$LAB/trace/m2-127.log" | cut -c1-150 | head -12
  pair "A1: interface 10.255.255.254 (address of lo; expected PASS)" "$SUB" "$PUB" 1 \
    "CYCLONEDDS_URI=file://$LAB/cyclonedds-lab.xml"
}

gate() {
  echo "# M2 gate — generated $(stamp)"
  run blood --version
  run uname -m
  for repo in blood-cdr blood-udp blood-rtps BloodDDS; do
    echo
    echo "## $repo"
    cd "$ROOT/$repo" || exit 1
    echo "commit $(git rev-parse --short HEAD)  dirty_files=$(git status --porcelain | wc -l)"
    run blood check
    run blood lint
    for mode in "" "--seeds 0:64" "--engine native" "--release"; do
      # shellcheck disable=SC2086
      out=$(blood test $mode 2>&1 | grep -E "^ok|FAIL|fail |refused=[1-9]" | tail -3)
      echo "\$ blood test $mode"; echo "$out"; echo "[exit ${PIPESTATUS[0]}]"
    done
    if [ -d examples ]; then
      cd examples || exit 1
      run blood check
      run blood lint
    fi
  done
}

# pair_ee <label> <subscriber> <publisher> <seconds> "<subscriber env>" "<publisher env>"
# Like pair, with an environment of its own for each side. Both get the contract values first;
# a side's own variables come last and may override them — that is how a case of the matrix
# makes one side sit in another domain, or under another topic, type or QoS.
pair_ee() {
  local label="$1" sub="$2" pub="$3" delay="$4" senv="$5" penc="$6"
  local topic="lab-$(date +%s)-$RANDOM"
  echo
  echo "## $label — $(stamp)"
  echo "topic=$topic DDS_DOMAIN_ID=37 DDS_PUB_COUNT=10 (unless a side's env says otherwise)"
  echo "subscriber: $sub"; echo "  env: ${senv:-<none>}"
  echo "publisher:  $pub"; echo "  env: ${penc:-<none>}"
  ( export DDS_DOMAIN_ID=37 DDS_TOPIC_NAME="$topic" DDS_PUB_COUNT=10
    [ -n "$senv" ] && export $senv
    timeout 60 "$sub" > "$BIN/m2_sub.out" 2>&1 ) &
  local sp=$!
  sleep "$delay"
  ( export DDS_DOMAIN_ID=37 DDS_TOPIC_NAME="$topic" DDS_PUB_COUNT=10
    [ -n "$penc" ] && export $penc
    timeout 60 "$pub" > "$BIN/m2_pub.out" 2>&1 ); local pe=$?
  wait "$sp"; local se=$?
  echo "publisher exit=$pe subscriber exit=$se"
  echo "--- publisher stdout/stderr"; cat "$BIN/m2_pub.out"
  echo "--- subscriber stdout/stderr"; cat "$BIN/m2_sub.out"
  rm -f "$BIN/m2_sub.out" "$BIN/m2_pub.out"
}

# The CycloneDDS of the laboratory, fixed index and the Blood subscriber as a peer; the trace
# variant writes the finest log to $LAB/trace/m2-fixed.log.
CYC="CYCLONEDDS_URI=file://$LAB/cyclonedds-lab-fixed.xml"
CYC_TRACE="CYCLONEDDS_URI=file://$LAB/cyclonedds-trace-fixed.xml"
# The Blood side on the same address, subscriber on participant index 7, publisher on 8.
BADDR="DDS_ADDRESS=10.255.255.254"

build_blood() {
  echo "# Blood interop examples — built $(stamp)"
  echo "BloodDDS commit $(cd "$ROOT/BloodDDS" && git rev-parse --short HEAD)  dirty_files=$(cd "$ROOT/BloodDDS" && git status --porcelain | wc -l)"
  cd "$ROOT/BloodDDS/examples" || exit 1
  run blood build blood_dds_examples.interop_sub.main -o "$BIN/blood_interop_sub"
  run blood build blood_dds_examples.interop_pub.main -o "$BIN/blood_interop_pub"
  for b in blood_interop_sub blood_interop_pub; do
    echo "--- readelf -d $b | grep NEEDED"; readelf -d "$BIN/$b" | grep NEEDED
  done
}

case_b() {
  echo "# Case B — Blood -> Blood — generated $(stamp)"
  load_lab
  for i in 1 2 3; do
    pair_ee "B$i: Blood subscriber, Blood publisher (expected PASS)" \
      "$BIN/blood_interop_sub" "$BIN/blood_interop_pub" 1 "$BADDR DDS_PARTICIPANT_INDEX=7" "$BADDR DDS_PARTICIPANT_INDEX=8"
  done
}

case_c() {
  echo "# Case C — Rust publisher -> Blood subscriber — generated $(stamp)"
  echo "The Blood side validates id, value, text, the set, duplicates and the marker (§ 7.1)."
  load_lab
  cd "$LAB" || exit 1   # CycloneDDS writes its trace file into the working directory
  for i in 1 2 3; do
    pair_ee "C$i: Blood subscriber, Rust publisher (expected PASS)" \
      "$BIN/blood_interop_sub" "$BLOODDDS_LAB_EXAMPLES/interop_pub" 1 "$BADDR DDS_PARTICIPANT_INDEX=7" "$CYC"
  done
}

# capture <pcap> <log>: an independent capture on lo for the RTPS ports, started in the
# background; prints the pid. Permission is refused until the owner grants it (ENV-21).
capture_start() {
  tshark -i lo -f "udp and portrange 7400-7699" -w "$1" > "$2" 2>&1 &
  echo $!
}

# capture_stop <pid> <pcap> <log> <subscriber output>
capture_stop() {
  local pid="$1" pcap="$2" log="$3"
  sleep 1; kill -INT "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; echo "tshark exit=$?"
  echo "--- tshark stderr"; cat "$log"
  if [ -s "$pcap" ]; then
    echo "--- tshark -r $(basename "$pcap") : RTPS protocol frames"
    tshark -r "$pcap" -Y rtps -T fields -e frame.number -e ip.src -e udp.srcport -e udp.dstport -e _ws.col.Protocol 2>&1 | head -40
    echo "--- tshark -r $(basename "$pcap") : DATA submessages decoded by the RTPS dissector"
    tshark -r "$pcap" -Y "rtps.submessage.id == 0x15" -T fields -e frame.number -e rtps.submessage.id -e rtps.data.writerId -e rtps.data.seqNum 2>&1 | head -40
  else
    echo "no capture file: the capture never ran (see tshark stderr)"
  fi
}

case_d() {
  echo "# Case D — Blood publisher -> Rust subscriber — generated $(stamp)"
  echo "Two kinds of evidence: the Rust subscriber's own validation (exit 0 and its line), and an independent capture on lo decoded by the RTPS dissector."
  load_lab
  cd "$LAB" || exit 1   # CycloneDDS writes its trace file into the working directory
  for i in 1 2 3; do
    local pcap="$LAB/trace/m2-case-d-$i.pcapng" tlog="$LAB/trace/m2-case-d-$i.tshark.log"
    echo; echo "## D$i: Rust subscriber, Blood publisher — $(stamp)"
    local cpid; cpid=$(capture_start "$pcap" "$tlog"); echo "capture pid=$cpid ($pcap)"
    pair_ee "D$i: Rust subscriber, Blood publisher (expected PASS)" \
      "$BLOODDDS_LAB_EXAMPLES/interop_sub" "$BIN/blood_interop_pub" 1 "$CYC" "$BADDR DDS_PARTICIPANT_INDEX=8"
    capture_stop "$cpid" "$pcap" "$tlog"
  done
}

# Every case of E gives the subscriber six seconds and the publisher three to match, so a
# pair that must not match finishes in six seconds instead of thirty.
E_SUB="DDS_TIMEOUT_MS=6000"
E_PUB="DDS_MATCH_MS=3000"

case_e() {
  echo "# Case E — what must not match, and a control — generated $(stamp)"
  echo "A pair that must not match is proven so by the subscriber receiving nothing: 'TIMEOUT: received 0 of 10' from the Blood subscriber (exit 1), 'TIMEOUT' from the Rust one (exit 1), and the publisher waiting for a reader in vain (exit 1) or writing into the void (exit 0). The control proves the variable itself is not what blocks the match."
  load_lab
  cd "$LAB" || exit 1
  pair_ee "E1: another domain — Blood subscriber in 37, Rust publisher in 38 (expected: no sample)" \
    "$BIN/blood_interop_sub" "$BLOODDDS_LAB_EXAMPLES/interop_pub" 1 "$BADDR DDS_PARTICIPANT_INDEX=7 $E_SUB" \
    "$CYC DDS_DOMAIN_ID=38 $E_PUB"
  pair_ee "E2: another topic — Rust publisher on <topic>-other (expected: no sample)" \
    "$BIN/blood_interop_sub" "$BLOODDDS_LAB_EXAMPLES/interop_pub" 1 "$BADDR DDS_PARTICIPANT_INDEX=7 $E_SUB" \
    "$CYC DDS_TOPIC_NAME=lab-other-topic $E_PUB"
  pair_ee "E3: another type — Blood publisher announces OtherTestMessage, the same octets (expected: no sample)" \
    "$BLOODDDS_LAB_EXAMPLES/interop_sub" "$BIN/blood_interop_pub" 1 "$CYC_TRACE DDS_TIMEOUT_MS=6000" \
    "$BADDR DDS_PARTICIPANT_INDEX=8 DDS_TYPE=other DDS_MATCH_MS=3000"
  pair_ee "E4: incompatible QoS — Blood publisher BEST_EFFORT, Blood subscriber RELIABLE (expected: no sample)" \
    "$BIN/blood_interop_sub" "$BIN/blood_interop_pub" 1 "$BADDR DDS_PARTICIPANT_INDEX=7 $E_SUB" \
    "$BADDR DDS_PARTICIPANT_INDEX=8 DDS_RELIABILITY=best-effort DDS_MATCH_MS=3000"
  pair_ee "E5: control — the same pair, both BEST_EFFORT (expected PASS)" \
    "$BIN/blood_interop_sub" "$BIN/blood_interop_pub" 1 "$BADDR DDS_PARTICIPANT_INDEX=7 DDS_RELIABILITY=best-effort" \
    "$BADDR DDS_PARTICIPANT_INDEX=8 DDS_RELIABILITY=best-effort"
  echo "--- CycloneDDS trace of E3: the announcement it read, and the reader it did not pair with"
  grep -E "SEDP ST0 .*InteropTestMessage|SEDP ST0 .*OtherTestMessage|incompatible|incompat" "$LAB/trace/m2-fixed.log" 2>/dev/null | cut -c1-260 | head -6
}

case_f() {
  echo "# Case F — a restarted peer — generated $(stamp)"
  echo "The subscriber stays; a first publisher writes five samples without the marker and leaves without a word; its lease of four seconds ends and it is forgotten; a second publisher, another participant with another GUID, writes the other five and the marker. The subscriber accepts the second writer only because the first one is gone (DDS_ALLOW_RESTART), and its trace names both participants and the expiry."
  load_lab
  cd "$LAB" || exit 1
  local topic="lab-f-$(date +%s)-$RANDOM"
  echo "topic=$topic DDS_DOMAIN_ID=37 DDS_PUB_COUNT=10 (sub) 5 (each pub) DDS_LEASE_S=4"
  ( export DDS_DOMAIN_ID=37 DDS_TOPIC_NAME="$topic" DDS_PUB_COUNT=10 DDS_ADDRESS=10.255.255.254 DDS_PARTICIPANT_INDEX=7 \
           DDS_ALLOW_RESTART=1 DDS_LEASE_S=4 DDS_TIMEOUT_MS=45000 DDS_TRACE=1
    timeout 90 "$BIN/blood_interop_sub" > "$BIN/m2_sub.out" 2>&1 ) &
  local sp=$!
  sleep 1
  echo; echo "## F1: first publisher, five samples, no marker — $(stamp)"
  ( export DDS_DOMAIN_ID=37 DDS_TOPIC_NAME="$topic" DDS_PUB_COUNT=5 DDS_ADDRESS=10.255.255.254 DDS_PARTICIPANT_INDEX=8 \
           DDS_NO_MARKER=1 DDS_LEASE_S=4 DDS_MATCH_MS=10000
    timeout 60 "$BIN/blood_interop_pub" > "$BIN/m2_pub.out" 2>&1 ); echo "publisher 1 exit=$?"
  cat "$BIN/m2_pub.out"
  echo "--- waiting nine seconds: the lease of the first publisher ends after four without an announcement"
  sleep 9
  echo "## F2: second publisher, the other five and the marker — $(stamp)"
  ( export DDS_DOMAIN_ID=37 DDS_TOPIC_NAME="$topic" DDS_PUB_COUNT=5 DDS_ADDRESS=10.255.255.254 DDS_PARTICIPANT_INDEX=8 \
           DDS_FIRST_ID=5 DDS_LEASE_S=4 DDS_MATCH_MS=10000
    timeout 60 "$BIN/blood_interop_pub" > "$BIN/m2_pub.out" 2>&1 ); echo "publisher 2 exit=$?"
  cat "$BIN/m2_pub.out"
  wait "$sp"; echo "subscriber exit=$?"
  echo "--- subscriber: writer lines, restart, expiry in the trace, verdict"
  grep -E "^interop_sub: (writer|restart|OK|MISMATCH|TIMEOUT)|expired=[1-9]" "$BIN/m2_sub.out" | cut -c1-300 | head -30
  echo "--- subscriber: the counters around the expiry (known=1, then known=0 with expired=1, then known=1 again)"
  grep -E "participants known=" "$BIN/m2_sub.out" | sed -E 's/.*samples rx=([0-9]+).*participants (known=[0-9]+ expired=[0-9]+ \[[^]]*\]).*/rx=\1 \2/' | uniq -c | head -20
  rm -f "$BIN/m2_sub.out" "$BIN/m2_pub.out"
}

case "${1:-}" in
  gate) gate > "$OUT/m2-gate.log" ;;
  lab) lab > "$OUT/m2-lab.log" ;;
  case-a) case_a > "$OUT/m2-case-a.log" ;;
  build) build_blood > "$OUT/m2-build.log" ;;
  case-b) case_b > "$OUT/m2-case-b.log" ;;
  case-c) case_c > "$OUT/m2-case-c.log" ;;
  case-d) case_d > "$OUT/m2-case-d.log" ;;
  case-e) case_e > "$OUT/m2-case-e.log" ;;
  case-f) case_f > "$OUT/m2-case-f.log" ;;
  *) echo "targets: gate | lab | build | case-a | case-b | case-c | case-d | case-e | case-f" >&2; exit 2 ;;
esac
echo "written to $OUT"
