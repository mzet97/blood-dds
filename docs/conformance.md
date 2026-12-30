# Conformance

Requirement → normative clause → module → test → state → evidence. States are `PASS`, `FAIL`,
`PARTIAL`, `BLOCKED` and `NOT RUN`. Nothing is marked `PASS` without a command that was run and
its output recorded under `docs/evidence/` or inline in `docs/environment.md`.

Normative references: OMG DDS 1.4, OMG DDSI-RTPS 2.5 (chapter 8 = PIM, chapter 9 = PSM;
clauses 9.3–9.6 and 10 in particular), OMG DDS-XTypes 1.3 (§§ 7.4, 7.6), OMG IDL 4.2. RTPS
clause numbers were pinned against the specification text: 8.3.8.x are the PIM submessages,
9.4.5.x their PSM mapping, 9.3.1.2/9.3.1.3 the entity identifiers, 9.6.2.3 the default ports
and 10.2 the serialized payload header.

## Legend

- **Spec** = required by the referenced specification. **Local** = a choice of this project
  (recorded in `docs/architecture.md`). **Observed** = behaviour of an external peer or of the
  platform, recorded as seen, not claimed.
- Evidence files are produced by `docs/evidence/run-m1.sh` (`gate`, `loopback`, `audit`,
  `publish`) and `docs/evidence/run-m2.sh` (`lab`, `case-a`, … as the matrix proceeds); each
  records the commit of every package it exercised.

## M0 — Environment and package graph

| ID | Requirement | Kind | Clause | Module | Test / command | State | Evidence |
|---|---|---|---|---|---|---|---|
| ENV-01 | Linux x86-64-v3 host with Blood 0.0.26 pinned | Local | — | all | `blood --version` → `blood 0.0.26 (#9278c48e)`; `toolchain: "0.0.26"` in every `workspace.blood` | PASS | `docs/environment.md` |
| ENV-02 | Compiler artifact validated by the release | Local | — | — | `sha256sum -c` of `blood-0.0.26-linux-x86_64.tar.gz` = `48d8559…c1e6` | PASS | `docs/environment.md` |
| ENV-03 | Clang 16+ available | Local | — | — | `clang --version` → 18.1.3 | PASS | `docs/environment.md` |
| ENV-04 | Library imported by a minimal consumer | Local | — | `blood_dds`, `blood_cdr`, `blood_rtps`, `blood_udp` | `blood build blood_dds_examples.main` prints one line per package; `readelf -d` lists only `libc.so.6` | PASS | `docs/environment.md` |
| ENV-05 | Tests discovered by the suite | Local | — | all | `blood test` in each package: `picked=N executed=N passed=N refused=0`; also `--engine native` and `--release`. `--seeds 0:64` now runs in every package that has a `(seed)` test (`blood_cdr`, `blood_rtps`, `blood_udp`, `blood_dds`) | PASS | `docs/evidence/m1-gate.log` |
| ENV-06 | Byte and integer primitives (LE/BE push/put, narrowing, sign extension, swap, shifts) | Local | — | platform | `probe_bytes` exit 0 | PASS | `docs/environment.md` |
| ENV-07 | Monotonic clock and wall clock | Local | — | platform | `probe_clock` exit 0 | PASS | `docs/environment.md` |
| ENV-08 | UDP bind, send, receive on loopback with sender address | Local | — | platform | `probe_udp` exit 0 × 3 | PASS | `docs/environment.md` |
| ENV-09 | Truncation semantics: oversize fails `EMSGSIZE`, buffer untouched, datagram consumed | Observed | — | platform | `probe_udp`: `oversize_consumed=true` | PASS | `docs/environment.md` |
| ENV-10 | Empty datagram valid (`len == 0`) | Observed | — | platform | `probe_udp`: `empty_datagram_len=0 valid=true` | PASS | `docs/environment.md` |
| ENV-11 | Non-blocking receive → `WouldBlock`; `Poll.wait` honours timeout and reports readiness | Local | — | platform | `probe_nonblocking` exit 0 | PASS | `docs/environment.md` |
| ENV-12 | `join_multicast_v4` implemented on Linux; same-host multicast delivery | Observed | — | platform | `probe_multicast`: join ok on `lo` and `192.168.1.11`; received from `127.0.0.1` | PASS | `docs/environment.md` |
| ENV-13 | Cross-host multicast in WSL2 mirrored mode | Observed | — | platform | two-machine test | NOT RUN | scheduled M6 |
| ENV-14 | Port sharing (`SO_REUSEADDR`) | Observed | — | platform | `probe_multicast` and `probe_reuse`: second bind → `EADDRINUSE`; not available, participant ports must differ | PASS (documented limitation) | `docs/environment.md` |
| ENV-15 | No existing Blood package covers UDP/RTPS/CDR/DDS | Observed | — | — | `blood pkg search udp\|rtps\|cdr\|dds` → none | PASS | `docs/environment.md` |
| ENV-16 | Package consumption model (`.Git` tag, `--name`, lock with commit + blake3) | Local | — | — | clean consumer: `blood pkg add github:mzet97/blood-cdr@v0.1.0 --name blood_cdr` (and rtps, udp) from GitHub; `blood pkg lock` → 3 verified | PASS | `docs/evidence/m1-publish.log` |
| ENV-17 | Largest UDP datagram across the loopback; larger ones are dropped silently | Observed | — | platform | `probe_mtu`: 1472 octets cross, 1473 and above never arrive while the send succeeds (MTU 1500, no fragmentation) | PASS (documented limitation) | `docs/environment.md` |
| ENV-18 | UDP ordering on the loopback: kept within one sending socket, not kept between two sockets | Observed | — | platform | kernel measurement (0 inversions per sender, 1–7 between senders over 4–32 datagrams) and the seeded test of `blood_udp` | PASS (documented) | `docs/environment.md` |
| ENV-19 | Host capability grants of a dependency live in `package.lock` | Observed | — | packages | `Dep { …, caps: [.Net, .Clock] }` is refused by `blood check` until `blood pkg lock` writes `caps` into the `LockedDep` | PASS | `docs/environment.md` |
| ENV-20 | Loopback routing of this WSL2 in mirrored mode: `127.0.0.1` leaves through `loopback0` (index 3), `10.255.255.254` and `192.168.1.11` are delivered on `lo`; CycloneDDS silently drops every SPDP that arrives through an interface it did not enable | Observed | — | platform + external peer | `ip route get` for the three addresses; CycloneDDS `ddsi_discovery_spdp.c`: `handle_spdp_alive` → `accept_packet_from_interface` → `FIIIR_NO_MATCH`; case A with `127.0.0.1` → `TIMEOUT`, with `10.255.255.254` → `OK` | PASS (documented; fixes the lab configuration) | `docs/evidence/m2-lab.log`, `docs/evidence/m2-case-a.log` |
| ENV-21 | Non-root packet capture for the independent observation of case D | Observed | — | platform | `tshark -i lo` → `You do not have permission to capture on device "lo" (socket: Operation not permitted)`; user `zet` not in group `wireshark`; `sudo` not available to the agent | BLOCKED (owner: `sudo usermod -aG wireshark zet && sudo dpkg-reconfigure wireshark-common`, then restart the WSL session) | `docs/evidence/m2-lab.log` |
| AUDIT-01 | No `extern service`, `ffi`, `allow_ffi`, `allow_callbacks`, `std.os.Libc`, subprocess, bridge in any `.blood` or manifest | Local | — | all | `grep -rn -i -E "extern service\|\bffi\b\|allow_ffi\|allow_callbacks\|std\.os\.Libc\|std\.sys\.Process\|@export\|abi\.C\|std\.Unsafe\|\.spawn\|Command" --include="*.blood"` over the five repositories (45 files): no match; `caps` appears only as `Dep { caps: [.Net, .Clock] }` granting host services to the transport; no `grants`, no `ffi` | PASS (M1) | `docs/evidence/m1-audit.log` |
| AUDIT-02 | Binaries depend only on libc | Local | — | all | `readelf -d` on `explicit_sub` and `explicit_pub` (release): `libc.so.6` only, no RPATH/RUNPATH | PASS (M1) | `docs/evidence/m1-loopback.log` |

## M1 — CDR, RTPS wire, explicit-locator UDP

Every row below passed in the VM engine, `--engine native` and `--release`; seeded rows also
under `--seeds 0:64` (`blood_udp`: also `--seeds 0:256 --engine native`).

| ID | Requirement | Kind | Clause | Module | Test | State | Evidence |
|---|---|---|---|---|---|---|---|
| CDR-01 | XCDR1 little-endian vector: 20 bytes, byte-for-byte and field-by-field | Spec | XTypes 1.3 § 7.4 (CDR encapsulation) | `blood_cdr` | `cdr_tests.blood`: "XCDR1 little-endian vector: 20 bytes, byte for byte and field by field" | PASS | `docs/evidence/m1-gate.log` (17 tests) |
| CDR-02 | XCDR1 big-endian vector: 20 bytes | Spec | XTypes 1.3 § 7.4 | `blood_cdr` | "XCDR1 big-endian vector: 20 bytes, byte for byte" | PASS | `docs/evidence/m1-gate.log` |
| CDR-03 | Negative values, empty string, exact bound, above bound, multibyte UTF-8, missing NUL, embedded NUL, short buffer, impossible length, unknown representation, non-trivial alignment | Spec + Local | XTypes 1.3 §§ 7.4, 7.6 | `blood_cdr` | "negative values, empty string, exact bound and multibyte text round trip…", "struct with non-trivial alignment…", the six refusal tests, "every truncation of the 20-byte vector is rejected" | PASS | `docs/evidence/m1-gate.log` |
| CDR-04 | Reject before allocating from external sizes | Local | — | `blood_cdr` | "an impossible length is refused as truncated before any allocation", "a length above the bound is refused on decode without reading the bytes", "a string above its bound is refused before anything is written" | PASS | `docs/evidence/m1-gate.log` |
| CDR-05 | Random samples round trip; every truncation of them fails | Local | — | `blood_cdr` | "random samples round trip and every truncation of them fails" (seeded) | PASS | `docs/evidence/m1-gate.log` |
| RTPS-01 | 64-byte `DATA` datagram decodes field by field and re-encodes byte for byte | Spec | RTPS 2.5 §§ 9.4.4, 9.4.5.1, 9.4.5.4, 10.2 (PSM); 8.3.8.2 (PIM) | `blood_rtps` | "RTPS vector 5.2: 64 bytes decode field by field and re-encode byte for byte" | PASS | `docs/evidence/m1-gate.log` (24 tests) |
| RTPS-02 | Truncation sweep 0..63 never delivers the sample | Local | — | `blood_rtps`, `blood_dds` | "every truncation of the 64-byte vector is rejected or empty; none delivers"; `dds_tests.blood`: "every truncation of the datagram delivers no sample" | PASS | `docs/evidence/m1-gate.log` |
| RTPS-03 | Two consecutive submessages, ignorable unknown extension, zero length only for `PAD`/`INFO_TS`, incompatible flags rejected, cursor always advances | Spec | RTPS 2.5 §§ 9.4.5.1, 9.4.5.2, 9.4.5.7, 9.4.5.11, 9.4.5.12, 9.4.5.13 | `blood_rtps` | "two submessages: INFO_SRC then DATA, and DATA then HEARTBEAT", "an unknown extension is kept as Unknown, counted, and the rest is still decoded", "zero length: PAD and INFO_TS may be empty…", "incompatible flags and invalid fields make the DATA invalid…", "structural damage fails the whole datagram" | PASS | `docs/evidence/m1-gate.log` |
| RTPS-04 | Default ports `PB 7400 + 250·D`, `DG +2·D`, `PG +2`, `d0 +10`, `d1 +11`, `d2 +1`, `d3 +11`; `D=0,P=0` → 7400, 7410, 7401, 7411; out-of-range ports rejected | Spec | RTPS 2.5 §§ 9.6.2, 9.6.2.3 | `blood_rtps` | "well-known ports: PB 7400, DG 250, PG 2, d0 0, d1 10, d2 1, d3 11"; `Error.PortOutOfRange` in the encoder tests | PASS | `docs/evidence/m1-gate.log` |
| RTPS-05 | Parameter list: ids, lengths, four-octet alignment, `PID_SENTINEL`; unknown ignorable parameters skipped and counted; unknown must-understand rejected | Spec | RTPS 2.5 §§ 9.4.2.11, 9.6.4 | `blood_rtps` | "encode_parameters pads each value to four octets and ends with the sentinel", "inline QoS: parameters follow the sequence number; unknown ones are skipped and counted" | PASS | `docs/evidence/m1-gate.log` |
| RTPS-06 | Wire types: `EntityId_t` kinds and predefined ids, `GuidPrefix_t`, `Locator_t` (IPv4 in the last four octets), `SequenceNumber_t` (strictly positive, two halves), `SequenceNumberSet` (base = leftmost bit, ≤ 256 bits), `Time_t` (seconds + 2⁻³² fraction) | Spec | RTPS 2.5 §§ 9.3.1.2, 9.3.1.3, 9.3.2.4, 9.3.2.10, 9.4.2.5, 9.4.2.6, 9.4.2.9 | `blood_rtps` | "predefined EntityIds carry the key octets and kinds of Table 9.2", "GUIDs split into prefix and EntityId…", "locators: an IPv4 address lives in the last four octets…", "sequence numbers are strictly positive 64-bit values…", "SequenceNumberSet: the base is the leftmost bit…", "a set built at random travels through a GAP and back…", "times split a nanosecond count…" | PASS | `docs/evidence/m1-gate.log` |
| RTPS-07 | Every submessage kind encodes and decodes in both byte orders; a big-endian payload inside a little-endian submessage keeps its encapsulation; a random single-byte mutation never delivers a sample it did not carry | Spec + Local | RTPS 2.5 §§ 8.3.8.2–8.3.8.13, 9.4.5.3–9.4.5.15, 10.2 | `blood_rtps` | "every kind round trips in both byte orders…", "a big-endian sample inside a little-endian submessage keeps its own encapsulation", "a random single-byte mutation never delivers a sample it did not carry" (seeded) | PASS | `docs/evidence/m1-gate.log` |
| RTPS-08 | The encoder refuses what the decoder would reject (no invalid output) | Local | — | `blood_rtps` | "the encoder refuses what the decoder would reject" | PASS | `docs/evidence/m1-gate.log` |
| UDP-01 | A receive is classified: `Got`, `Pending` (nothing, or interrupted) or `TooLarge` (kernel `EMSGSIZE`, datagram dropped, buffer untouched) | Local + Observed | — | `blood_udp` | "a datagram above the room offered is dropped by the kernel and reported" | PASS | `docs/evidence/m1-gate.log` (6 tests) |
| UDP-02 | Drain keeps arrival order, offsets and senders; a reactor reports readable sockets by token and timers by slot, fires a timer once and never sleeps past the next deadline | Local | — | `blood_udp` | "recv_all drains queued datagrams in order with offsets and senders", "the reactor reports readable sockets by token and timers by slot" | PASS | `docs/evidence/m1-gate.log` |
| UDP-03 | Random datagrams from two senders arrive whole, once each, in order within each sender | Local | — | `blood_udp` | "random datagrams from two senders arrive whole, once each, in order per sender" (seeded, 0:64 and 0:256 native) | PASS | `docs/evidence/m1-gate.log` |
| UDP-04 | Multicast join on the loopback interface receives datagrams sent to the group | Observed | — | `blood_udp` | "joining a multicast group on loopback receives datagrams sent to the group" | PASS | `docs/evidence/m1-gate.log` |
| DDS-01 | A datagram yields its data samples: writer GUID, sequence number and payload; key payloads, invalid and unknown submessages are not samples | Local | — | `blood_dds` | `dds_tests.blood`: "the 5.2 datagram is one sample…", "key payloads, invalid DATA and unknown submessages are not samples" | PASS | `docs/evidence/m1-gate.log` (8 tests) |
| DDS-02 | A DATA datagram built here is byte for byte the 5.2 datagram | Local | — | `blood_dds` | "a datagram built here decodes here, byte for byte the 5.2 datagram" | PASS | `docs/evidence/m1-gate.log` |
| DDS-03 | Two writers (two types) over one loopback socket: every sample decodes with its own type and in order per writer; random samples survive CDR → RTPS → CDR in both byte orders | Local | — | `blood_dds` | "two writers send samples over loopback; the reader decodes both in order", "random samples survive CDR, RTPS and back in both byte orders" (seeded) | PASS | `docs/evidence/m1-gate.log` |
| DEMO-01 | Two processes exchange samples over UDP with explicit locators ("RTPS with explicit destinations") and a second type with a different layout; negative paths exit with the documented status | Local | — | `blood_dds/examples` | `run-m1.sh loopback`: 3 positive runs with fresh processes (publisher exit 0, subscriber exit 0, empty stderr); timeout → 1, bad `BLOOD_DDS_PORT`/`BLOOD_DDS_HOST` → 2, bound address → 1 with the kernel's reason, `COUNT=0` → marker only | PASS | `docs/evidence/m1-loopback.log` |
| PUB-01 | The three libraries are public, tagged `v0.1.0`, consumable from GitHub by a clean consumer, and submitted to the blood.so directory | Local | — | `blood_cdr`, `blood_rtps`, `blood_udp` | `run-m1.sh publish` + `gh repo view` + the blood.so/submit form ("passed a source check" × 3) | PASS (directory listing pending the site's build) | `docs/evidence/m1-publish.log` |

Known gaps at the end of M1 (not failures, scope of later milestones): no discovery, no
reliability, no typed API (the test types live in `examples/`); the wire version announced is
2.3 and the vendor id is `VENDORID_UNKNOWN {0,0}` until the OMG assigns one (owner action); a
message above 1472 octets cannot cross a MTU-1500 path until fragmentation (M3).

## M2 — SPDP, reliable SEDP, typed API, matrix A–F

| ID | Requirement | Kind | Clause | Module | Test | State | Evidence |
|---|---|---|---|---|---|---|---|
| DISC-01 | SPDP announcement, periodic resend, initial response, lease, expiry, withdrawal, duplicates, peer restart | Spec | RTPS 2.5 §§ 9.6.1, 9.6.2.1 (SPDP), 10.3 | `blood_dds/discovery` | simulator + matrix F | NOT RUN | — |
| DISC-02 | SEDP reliable, `TransientLocal`, delivery to late joiners, removal propagation, obsolete entries | Spec | RTPS 2.5 §§ 9.6.3, 10.4 | `blood_dds/discovery` | simulator | NOT RUN | — |
| REL-01 | Writer history, reader state per peer, `HEARTBEAT`/`ACKNACK`/`GAP`, retransmission, timers and limits | Spec | RTPS 2.5 §§ 8.3.8.3, 8.3.8.4, 8.3.8.6, 9.4.5.3, 9.4.5.6, 9.4.5.7 | `blood_rtps/state` | `state_tests.blood` (12): "a reader that loses the first sample gets the repair after ACKNACK and HEARTBEAT", "…announced with a GAP and the reader skips it", "a gap wider than one bitmap…", "a late reader…", "beyond 256 numbers…", "…drive the peer (little and big endian)", "random datagram losses are repaired in order over the wire…" (seeded, 0:64). The simulator scenarios on the DDS layer (first SEDP announcement lost, reliable sample lost, same loss under BestEffort) are SIM rows below | PASS | `docs/evidence/m2-gate.log` (36 tests, four modes) |
| API-01 | `DomainParticipant`, `Topic<T>`, `Publisher`, `Subscriber`, `DataWriter<T>`, `DataReader<T>`, `SampleInfo`, `read`/`take`, `wait_for_match` | Spec (DDS 1.4 entities) | DDS 1.4 § 2.2 | `blood_dds/dds` | unit tests + examples | NOT RUN | — |
| QOS-01 | Offered/requested compatibility; `BestEffort` writer vs `Reliable` reader refused, inverse allowed; unsupported settings refused naming the policy | Spec | DDS 1.4 § 2.2.3 | `blood_dds/qos` | unit tests + matrix E | NOT RUN | — |
| SIM-01 | Loss, duplication, delay, reordering, reconnection, saturation under virtual time | Local | — | `blood_udp/sim` | simulator tests | NOT RUN | — |
| MODEL-01 | Finite model: one writer, two readers, three sequences, bounded history; no duplicate delivery, isolation, limits respected | Local | — | `blood_dds` | `pkg/verify` if available, otherwise exhaustive enumeration | NOT RUN | — |
| INTEROP-A | Rust → Rust, control of the laboratory | Observed | RTPS 2.5 §§ 8, 9 | `cyclonedds-rust` examples | `run-m2.sh case-a`: publisher exit 0, subscriber exit 0, `OK: received all 10 samples` (CycloneDDS interface `10.255.255.254`; with `127.0.0.1` the same run is `TIMEOUT`, ENV-20) | PASS (×1) | `docs/evidence/m2-case-a.log` |
| INTEROP-B | Blood → Blood, ×3 | Spec + Observed | RTPS 2.5 §§ 8, 9 | `blood_dds/examples` | see `docs/interop.md` | NOT RUN | — |
| INTEROP-C | Rust → Blood, ×3 (validates `id`, `value`, `text`, set, duplicates, marker) | Spec + Observed | RTPS 2.5 §§ 8, 9 | `blood_dds/examples` | see `docs/interop.md` | NOT RUN | — |
| INTEROP-D | Blood → Rust, ×3, plus an independent capture decoded by the RTPS dissector | Spec + Observed | RTPS 2.5 §§ 8, 9 | `blood_dds/examples` | see `docs/interop.md` | NOT RUN; the capture is BLOCKED (ENV-21) | — |
| INTEROP-E | Blood ↔ incompatible peer: domain, topic, type, QoS; with a positive control | Spec + Observed | RTPS 2.5 §§ 8, 9 | `blood_dds/examples` | see `docs/interop.md` | NOT RUN | — |
| INTEROP-F | Blood ↔ restarted peer: expiry, new GUID, new match | Spec + Observed | RTPS 2.5 §§ 8, 9, 9.6.2.1 | `blood_dds/examples` | see `docs/interop.md` | NOT RUN | — |

## M3–M6

Rows are added when each milestone starts; see `STATUS.md` for the current list.
