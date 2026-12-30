# Interoperability

Commands, pinned references and results of the matrix A–F between BloodDDS and CycloneDDS
through the `cyclonedds-rust` binding. **Status: NOT RUN.** This page is filled as each case is
executed; a case never appears here as passed without its log under `docs/evidence/`.

## Pinned references

| Item | Value |
|---|---|
| Binding | `https://github.com/mzet97/cyclonedds-rust` at `e3d368df1b1f3975f2f280d0b260a7a62c77f48a` |
| CycloneDDS C library | the `vendor/cyclonedds` submodule commit of that revision (recorded here after the clone) |
| Lab copy | `~/blooddds-lab/cyclonedds-rust` inside WSL (isolated; the owner's research checkouts under `D:\TI\git\tese\…` and `C:\Users\mathe\cyclonedds-rust` are never touched) |
| Build | `cargo build --locked -p cyclonedds-test-suite --example interop_pub --example interop_sub` |

Known before the first run: the pinned commit is not present in any local checkout (verified by
searching the pack index of each clone). The newest local commit is `81144c48` on `main`
(fetched 2026-12-18), whose `interop_pub.rs`/`interop_sub.rs` match the contract below byte for
byte. If the pinned commit cannot be fetched, the run uses `81144c48` and says so in every log.

## Contract (§7.1 of the master prompt)

- DDS type name `InteropTestMessage` (Rust struct `TestMessage`), no key. Fields in order:
  `id: i32`, `value: i32`, `text: bounded string<64>` (`adr_bst(8, 64)`), sent as a CDR string
  with length and NUL — never as a 64-byte array; at most 63 bytes of text.
- Environment: `DDS_DOMAIN_ID` (lab default 37), `DDS_TOPIC_NAME` (unique per run),
  `DDS_PUB_COUNT` (default 10). Same values in both processes.
- Data: for `i` in `0..N`: `id = i`, `value = i * 10`, `text = "hello"`. Then the end marker
  `id = -1`, `value = -1`, `text = "done"` (not counted in `N`).
- Order: subscriber first, publisher second. The Rust publisher sleeps 500 ms before sending;
  the Rust subscriber times out after 30 s. The Blood side waits for the match with a deadline.
- The Rust subscriber counts samples until `id == -1`; it does not check `value` or `text`.

## Commands

(to be written after the first successful build)

## Matrix

| Case | Publisher → subscriber | Runs | Result | Evidence |
|---|---|---|---|---|
| A | Rust → Rust (control) | — | NOT RUN | — |
| B | Blood → Blood | ×3 | NOT RUN | — |
| C | Rust → Blood | ×3 | NOT RUN | — |
| D | Blood → Rust (+ independent capture) | ×3 | NOT RUN | — |
| E | Blood ↔ incompatible peer (domain, topic, type, QoS) | — | NOT RUN | — |
| F | Blood ↔ restarted peer | — | NOT RUN | — |

Discovery mode observed (multicast vs unicast peers): NOT RUN.

## Constraints established before the first run (M1)

These are platform facts, each measured and recorded in `docs/environment.md`; they shape how
the matrix will be run.

- **Same host, same domain: no shared multicast port.** `bind_udp` in Blood 0.0.26 sets no
  `SO_REUSEADDR`, and a second bind on a port CycloneDDS already holds fails `EADDRINUSE`
  (code 98) — the SPDP multicast port `7410 + 250·D` (16650 for `D = 37`) cannot be shared.
  For cases C and D on one host, at least one side must discover through **unicast peers**
  (CycloneDDS: `<Discovery><Peers><Peer address="localhost"/></Peers></Discovery>` plus
  `<General><Interfaces><address>127.0.0.1</address>`, with participant ids giving distinct
  unicast ports), or the two sides must run in separate network namespaces. Multicast between
  the two is only possible on two machines (M6).
- **Datagram ceiling of 1472 octets** on any MTU-1500 path, the loopback included; a larger
  UDP datagram is dropped silently. The matrix uses samples of a few dozen octets; anything
  larger needs RTPS fragmentation (M3).
- **No global arrival order** between two sockets; the subscriber checks sequence numbers per
  writer and the set of samples, never the interleaving.
- **Vendor id `VENDORID_UNKNOWN {0,0}`** and protocol version 2.3 on the wire until the OMG
  assigns a vendor id (owner action). Whether CycloneDDS accepts vendor 0 in SPDP/SEDP data is
  itself an observation of case B; if it refuses, the case is recorded as BLOCKED on that
  condition, not worked around.
- The Blood side cannot `exit` from a library and does not spawn processes; `tshark` (case D)
  is started by the test harness around the Blood programs, never by them.
