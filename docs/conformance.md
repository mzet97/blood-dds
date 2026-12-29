# Conformance

Requirement → normative clause → module → test → state → evidence. States are `PASS`, `FAIL`,
`PARTIAL`, `BLOCKED` and `NOT RUN`. Nothing is marked `PASS` without a command that was run and
its output recorded under `docs/evidence/` or inline in `docs/environment.md`.

Normative references: OMG DDS 1.4, OMG DDSI-RTPS 2.5 (chapters 8 and 9; §§ 9.4 and 9.6 in
particular), OMG DDS-XTypes 1.3 (§§ 7.4, 7.6), OMG IDL 4.2. Clause numbers are written as
`chapter.section`; a clause marked *(confirm)* is pinned to the exact subsection when the test
that cites it is written.

## Legend

- **Spec** = required by the referenced specification. **Local** = a choice of this project
  (recorded in `docs/architecture.md`). **Observed** = behaviour of an external peer or of the
  platform, recorded as seen, not claimed.

## M0 — Environment and package graph

| ID | Requirement | Kind | Clause | Module | Test / command | State | Evidence |
|---|---|---|---|---|---|---|---|
| ENV-01 | Linux x86-64-v3 host with Blood 0.0.26 pinned | Local | — | all | `blood --version` → `blood 0.0.26 (#9278c48e)`; `toolchain: "0.0.26"` in every `workspace.blood` | PASS | `docs/environment.md` |
| ENV-02 | Compiler artifact validated by the release | Local | — | — | `sha256sum -c` of `blood-0.0.26-linux-x86_64.tar.gz` = `48d8559…c1e6` | PASS | `docs/environment.md` |
| ENV-03 | Clang 16+ available | Local | — | — | `clang --version` → 18.1.3 | PASS | `docs/environment.md` |
| ENV-04 | Library imported by a minimal consumer | Local | — | `blood_dds`, `blood_cdr`, `blood_rtps`, `blood_udp` | `blood build blood_dds_examples.main` prints one line per package; `readelf -d` lists only `libc.so.6` | PASS | `docs/environment.md` |
| ENV-05 | Tests discovered by the suite | Local | — | all | `blood test` in each package: `picked=N executed=N passed=N refused=0`; also `--engine native` and `--release`. `--seeds 0:64` reports `refused=1` until a `(seed)` test exists (first seeded properties arrive in M1) | PASS | `STATUS.md` |
| ENV-06 | Byte and integer primitives (LE/BE push/put, narrowing, sign extension, swap, shifts) | Local | — | platform | `probe_bytes` exit 0 | PASS | `docs/environment.md` |
| ENV-07 | Monotonic clock and wall clock | Local | — | platform | `probe_clock` exit 0 | PASS | `docs/environment.md` |
| ENV-08 | UDP bind, send, receive on loopback with sender address | Local | — | platform | `probe_udp` exit 0 × 3 | PASS | `docs/environment.md` |
| ENV-09 | Truncation semantics: oversize fails `EMSGSIZE`, buffer untouched, datagram consumed | Observed | — | platform | `probe_udp`: `oversize_consumed=true` | PASS | `docs/environment.md` |
| ENV-10 | Empty datagram valid (`len == 0`) | Observed | — | platform | `probe_udp`: `empty_datagram_len=0 valid=true` | PASS | `docs/environment.md` |
| ENV-11 | Non-blocking receive → `WouldBlock`; `Poll.wait` honours timeout and reports readiness | Local | — | platform | `probe_nonblocking` exit 0 | PASS | `docs/environment.md` |
| ENV-12 | `join_multicast_v4` implemented on Linux; same-host multicast delivery | Observed | — | platform | `probe_multicast`: join ok on `lo` and `192.168.1.11`; received from `127.0.0.1` | PASS | `docs/environment.md` |
| ENV-13 | Cross-host multicast in WSL2 mirrored mode | Observed | — | platform | two-machine test | NOT RUN | scheduled M6 |
| ENV-14 | Port sharing (`SO_REUSEADDR`) | Observed | — | platform | `probe_multicast`: second bind → `EADDRINUSE`; not available, participant ports must differ | PASS (documented limitation) | `docs/environment.md` |
| ENV-15 | No existing Blood package covers UDP/RTPS/CDR/DDS | Observed | — | — | `blood pkg search udp\|rtps\|cdr\|dds` → none | PASS | `docs/environment.md` |
| ENV-16 | Package consumption model (`.Git` tag, `--name`, lock with commit + blake3) | Local | — | — | scratch repo: `blood pkg add file://…@v0.1.0 --name …`; `blood pkg lock`; `blood pkg update` | PASS | `docs/environment.md` |
| AUDIT-01 | No `extern service`, `ffi`, `allow_ffi`, `std.os.Libc`, subprocess, bridge in any `.blood` or manifest | Local | — | all | `grep -rn -i -E "extern service\|\bffi\b\|allow_ffi\|allow_callbacks\|std\.os\.Libc\|std\.sys\.Process\|@export\|abi\.C\|std\.Unsafe\|\.spawn" --include="*.blood"` over the five repositories (30 files): no match; manifests carry no `caps`/`ffi`/`grants` | PASS (M0) | re-run at every milestone |
| AUDIT-02 | Binaries depend only on libc | Local | — | all | `readelf -d` on every built entry (run at every milestone) | PASS (M0 probes + examples) | `docs/environment.md` |

## M1 — CDR, RTPS wire, explicit-locator UDP

| ID | Requirement | Kind | Clause | Module | Test | State | Evidence |
|---|---|---|---|---|---|---|---|
| CDR-01 | XCDR1 little-endian vector: 20 bytes, byte-for-byte and field-by-field | Spec | XTypes 1.3 § 7.4 (CDR encapsulation) | `blood_cdr` | `cdr_tests.blood` | NOT RUN | — |
| CDR-02 | XCDR1 big-endian vector: 20 bytes | Spec | XTypes 1.3 § 7.4 | `blood_cdr` | `cdr_tests.blood` | NOT RUN | — |
| CDR-03 | Negative values, empty string, exact bound, above bound, multibyte UTF-8, missing NUL, short buffer, impossible length, unknown representation, non-trivial alignment | Spec + Local | XTypes 1.3 §§ 7.4, 7.6 | `blood_cdr` | `cdr_tests.blood` | NOT RUN | — |
| CDR-04 | Reject before allocating from external sizes | Local | — | `blood_cdr` | `cdr_tests.blood` | NOT RUN | — |
| RTPS-01 | 64-byte `DATA` datagram decodes, offsets 0–63 as specified, canonical re-encoding equals the vector | Spec | RTPS 2.5 § 9.3 (messages, submessages) | `blood_rtps` | `wire_tests.blood` | NOT RUN | — |
| RTPS-02 | Truncation sweep 0..63 never delivers the sample | Local | — | `blood_rtps` | `wire_tests.blood` | NOT RUN | — |
| RTPS-03 | Two consecutive submessages, ignorable unknown extension, zero length only for `PAD`/`INFO_TS`, incompatible flags rejected, cursor always advances | Spec | RTPS 2.5 § 9.4 (submessage semantics) | `blood_rtps` | `wire_tests.blood` | NOT RUN | — |
| RTPS-04 | Default ports `7400 + 250·D`; `D=0,P=0` → 7400, 7410, 7401, 7411; invalid ports rejected | Spec | RTPS 2.5 § 9.6 (UDP mapping) | `blood_rtps` | `ports_tests.blood` | NOT RUN | — |
| DEMO-01 | Two processes exchange a sample over UDP with explicit locators ("RTPS with explicit destinations") and a second type with different layout | Local | — | `blood_dds/examples` | run both binaries, compare output | NOT RUN | — |

## M2 — SPDP, reliable SEDP, typed API, matrix A–F

| ID | Requirement | Kind | Clause | Module | Test | State | Evidence |
|---|---|---|---|---|---|---|---|
| DISC-01 | SPDP announcement, periodic resend, initial response, lease, expiry, withdrawal, duplicates, peer restart | Spec | RTPS 2.5 § 9.6 | `blood_dds/discovery` | simulator + matrix F | NOT RUN | — |
| DISC-02 | SEDP reliable, `TransientLocal`, delivery to late joiners, removal propagation, obsolete entries | Spec | RTPS 2.5 § 9.6 | `blood_dds/discovery` | simulator | NOT RUN | — |
| REL-01 | Writer history, reader state per peer, `HEARTBEAT`/`ACKNACK`/`GAP`, retransmission, timers and limits | Spec | RTPS 2.5 § 9.4 | `blood_rtps/state` | simulator: drop first SEDP announcement → repair → delivery | NOT RUN | — |
| API-01 | `DomainParticipant`, `Topic<T>`, `Publisher`, `Subscriber`, `DataWriter<T>`, `DataReader<T>`, `SampleInfo`, `read`/`take`, `wait_for_match` | Spec (DDS 1.4 entities) | DDS 1.4 § 2.2 | `blood_dds/dds` | unit tests + examples | NOT RUN | — |
| QOS-01 | Offered/requested compatibility; `BestEffort` writer vs `Reliable` reader refused, inverse allowed; unsupported settings refused naming the policy | Spec | DDS 1.4 § 2.2.3 | `blood_dds/qos` | unit tests + matrix E | NOT RUN | — |
| SIM-01 | Loss, duplication, delay, reordering, reconnection, saturation under virtual time | Local | — | `blood_udp/sim` | simulator tests | NOT RUN | — |
| MODEL-01 | Finite model: one writer, two readers, three sequences, bounded history; no duplicate delivery, isolation, limits respected | Local | — | `blood_dds` | `pkg/verify` if available, otherwise exhaustive enumeration | NOT RUN | — |
| INTEROP-A…F | Matrix A–F, three runs each of B, C, D | Spec + Observed | RTPS 2.5 §§ 8, 9 | `blood_dds/examples` | see `docs/interop.md` | NOT RUN | — |

## M3–M6

Rows are added when each milestone starts; see `STATUS.md` for the current list.
