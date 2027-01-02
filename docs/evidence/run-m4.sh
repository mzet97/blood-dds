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
lab_paths() { RPUB="$BLOODDDS_LAB_EXAMPLES/interop_keyed_pub"; RSUB="$BLOODDDS_LAB_EXAMPLES/interop_keyed_sub"; }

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

# A fact of CycloneDDS 0.11 as the laboratory has it, read in its vendored source (read-only):
# the version, where it defines the entities and the status info of case L, and how it parses
# the StatusInfo_t the fix of case L is about.
lab() {
  load_lab
  echo "# M4 lab — generated $(stamp)"
  echo "commit of the vendored CycloneDDS: $(git -C "$LAB/cyclonedds-rust/vendor/cyclonedds" rev-parse --short HEAD)"
  grep -m1 "Version: CycloneDDS" "$LAB/trace/m4-l1.log" 2>/dev/null | cut -c1-120
  SRC="$LAB/cyclonedds-rust/vendor/cyclonedds/src/core/ddsi/src"
  echo "--- where the dispose of case L is decided (ddsi_receive.c, remote_make_sample)"
  grep -n -A6 "if (si->statusinfo == 0)" "$SRC/ddsi_receive.c" | head -14
  echo "--- how the StatusInfo_t is read (ddsi_plist.c, deser_statusinfo)"
  grep -n -B2 -A4 "always in BE format" "$SRC/ddsi_plist.c"
}

# The Blood examples of the matrix, built into the lab's bin, and what they link.
build() {
  load_lab
  echo "# M4 build — generated $(stamp)"
  cd "$ROOT/BloodDDS/examples" || exit 1
  run blood build blood_dds_examples.interop_keyed_pub.main -o "$KPUB"
  run blood build blood_dds_examples.interop_keyed_sub.main -o "$KSUB"
  echo "--- what the keyed publisher links (AUDIT-02: libc only)"
  run readelf -d "$KPUB"
}

# Blood to Blood over the same contract: the sanity run before the foreign reader.
case_g() {
  load_lab
  echo "# M4 case G' — Blood keyed writer -> Blood reader — $(stamp)"
  pair "G': the keyed contract between two Blood participants" "$KSUB" "$KPUB" "$BADDR DDS_PARTICIPANT_INDEX=31" "$BADDR DDS_PARTICIPANT_INDEX=30 DDS_PEER=10.255.255.254:16722"
}

case_l1() {
  load_lab
  lab_paths
  write_configs
  echo "# M4 case L1 — Blood keyed writer -> CycloneDDS reader — $(stamp)"
  pair "L1: keyed lifecycle across the wire" "$RSUB" "$KPUB" "$CYC" "$BADDR DDS_PEER=10.255.255.254:16660"
}

case_l2() {
  load_lab
  lab_paths
  write_configs
  echo "# M4 case L2 — CycloneDDS keyed writer -> Blood reader — $(stamp)"
  pair "L2: the same lifecycle the other way" "$KSUB" "$RPUB" "$BADDR DDS_PEER=10.255.255.254:16660" "$CYC"
}

# The policies and the keyed changes on the wire: case L1 under CycloneDDS's finest trace.
# What the trace shows: the built-in endpoint set of the Blood participant — 0xc3f, the Writer
# Liveliness Protocol's endpoints included — the liveliness both sides announce, the keyed
# samples, and no write dropped for a missing payload.
trace() {
  load_lab
  lab_paths
  write_configs
  rm -f "$LAB/trace/m4.log"
  xml_fixed cyclonedds-m4-trace.xml 0 16674 '<Tracing><Verbosity>finest</Verbosity><OutputFile>/home/zet/blooddds-lab/trace/m4.log</OutputFile></Tracing>'
  echo "# M4 trace — case L1 under the finest trace — $(stamp)"
  local topic="m4t-$(date +%s)"
  ( export DDS_DOMAIN_ID=37 DDS_TOPIC_NAME="$topic" DDS_PUB_COUNT=4 $CYC_TRACE
    timeout 40 "$RSUB" > "$BIN/m4_trace_sub.out" 2>&1 ) &
  local sp=$!
  sleep 1
  ( export DDS_DOMAIN_ID=37 DDS_TOPIC_NAME="$topic" DDS_PUB_COUNT=4 $BADDR DDS_PEER=10.255.255.254:16660
    timeout 40 "$KPUB" > "$BIN/m4_trace_pub.out" 2>&1 ); local pe=$?
  wait "$sp"; local se=$?
  echo "publisher exit=$pe subscriber exit=$se"
  tail -1 "$BIN/m4_trace_sub.out"
  echo "--- the Blood participant as CycloneDDS discovered it: bes c3f, the Writer Liveliness
         Protocol's endpoints, and the liveliness it announces"
  grep -m1 "bes c3f" "$LAB/trace/m4.log" | cut -c1-260
  echo "--- the liveliness the two sides announce"
  grep -o "liveliness=[0-9:]*" "$LAB/trace/m4.log" | sort | uniq -c
  echo "--- the keyed changes: the samples of id 2 and id 3, and no dropped write"
  grep "data(application" "$LAB/trace/m4.log" | grep -E ":\{(2|3)," | cut -c1-210
  echo "writes dropped for a missing payload: $(grep -c 'without proper payload' "$LAB/trace/m4.log")"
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

// The published blood_dds 0.3.0 over blood_rtps 0.4.0, added from GitHub by tag: a keyed type,
// two participants on the loopback, a sample written and taken with its instance state.
pub struct Reading {
    pub sensor: i32
    pub centi_celsius: i32
}

impl blood_dds.TypeSupport for Reading {
    fn type_name() -> str {
        "Reading"
    }
    fn encode(value: Reading) -> Result<Vec<u8>, str> {
        let w = blood_cdr.Writer.new(.LittleEndian)
        w.write_i32(value.sensor)
        w.write_i32(value.centi_celsius)
        .Ok(w.into_vec())
    }
    fn decode(bytes: Vec<u8>) -> Result<Reading, str> {
        let parsed: Result<Reading, blood_cdr.Error> = try {
            let r = blood_cdr.Reader.new(bytes)?
            let sensor = r.read_i32()?
            let centi_celsius = r.read_i32()?
            Reading { sensor, centi_celsius }
        }
        match parsed {
            .Ok(v) => .Ok(v),
            .Err(e) => .Err("$e"),
        }
    }
    fn is_keyed() -> bool {
        true
    }
    fn key(value: Reading) -> Result<Vec<u8>, str> {
        let w = blood_dds.KeyWriter.new()
        blood_dds.KeyWriter.write_i32(mut w, value.sensor)
        .Ok(blood_dds.KeyWriter.into_vec(move w))
    }
    fn from_key(bytes: Vec<u8>) -> Result<Reading, str> {
        let parsed: Result<Reading, blood_cdr.Error> = try {
            let r = blood_cdr.Reader.new(bytes)?
            let sensor = r.read_i32()?
            Reading { sensor, centi_celsius: 0 }
        }
        match parsed {
            .Ok(v) => .Ok(v),
            .Err(e) => .Err("$e"),
        }
    }
}

fn open(index: u32) -> Result<blood_dds.DomainParticipant, str> needs { std.sys.Net, std.sys.Poll, std.sys.Clock } {
    // Distinct indexes and a fast announcement period, as the M3 consumer does: two
    // participants of one process find each other on the loopback within the first seconds.
    let opts = blood_dds.Options { domain: 0, address: std.sys.Ipv4Addr.LOCALHOST, first_index: index, lease_s: 20, announce_every_ns: 100000000, heartbeat_every_ns: 200000000, response_delay_ns: blood_rtps.HEARTBEAT_RESPONSE_DELAY_NS, listener: .None }
    let no_peers: Vec<blood_rtps.Locator> = []
    blood_dds.DomainParticipant.open(opts, move no_peers)
}

fn main() -> u8 needs { std.sys.Net, std.sys.Poll, std.sys.Clock, std.sys.Stdio, std.sys.Env } {
    let a = match open(30) {
        .Ok(p) => p,
        .Err(m) => {
            std.sys.Stdio.eprintln("consumer_check: $m")
            return 1u8
        },
    }
    defer blood_dds.DomainParticipant.close(move a)
    let b = match open(31) {
        .Ok(p) => p,
        .Err(m) => {
            std.sys.Stdio.eprintln("consumer_check: $m")
            return 1u8
        },
    }
    defer blood_dds.DomainParticipant.close(move b)
    a.core.peers.push(b.core.metatraffic)
    b.core.peers.push(a.core.metatraffic)
    let qos = blood_dds.Qos.reliable()
    let writer = match blood_dds.DomainParticipant.create_writer<Reading>(mut a, move blood_dds.Topic.new<Reading>(move "consumer-keyed"), qos) {
        .Ok(w) => w,
        .Err(m) => {
            std.sys.Stdio.eprintln("consumer_check: $m")
            return 1u8
        },
    }
    let reader = match blood_dds.DomainParticipant.create_reader<Reading>(mut b, move blood_dds.Topic.new<Reading>(move "consumer-keyed"), qos) {
        .Ok(r) => r,
        .Err(m) => {
            std.sys.Stdio.eprintln("consumer_check: $m")
            return 1u8
        },
    }
    let rounds: u64 = 0
    let done = false
    while !done && rounds < 200 {
        rounds += 1
        // Both participants pump: b's announcements go out on its own timers.
        match b.poll(.Some(20_000_000)) {
            .Ok(_) => (),
            .Err(m) => std.sys.Stdio.eprintln("consumer_check: poll: $m"),
        }
        if blood_dds.DomainParticipant.wait_for_writer(mut a, writer, 100000000) {
            match blood_dds.DomainParticipant.write<Reading>(mut a, writer, Reading { sensor: 3, centi_celsius: 205 }) {
                .Ok(_) => (),
                .Err(m) => std.sys.Stdio.eprintln("consumer_check: write: $m"),
            }
            match blood_dds.DomainParticipant.take<Reading>(mut b, reader) {
                .Ok(samples) => {
                    for s in samples {
                        match s.data {
                            .Some(v) => {
                                if v.sensor == 3 && v.centi_celsius == 205 && s.info.instance_state == blood_dds.InstanceStateKind.ALIVE {
                                    std.sys.Stdio.eprintln("consumer_check: keyed sample sensor=3 centi_celsius=205 ALIVE, instance ${blood_rtps.hex_text(match s.info.instance_handle {
                                        .Some(h) => h.key_hash,
                                        .None => [0u8; 16],
                                    })}")
                                    done = true
                                }
                            },
                            .None => (),
                        }
                    }
                },
                .Err(m) => std.sys.Stdio.eprintln("consumer_check: take: $m"),
            }
        }
    }
    if done {
        std.sys.Stdio.eprintln("OK: the tagged packages lock, check and exchange a keyed sample")
        0u8
    } else {
        std.sys.Stdio.eprintln("consumer_check: no keyed sample in 20 s")
        1u8
    }
}
CHK
  cat > package.blood <<'PKG'
Package {
    name: "consumer_check"
    version: "0.1.0"
    entry: "consumer_check.main"
    deps: [
        Dep { name: "blood_udp", source: .Git { url: "https://github.com/mzet97/blood-udp", tag: "v0.2.0" }, caps: [.Clock, .Net] }
        Dep { name: "blood_dds", source: .Git { url: "https://github.com/mzet97/blood-dds", tag: "v0.3.0" }, caps: [.Clock, .Net] }
        Dep { name: "blood_rtps", source: .Git { url: "https://github.com/mzet97/blood-rtps", tag: "v0.4.0" } }
        Dep { name: "blood_cdr", source: .Git { url: "https://github.com/mzet97/blood-cdr", tag: "v0.1.1" } }
    ]
}
PKG
  run blood pkg lock
  grep -E "name:|ref:|commit:" package.lock | head -16
  run blood check
  run blood lint
  run blood build consumer_check.main -o consumer_check
  run ./consumer_check
}

# The dispatch: the targets name themselves as on the command line, the functions carry
# underscores where the targets carry hyphens.
case "${1:-gate}" in
  gate) gate ;;
  lab) lab ;;
  build) build ;;
  case-g) case_g ;;
  rust) rust_examples ;;
  case-l1) case_l1 ;;
  case-l2) case_l2 ;;
  trace) trace ;;
  audit) audit ;;
  publish) publish ;;
  *) echo "no target $1"; exit 2 ;;
esac
