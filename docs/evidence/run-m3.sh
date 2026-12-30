#!/usr/bin/env bash
# Evidence for milestone M3 of BloodDDS: reliable user data, TRANSIENT_LOCAL, fragmentation.
# Run inside WSL with Blood 0.0.26 on PATH and the lab cloned under ~/blooddds-lab:
#   bash docs/evidence/run-m3.sh gate       # check, lint and the four test modes of the four packages
#   bash docs/evidence/run-m3.sh lab        # laboratory facts: CycloneDDS as the other side, in its source and configuration
#   bash docs/evidence/run-m3.sh build      # the Blood examples, and what they link
#   bash docs/evidence/run-m3.sh case-g     # Blood -> Blood: 5000 and 40000 octets, three times each
#   bash docs/evidence/run-m3.sh case-h     # Rust publisher -> Blood subscriber: the same sizes, three times each
#   bash docs/evidence/run-m3.sh case-i     # Blood publisher -> Rust subscriber: the same, three times each, with a trace
#   bash docs/evidence/run-m3.sh case-j     # a TRANSIENT_LOCAL reader two seconds late, in every pairing
#   bash docs/evidence/run-m3.sh case-k     # CycloneDDS as the fragmenter: its fragment size and what the Blood reader counts
#   bash docs/evidence/run-m3.sh audit      # AUDIT-01 (no foreign interface, five repositories) and AUDIT-02
#   bash docs/evidence/run-m3.sh publish    # a clean consumer adds the releases from GitHub and exchanges a large sample
# Writes m3-*.log next to this script. Every section records the command it ran; the exit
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

# xml_fixed <file> <participant index> <peer port> <Tracing element>: CycloneDDS on the address of
# lo, a fixed participant index (ENV-22), and one peer to look for from its start.
xml_fixed() {
  printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' \
    '<CycloneDDS xmlns="https://cdds.io/config">' '  <Domain id="any">' '    <General>' \
    '      <Interfaces>' '        <NetworkInterface address="10.255.255.254"/>' '      </Interfaces>' \
    '    </General>' '    <Discovery>' "      <ParticipantIndex>$2</ParticipantIndex>" '      <Peers>' \
    "        <Peer address=\"udp/10.255.255.254:$3\"/>" '      </Peers>' '    </Discovery>' \
    "    $4" '  </Domain>' '</CycloneDDS>' > "$LAB/$1"
}

write_configs() {
  xml_fixed cyclonedds-m3.xml 0 16674 ''
  xml_fixed cyclonedds-m3-trace.xml 0 16674 '<Tracing><Verbosity>finest</Verbosity><OutputFile>/home/zet/blooddds-lab/trace/m3.log</OutputFile></Tracing>'
  xml_fixed cyclonedds-m3-config.xml 0 16674 "<Tracing><Verbosity>config</Verbosity><OutputFile>$LAB/trace/m3-config.log</OutputFile></Tracing>"
  xml_fixed cyclonedds-m3-index1.xml 1 16660 ''
  sed -i "s#^BLOODDDS_LAB_URI=.*#BLOODDDS_LAB_URI=file://$LAB/cyclonedds-m3.xml#" "$LAB/env.sh"
}

CYC="CYCLONEDDS_URI=file://$LAB/cyclonedds-m3.xml"
CYC_TRACE="CYCLONEDDS_URI=file://$LAB/cyclonedds-m3-trace.xml"
CYC_CONFIG="CYCLONEDDS_URI=file://$LAB/cyclonedds-m3-config.xml"
CYC1="CYCLONEDDS_URI=file://$LAB/cyclonedds-m3-index1.xml"
BADDR="DDS_ADDRESS=10.255.255.254"
BSUB="$BIN/blood_large_sub"
BPUB="$BIN/blood_large_pub"

# pair <label> <subscriber> <publisher> <seconds> "<subscriber env>" "<publisher env>"
# Subscriber first, publisher second, same contract values in both; unique topic per run. The
# publisher writes three samples and the marker, both sides on the loopback address, domain 37.
pair() {
  local label="$1" sub="$2" pub="$3" delay="$4" senv="$5" penc="$6"
  local topic="m3-$(date +%s)-$RANDOM"
  echo
  echo "## $label — $(stamp)"
  echo "topic=$topic DDS_DOMAIN_ID=37 DDS_PUB_COUNT=3"
  echo "subscriber: $sub"; echo "  env: ${senv:-<none>}"
  echo "publisher:  $pub"; echo "  env: ${penc:-<none>}"
  ( export DDS_DOMAIN_ID=37 DDS_TOPIC_NAME="$topic" DDS_PUB_COUNT=3
    [ -n "$senv" ] && export $senv
    timeout 60 "$sub" > "$BIN/m3_sub.out" 2>&1 ) &
  local sp=$!
  sleep "$delay"
  ( export DDS_DOMAIN_ID=37 DDS_TOPIC_NAME="$topic" DDS_PUB_COUNT=3
    [ -n "$penc" ] && export $penc
    timeout 60 "$pub" > "$BIN/m3_pub.out" 2>&1 ); local pe=$?
  wait "$sp"; local se=$?
  echo "publisher exit=$pe subscriber exit=$se"
  echo "--- publisher stdout/stderr"; grep -v "^#" "$BIN/m3_pub.out" | cut -c1-220
  echo "publisher samples written: $(grep -c '^#' "$BIN/m3_pub.out")"
  echo "--- subscriber stdout/stderr"; grep -v "^#\|spdp sent=" "$BIN/m3_sub.out" | cut -c1-220
  echo "subscriber samples validated: $(grep -c '^#' "$BIN/m3_sub.out")"
  rm -f "$BIN/m3_sub.out" "$BIN/m3_pub.out"
}

gate() {
  echo "# M3 gate — generated $(stamp)"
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

# The Rust side of the large-data cases: the two examples kept in this repository, copied into
# the lab clone and built against the CycloneDDS the matrix uses.
rust_examples() {
  local ex="$LAB/cyclonedds-rust/cyclonedds-test-suite/examples"
  cp "$OUT/rust/interop_large_pub.rs" "$OUT/rust/interop_large_sub.rs" "$ex/" || exit 1
  echo "--- diff of the copies against this repository: $(diff "$OUT/rust/interop_large_pub.rs" "$ex/interop_large_pub.rs" && echo identical) $(diff "$OUT/rust/interop_large_sub.rs" "$ex/interop_large_sub.rs" && echo identical)"
  cd "$LAB/cyclonedds-rust" || exit 1
  run cargo build --locked -p cyclonedds-test-suite --example interop_large_pub --example interop_large_sub
  ls -la "$BLOODDDS_LAB_EXAMPLES/" | grep large
  echo "--- ldd interop_large_pub | grep ddsc"; ldd "$BLOODDDS_LAB_EXAMPLES/interop_large_pub" | grep ddsc
}

# A fact of CycloneDDS 0.11 as the laboratory has it, read in its vendored source (read-only):
# cyc_fact <path under vendor/cyclonedds> <extended pattern>
cyc_fact() {
  local f="$LAB/cyclonedds-rust/vendor/cyclonedds/$1" p="$2"
  echo "\$ grep -n -E '$p' -- $1"
  grep -n -E "$p" "$f" | cut -c1-200
}

lab() {
  echo "# M3 laboratory — CycloneDDS 0.11 through cyclonedds-rust as the other side — generated $(stamp)"
  echo "## configuration files written by this script"
  write_configs
  for f in cyclonedds-m3.xml cyclonedds-m3-trace.xml cyclonedds-m3-config.xml cyclonedds-m3-index1.xml; do echo "--- \$LAB/$f"; cat "$LAB/$f"; done
  load_lab_cyc
  cd "$LAB/cyclonedds-rust" || exit 1
  echo
  echo "## clone"
  echo "commit $(git rev-parse HEAD)  (expected e3d368df1b1f3975f2f280d0b260a7a62c77f48a)"
  echo "vendor/cyclonedds submodule: $(git submodule status 2>&1 | head -2 | tr '\n' ' ')"
  echo
  echo "## the Rust examples of the large-data cases"
  rust_examples
  cd "$LAB" || exit 1
  echo
  echo "## the configuration CycloneDDS runs with (its own dump at startup, in its trace file)"
  : > "$LAB/trace/m3-config.log"
  ( export $CYC_CONFIG DDS_DOMAIN_ID=37 DDS_TOPIC_NAME="m3-config-$$" DDS_TIMEOUT_MS=1500
    timeout 10 "$RSUB" > "$BIN/m3_cfg.out" 2>&1 ); echo "interop_large_sub with Verbosity=config: exit $? (a TIMEOUT is expected: nobody writes)"
  grep -E "FragmentSize|MaxSampleSize|MaxMessageSize|DefragReliableMaxSamples|ParticipantIndex|HeartbeatInterval|NackDelay|AckDelay|PreEmptiveAckDelay|MaxFragsRexmitSample" "$LAB/trace/m3-config.log" | sed -E 's/^[0-9.]+ \[[0-9]+\] [^ ]+ config: /  /' | sort -u
  rm -f "$BIN/m3_cfg.out"
  echo
  echo "## facts of CycloneDDS the interop with large data depends on, in its source (read-only)"
  D=src/core/ddsi/src
  cyc_fact $D/ddsi__cfgelems.h 'STRING\("FragmentSize"'
  cyc_fact $D/ddsi_receive.c 'have_seen_heartbeat'
  cyc_fact $D/ddsi_receive.c 'gap_end_seq = lastseq \+ 1|ddsi_defrag_notegap \(pwr->defrag, 1, gap_end_seq\)'
  cyc_fact $D/ddsi_endpoint_match.c 'm->seq = wr->seq|pretend_everything_acked = true'
  cyc_fact $D/ddsi_hbcontrol.c 'min = whcst->min_seq|hb->firstSN = ddsi_to_seqno \(min\)'
  cyc_fact src/core/ddsc/src/dds_whc.c 'st->min_seq = intv->min|wrinfo->hdepth = |wrinfo->tldepth = '
  cyc_fact $D/ddsi_receive.c 'fragmentSize <= 1024 && msg->fragmentSize < rst->gv->config.fragment_size|fragmentSize >= msg->sampleSize|ddsi_vendor_is_eclipse \(rst->vendor\)'
  cyc_fact $D/ddsi_transmit.c 'ddcmn->smhdr.flags \|= DDSI_DATAFRAG_FLAG_INLINE_QOS'
}

build_blood() {
  echo "# Blood examples of M3 — built $(stamp)"
  echo "BloodDDS commit $(cd "$ROOT/BloodDDS" && git rev-parse --short HEAD)  dirty_files=$(cd "$ROOT/BloodDDS" && git status --porcelain | wc -l)"
  cd "$ROOT/BloodDDS/examples" || exit 1
  for e in large_sub large_pub interop_sub interop_pub; do
    run blood build "blood_dds_examples.$e.main" -o "$BIN/blood_$e"
  done
  for b in blood_large_sub blood_large_pub; do
    echo "--- readelf -d $b | grep NEEDED"; readelf -d "$BIN/$b" | grep NEEDED
  done
}

load_lab_cyc() { load_lab; RSUB="$BLOODDDS_LAB_EXAMPLES/interop_large_sub"; RPUB="$BLOODDDS_LAB_EXAMPLES/interop_large_pub"; }

case_g() {
  echo "# Case G — Blood -> Blood with large samples — generated $(stamp)"
  echo "The subscriber validates the id order, the length and every octet of each sample (octet i is (id + i) & 0xff) and the marker; its last line counts the DATA_FRAGs it re-assembled from."
  load_lab_cyc
  for i in 1 2 3; do
    pair "G$i/5000: Blood subscriber, Blood publisher" "$BSUB" "$BPUB" 0.5 "$BADDR DDS_PARTICIPANT_INDEX=7 DDS_PAYLOAD_BYTES=5000" "$BADDR DDS_PARTICIPANT_INDEX=8 DDS_PAYLOAD_BYTES=5000"
  done
  for i in 1 2 3; do
    pair "G$i/40000: Blood subscriber, Blood publisher" "$BSUB" "$BPUB" 0.5 "$BADDR DDS_PARTICIPANT_INDEX=7 DDS_PAYLOAD_BYTES=40000" "$BADDR DDS_PARTICIPANT_INDEX=8 DDS_PAYLOAD_BYTES=40000"
  done
}

case_h() {
  echo "# Case H — Rust publisher -> Blood subscriber with large samples — generated $(stamp)"
  echo "CycloneDDS fragments at its own FragmentSize (1344 B by default, the same as Blood's FRAGMENT_SIZE); the Blood subscriber re-assembles and validates every octet."
  load_lab_cyc
  cd "$LAB" || exit 1
  for i in 1 2 3; do
    pair "H$i/5000: Blood subscriber, Rust publisher" "$BSUB" "$RPUB" 0.5 "$BADDR DDS_PARTICIPANT_INDEX=7 DDS_PAYLOAD_BYTES=5000" "$CYC DDS_PAYLOAD_BYTES=5000"
  done
  for i in 1 2 3; do
    pair "H$i/40000: Blood subscriber, Rust publisher" "$BSUB" "$RPUB" 0.5 "$BADDR DDS_PARTICIPANT_INDEX=7 DDS_PAYLOAD_BYTES=40000" "$CYC DDS_PAYLOAD_BYTES=40000"
  done
}

case_i() {
  echo "# Case I — Blood publisher -> Rust subscriber with large samples — generated $(stamp)"
  echo "The Rust subscriber validates the same contract. The last run leaves CycloneDDS's finest trace: what its reader saw of the first sample, and that no repair was asked for it."
  load_lab_cyc
  cd "$LAB" || exit 1
  for i in 1 2 3; do
    pair "I$i/5000: Rust subscriber, Blood publisher" "$RSUB" "$BPUB" 0.5 "$CYC DDS_PAYLOAD_BYTES=5000" "$BADDR DDS_PARTICIPANT_INDEX=8 DDS_PAYLOAD_BYTES=5000"
  done
  for i in 1 2; do
    pair "I$i/40000: Rust subscriber, Blood publisher" "$RSUB" "$BPUB" 0.5 "$CYC DDS_PAYLOAD_BYTES=40000" "$BADDR DDS_PARTICIPANT_INDEX=8 DDS_PAYLOAD_BYTES=40000"
  done
  : > "$LAB/trace/m3.log"
  pair "I3/40000: Rust subscriber, Blood publisher — with CycloneDDS's finest trace" "$RSUB" "$BPUB" 0.5 "$CYC_TRACE DDS_PAYLOAD_BYTES=40000" "$BADDR DDS_PARTICIPANT_INDEX=8 DDS_PAYLOAD_BYTES=40000"
  echo "--- CycloneDDS finest trace of I3/40000: the HEARTBEATs of the user writer it received, the DATAFRAGs of sample #1, and every ACKNACK and NACKFRAG it sent"
  grep -E "recv: HEARTBEAT\(|DATAFRAG\(.*#1/|acknack .* -> .*:103:|nackfrag" "$LAB/trace/m3.log" | grep -v ":c2\|:c7" | cut -c1-200
}

case_j() {
  echo "# Case J — a TRANSIENT_LOCAL reader two seconds late — generated $(stamp)"
  echo "The publisher writes three samples and the marker without waiting for a reader (DDS_MATCH_MS=0) and holds for six seconds; the reader's participant appears two seconds after the process starts, when the samples are already written. It must get the whole history, in order, and the marker. J4 is the control: CycloneDDS with itself."
  load_lab_cyc
  cd "$LAB" || exit 1
  local LATE="DDS_DURABILITY=transient-local DDS_START_DELAY_MS=2000" NOW="DDS_DURABILITY=transient-local DDS_MATCH_MS=0 DDS_HOLD_MS=6000"
  for i in 1 2; do
    pair "J$i.1: Blood reader late, Blood TRANSIENT_LOCAL writer" "$BSUB" "$BPUB" 0.5 "$BADDR DDS_PARTICIPANT_INDEX=7 $LATE" "$BADDR DDS_PARTICIPANT_INDEX=8 $NOW"
    pair "J$i.2: Rust reader late, Blood TRANSIENT_LOCAL writer" "$RSUB" "$BPUB" 0.5 "$CYC $LATE" "$BADDR DDS_PARTICIPANT_INDEX=8 $NOW"
    pair "J$i.3: Blood reader late, Rust TRANSIENT_LOCAL writer" "$BSUB" "$RPUB" 0.5 "$BADDR DDS_PARTICIPANT_INDEX=7 $LATE" "$CYC $NOW"
    pair "J$i.4: Rust reader late, Rust TRANSIENT_LOCAL writer (control)" "$RSUB" "$RPUB" 0.5 "$CYC $LATE" "$CYC1 $NOW"
  done
  echo
  echo "## J5: the control — a VOLATILE reader two seconds late gets nothing from before it matched"
  pair "J5: Blood reader late, Blood VOLATILE writer (expected: TIMEOUT, 0 samples)" "$BSUB" "$BPUB" 0.5 "$BADDR DDS_PARTICIPANT_INDEX=7 DDS_START_DELAY_MS=2000 DDS_TIMEOUT_MS=6000" "$BADDR DDS_PARTICIPANT_INDEX=8 DDS_MATCH_MS=0"
}

case_k() {
  echo "# Case K — CycloneDDS as the fragmenter — generated $(stamp)"
  echo "A 40000-octet sample from CycloneDDS: its configuration says at what size it fragments, and the Blood subscriber counts the DATA_FRAGs it received — 30 for a sample of 40012 octets at 1344 octets a fragment, the size Blood cuts at too."
  load_lab_cyc
  cd "$LAB" || exit 1
  pair "K1: Blood subscriber, Rust publisher, 40000 octets" "$BSUB" "$RPUB" 0.5 "$BADDR DDS_PARTICIPANT_INDEX=7 DDS_PAYLOAD_BYTES=40000" "$CYC DDS_PAYLOAD_BYTES=40000"
  echo "--- CycloneDDS's own configuration, dumped at its start (Verbosity=config): the publisher alone for a second, waiting for no reader"
  ( export $CYC_CONFIG DDS_DOMAIN_ID=37 DDS_TOPIC_NAME="m3-k-$$" DDS_MATCH_MS=1000
    timeout 10 "$RPUB" > "$BIN/m3_k.out" 2>&1 ); echo "interop_large_pub alone: exit $? (TIMEOUT expected: no reader)"
  grep -E "FragmentSize|MaxSampleSize|ParticipantIndex" "$BIN/m3_k.out" | sed -E 's/^[0-9.]+ \[[0-9]+\] interop_la: config: /  /' | sort -u
  rm -f "$BIN/m3_k.out"
  echo "--- the same sample from Blood: the publisher says how many DATA_FRAGs it cut, at blood_dds.FRAGMENT_SIZE (1344)"
  pair "K2: Blood subscriber, Blood publisher, 40000 octets" "$BSUB" "$BPUB" 0.5 "$BADDR DDS_PARTICIPANT_INDEX=7 DDS_PAYLOAD_BYTES=40000" "$BADDR DDS_PARTICIPANT_INDEX=8 DDS_PAYLOAD_BYTES=40000"
}

# AUDIT-01: no foreign interface in any package of the graph — the five repositories, manifests
# and pins on record. AUDIT-02: Blood -> Blood with an empty environment, large samples included.
audit() {
  echo "# M3 independence audit — generated $(stamp)"
  repos=(blood-cdr blood-udp blood-rtps blood-idl BloodDDS)
  pat='extern service|\bffi\b|allow_ffi|allow_callbacks|std\.os\.Libc|std\.sys\.Process|@export|abi\.C|std\.Unsafe|\.spawn|Command'
  total=0
  for repo in "${repos[@]}"; do
    cd "$ROOT/$repo" || exit 1
    n=$(find . -name "*.blood" -not -path "./.blood/*" | wc -l)
    total=$((total + n))
    echo "## $repo — commit $(git rev-parse --short HEAD) — $n .blood files"
    echo "\$ grep -rn -i -E \"$pat\" --include='*.blood' (excluding .blood/ build dir)"
    grep -rn -i -E "$pat" --include="*.blood" --exclude-dir=.blood . ; echo "[grep exit $? — 1 means no match]"
    echo "\$ manifests"
    for m in package.blood workspace.blood examples/package.blood; do
      [ -f "$m" ] && { echo "--- $m"; cat "$m"; }
    done
  done
  echo
  echo "## total .blood files audited: $total"
  echo "## dependency graph (package.lock pins)"
  for repo in "${repos[@]}"; do
    cd "$ROOT/$repo" || exit 1
    [ -f package.lock ] && { echo "--- $repo/package.lock"; grep -E "name:|commit:|caps:" package.lock; }
  done
  echo
  echo "## what the Blood binaries of M3 link (readelf -d | grep NEEDED)"
  for b in blood_large_sub blood_large_pub; do echo "--- $b"; readelf -d "$BIN/$b" | grep NEEDED; done
  echo
  echo "## AUDIT-02: Blood -> Blood under env -i, 40000 octets"
  local topic="audit-$(date +%s)"
  echo "env -i PATH=\$HOME/.local/bin:/usr/bin:/bin HOME=\$HOME DDS_DOMAIN_ID=37 DDS_TOPIC_NAME=$topic DDS_PUB_COUNT=3 DDS_PAYLOAD_BYTES=40000 DDS_ADDRESS=10.255.255.254"
  ( env -i PATH="$HOME/.local/bin:/usr/bin:/bin" HOME="$HOME" DDS_DOMAIN_ID=37 DDS_TOPIC_NAME="$topic" DDS_PUB_COUNT=3 DDS_PAYLOAD_BYTES=40000 \
           DDS_ADDRESS=10.255.255.254 DDS_PARTICIPANT_INDEX=7 timeout 60 "$BIN/blood_large_sub" > "$BIN/m3_sub.out" 2>&1 ) &
  local sp=$!
  sleep 0.5
  ( env -i PATH="$HOME/.local/bin:/usr/bin:/bin" HOME="$HOME" DDS_DOMAIN_ID=37 DDS_TOPIC_NAME="$topic" DDS_PUB_COUNT=3 DDS_PAYLOAD_BYTES=40000 \
           DDS_ADDRESS=10.255.255.254 DDS_PARTICIPANT_INDEX=8 timeout 60 "$BIN/blood_large_pub" > "$BIN/m3_pub.out" 2>&1 ); echo "publisher exit=$?"
  wait "$sp"; echo "subscriber exit=$?"
  grep -E "^OK|^TIMEOUT|^MISMATCH" "$BIN/m3_pub.out" "$BIN/m3_sub.out"
  rm -f "$BIN/m3_sub.out" "$BIN/m3_pub.out"
  echo
  echo "## by comparison: the third-party DDS the Rust examples link"
  load_lab_cyc
  echo "\$ ldd interop_large_pub | grep ddsc"; ldd "$BLOODDDS_LAB_EXAMPLES/interop_large_pub" | grep ddsc
}

# A clean consumer adds blood-dds from GitHub by tag — resolving blood-cdr, blood-rtps and
# blood-udp from GitHub too — and runs the program below: two participants on the loopback that
# find each other, match a typed writer with a typed reader, and exchange a sample too large for
# one datagram. The consumer lives here, so that no program ships inside a library package.
publish() {
  echo "# M3 publication — consumer check from GitHub — generated $(stamp)"
  dir="$HOME/blooddds-lab/consumer-check-m3"
  rm -rf "$dir" && mkdir -p "$dir" && cd "$dir" || exit 1
  printf 'Package {\n    name: "consumer_check"\n    version: "0.0.0"\n    entry: "consumer_check.main"\n}\n' > package.blood
  cat > main.blood <<'BLOOD'
// Minimal consumer of the published packages, added from GitHub: a type with its encoder and
// decoder, two participants on the loopback, a typed exchange of a sample too large for one
// datagram, and one line of verdict.
namespace consumer_check

pub struct Reading {
    pub sensor: i32
    pub data: Vec<u8>
}

fn reading_decode(payload: [u8]) -> Result<Reading, blood_cdr.Error> {
    try {
        let r = blood_cdr.Reader.new(payload)?
        let sensor = r.read_i32()?
        let len = r.read_sequence_len()?
        if len > 1048576 {
            let at = r.pos()
            fail blood_cdr.Error.BoundExceeded { at, len, bound: 1048576 }
        }
        let data: Vec<u8> = Vec.with_capacity<u8>(len)
        let i: u64 = 0
        while i < len {
            data.push(r.read_u8()?)
            i += 1
        }
        r.expect_end()?
        Reading { sensor, data }
    }
}

impl blood_dds.TypeSupport for Reading {
    fn type_name() -> str {
        "Reading"
    }
    fn encode(value: Reading) -> Result<Vec<u8>, str> {
        let w = blood_cdr.Writer.new(.LittleEndian)
        w.write_i32(value.sensor)
        let written: Result<Vec<u8>, blood_cdr.Error> = try {
            w.write_sequence_len(value.data.len())?
            for b in value.data {
                w.write_u8(b)
            }
            w.into_vec()
        }
        blood_dds.or_cdr_text(move written)
    }
    fn decode(payload: [u8]) -> Result<Reading, str> {
        blood_dds.or_cdr_text(move reading_decode(payload))
    }
}

fn open(index: u32) -> Result<blood_dds.DomainParticipant, str> needs { std.sys.Net, std.sys.Poll, std.sys.Clock } {
    let opts = blood_dds.Options { domain: 0, address: std.sys.Ipv4Addr.LOCALHOST, first_index: index, lease_s: 20, announce_every_ns: 100000000, heartbeat_every_ns: 200000000, response_delay_ns: blood_rtps.HEARTBEAT_RESPONSE_DELAY_NS }
    let no_peers: Vec<blood_rtps.Locator> = []
    blood_dds.DomainParticipant.open(opts, move no_peers)
}

fn pump(mut p: blood_dds.DomainParticipant, ms: u64) needs { std.sys.Net, std.sys.Poll, std.sys.Clock, std.sys.Stdio } {
    let rounds = ms / 20
    let i: u64 = 0
    while i < rounds {
        match blood_dds.DomainParticipant.poll(mut p, .Some(20_000_000)) {
            .Ok(_) => (),
            .Err(m) => std.sys.Stdio.eprintln("consumer_check: poll: $m"),
        }
        i += 1
    }
}

fn qos() -> blood_dds.Qos {
    blood_dds.Qos { reliable: true, transient_local: false, depth: 8 }
}

pub fn main() -> u8 needs { std.sys.Net, std.sys.Poll, std.sys.Clock, std.sys.Stdio } {
    let a = match open(20) {
        .Ok(p) => p,
        .Err(m) => {
            std.sys.Stdio.eprintln("consumer_check: cannot open: $m")
            return 1u8
        },
    }
    defer blood_dds.DomainParticipant.close(move a)
    let b = match open(21) {
        .Ok(p) => p,
        .Err(m) => {
            std.sys.Stdio.eprintln("consumer_check: cannot open: $m")
            return 1u8
        },
    }
    defer blood_dds.DomainParticipant.close(move b)
    let b_meta = b.core.metatraffic
    a.core.peers.push(b_meta)
    let a_meta = a.core.metatraffic
    b.core.peers.push(a_meta)
    let publisher = blood_dds.DomainParticipant.create_publisher(a)
    let writer = match blood_dds.Publisher.create_writer<consumer_check.Reading>(publisher, mut a, move blood_dds.Topic.new<consumer_check.Reading>(move "readings"), qos()) {
        .Ok(w) => w,
        .Err(m) => {
            std.sys.Stdio.eprintln("consumer_check: cannot create: $m")
            return 1u8
        },
    }
    let subscriber = blood_dds.DomainParticipant.create_subscriber(b)
    let reader = match blood_dds.Subscriber.create_reader<consumer_check.Reading>(subscriber, mut b, move blood_dds.Topic.new<consumer_check.Reading>(move "readings"), qos()) {
        .Ok(r) => r,
        .Err(m) => {
            std.sys.Stdio.eprintln("consumer_check: cannot create: $m")
            return 1u8
        },
    }
    // one thread, two participants: each wait pumps only its own, so the handshake is done first
    pump(mut a, 100)
    pump(mut b, 200)
    if !blood_dds.DomainParticipant.wait_for_writer(mut a, writer, 3_000_000_000) {
        std.sys.Stdio.eprintln("consumer_check: no reader matched")
        return 1u8
    }
    if !blood_dds.DomainParticipant.wait_for_reader(mut b, reader, 3_000_000_000) {
        std.sys.Stdio.eprintln("consumer_check: no writer matched")
        return 1u8
    }
    // 40000 octets in fragments of blood_dds.FRAGMENT_SIZE: the count the library computes
    let fragments = blood_rtps.fragment_count(40008, blood_dds.FRAGMENT_SIZE)
    let payload: Vec<u8> = Vec.with_capacity<u8>(40000)
    let i: u64 = 0
    while i < 40000 {
        payload.push((i & 0xff).to_u8())
        i += 1
    }
    match blood_dds.DomainParticipant.write(mut a, writer, consumer_check.Reading { sensor: 7, data: payload }) {
        .Ok(_) => (),
        .Err(m) => {
            std.sys.Stdio.eprintln("consumer_check: cannot write: $m")
            return 1u8
        },
    }
    pump(mut a, 100)
    pump(mut b, 300)
    let samples = blood_dds.DomainParticipant.take<consumer_check.Reading>(mut b, reader)
    let got: u64 = 0
    let whole = false
    match samples {
        .Ok(list) => for s in move list {
            let r = s.data
            got += 1
            let wrong: u64 = 0
            let k: u64 = 0
            while k < r.data.len() {
                if r.data[k] != (k & 0xff).to_u8() {
                    wrong += 1
                }
                k += 1
            }
            whole = r.sensor == 7 && r.data.len() == 40000 && wrong == 0
            std.sys.Stdio.eprintln("consumer_check: #${r.sensor} octets=${r.data.len()} out_of_place=$wrong")
        },
        .Err(m) => std.sys.Stdio.eprintln("consumer_check: cannot take: $m"),
    }
    std.sys.Stdio.eprintln("consumer_check: typed samples=${got} of 40000 octets in $fragments fragments at ${blood_dds.FRAGMENT_SIZE} versions cdr=${blood_cdr.PADDING_MASK} rtps=${blood_rtps.PROTOCOL_VERSION.major}.${blood_rtps.PROTOCOL_VERSION.minor}")
    if got == 1 && whole {
        0u8
    } else {
        1u8
    }
}
BLOOD
    # blood_udp first, as a direct dependency with its capabilities: a transitive dependency
    # that uses host services makes `blood pkg add` stop with "authority approval required";
    # declared directly, no Grant is needed. The three others are direct too.
    # the releases checked: the versions of the packages' package.blood
    ver="$(grep -o 'version: "[0-9][0-9.]*"' "$ROOT/BloodDDS/package.blood" | head -1 | cut -d'"' -f2)"
    rver="$(grep -o 'version: "[0-9][0-9.]*"' "$ROOT/blood-rtps/package.blood" | head -1 | cut -d'"' -f2)"
    echo "# the releases checked: blood-dds v$ver, blood-rtps v$rver (versions of their package.blood)"
    run blood pkg add "github:mzet97/blood-udp@v0.2.0" --name blood_udp --caps .Net,.Clock
    run blood pkg add "github:mzet97/blood-dds@v$ver" --name blood_dds --caps .Net,.Clock
    run blood pkg add "github:mzet97/blood-rtps@v$rver" --name blood_rtps
    run blood pkg add github:mzet97/blood-cdr@v0.1.1 --name blood_cdr
    run blood pkg lock
    echo "--- package.blood"; cat package.blood
    echo "--- package.lock"; cat package.lock
    run blood check
    run blood lint
    run blood build consumer_check.main -o "$BIN/consumer_check_m3"
    run "$BIN/consumer_check_m3"
}

case "${1:-}" in
  gate) gate > "$OUT/m3-gate.log" ;;
  lab) lab > "$OUT/m3-lab.log" ;;
  audit) audit > "$OUT/m3-audit.log" ;;
  publish) publish > "$OUT/m3-publish.log" ;;
  build) build_blood > "$OUT/m3-build.log" ;;
  case-g) case_g > "$OUT/m3-case-g.log" ;;
  case-h) case_h > "$OUT/m3-case-h.log" ;;
  case-i) case_i > "$OUT/m3-case-i.log" ;;
  case-j) case_j > "$OUT/m3-case-j.log" ;;
  case-k) case_k > "$OUT/m3-case-k.log" ;;
  *) echo "targets: gate | lab | build | case-g | case-h | case-i | case-j | case-k | audit | publish" >&2; exit 2 ;;
esac
echo "written to $OUT"
