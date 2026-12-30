# Architecture

BloodDDS is a DDS 1.4 implementation speaking DDSI-RTPS 2.5 over UDP/IPv4, written only in Blood.
This document records the decisions that are in force and the limits that are enforced; it is
updated as each decision is backed by running code. Clause numbers are those of the formal
DDSI-RTPS 2.5 specification (2022-07-01), see `docs/conformance.md`.

## Package graph

```
blood_dds  ──►  blood_cdr   (XCDR serialization)
           ──►  blood_rtps  (wire types, submessages, parameters, reliability state)
           ──►  blood_udp   (UDP/IPv4 transport, readiness loop, in-memory network)
           ──►  blood_idl   (M5: IDL subset parser — a scaffold today)
```

- Each library is an independent public repository under `D:\TI\git\<repo>` with the library at
  the root (`package.blood`) and a `workspace.blood` whose members are `"."` and `"examples"`.
  Consumers add `blood pkg add github:mzet97/<repo>@vX.Y.Z --name <package>`.
- **A tagged release declares its dependencies by tag.** In the commit that carries a tag,
  `blood_dds` depends on `blood_cdr`, `blood_rtps` and `blood_udp` through
  `.Git { url: "https://github.com/mzet97/<repo>.git", tag: "vX.Y.Z" }`, so a consumer of the
  release resolves everything from GitHub (`docs/evidence/m2-publish.log`: a clean consumer
  adds `blood-dds` by tag and runs). Between releases, while the libraries move, the same
  dependencies are `.Git { url: "file:///mnt/d/TI/git/<repo>", branch: "main" }` sources pinned
  by `package.lock`; `blood pkg update <name>` moves a pin after a library commit.
- Published: `github.com/mzet97/blood-cdr` (v0.1.0, v0.1.1), `blood-rtps` (v0.1.0, v0.2.0),
  `blood-udp` (v0.1.0, v0.2.0) and `blood-dds` (v0.1.0; v0.1.1 the same library with the
  README's install recipe corrected), all MIT, topic `blood-so`
  (`docs/evidence/m1-publish.log`, `m2-publish.log`).
- **Capabilities.** No library declares `caps` or `grants` of its own (a library may use all of
  std), but `blood_udp` and `blood_dds` use host services (`std.sys.Net`, `std.sys.Poll`,
  `std.sys.Clock`), so every consumer — including `blood_dds` for its transport — grants them
  explicitly: `Dep { name: "blood_udp", source: …, caps: [.Net, .Clock] }`, followed by
  `blood pkg lock`, which records the grant. A program declares the transport as a direct
  dependency with its `caps` — before adding `blood_dds`, because `blood pkg add` stops when a
  transitive dependency would need a `Grant` — or writes the `Grant { via: ["blood_dds",
  "blood_udp"], caps: [.Clock, .Net] }` by hand; nothing is granted beyond these, and there is
  no `ffi` or `allow_callbacks` anywhere. Test types (`InteropTestMessage`, `OtherMessage`, the
  second example type) live only in `blood_dds/examples`.
- Package rules that constrain the layout (observed with Blood 0.0.26): `toolchain` is a
  root-only field; a `.Path` dependency must be a workspace member; only `main` may carry
  `needs` as a binary entry; a fetched package must not ship programs in the library package.

## State (what runs)

| Package | Provides | Tests |
|---|---|---|
| `blood_cdr` 0.1.1 | XCDR1 `Writer`/`Reader`: encapsulation LE `00 01 00 00`/BE `00 00 00 00`, the padding count in the options (XTypes 1.3 § 7.6.3.1.2), alignment, primitives, bounded strings, sequences; every length validated before it is read | 18 (vectors § 5.1 LE and BE, truncation sweep, options, seeded round trip) |
| `blood_rtps` 0.2.0 | Wire types (`Guid`, `EntityId`, `Locator`, `SequenceNumber(Set)`, `Time`, `VendorId`), the RTPS header, every submessage kind of the protocol (DATA, HEARTBEAT, ACKNACK, GAP, INFO_SRC/DST/TS/REPLY, PAD, and the frag kinds as octets), parameter lists, the default ports of Tables 9.15 and 9.16; `decode`/`encode`. **Reliability as pure transitions** (`state.blood`): `ReliableWriter` (bounded history, per-reader proxies, `write`/`write_change`, `on_timer`, `on_acknack`, `entry`, `reader_starts_from`), `ReliableReader` (in-order delivery above a gap, `on_data`/`on_change`, `on_heartbeat`, `on_gap`, `missing`, `take`), `Action` and `action_submessage`; `Sample.kind` | 41 (vector § 5.2, truncation sweep 0..63, both byte orders, seeded mutation; repair after ACKNACK and HEARTBEAT, GAP, the pre-emptive ACKNACK, a gap wider than one bitmap, late reader, window limits, both peers driven over encoded datagrams, seeded random losses) |
| `blood_udp` 0.2.0 | `recv_one` (classified receive), `recv_all` (drain with offsets), `Reactor` (sockets and `std.sys.TimerHeap` timers on one `Poll`); **the simulated network** (`sim.blood`): `Network` with endpoints, inboxes of a capacity, a wire with due times, and a fault plan (`lose_next`, `duplicate_next`, `delay_next`, `hold_next`, `lose_next_with`, `link_down`/`link_up`); nothing is delivered until `advance_to` | 14 (6 on real loopback sockets, 8 on the simulator: loss, duplication, delay, hold, reordering, saturation, link cut, seeded loss) |
| `blood_dds` 0.1.0 | **QoS** (`qos.blood`: reliability, durability, KEEP_LAST depth; `compatible`), **parameter lists** (`plist.blood`), **discovery data** (`discovery.blood`: SPDP and SEDP payloads as `PL_CDR_LE`), **the participant as pure transitions** (`participant.blood`, `endpoints.blood`, `endpoints_remote.blood`, `samples.blood`, `receive.blood`, `protocol.blood`, `timers.blood`, `traffic.blood`): `Participant.new(config)`, `add_writer`/`add_reader`/`remove_endpoint`, `write`, `read`/`take`, `matched`, `on_timer(now_ns)`, `on_datagram(bytes, from) -> Vec<Datagram>`; **the runtime adapter** (`runtime.blood`): `DomainParticipant`, a `linear struct` that owns the metatraffic and user sockets of its index and one `Poll` — `open(opts, peers)`, `poll(max_wait_ns)`, `wait_for_match(endpoint, timeout_ns)`, `close`; **the typed API** (`dds.blood`): `trait TypeSupport` and `Topic<T>`, `DataWriter<T>`, `DataReader<T>`, `Sample<T>`, `Publisher`/`Subscriber`; the interop examples `interop_pub`/`interop_sub` and the explicit-destination examples of M1 | 35 — 32 in the library and 3 in `examples/types.blood`; the list by file follows the table |

The 35 tests of the last row, by file: `plist_tests.blood` 3 (QoS compatibility, every kind of
parameter value, the hand-built SPDP vector); `discovery_tests.blood` 4 (the SPDP and SEDP
payloads, the writer announcement CycloneDDS 0.11 writes, the reliability kinds on the wire);
`sim_tests.blood` 3 and `sim2_tests.blood` 10 (on the simulator: discovery by unicast,
matching, reliable and best-effort delivery, lost SEDP announcement repaired, lost sample
repaired, late participant, lease expiry, SPDP and SEDP withdrawals, restart under a new GUID,
KEEP_LAST depth, QoS mismatch, duplicate, one writer two readers, INFO_DST on every datagram);
`dds_tests.blood` 6 (the M1 byte layer); `runtime_tests.blood` 3 (real sockets: discover, match,
exchange and close; the index fallback; the `wait_for_match` timeout); `typed_tests.blood` 3
(real sockets: the type's round trip, a typed exchange with `read` before `take`, a sample that
does not decode); and 3 in `examples/types.blood`.

What does not exist yet: fragmentation, keys and instances, conditions, multicast discovery,
IDL, XCDR2.

## Decisions in force from M2

- **Reliability is a state machine with no clock.** A transition consumes one event, updates
  the state in place and returns the `Action`s to send (`Data`, `Heartbeat`, `AckNack`, `Gap`);
  the adapter sends them, calls `ReliableWriter.on_timer` when its timer fires and feeds the
  peer's submessages back in. `Action` is a value, not a `Submessage`: a `Submessage` borrows
  the bytes it carries, and an action has to outlive them. `action_submessage` joins the two at
  the moment of sending, with the history entry lent by the caller.
- **The `ACKNACK` bitmap asks for what is missing** (§ 8.3.8.1, Table 8.40; § 9.4.2.6): the base
  is the next number the reader expects, the bitmap is as wide as the range the heartbeat told
  of — at most 256 numbers — and a set bit is a number to send again. The writer sends exactly
  the numbers asked for, announces with one `GAP` the asked numbers it no longer holds, and
  follows a repair with a `HEARTBEAT` to the reader that asked, so it learns at once what else
  exists. A pre-emptive `ACKNACK` — nothing received, nothing asked for, the form a reader
  sends on start-up (§ 8.4.2.3 says the writer need not answer it) — is answered with the first
  sample the reader can get and a `HEARTBEAT`.
- **Counts, not timeouts, decide staleness.** A `HEARTBEAT` or an `ACKNACK` whose count is lower
  than the last accepted one is ignored; the same count is accepted again (a repeated message is
  not stale, and the state it produces is the same). A new gap makes the reader ask at once,
  once; every heartbeat asks again or confirms, so a lost `ACKNACK` is repaired by the next
  heartbeat without any timer inside the state.
- **A reader holds at most 256 samples above a gap** (one bitmap); beyond that a sample is
  dropped and the gap asked for. A `GAP` from the writer covers 257 numbers (`gapStart` plus a
  bitmap) and is split into several messages for a longer stretch; the reader delivers what it
  can when its window is full, so the 257th number is still recorded.
- **Every sample of a `DATA` that is not the last submessage is a multiple of four octets.**
  The encoder pads a submessage to the four-octet boundary and a receiver reads that padding as
  the end of the payload; the DDS layer pads every sample it encodes to four octets and accepts
  trailing octets on decode. (Found by a wire test with a five-octet payload.)
- **What the discovery data looks like on the wire** — each found against CycloneDDS 0.11, each
  normative: the SPDP and SEDP payloads are encapsulated as `PL_CDR_LE` (§ 10.3, Table 10.1)
  and read back as `PL_CDR_LE`, `PL_CDR_BE` or plain CDR; every datagram starts with `INFO_DST`
  naming the participant it goes to, or the unknown prefix for an announcement (§ 8.3.8.8), and
  a datagram naming another participant is ignored; `ReliabilityQosPolicy.kind` travels as
  BEST_EFFORT 1 / RELIABLE 2 (§ 9.3.2.1), and a policy a peer leaves out has the default of its
  kind of endpoint — a writer RELIABLE, a reader BEST_EFFORT — because CycloneDDS writes only
  what differs from the default; the encapsulation options of a sample are read as the padding
  count they are (XTypes 1.3 § 7.6.3.1.2).
- **The ports are those of Tables 9.15 and 9.16**, which is also what CycloneDDS computes
  (`ddsi_portmapping.c`). A commit of `blood-rtps` exchanged d2 and d3 during the
  interoperability work, on a misdiagnosis; it was undone before any tag and the matrix passes
  with the clauses' mapping (`docs/interop.md`).
- **Discovery on one host goes by unicast to the peers.** The SPDP multicast port cannot be
  shared (ENV-14) and `127.0.0.1` arrives through `loopback0`, which CycloneDDS drops (ENV-20);
  the participant owns two unicast sockets — metatraffic and user — of the first index whose
  ports bind, announces itself every 100 ms to the configured peers and to every known
  participant's metatraffic locators, answers each SPDP it receives, and addresses the locators
  the peer announces. The address announced is the one of the selected interface.
- **The participant is pure transitions.** `on_datagram(bytes, from)` applies every submessage
  to the state it addresses and returns the datagrams to send; `on_timer(now_ns)` sends the
  announcement and the HEARTBEATs when due and forgets the participants whose lease ended. The
  adapter owns the sockets and the clock; the simulator drives the same transitions with
  `blood_udp.Network` and a clock that advances by hand.
- **`poll` never waits past a due timer.** The adapter waits on one `Poll` for a datagram or
  for the time left until the next announcement or HEARTBEAT, whichever is sooner, then runs
  `on_timer(now)` first and drains the user port and the metatraffic port afterwards; every
  datagram goes through `on_datagram` and what it returns is sent at once from the metatraffic
  socket. `wait_for_match` is `poll` in a loop with a deadline. The participant index is the
  first of ten whose two ports bind, so a peer's ports are learned from its announcement, never
  assumed.
- **A GUID prefix comes from the opening time.** The first twelve octets of the MD5 of the
  monotonic clock at `open`, the index and the address — a `GuidPrefix_t` is twelve octets
  (§ 9.3.1.1) and this one differs from one participant of a host to the next. There is no
  injected id source.
- **The typed API is a phantom layer over GUIDs.** A user type implements `TypeSupport`
  (`type_name` announced as `PID_TYPE_NAME`, `encode` and `decode` to and from CDR, failures as
  text). `Topic<T>`, `DataWriter<T>` and `DataReader<T>` carry the type parameter and nothing
  of the type: the compiler refuses a value of another type at `write`, and nothing of the
  user's type reaches the core, which stays in bytes (`RawSample`). The handles are values
  without ownership: every operation takes the participant, which owns the sockets.
  `Publisher` and `Subscriber` are grouping handles with no policy of their own in this
  release. A sample that does not decode fails the whole `take`/`read` by type and topic —
  the application never receives bytes it did not ask for.
- **A sample keeps the kind of its change.** `Sample.kind` (`CHANGE_ALIVE`, `CHANGE_DISPOSE`,
  `CHANGE_UNREGISTER`) travels with the sample through gaps and repairs; a `DATA` says it in
  its inline QoS (`STATUS_INFO`) when it is not an alive sample. This is what lets a withdrawal
  be applied after repair, on the SEDP streams now and on user data in M4.
- **SEDP is TRANSIENT_LOCAL on the history of a `ReliableWriter`.** Every announcement ever
  made stays in the SEDP writer's history; a participant that appears later is sent the whole
  history followed by a HEARTBEAT, and a peer that lacks something is repaired through the
  ordinary ACKNACK path — the remote built-in readers are proxies of our SEDP writers from the
  moment their participant is learned.
- **A late reader of a VOLATILE writer is sent nothing from before the match**:
  `reader_starts_from(reader, last_sn + 1)` when the match is made; the answer to the reader's
  first ACKNACK is a GAP, not the history. (A `TRANSIENT_LOCAL` user writer, M3, keeps the
  default.)
- **Where things go.** User DATA goes to the locator the reader announced, else its
  participant's default unicast locator (Table 8.78); HEARTBEATs, GAPs, ACKNACKs and all SEDP
  traffic go to the participant's metatraffic locators; SPDP goes to the configured peers and
  to every known participant's metatraffic locators, once each.
- **Matching is by topic and type name, and offered/requested QoS.** Opposite kinds, equal
  names, `Qos.compatible(writer.qos, reader.qos)`; a reader is reliable only when both ends
  are; an incompatible pair is left unmatched (counted nowhere else).
- **Leases end on the participant's clock.** `lease_until = now + lease`, infinite for a lease
  of `0x7fffffff` or more; on expiry the participant goes with its endpoints, the matches to
  them, our SEDP readers for its writers and its proxies in our SEDP writers. A participant's
  SPDP or an endpoint's SEDP `DATA` with STATUS_INFO dispose/unregister does the same at once.
  A withdrawal applied before the announcement it withdraws has been repaired is not tracked
  (the announcement, when it arrives, is applied as alive) — a known limit, listed in the
  README.
- **The examples say what they refused.** `Participant.last_refusal` (why the last datagram
  was refused, by name) and `Participant.last_sedp` (the last SEDP sample as text) feed the
  trace of the interop examples, printed when they change; the periodic counters name the
  participants known. The publisher paces its samples strictly — `pause` pumps the participant
  until the whole interval has passed — because the CycloneDDS reader keeps one sample and
  reads every 50 ms.

## Decisions in force from M1

- **Public functions return `Result<T, Error>` instead of raising.** A consumer that calls a
  raising function with an enum error cannot print the error without listing every variant
  (Blood 0.0.26: a last `catch` arm over several error types may only re-raise, and an error
  enum cannot be matched as `Error { .. }`); with a `Result` it writes `match r { .Err(e) => … }`
  and prints `e`. `blood_rtps.decode`/`encode` still raise (0.1.0 is published); consumers
  write `try decode(…)` to get the `Result`. New public functions follow the `Result` form.
- **A sample owns its payload.** `Incoming.payload` is a `Vec<u8>` (encapsulation header
  included) rather than a view into the datagram. The reason is a rule of the language, not a
  preference: a view obtained from an element of a `Vec` of non-`Copy` values cannot be
  returned (`BorrowedReturn`/`LenderKilled`, `docs/environment.md`), and the compiler's own
  remedy is `.to_vec()`. It is also what the reader queue of M2 needs: a sample must outlive
  the receive buffer.
- **The decoder never reads past a submessage and never loops.** Each submessage is decoded
  within its announced length; unknown ignorable submessages and parameters are kept and
  counted in `ParseStats`, unknown must-understand parameters fail the datagram, and a
  truncated datagram delivers nothing. `incoming` returns only DATA submessages that carry a
  data value (`D` flag set, not a key payload).
- **Order is checked per writer, never globally.** UDP on this host keeps no order between two
  sockets and none at a burst within one (`docs/environment.md`); sequence numbers per writer
  are the only ordering the protocol promises, so every reader follows each writer's sequence.
- **Programs report configuration as data.** Examples read the environment into a
  `config() -> Result<Config, str>` whose error names the variable, and return the exit status
  from the arm (`std.sys.Process.exit` is not used anywhere; the audit forbids `std.sys.Process`).
  Exit status of the examples: 0 success, 1 runtime failure (timeout, rejected sample, bind
  refused — with the kernel's reason on stderr), 2 bad configuration.
- **Wire identity.** Protocol version announced is 2.3 and the vendor id is
  `VENDORID_UNKNOWN {0,0}`; a vendor id in the OMG range is an owner action (request pending)
  and will replace the constant without touching the encoder. `octetsToInlineQos` is written
  as 16 (what implementations write) and 16 or 20 are accepted.

## Layering: pure transitions, effectful adapter

- **Core = transitions.** Protocol logic is written as pure functions over an explicit state:
  `step(state, event, now_ns) -> (state, actions)` with no `needs`. Events are a received
  datagram, a `write`, an API call or a due timer. Actions are send datagram, deliver a sample,
  signal a match or removal, bump a counter. The same transitions run in production, in the
  examples and in the simulator; nothing in the core touches a socket.
- **Adapter = effects.** The runtime adapter owns the sockets and executes the actions:
  `needs { std.sys.Net, std.sys.Poll, std.sys.Clock }`. One single-threaded event loop waits in
  `Poll` until a descriptor is ready or the next due time comes; there is no busy waiting.
  `blood_udp.Reactor` offers the same loop with `std.sys.TimerHeap` timers.
- **Injection.** `blood_udp` defines the simulated network (`sim.blood`, `Network`) with
  programmable loss, duplication, delay, reordering, saturation and a virtual clock; the
  library's tests drive the participant's transitions over it. Deadline time always comes from
  the monotonic clock (`std.sys.Clock.now`) in the adapter; the wall clock (`std.sys.Clock.wall`)
  is read only for sample timestamps.
- **Typing.** `blood_dds` exposes `pub trait TypeSupport<T>` (type name, encode/decode over
  `blood_cdr`) and the generic entities `Topic<T>`, `DataWriter<T>`, `DataReader<T>`. The core
  deals in bytes; no core code recognizes a test type by name.

## Resources and limits

- `std.os.Fd` is linear. The `DomainParticipant` is a `linear struct` that owns its two sockets
  (metatraffic unicast and user unicast) and exposes `close(move p)`, which takes the struct
  apart and consumes each descriptor once. Sockets are registered with `Poll` through
  `Fd.borrow()`, which never consumes the owner.
- The receive buffer is always sized to the maximum datagram (65536 bytes). `Net.recv_from`
  fails `EMSGSIZE` **and consumes** a datagram larger than `max` (see `docs/environment.md`),
  so a buffer smaller than the peer's datagram would silently drop it; truncation into a sample
  is impossible by construction.
- Loopback delivery is asynchronous with `send_to`; the adapter never blocks in `recv_from`
  expecting a datagram it just sent — it waits for readiness and maps `WouldBlock` to "nothing".
- Every queue is bounded and its behaviour at saturation is tested: the reader history keeps the
  newest `depth` samples (KEEP_LAST), the writer history announces with a `GAP` what it no
  longer holds, a reader keeps at most 256 samples above a gap.
- Port sharing is unavailable (`bind_udp` has no `SO_REUSEADDR`): each participant on a host
  binds its own two unicast ports from its participant index. Multicast discovery — one socket
  per process on the shared SPDP port — is not implemented in this release; a peer is a
  configured locator or one learned from an announcement.

## Platform boundary

Only official `std` services are used: `std.bytes`, `std.text`, `std.num`, `std.crypto.md5`
(GUID prefixes; key hashes in M4), `std.sys.Net`, `std.sys.Poll`, `std.sys.TimerHeap`,
`std.sys.Clock`, `std.sys.Stdio`, `std.sys.Env`. Not used anywhere: `std.sys.Process` (no
subprocess, no `exit`), `std.os.Libc`, `extern service`, `ffi`, `std.sim`. The compiler, linker
and runtime are the official Blood 0.0.26 release. The audit procedure is described in
`docs/conformance.md` (AUDIT rows) and reproduced by `docs/evidence/run-m1.sh audit` and
`docs/evidence/run-m2.sh audit`.

## Conventions in force

- Identifiers are octet sequences where the norm says so: `EntityId` is three key octets plus
  a kind octet (the 64-byte test vector carries writer kind `0x03`, user writer without key,
  Table 9.1).
- Payload endianness is independent from submessage endianness; the encapsulation identifier
  selects the payload decoder.
- A datagram larger than the MTU-1500 path (1472 octets of UDP payload) does not cross the
  loopback and would not cross a real network either; until fragmentation exists (M3) every
  datagram the examples send stays far below it.
- Public names, code, examples and this documentation are English; status reports to the
  owner are in Brazilian Portuguese.
