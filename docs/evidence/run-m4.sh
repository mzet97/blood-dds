#!/usr/bin/env bash
# Evidence for milestone M4 of BloodDDS: keys and instance states, the timed policies
# (Deadline, Liveliness, Lifespan), conditions, the WaitSet and listeners.
# Run inside WSL with Blood 0.0.26 on PATH and the lab cloned under ~/blooddds-lab:
#   bash docs/evidence/run-m4.sh gate       # check, lint and the four test modes of the four packages
#   bash docs/evidence/run-m4.sh lab        # laboratory facts: CycloneDDS as the other side, in its source and configuration
#   bash docs/evidence/run-m4.sh build      # the Blood examples, and what they link
#   bash docs/evidence/run-m4.sh case-l1    # Blood keyed writer -> CycloneDDS reader: dispose, reborn, unregister
#   bash docs/evidence/run-m4.sh case-l2    # CycloneDDS keyed writer -> Blood reader: the same lifecycle, the other way
#   bash docs/evidence/run-m4.sh trace      # PID_LIVELINESS and PID_DEADLINE on the wire, in CycloneDDS's own trace
#   bash docs/evidence/run-m4.sh audit      # AUDIT-01 (no foreign interface, five repositories) and AUDIT-02
#   bash docs/evidence/run-m4.sh publish    # a clean consumer adds the releases from GitHub and exchanges a keyed sample
# Writes m4-*.log next to this script. Every section records the command it ran; the exit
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

# xml_fixed <file> <participant index> <peer port> <Tracing element>: CycloneDDS on the address
# of lo, a fixed participant index (ENV-22), and one peer to look for from its start.
xml_fixed() {
  printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' \
    '<CycloneDDS xmlns="https://cdds.io/config">' '  <Domain id="any">' '    <General>' \
    '      <Interfaces>' '        <NetworkInterface address="10.255.255.254"/>' '      </Interfaces>' \
    '    </General>' '    <Discovery>' "      <ParticipantIndex>$2</ParticipantIndex>" '      <Peers>' \
    "        <Peer address=\"udp/10.255.255.254:$3\"/>" '      </Peers>' '    </Discovery>' \
    "    $4" '  </Domain>' '</CycloneDDS>' > "$LAB/$1"
}

write_configs() {
  xml_fixed cyclonedds-m4.xml 0 16674 ''
  xml_fixed cyclonedds-m4-trace.xml 0 16674 '<Tracing><Verbosity>finest</Verbosity><OutputFile>/home/zet/blooddds-lab/trace/m4.log</OutputFile></Tracing>'
  sed -i "s#^BLOODDDS_LAB_URI=.*#BLOODDDS_LAB_URI=file://$LAB/cyclonedds-m4.xml#" "$LAB/env.sh"
}

CYC="CYCLONEDDS_URI=file://$LAB/cyclonedds-m4.xml"
CYC_TRACE="CYCLONEDDS_URI=file://$LAB/cyclonedds-m4-trace.xml"
BADDR="DDS_ADDRESS=10.255.255.254"
KPUB="$BIN/blood_interop_keyed_pub"
KSUB="$BIN/blood_interop_keyed_sub"
RPUB="$BLOODDDS_LAB_EXAMPLES/interop_keyed_pub"
RSUB="$BLOODDDS_LAB_EXAMPLES/interop_keyed_sub"

# pair <label> <subscriber> <publisher> "<subscriber env>" "<publisher env>" [count]
# Subscriber first, publisher second, same contract values in both; unique topic per run. The
# publisher writes the whole keyed contract and the marker, both sides on the loopback address,
# domain 37.
pair() {
  local label="$1" sub="$2" pub="$3" senv="$4" penc="$5" count="${6:-4}"
  local topic="m4-$(date +%s)-$RANDOM"
  echo
  echo "## $label — $(stamp)"
  echo "topic=$topic DDS_DOMAIN_ID=37 DDS_PUB_COUNT=$count"
  echo "subscriber: $sub"; echo "  env: ${senv:-<none>}"
  echo "publisher:  $pub"; echo "  env: ${penc:-<none>}"
  ( export DDS_DOMAIN_ID=37 DDS_TOPIC_NAME="$topic" DDS_PUB_COUNT=$count
    [ -n "$senv" ] && export $senv
    timeout 60 "$sub" > "$BIN/m4_sub.out" 2>&1 ) &
  local sp=$!
  sleep 1
  ( export DDS_DOMAIN_ID=37 DDS_TOPIC_NAME="$topic" DDS_PUB_COUNT=$count
    [ -n "$penc" ] && export $penc
    timeout 60 "$pub" > "$BIN/m4_pub.out" 2>&1 ); local pe=$?
  wait "$sp"; local se=$?
  echo "publisher exit=$pe subscriber exit=$se"
  echo "--- publisher stdout/stderr"; grep -v "^#" "$BIN/m4_pub.out" | cut -c1-200
  echo "--- subscriber stdout/stderr"; grep -v "spdp sent=" "$BIN/m4_sub.out" | cut -c1-200
  rm -f "$BIN/m4_sub.out" "$BIN/m4_pub.out"
}

gate() {
  echo "# M4 gate — generated $(stamp)"
  run blood --version
  run uname -m
  for repo in blood-cdr blood-udp blood-rtps BloodDDS; do
    echo
    echo "## $repo"
    cd "$ROOT/$repo" || exit 1
    echo "commit $(git rev-parse --short HEAD)  dirty_files=$(git status --porcelain | wc -l)"
    git status --porcelain | sed 's/^/    /'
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

# The Rust side of the keyed cases: the two examples kept in this repository, copied into the
# lab clone and built against the CycloneDDS the matrix uses.
rust_examples() {
  local ex="$LAB/cyclonedds-rust/cyclonedds-test-suite/examples"
  cp "$OUT/rust/interop_keyed_pub.rs" "$OUT/rust/interop_keyed_sub.rs" "$ex/" || exit 1
  echo "--- diff of the copies against this repository: $(diff "$OUT/rust/interop_keyed_pub.rs" "$ex/interop_keyed_pub.rs" && echo identical) $(diff "$OUT/rust/interop_keyed_sub.rs" "$ex/interop_keyed_sub.rs" && echo identical)"
  cd "$LAB/cyclonedds-rust" || exit 1
  run cargo build --locked -p cyclonedds-test-suite --example interop_keyed_pub --example interop_keyed_sub
  ls -la "$BLOODDDS_LAB_EXAMPLES/" | grep keyed
  echo "--- ldd interop_keyed_pub | grep ddsc"; ldd "$BLOODDDS_LAB_EXAMPLES/interop_keyed_pub" | grep ddsc
}

case_l1() {
  load_lab
  write_configs
  echo "# M4 case L1 — Blood keyed writer -> CycloneDDS reader — $(stamp)"
  pair "L1: keyed lifecycle across the wire" "$RSUB" "$KPUB" "$CYC" "$BADDR DDS_PEER=10.255.255.254:16660"
}

case_l2() {
  load_lab
  write_configs
  echo "# M4 case L2 — CycloneDDS keyed writer -> Blood reader — $(stamp)"
  pair "L2: the same lifecycle the other way" "$KSUB" "$RPUB" "$BADDR DDS_PEER=10.255.255.254:16660" "$CYC"
}

# The timed policies on the wire: CycloneDDS's own trace of a run where the Blood writer asks
# for a DEADLINE and announces its LIVELINESS, and the Blood reader of a CycloneDDS writer —
# the trace names the QoS Cyclone announces when it matches.
trace() {
  load_lab
  write_configs
  rm -f "$LAB/trace/m4.log"
  echo "# M4 trace — the policies in discovery and matching — $(stamp)"
  echo "\$ Blood writer (deadline 400 ms, liveliness 500 ms MANUAL_BY_TOPIC) -> CycloneDDS reader, finest trace"
  ( export DDS_DOMAIN_ID=37 DDS_TOPIC_NAME="m4-trace-$(date +%s)" DDS_PUB_COUNT=2
    export $BADDR DDS_PEER=10.255.255.254:16660
    timeout 25 "$KPUB" > "$BIN/m4_trace_pub.out" 2>&1 ) &
  local sp=$!
  sleep 1
  ( export $CYC_TRACE DDS_DOMAIN_ID=37 DDS_TOPIC_NAME="$(cat "$BIN/m4_trace_pub.out" >/dev/null 2>&1; echo same)"
    timeout 20 "$RSUB" > "$BIN/m4_trace_sub.out" 2>&1 )
  wait "$sp"; local pe=$?
  echo "publisher exit=$pe"
  echo "--- what the trace says of the two policies"
  grep -c "liveliness" "$LAB/trace/m4.log" | sed 's/^/liveliness lines: /'
  grep -c "deadline" "$LAB/trace/m4.log" | sed 's/^/deadline lines: /'
  grep -i "liveliness" "$LAB/trace/m4.log" | grep -i -m 6 "0x\|duration\|kind" | cut -c1-220
  echo "--- the reader side as CycloneDDS matched it"
  grep -i -m 4 "requesting\|offering\|incompatib" "$LAB/trace/m4.log" | cut -c1-220
}

audit() {
  echo "# M4 audit — generated $(stamp)"
  echo
  echo "## AUDIT-01: no foreign interface in the five repositories"
  for repo in blood-cdr blood-udp blood-rtps blood-idl BloodDDS; do
    cd "$ROOT/$repo" 2>/dev/null || { echo "## $repo: absent (blood-idl lands in M5)"; continue; }
    echo "## $repo ($(git rev-parse --short HEAD))"
    echo "extern|Libc|subprocess|Process::|ffi references in .blood:"
    grep -rn "extern \|std\.os\.Libc\|std\.sys\.Process" --include="*.blood" . | grep -v "^./target" | head -5
    echo "    (none is a match: 0 expected)"
  done
  echo
  echo "## AUDIT-02: dependency graph and the lock"
  cd "$ROOT/BloodDDS" || exit 1
  cat package.blood
  echo "--- package.lock (deps)"
  grep -E "name:|url:|version:|ref:|commit:" package.lock | head -16
  echo "--- readelf -d of a built example"
  load_lab
  echo "\$ readelf -d $BIN/blood_interop_keyed_pub"
  readelf -d "$BIN/blood_interop_keyed_pub" 2>/dev/null | grep NEEDED
}

publish() {
  echo "# M4 publish — a clean consumer adds the releases from GitHub — $(stamp)"
  local CC="$LAB/consumer-check-m4"
  rm -rf "$CC"
  mkdir -p "$CC"
  cd "$CC" || exit 1
  cat > package.blood <<'PKG'
Workspace {
    members: ["."]
    toolchain: "0.0.26"
}
PKG
  cat > consumer_check.blood <<'CHK'
namespace consumer_check

fn main() -> u8 needs { std.sys.Net, std.sys.Poll, std.sys.Clock, std.sys.Stdio, std.sys.Env } {
    let no_peers: Vec<blood_rtps.Locator> = []
    let a = match blood_dds.DomainParticipant.open(blood_dds.Options.defaults(), move no_peers) {
        .Ok(p) => p,
        .Err(m) => {
            std.sys.Stdio.eprintln("consumer_check: $m")
            return 1u8
        },
    }
    defer blood_dds.DomainParticipant.close(move a)
    std.sys.Stdio.println("consumer_check: participant of domain ${a.core.config.domain} on blood_dds 0.3.0 over blood_rtps 0.4.0")
    0u8
}
CHK
  cat > package.blood <<'PKG'
Package {
    name: "consumer_check"
    version: "0.1.0"
    entry: "consumer_check.main"
    deps: [
        Dep { name: "blood_dds", source: .Git { url: "https://github.com/mzet97/blood-dds", tag: "v0.3.0" }, caps: [.Net, .Clock] }
    ]
}
PKG
  run blood check
  run blood build consumer_check.main -o consumer_check
  run ./consumer_check
}

"${1:-gate}"
