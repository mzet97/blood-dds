#!/usr/bin/env bash
# Evidence for milestone M2 of BloodDDS: the CycloneDDS laboratory and the interop matrix A–F.
# Run inside WSL with Blood 0.0.26 on PATH and the lab cloned under ~/blooddds-lab:
#   bash docs/evidence/run-m2.sh gate       # check, lint and the four test modes of the four packages
#   bash docs/evidence/run-m2.sh lab        # laboratory facts and configuration files
#   bash docs/evidence/run-m2.sh case-a     # Rust -> Rust control, both configurations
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

write_configs() {
  xml cyclonedds-loopback.xml 127.0.0.1 '<Tracing><Verbosity>config</Verbosity></Tracing>'
  xml cyclonedds-trace-127.xml 127.0.0.1 '<Tracing><Verbosity>finest</Verbosity><OutputFile>/home/zet/blooddds-lab/trace/m2-127.log</OutputFile></Tracing>'
  xml cyclonedds-lab.xml 10.255.255.254 '<Tracing><Verbosity>config</Verbosity></Tracing>'
  xml cyclonedds-trace.xml 10.255.255.254 '<Tracing><Verbosity>finest</Verbosity><OutputFile>/home/zet/blooddds-lab/trace/m2.log</OutputFile></Tracing>'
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
  for f in cyclonedds-lab.xml cyclonedds-trace.xml; do echo "--- \$LAB/$f"; cat "$LAB/$f"; done
  echo "--- \$LAB/env.sh"; cat "$LAB/env.sh"
  load_lab
  cd "$LAB" || exit 1   # CycloneDDS writes its trace file into the working directory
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

case "${1:-}" in
  gate) gate > "$OUT/m2-gate.log" ;;
  lab) lab > "$OUT/m2-lab.log" ;;
  case-a) case_a > "$OUT/m2-case-a.log" ;;
  *) echo "targets: gate | lab | case-a" >&2; exit 2 ;;
esac
echo "written to $OUT"
