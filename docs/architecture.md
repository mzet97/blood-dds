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
- Published: `github.com/mzet97/blood-cdr` (v0.1.0, v0.1.1), `blood-rtps` (v0.1.0, v0.2.0,
  v0.3.0), `blood-udp` (v0.1.0, v0.2.0) and `blood-dds` (v0.1.0; v0.1.1 the same library with
  the README's install recipe corrected; v0.2.0), all MIT, topic `blood-so`
  (`docs/evidence/m1-publish.log`, `m2-publish.log`, `m3-publish.log`).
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
| `blood_rtps` 0.3.0 | Wire types (`Guid`, `EntityId`, `Locator`, `SequenceNumber(Set)`, `FragmentNumberSet`, `Time`, `VendorId`), the RTPS header, every submessage kind of the protocol (DATA, DATA_FRAG, HEARTBEAT, HEARTBEAT_FRAG, ACKNACK, GAP, NACK_FRAG, INFO_SRC/DST/TS/REPLY, PAD), parameter lists, the default ports of Tables 9.15 and 9.16; `decode`/`encode`. **Reliability as pure transitions** (`state.blood`): `ReliableWriter` (bounded history, per-reader proxies, `write`/`write_change`, `on_timer`, `on_acknack`, `on_nackfrag`, `entry`, `fragment`, `set_fragmentation`, `reader_starts_from`, `greet`), `ReliableReader` (in-order delivery above a gap, `on_data`/`on_change`, `on_data_frag`, `on_heartbeat`, `on_heartbeat_frag`, `on_gap`, `on_timer`, `expire`, `missing`, `set_reassembly_limits`, `set_response_delay`, `take`), `Action` (with `DataFrag`, `HeartbeatFrag`, `NackFrag`) and `action_submessage`; `Sample.kind`, `FragStats` | 67 (`types_tests` 9, `wire_tests` 23 with the three fragment kinds, `state_tests` 18, `fragment_tests` 17: fragment count and offset, DATA_FRAGs in order, re-assembly in any order, NACK_FRAG on HEARTBEAT and HEARTBEAT_FRAG after the response delay, a HEARTBEAT that overtakes fragments, the writer's answer within a bound, expiry and the bounds of re-assembly, GAP, the first fragment's inline QoS, seeded random fragment losses and a wire round trip) |
| `blood_udp` 0.2.0 | `recv_one` (classified receive), `recv_all` (drain with offsets), `Reactor` (sockets and `std.sys.TimerHeap` timers on one `Poll`); **the simulated network** (`sim.blood`): `Network` with endpoints, inboxes of a capacity, a wire with due times, and a fault plan (`lose_next`, `duplicate_next`, `delay_next`, `hold_next`, `lose_next_with`, `link_down`/`link_up`); nothing is delivered until `advance_to` | 14 (6 on real loopback sockets, 8 on the simulator: loss, duplication, delay, hold, reordering, saturation, link cut, seeded loss) |
| `blood_dds` 0.2.0 | **QoS** (`qos.blood`: reliability, durability, KEEP_LAST depth; `compatible`), **parameter lists** (`plist.blood`), **discovery data** (`discovery.blood`: SPDP and SEDP payloads as `PL_CDR_LE`), **the participant as pure transitions** (`participant.blood`, `endpoints.blood`, `endpoints_remote.blood`, `samples.blood`, `receive.blood`, `protocol.blood`, `timers.blood`, `traffic.blood`): `Participant.new(config)`, `add_writer`/`add_reader`/`remove_endpoint`, `write`, `read`/`take`, `matched`, `on_timer(now_ns)`, `on_datagram(bytes, from) -> Vec<Datagram>`, `reply_due`; `traffic.blood` cuts a write into datagrams of at most `MAX_MESSAGE_SIZE` (1472) as `DATA_FRAG`s of `FRAGMENT_SIZE` (1344), the HEARTBEAT of the write following them; **the runtime adapter** (`runtime.blood`): `DomainParticipant`, a `linear struct` that owns the metatraffic and user sockets of its index and one `Poll` — `open(opts, peers)`, `poll(max_wait_ns)`, `wait_for_match(endpoint, timeout_ns)`, `close`; `Options.response_delay_ns`; **the typed API** (`dds.blood`): `trait TypeSupport` and `Topic<T>`, `DataWriter<T>`, `DataReader<T>`, `Sample<T>`, `Publisher`/`Subscriber`; the interop examples `interop_pub`/`interop_sub`, the large-data examples `large_pub`/`large_sub` and the explicit-destination examples of M1 | 46 — 42 in the library and 4 in `examples/types.blood`; the list by file follows the table |

The 46 tests of the last row, by file: `plist_tests.blood` 3 (QoS compatibility, every kind of
parameter value, the hand-built SPDP vector); `discovery_tests.blood` 4 (the SPDP and SEDP
payloads, the writer announcement CycloneDDS 0.11 writes, the reliability kinds on the wire);
`sim_tests.blood` 3 and `sim2_tests.blood` 11 (on the simulator: discovery by unicast,
matching, reliable and best-effort delivery, lost SEDP announcement repaired, lost sample
repaired, late participant, lease expiry, SPDP and SEDP withdrawals, restart under a new GUID,
KEEP_LAST depth, QoS mismatch, duplicate, one writer two readers, INFO_DST on every datagram,
the SEDP readers answering at once); `frag_tests.blood` 9 (large samples as DATA_FRAGs within
1472 octets, the HEARTBEAT on the reader's locator, a fragment lost and repaired, the
re-assembly time, a HEARTBEAT overtaking fragments, another writer's fragments, BEST_EFFORT,
TRANSIENT_LOCAL against VOLATILE, the greeting of a reader that matches first);
`dds_tests.blood` 6 (the M1 byte layer); `runtime_tests.blood` 3 (real sockets: discover, match,
exchange and close; the index fallback; the `wait_for_match` timeout); `typed_tests.blood` 3
(real sockets: the type's round trip, a typed exchange with `read` before `take`, a sample that
does not decode); and 4 in `examples/types.blood`.

What does not exist yet: keys and instances, conditions, multicast discovery, IDL, XCDR2.

## Decisions in force from M4

- **The policies live in the entity tables.** A reader's matched writer carries its liveliness
  kind, lease and lease end; an endpoint carries its deadline (`deadline_at_ns`, per registered
  instance when keyed) and its statuses. The participant carries the Writer Liveliness
  Protocol's schedule: the sequence number of its ParticipantMessageData, when the automatic
  kind is next due, whether a write or an assert called for the manual kind and when that last
  went.
- **The Writer Liveliness Protocol is one sample, best effort.** The participant asserts for its
  AUTOMATIC writers every four fifths of the smallest lease among them, and for its
  MANUAL_BY_PARTICIPANT writers no sooner than a third of the smallest lease after a write or an
  assert (§ 8.4.13.5). One ParticipantMessageData is one sequence number sent to every known
  participant's metatraffic locators; a lost one is not repaired — the next comes within the
  lease. A MANUAL_BY_TOPIC writer asserts itself with a final HEARTBEAT carrying the liveliness
  flag (§ 8.7.2.2.3).
- **A writer owes its first assert within a lease of its creation.** `lease_until_ns` starts at
  the creation for every MANUAL writer with a finite lease; a write, a dispose, an unregister or
  an assert restarts it — for every MANUAL_BY_PARTICIPANT writer of the participant at once.
- **Statuses are counters with changes; reading resets the change.** `StatusCount.bumped` and
  `StatusCount.reset` are the only ways the counts move. `liveliness_changed` counts the writers
  alive and not; the matched status counts the matches; `data_changed` is DATA_AVAILABLE's
  ChangedStatusFlag. The listener consumes the changes before the WaitSet sees them (§ 2.2.4.6:
  one mechanism per status); without a listener the changes stand for the accessors, the
  WaitSet and `poll_events`.
- **A condition is a question, not an object with identity.** `WaitSet.attach_*` returns the
  index that names the condition in the WaitSet's list — a stored `fn` captures nothing, so a
  condition holds no closure. `WaitSet.fired` is pure; the adapter pumps between two looks.
- **The listener answers a code.** `fn(ListenerEvent) -> u64`, told after each poll; the
  participant adds the answers up in `stats.listener_acks`. It cannot read the participant —
  that is what `poll_events` and the WaitSet are for.
- **`Duration_t` fractions round to the nearest nanosecond on read** (FIX-02): a policy that
  travels the wire and comes back is the value it was written from.
- **`PID_STATUS_INFO` is four octets with the flags in the last one** (FIX-01, § 9.6.4.9):
  what a reader takes as a big-endian u32 whatever the parameter list's endianness.

## Decisions in force from M3

- **Fragmentation belongs to the writer's state, re-assembly to the reader's.** A writer with
  `set_fragmentation(fragment_size, fragments_per_submessage)` writes a sample larger than its
  fragment size as `Action.DataFrag`s in order — as many fragments a submessage as configured,
  one at least — and a sample that fits as a `Data`; `fragment(sn, first, n)` copies a range of
  fragments out of the history entry alone, and `action_submessage` takes a `DataFrag` with
  exactly its fragment. The fragment count is `(size / fragment_size) + (size % fragment_size ?
  1 : 0)` (§ 8.3.8.3); the inline QoS travel with the first fragment only (§ 8.4.14.1).
- **A datagram carries at most 1472 octets and one fragment of 1344.** `traffic.blood` cuts a
  write into messages of at most `MAX_MESSAGE_SIZE` — the UDP payload every MTU-1500 path
  carries (ENV-17) — each with the header, `INFO_DST` and one `DATA_FRAG`; the HEARTBEAT of the
  write goes after the last fragment in the same datagram when it fits, else in the next, and
  the whole stream to the reader's own locator (the locator it announced, else its
  participant's default unicast locator), so that a HEARTBEAT cannot be taken before the
  fragments it tells of. The kernel carries far more on `10.255.255.254` (ENV-27); the writer
  keeps the smaller ceiling because what it sends must cross a real network too. A repair and
  its HEARTBEAT_FRAG go the same way.
- **Re-assembly is bounded and expires.** A reader holds at most `MAX_REASSEMBLY` (4) incomplete
  samples, at most `MAX_SAMPLE_SIZE` (1 MiB) each, for `REASSEMBLY_TIMEOUT_NS` (30 s); what
  exceeds a bound is refused and counted (`FragStats`: `refused_size`, `refused_full`,
  `inconsistent` — a fragment whose size or sample size disagrees with the part held under the
  same number), an incomplete sample whose time ran out is dropped by `expire` and its number
  asked for whole by the next HEARTBEAT, and a GAP drops the half-assembled sample. Fragments
  are taken in any order and any number a submessage: CycloneDDS packs ten, Blood one.
- **`NACK_FRAG` only for a sample of which some fragments are held, and only in answer to a
  HEARTBEAT or a HEARTBEAT_FRAG** (§ 8.4.14.1). The ACKNACK's bitmap neither asks for nor
  confirms such a sample — a clear bit would confirm it, and CycloneDDS would repair nothing; a
  sample of which every fragment is missing is a set bit in the ACKNACK like any lost sample.
  One HEARTBEAT asks for at most `MAX_NACKFRAGS_PER_HEARTBEAT` (4) samples, the rest wait for
  the next; one ACKNACK for a fragmented sample re-sends at most `MAX_REXMIT_FRAGMENTS` (64)
  fragments and ends with a HEARTBEAT_FRAG. The same NACK_FRAG twice (same count) changes
  nothing.
- **A HEARTBEAT or a HEARTBEAT_FRAG that asks for an answer gets it after
  `R::heartbeatResponseDelay`** (§ 8.4.12.2, Table 8.77: T2 enters `must_send_ack` when the
  Final flag is not set, T5 answers after the delay, with what is missing then; T7 applies
  `firstSN`). The reader records `reply_due`; the participant's `on_timer` sends every due answer
  first, and `poll` never waits past the nearest `reply_due`. The delay exists because a small
  HEARTBEAT overtakes the last datagrams of a large sample: answered at once, the reader asked
  for fragments still on the way and CycloneDDS re-sent them. `HEARTBEAT_RESPONSE_DELAY_NS` is
  the norm's default (500 ms); `Options.response_delay_ns` sets it (§ 8.4.2.1: the timing must be
  tunable); 0 answers at once. An answer pending is not postponed by a later HEARTBEAT; a
  HEARTBEAT with the Final flag set tells and asks for nothing. The answer covers everything up
  to the newest number a HEARTBEAT or a HEARTBEAT_FRAG told of: the ACKNACK for what is lacking
  and the NACK_FRAGs for the fragments still lacking.
- **The SEDP readers answer at once.** The response delay applies to the readers of user data
  only. A peer sends a reader it just heard of its endpoint history only after that reader's
  ACKNACK (CycloneDDS: `ddsi_writer_add_connection` pretends nothing acked for a reliable reader,
  ENV-25), and discovery has to be over before the first sample: with the delay on the SEDP
  readers the match of case H came 700 ms late and the samples written in the meantime reached a
  participant with no reader state for their writer (ENV-28).
- **A pre-emptive ACKNACK is answered with a sample only for a reader that was sent none.** Each
  reader proxy records the newest number it was sent; a reader that matched before a write is
  sent that write with the others, and the answer to its greeting arrives after it — sending the
  first sample again was a retransmission every time (G: 16 and 120 DATA_FRAGs instead of 12 and
  90). What exists is told either way, with a HEARTBEAT.
- **A reader that matches a VOLATILE reliable writer before any write is greeted** with an empty
  HEARTBEAT — firstSN = lastSN + 1 — directed at it on the way its data will take
  (`ReliableWriter.greet`). A CycloneDDS reader starts a VOLATILE writer at its first HEARTBEAT:
  it notes a GAP up to `lastSN + 1` and takes nothing from before (ENV-24); without the greeting
  the first samples of a write that follows the match were dropped there. A TRANSIENT_LOCAL writer
  sends none: its reader asks for the history, and § 8.4.2.2 lets a writer with nothing available
  send no HEARTBEAT.
- **A TRANSIENT_LOCAL user writer serves a late reader its KEEP_LAST history** (DDS 1.4
  §§ 2.2.3.4, 2.2.3.18; RTPS 2.5 § 8.7.2.2: volatile and transient-local durability do not affect
  the protocol): the proxy keeps the default start and the reader's first ACKNACK gets the
  history; a VOLATILE writer keeps `reader_starts_from(reader, last_sn + 1)`.
- **Known inefficiency.** The ACKNACK a reader sends at once when a gap appears (`on_change`,
  once per gap) can ask for fragments still on the way when a small sample overtakes a large
  one; the period's HEARTBEAT asks again after the delay. Not exercised at the 200 ms pacing of
  the laboratory; to be revisited with flow control.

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
  longer holds, a reader keeps at most 256 samples above a gap, a reader re-assembles at most 4
  samples at once and holds an incomplete one for 30 s.
- A sample is at most 1 MiB (`MAX_SAMPLE_SIZE` on the reader, `LARGE_MAX_BYTES` in the examples);
  a larger one is refused before anything is written, and a reader counts it as `refused_size`.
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
`docs/conformance.md` (AUDIT rows) and reproduced by `docs/evidence/run-m1.sh audit`,
`run-m2.sh audit` and `run-m3.sh audit`.

## Conventions in force

- Identifiers are octet sequences where the norm says so: `EntityId` is three key octets plus
  a kind octet (the 64-byte test vector carries writer kind `0x03`, user writer without key,
  Table 9.1).
- Payload endianness is independent from submessage endianness; the encapsulation identifier
  selects the payload decoder.
- No datagram a participant sends exceeds 1472 octets of UDP payload, the most an MTU-1500 path
  carries (ENV-17): a sample that does not fit is fragmented at 1344 octets, one fragment a
  datagram. The laboratory's own address carries more (ENV-27); nothing depends on it.
- Public names, code, examples and this documentation are English; status reports to the
  owner are in Brazilian Portuguese.
