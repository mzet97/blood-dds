#!/usr/bin/env bash
# Evidence for milestone M1 of BloodDDS. Run inside WSL with Blood 0.0.26 on PATH:
#   bash docs/evidence/run-m1.sh
# Writes m1-gate.log, m1-loopback.log and m1-audit.log next to this script. Every section
# records the command it ran; exit status of each step is printed after it.
set -u
export PATH="$HOME/.local/bin:$PATH"
export BLOOD_TOOLCHAIN_AUTO=1
ROOT=/mnt/d/TI/git
OUT="$(cd "$(dirname "$0")" && pwd)"
BIN="$HOME/blooddds-lab/bin"
mkdir -p "$BIN"
stamp() { date -u +"%Y-%m-%dT%H:%M:%SZ"; }
run() { echo "\$ $*"; "$@" 2>&1; echo "[exit $?]"; }
libs=(blood-cdr blood-udp blood-rtps BloodDDS)

gate() {
  echo "# M1 gate — generated $(stamp)"
  run blood --version
  run uname -m
  for repo in "${libs[@]}"; do
    echo
    echo "## $repo"
    cd "$ROOT/$repo" || exit 1
    echo "commit $(git rev-parse --short HEAD)  dirty_files=$(git status --porcelain | wc -l)"
    run blood check
    run blood lint
    for mode in "" "--seeds 0:64" "--engine native" "--release"; do
      # shellcheck disable=SC2086
      out=$(blood test $mode 2>&1 | grep -E "^ok|FAIL|fail|refused=[1-9]" | tail -3)
      echo "\$ blood test $mode"; echo "$out"; echo "[exit ${PIPESTATUS[0]}]"
    done
    if [ -d examples ]; then
      cd examples || exit 1
      run blood check
      run blood lint
    fi
  done
}

loopback() {
  echo "# M1 explicit-locator exchange — generated $(stamp)"
  cd "$ROOT/BloodDDS/examples" || exit 1
  run blood build blood_dds_examples.explicit_sub.main -o "$BIN/explicit_sub" --release
  run blood build blood_dds_examples.explicit_pub.main -o "$BIN/explicit_pub" --release
  echo
  echo "## readelf -d (NEEDED entries only)"
  for b in explicit_sub explicit_pub; do
    echo "$b: $(readelf -d "$BIN/$b" | grep NEEDED | sed 's/^ *0x[0-9a-f]* //' | tr '\n' ' ')"
    echo "$b rpath/runpath: $(readelf -d "$BIN/$b" | grep -c -E 'RPATH|RUNPATH')"
  done
  port=17421
  for round in 1 2 3; do
    echo
    echo "## positive run $round (fresh processes, port $port)"
    BLOOD_DDS_PORT=$port "$BIN/explicit_sub" > "$BIN/sub.out" 2> "$BIN/sub.err" &
    sp=$!
    sleep 0.3
    BLOOD_DDS_PORT=$port BLOOD_DDS_COUNT=5 "$BIN/explicit_pub" > "$BIN/pub.out" 2> "$BIN/pub.err"; pe=$?
    wait "$sp"; se=$?
    echo "publisher exit=$pe subscriber exit=$se"
    echo "--- publisher stdout"; cat "$BIN/pub.out"
    echo "--- publisher stderr"; cat "$BIN/pub.err"
    echo "--- subscriber stdout"; cat "$BIN/sub.out"
    echo "--- subscriber stderr"; cat "$BIN/sub.err"
    port=$((port + 1))
  done
  echo
  echo "## negative paths"
  echo "\$ BLOOD_DDS_PORT=17431 BLOOD_DDS_TIMEOUT_MS=400 explicit_sub   (no publisher)"
  BLOOD_DDS_PORT=17431 BLOOD_DDS_TIMEOUT_MS=400 "$BIN/explicit_sub"; echo "exit $?"
  echo "\$ BLOOD_DDS_PORT=abc explicit_pub"
  BLOOD_DDS_PORT=abc "$BIN/explicit_pub"; echo "exit $?"
  echo "\$ BLOOD_DDS_HOST=999.1.1.1 explicit_sub"
  BLOOD_DDS_HOST=999.1.1.1 "$BIN/explicit_sub"; echo "exit $?"
  echo "\$ BLOOD_DDS_PORT=70000 explicit_pub"
  BLOOD_DDS_PORT=70000 "$BIN/explicit_pub"; echo "exit $?"
  echo "\$ second subscriber on a bound address"
  BLOOD_DDS_PORT=17432 BLOOD_DDS_TIMEOUT_MS=1500 "$BIN/explicit_sub" >/dev/null 2>&1 & sp=$!
  sleep 0.2
  BLOOD_DDS_PORT=17432 BLOOD_DDS_TIMEOUT_MS=1500 "$BIN/explicit_sub"; echo "exit $? (second)"
  wait "$sp"; echo "first subscriber exit $?"
  echo "\$ BLOOD_DDS_COUNT=0 (marker only)"
  BLOOD_DDS_PORT=17433 BLOOD_DDS_TIMEOUT_MS=1500 "$BIN/explicit_sub" > "$BIN/sub.out" 2>&1 & sp=$!
  sleep 0.2
  BLOOD_DDS_PORT=17433 BLOOD_DDS_COUNT=0 "$BIN/explicit_pub" >/dev/null 2>&1; echo "publisher exit $?"
  wait "$sp"; echo "subscriber exit $?"; cat "$BIN/sub.out"
  rm -f "$BIN/sub.out" "$BIN/sub.err" "$BIN/pub.out" "$BIN/pub.err"
}

audit() {
  echo "# M1 independence audit — generated $(stamp)"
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
  for repo in "${libs[@]}"; do
    cd "$ROOT/$repo" || exit 1
    [ -f package.lock ] && { echo "--- $repo/package.lock"; grep -E "name:|commit:|caps:" package.lock; }
  done
}

case "${1:-all}" in
  gate) gate > "$OUT/m1-gate.log" ;;
  loopback) loopback > "$OUT/m1-loopback.log" ;;
  audit) audit > "$OUT/m1-audit.log" ;;
  publish)
    # A clean consumer adds the three libraries from GitHub (not from the local file://
    # sources) and runs the program below. The consumer lives here, in this script, so that
    # no program ships inside the blood_dds library package. The GitHub metadata at the top
    # of the log is appended from the Windows side with `gh repo view`.
    echo "# M1 publication — consumer check from GitHub — generated $(stamp)"
    dir="$HOME/blooddds-lab/consumer-check"
    rm -rf "$dir" && mkdir -p "$dir" && cd "$dir" || exit 1
    printf 'Package {\n    name: "consumer_check"\n    version: "0.0.0"\n    entry: "consumer_check.main"\n}\n' > package.blood
    cat > main.blood <<'BLOOD'
// Minimal consumer of the three published packages, added from GitHub. Decodes the
// 64-octet vector of RTPS 2.5 § 9.4.5.4 with blood_rtps, reads its payload with blood_cdr,
// and opens and closes a blood_udp reactor (which needs the .Net and .Clock grants the
// consumer gave it). Each raising call is turned into a `Result` with `try` and matched, so
// every failure is reported with its text; only `IoError` reaches the `catch` at the end.
namespace consumer_check

/// The serialized data of the first DATA submessage, encapsulation header included.
fn payload_of(m: blood_rtps.Message) -> [u8] {
    match m.submessages[0] {
        .Data { payload: .Some(pl), .. } => pl.bytes,
        _ => [],
    }
}

fn report(what: str, e: str) needs { std.sys.Stdio } {
    std.sys.Stdio.eprintln("consumer_check: $what: $e")
}

pub fn main() -> u8 needs { std.sys.Stdio, std.sys.Poll } {
    try {
        let v: [u8; 64] = b"\x52\x54\x50\x53\x02\x03\x00\x00\x01\x02\x03\x04\x05\x06\x07\x08\x09\x0a\x0b\x0c\x15\x05\x28\x00\x00\x00\x10\x00\x00\x00\x00\x00\x00\x00\x01\x03\x00\x00\x00\x00\x01\x00\x00\x00\x00\x01\x00\x00\x07\x00\x00\x00\x46\x00\x00\x00\x04\x00\x00\x00abc\x00"
        let stats = blood_rtps.ParseStats.new()
        let decoded: Result<blood_rtps.Message, blood_rtps.Error> = try blood_rtps.decode(v, mut stats)
        let m = match decoded {
            .Ok(m) => m,
            .Err(e) => {
                report("blood_rtps.decode", "$e")
                return 1u8
            },
        }
        let opened: Result<blood_cdr.Reader, blood_cdr.Error> = try blood_cdr.Reader.new(payload_of(m))
        let r = match opened {
            .Ok(r) => r,
            .Err(e) => {
                report("blood_cdr.Reader.new", "$e")
                return 1u8
            },
        }
        let ids: Result<i32, blood_cdr.Error> = try r.read_i32()
        let id = match ids {
            .Ok(x) => x,
            .Err(e) => {
                report("read_i32", "$e")
                return 1u8
            },
        }
        let values: Result<i32, blood_cdr.Error> = try r.read_i32()
        let value = match values {
            .Ok(x) => x,
            .Err(e) => {
                report("read_i32", "$e")
                return 1u8
            },
        }
        let texts: Result<str, blood_cdr.Error> = try r.read_string(64)
        let text = match texts {
            .Ok(x) => x,
            .Err(e) => {
                report("read_string", "$e")
                return 1u8
            },
        }
        let spdp: Result<blood_rtps.Locator, blood_rtps.Error> = try blood_rtps.PortMapping.spdp_multicast_locator(blood_rtps.DEFAULT_PORT_MAPPING, 37)
        let where_to = match spdp {
            .Ok(l) => l,
            .Err(e) => {
                report("spdp_multicast_locator", "$e")
                return 1u8
            },
        }
        let reactor = blood_udp.Reactor.open()?
        blood_udp.Reactor.close(mut reactor)
        std.sys.Stdio.write_out("consumer_check: rtps submessages=${m.submessages.len()} sample id=$id value=$value text=$text spdp_d37=${blood_rtps.Locator.text(where_to)} udp max_datagram=${blood_udp.MAX_DATAGRAM}\n")?
        if id == 7 && value == 70 && text == "abc" && m.submessages.len() == 1 {
            0u8
        } else {
            1u8
        }
    } catch {
        e => {
            std.sys.Stdio.eprintln("consumer_check: $e")
            1u8
        },
    }
}
BLOOD
    run blood pkg add github:mzet97/blood-cdr@v0.1.0 --name blood_cdr
    run blood pkg add github:mzet97/blood-rtps@v0.1.0 --name blood_rtps
    run blood pkg add github:mzet97/blood-udp@v0.1.0 --name blood_udp --caps .Net,.Clock
    run blood pkg lock
    echo "--- package.blood"; cat package.blood
    echo "--- package.lock"; cat package.lock
    run blood check
    run blood lint
    run blood build consumer_check.main -o "$BIN/consumer_check"
    run "$BIN/consumer_check"
    ;;
  all) gate > "$OUT/m1-gate.log"; loopback > "$OUT/m1-loopback.log"; audit > "$OUT/m1-audit.log" ;;
esac
echo "written to $OUT"
