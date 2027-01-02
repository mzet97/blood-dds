# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses
[SemVer](https://semver.org/).

## [0.4.0] - 2027-01-02

The type-discovery groundwork and the IDL front end proven against the published stack.

[0.4.0]: https://github.com/mzet97/blood-dds/releases/tag/v0.4.0

### Added
- The type-discovery groundwork (XTypes 1.3 § 7.2.4): `PID_TYPE_INFORMATION` (0x0075, the id
  CycloneDDS speaks) is known to the parameter reader and carried on `EndpointData` — and
  deliberately NOT emitted: the payload must be the XTypes TypeInformation (XCDR2 TypeObject
  identifiers), and a nominal stand-in made CycloneDDS refuse the whole announcement
  ("invalid parameter list: pid 75 invalid"), matching nothing. It lands with the TypeLookup
  work once the XTypes 1.3 normative text is in the laboratory (owner action). `blood-rtps`
  v0.4.1 carries the parameter id.
- The IDL chain proven end to end: `blood-idl` v0.1.0 (published) lexes and parses the IDL
  4.2 subset and generates the `impl TypeSupport`; the generated `Reading` built as a package
  over the published tags exchanged a keyed sample between two participants.
- Dependencies: `blood-cdr` v0.2.0 (XCDR2), `blood-rtps` v0.4.1.

## [0.3.0] - 2027-01-02

Keys, instance states and the timed policies (`Deadline`, `Liveliness`, `Lifespan`), with the
statuses they count — the M4 work in progress.

### Added
- Instances and their states (DDS 1.4 §§ 2.2.2.4.2, 2.2.2.5.1.3, 2.2.2.5.1.8): a keyed type is
  announced with the WITH_KEY EntityId kinds and matches only its own kind; a write carries
  `PID_KEY_HASH` (§ 9.6.4.8, the key serialized big-endian and MD5 when longer than sixteen
  octets) or the reader computes it from the data; the reader keeps `qos.depth` samples per
  instance, registers instances as samples arrive, and tells ALIVE, NOT_ALIVE_DISPOSED and
  NOT_ALIVE_NO_WRITERS apart, with the disposed and no-writers generation counts and the ranks
  of § 2.2.2.5.1.6. A writer registers instances as it writes them and disposes
  (`Participant.dispose`) or unregisters (`Participant.unregister`) with the STATUS_INFO flags
  (§ 8.7.4); unregistering a live instance disposes it too, as WRITER_DATA_LIFECYCLE has it by
  default (§ 2.2.3.21); a writer deleted unregisters everything it wrote; a writer that
  disappears leaves the instances NOT_ALIVE_NO_WRITERS, alive again at its next write.
- The typed API of instances: `KeyWriter` for the key holder, `TypeSupport.is_keyed/key/from_key`,
  `DomainParticipant.register_instance`, `lookup_instance`, `get_key_value`, `dispose`,
  `unregister_instance`, samples as `Sample<T>` with `SampleInfo`.
- `DEADLINE` (§ 2.2.3.7), per instance for keyed types and per endpoint for keyless ones: the
  reader counts a missed period for every one an instance stays without a sample
  (REQUESTED_DEADLINE_MISSED, `Participant.requested_deadline_missed`), the writer its own
  (OFFERED_DEADLINE_MISSED, `Participant.offered_deadline_missed`); the counts name the instance
  missed last, a write starts the period over, a disposed or writer-less instance expects
  nothing, and the deadline moves on by whole periods.
- `LIVELINESS` (§ 2.2.3.11): a reader keeps a matched writer alive for its lease after the last
  sign of it — its data or fragments, a HEARTBEAT with the liveliness flag (§ 8.7.2.2.3), or its
  participant's ParticipantMessageData — and counts the writers alive and not
  (LIVELINESS_CHANGED, `Participant.liveliness_changed`); a MANUAL writer that lets its lease
  pass without asserting counts a loss (LIVELINESS_LOST, `Participant.liveliness_lost`). The
  Writer Liveliness Protocol (§ 8.4.13): the participant asserts for its AUTOMATIC writers with
  ParticipantMessageData of the automatic kind every four fifths of the smallest lease among
  them, and for its MANUAL_BY_PARTICIPANT writers with the manual kind after a write or an
  assert — no faster than a third of the lease — to every known participant's metatraffic
  locators; the built-in endpoint set of the announcement says so (0xc3f, bits 10 and 11). A
  ParticipantMessageData renews the writers of the prefix it names and that sent it (as
  CycloneDDS reads it), of the kind it names; one disposing withdraws the participant; an SPDP
  announcement renews the automatic ones. `Participant.assert_writer` asserts one writer — a
  final HEARTBEAT with the liveliness flag for MANUAL_BY_TOPIC, a ParticipantMessageData for the
  others; `Participant.assert_participant` asserts every MANUAL_BY_PARTICIPANT writer at once. A
  writer owes its first assert within a lease of its creation.
- `LIFESPAN` (§ 2.2.3.16): a writer with a finite lifespan stamps each sample with its source
  time — an INFO_TS before the DATA, with the first fragment of a large one (§ 8.3.8.9); a
  source time plus the lifespan later the sample has left the writer's history (a reader asking
  for it gets a GAP) and the reader's queue (counted in `stats.samples_expired`); a sample that
  arrives already expired is dropped on arrival. The reader expires by its own topic's lifespan,
  from the writer's source time through its own wall clock when it carried one, else from the
  reception.
- The timed policies in discovery and matching: a SEDP announcement carries PID_DEADLINE,
  PID_LIVELINESS (kind and lease) and PID_LIFESPAN; a writer serves a reader when it offers a
  deadline no longer, a liveliness kind no weaker and a lease no longer than the reader requests;
  a refusal is counted once per remote endpoint in INCOMPATIBLE_QOS and names the policy.
- `Participant.timer_due`: when the participant's next timer is due — announcement, HEARTBEATs,
  an answer owed, a ParticipantMessageData, the end of a liveliness lease or a deadline period —
  so that `poll` waits no longer than that and every count is made when its time comes.
- The typed API of the policies: `DomainParticipant.requested_deadline_missed`,
  `offered_deadline_missed`, `liveliness_changed`, `liveliness_lost`, `assert_liveliness` (a
  writer) and `assert_participant_liveliness`.
- Tests (33 more, 79 in all): `keys_tests.blood` (11), `qos_tests.blood` (4), `lifespan_tests.blood`
  (4), `deadline_tests.blood` (2), `liveliness_tests.blood` (4, with the ParticipantMessageData on
  the wire as CycloneDDS writes it), `time_tests.blood` and the timestamp tests of `blood-rtps`
  0.4.0, and `typed_policy_tests.blood` (4) with `typed_keys_tests.blood` (4) on real sockets —
  keyed instances, Deadline, Liveliness (MANUAL_BY_TOPIC, AUTOMATIC through the WLP) and Lifespan
  through the typed API between two participants.
- `Qos` gained `deadline_ns`, `liveliness`, `lease_ns`, `lifespan_ns` with `with_deadline`,
  `with_liveliness`, `with_lifespan`; a duration of 0 means infinite, and `duration_text` names
  one as the norm's defaults read.

[0.3.0]: https://github.com/mzet97/blood-dds/releases/tag/v0.3.0

### Added (conditions and the WaitSet, DDS 1.4 §§ 2.2.2.1.6–9, 2.2.2.5.8, 2.2.4.4–5)
- `StatusKind` and the statuses behind it: SUBSCRIPTION_MATCHED and PUBLICATION_MATCHED (how
  many endpoints of the other kind are matched, and the change since the status was read —
  `Participant.subscription_matched` / `publication_matched`), REQUESTED and
  OFFERED_INCOMPATIBLE_QOS (`Participant.requested_incompatible_qos` /
  `offered_incompatible_qos`), and DATA_AVAILABLE's flag on a reader — up with every sample
  queued, down after a read or a take collects them.
- The WaitSet (`waitset.blood`): a GuardCondition (the application's own switch, the trigger
  value `WaitSet.set_guard` sets), a StatusCondition on an endpoint for a list of `StatusKind`
  (empty means every status this release counts), and a ReadCondition on a reader through
  `ReadMasks` — the sample, view and instance states it accepts. `WaitSet.attach_*` returns the
  index that names the condition, `WaitSet.detach` takes it off (the precondition not met for
  an index with nothing), `WaitSet.fired` answers pure with every condition whose trigger_value
  stands TRUE (§ 2.2.4.4), and `DomainParticipant.wait` pumps the participant between two looks
  — datagrams, timers, statuses — and answers the fired ones, or the timeout as its error.
- `read_w_condition` and `take_w_condition` (§ 2.2.2.5.8), core and typed: only the samples the
  masks accept — a read marks them READ and leaves them, a take removes them; the fired
  question reads the instance a sample belongs to as it stands now, without the collection's
  side effects.
- The listener of § 2.2.4.3: `Options.listener` and `DomainParticipant.set_listener` take a
  stored function — the language's law is that it captures nothing, so it takes the event
  (`ListenerEvent`: the endpoint and the status as it stood) and answers whatever it pleases;
  the participant adds the answers up in `stats.listener_acks`. It is told after each poll;
  without one the changes stand for the status accessors, the WaitSet and `poll_events`, which
  returns the changes read. (Per § 2.2.4.6 the application chooses one mechanism per status;
  with a listener set, the WaitSet sees nothing of a change the listener consumed.)
- Tests (5 more, 84 in all): `condition_tests.blood` (4, sim) and the listener on real sockets —
  guard on and off, DATA_AVAILABLE until a take, the deadline missed and the liveliness lost
  waking their statuses, matches told of once, masks filtering read and take, and the codes a
  listener answers added up.

### Fixed
- A `Duration_t` fraction read back truncated to the nanosecond below — 400 ms is
  1717986918.4 units of 2^-32 — so a writer and a reader with the same deadline refused each
  other on real sockets, the writer's offer a whole nanosecond above the reader's request; the
  read rounds to the nearest nanosecond now, and a policy that travels the wire and comes back
  is the value it was written from.
- `poll` waited only for the announcement, the HEARTBEATs and the answers owed; the timers of
  the policies (leases, deadlines, expirations, the Writer Liveliness Protocol) fired late or
  never under a quiet adapter — `Participant.timer_due` ends the wait at any of them.

## [0.2.0] - 2026-12-30

Large data, a late TRANSIENT_LOCAL reader and the answer to a HEARTBEAT after the response
delay (`docs/conformance.md`, section M3); depends on `blood-rtps` 0.3.0 and `blood-udp` 0.2.0.

[0.2.0]: https://github.com/mzet97/blood-dds/releases/tag/v0.2.0

### Added
- Large data in the participant (RTPS 2.5 §§ 8.3.8.3, 8.3.8.7, 8.3.8.12, 8.4.14.1): a
  sample that does not fit one datagram leaves as `DATA_FRAG`s — `traffic.blood`,
  `MAX_MESSAGE_SIZE` 1472 octets a datagram, `FRAGMENT_SIZE` 1344, one fragment a datagram, the
  HEARTBEAT of the write after the last fragment in the same datagram when it fits — to the
  reader's own locator; the reader re-assembles fragments in any order and any number a
  submessage, a fragment lost is asked for by `NACK_FRAG` and repaired, an incomplete sample is
  given up after 30 s and asked for whole. A sample may be up to 1 MiB. BEST_EFFORT writers
  fragment too.
- `Options.response_delay_ns` and `Config.response_delay_ns`: `R::heartbeatResponseDelay` of the
  readers of user data (the norm's default, `blood_rtps.HEARTBEAT_RESPONSE_DELAY_NS` = 500 ms;
  0 answers at once). A HEARTBEAT or a HEARTBEAT_FRAG arms the answer, `Participant.reply_due`
  tells when it is due, `poll` waits no longer than that and `on_timer` sends it first, with
  what is missing then. The SEDP readers answer at once whatever it is.
- A TRANSIENT_LOCAL user writer serves a reader that matches after it wrote the samples of its
  KEEP_LAST history (DDS 1.4 § 2.2.3.4); with VOLATILE the late reader gets nothing from before
  the match, as before.
- A reader that matches a VOLATILE reliable writer before any write is greeted with an empty
  HEARTBEAT to its data locator.
- Examples `large_pub`/`large_sub`: `LargeTestMessage` (an id and a sequence of octets),
  `DDS_PAYLOAD_BYTES`, `DDS_DURABILITY`, `DDS_MATCH_MS`, `DDS_INTERVAL_MS`, `DDS_HOLD_MS`,
  `DDS_START_DELAY_MS`; the subscriber checks every octet and counts the DATA_FRAGs it
  re-assembled from; `DDS_TRACE=1` prints the re-assembly state (`interop.fragment_state`).
- `docs/evidence/run-m3.sh` and its logs: gate, lab (CycloneDDS's own configuration dump),
  build, cases G–K, audit, publish.
- Tests (11 more, 46 in all): `frag_tests.blood` (9: DATA_FRAGs within 1472 octets, the
  HEARTBEAT on the reader's locator, a fragment lost and repaired, the re-assembly time, a
  HEARTBEAT overtaking fragments, another writer's fragments, BEST_EFFORT, TRANSIENT_LOCAL
  against VOLATILE, the greeting), the SEDP readers answering at once, the large example type;
  the tests of the lost sample and of INFO_DST follow the response delay.

### Fixed
- Found against CycloneDDS 0.11 in the laboratory, each with the peer's source as the evidence:
  - A CycloneDDS reader starts a VOLATILE writer at its first HEARTBEAT and dropped the samples
    that followed the match — the writer greets the reader with an empty HEARTBEAT first.
  - A pre-emptive ACKNACK answered with a sample already sent cost a retransmission for every
    reader that matched before a write (case G: 16 and 120 DATA_FRAGs instead of 12 and 90) —
    the writer answers only a reader that was sent none (`blood-rtps` 0.3.0).
  - A HEARTBEAT answered at once asked for fragments still on the way and CycloneDDS re-sent
    them — the answer waits for the response delay (`blood-rtps` 0.3.0). The SEDP readers keep
    answering at once: a peer sends its endpoint history only after the SEDP readers' ACKNACK,
    and with the delay there too the Blood reader of case H matched 700 ms late and lost the
    samples written in the meantime — nine datagrams decoded whole, none applied, recovered by
    repair (90 DATA_FRAGs); now 9 DATA_FRAGs and nothing sent again.

### Changed
- `Options` has a new field, `response_delay_ns`; every literal names it.
- The dependencies are declared by tag: `blood-rtps` v0.3.0, `blood-udp` v0.2.0, `blood-cdr`
  v0.1.1 (`docs/evidence/m3-publish.log`).

## [0.1.1] - 2026-12-30

The library of 0.1.0 unchanged; the README's install recipe corrected.

[0.1.1]: https://github.com/mzet97/blood-dds/releases/tag/v0.1.1

### Fixed
- The install recipe of the README. `blood pkg add github:mzet97/blood-dds@…` stops with
  "authority approval required (no files modified)" — exit 3, nothing added — when the program
  does not declare `blood_udp`, a transitive dependency that uses host services; and a `Grant`
  whose `via` does not start at a root `Dep` is refused. The recipe now adds `blood_udp` with
  `--caps .Net,.Clock` first, then `blood-dds`, `blood-rtps` and `blood_cdr`, and names the
  hand-written `Grant` form as the alternative. Both verified against GitHub
  (`docs/evidence/m2-publish.log`).

## [0.1.0] - 2026-12-30

The first release: DDSI-RTPS 2.5 over UDP/IPv4 with SPDP and SEDP by unicast, a typed API,
and the interoperability with CycloneDDS of the matrix (docs/interop.md).

[0.1.0]: https://github.com/mzet97/blood-dds/releases/tag/v0.1.0

### Added (M2)
- QoS (`qos.blood`): `Qos { reliable, transient_local, depth }` with `best_effort`,
  `reliable`, `transient_local`, `with_depth` and `compatible(offered, requested)`, whose
  error names the policy that does not fit.
- Parameter lists (`plist.blood`): every value kind the discovery data is made of, encoded as
  a CDR_LE `SerializedPayload`, and read back from the byte order the encapsulation announces.
- Discovery data (`discovery.blood`): the SPDP payload (protocol version, vendor, GUID, built-in
  endpoint set, metatraffic and default locators, lease, domain) and the SEDP payload (GUID,
  topic, type, reliability, durability, history, locator), with their readers; a hand-built
  SPDP payload (76 octets) and a hand-built SEDP announcement (112 octets) decode as written.
- The participant as pure transitions: `Participant.new(config)`, `add_writer`, `add_reader`,
  `remove_endpoint`, `write`, `read`, `take`, `matched`, `on_timer(now_ns)`,
  `on_datagram(bytes, from)`. SPDP by unicast (announcement, answer, periodic resend, lease,
  expiry, withdrawal), SEDP on the reliability layer (whole history to a late participant,
  repair through HEARTBEAT/ACKNACK, withdrawal through STATUS_INFO), matching by topic, type
  and QoS, user data reliable or best-effort with KEEP_LAST depth.
- The runtime adapter (`runtime.blood`): `DomainParticipant`, a `linear struct` owning the
  metatraffic and user sockets of the first participant index whose two ports bind (ten are
  tried) and one `Poll` over both — `open(options, peers)`, `send`, `poll(max_wait_ns)` (timers
  first, then both sockets), `wait_for_match(endpoint, timeout_ns)` and `close`.
- Tests on real loopback sockets through `poll` only (3): two participants find each other,
  match, exchange three samples and close; the index fallback when a port is taken; the
  `wait_for_match` timeout when no peer answers.
- The typed API (`dds.blood`): `trait TypeSupport` (`type_name`, `encode`, `decode`, both
  directions `Result<_, str>`), `cdr_error` and `or_cdr_text` for implementers; `Topic<T>`,
  `DataWriter<T>`, `DataReader<T>`, `Sample<T>` with `SampleInfo.publication_handle`;
  `Publisher`/`Subscriber` as grouping handles; on `DomainParticipant`: `create_publisher`,
  `create_subscriber`, `create_writer<T>`, `create_reader<T>`, `write<T>`, `read<T>`,
  `take<T>`, `wait_for_writer<T>`, `wait_for_reader<T>`, `delete_writer<T>`,
  `delete_reader<T>`. A writer of one type takes no value of another (compile time); a sample
  that does not decode fails the take by type and topic.
- Tests of the typed API on real sockets (3): a topic names its type and a value round trips
  through CDR; a typed writer and reader exchange decoded samples and `read` keeps what `take`
  removes; a type that decodes nothing is reported, not handed over as bytes.
- `blood-lint.json` declaring `blood_dds.Sample` affine.
- Tests on the simulated network of `blood_udp` (12): discovery by unicast, lost SEDP
  announcement repaired, lost sample repaired (and not under BEST_EFFORT), late participant,
  lease expiry and re-learning, SPDP withdrawal, endpoint withdrawal, restart under a new GUID,
  KEEP_LAST depth and repair in the middle, QoS mismatch, duplicate, one writer two readers.
- `docs/evidence/run-m2.sh` with the M2 gate of the four packages (`m2-gate.log`), the
  CycloneDDS laboratory (`m2-lab.log`: clone, library, loopback routes, the `tshark` attempt)
  and the interop matrix — the control (`m2-case-a.log`), Blood → Blood (`m2-case-b.log`),
  Rust → Blood (`m2-case-c.log`), Blood → Rust (`m2-case-d.log`), what must not match and a
  control (`m2-case-e.log`), a restarted peer (`m2-case-f.log`) — and the independence audit
  (`m2-audit.log`). The publication record (`m2-publish.log`): the GitHub repositories and
  their tags, a clean consumer that adds `blood-dds@v0.1.0` from GitHub and runs, and the
  blood.so/submit form.
- The interoperability examples of the contract (§ 7.1), `examples/interop_pub.blood` and
  `examples/interop_sub.blood` over `interop.blood`: `DDS_DOMAIN_ID`, `DDS_TOPIC_NAME`,
  `DDS_PUB_COUNT`, and the variables of the laboratory — `DDS_ADDRESS`, `DDS_PARTICIPANT_INDEX`,
  `DDS_RELIABILITY`, `DDS_PEER`, `DDS_LEASE_S`, `DDS_TRACE`, and per side `DDS_MATCH_MS`,
  `DDS_INTERVAL_MS`, `DDS_SETTLE_MS`, `DDS_FIRST_ID`, `DDS_NO_MARKER`, `DDS_TYPE` for the
  publisher, `DDS_TIMEOUT_MS`, `DDS_ALLOW_RESTART` for the subscriber. The subscriber checks
  what the Rust one checks — the count, the ids in order, `value == id * 10`, `text == "hello"`,
  no duplicates, the marker — and decodes every sample as the type. `examples/types.blood`
  gains `OtherMessage`: the same octets under another type name.
- `Participant.last_refusal` and `Participant.last_sedp`: what the participant refused, and
  the last SEDP sample it received, for a trace.
- `docs/environment.md`: loopback routing in WSL2 mirrored mode (ENV-20), the `tshark` permission
  (ENV-21), the participant index CycloneDDS takes (ENV-22), datagram reordering on loopback
  (ENV-23), and the language facts observed in M2.

### Fixed (M2) — found against CycloneDDS 0.11 in the laboratory
- The SPDP and SEDP payloads are encapsulated as `PL_CDR_LE` (0x0003, § 10.2.1), not as the
  plain `CDR_LE`: CycloneDDS refuses the latter before reading the list. The reader takes
  `PL_CDR_BE` and the plain identifiers too.
- Every datagram starts with INFO_DST naming the participant it goes to (§ 8.3.8.8), or the
  unknown prefix for an announcement; without it CycloneDDS answers an ACKNACK with "not a
  connection". A datagram whose INFO_DST names another participant is ignored.
- `ReliabilityQosPolicy.kind` on the wire is BEST_EFFORT 1 and RELIABLE 2 (RTPS 2.5 § 9.3.2.1,
  and footnote 3 of Table 9.18) — not the 0 and 1 of the API. CycloneDDS read our RELIABLE as
  BEST_EFFORT, and we read its writer — which announces nothing when its QoS are the default —
  as BEST_EFFORT: no match. A policy left out now has the default of its kind of endpoint (a
  writer RELIABLE, a reader BEST_EFFORT), and a kind that is not on the wire is refused by name.
- A test on real loopback sockets placed its samples in arrival order; UDP on the mirrored
  network of WSL2 does reorder datagrams, so each sample is now placed by its own number.
- The examples pass `blood lint` with no finding: `take_sample` of the subscriber is a `priv fn`
  (two boolean flags are not public API), and the test-only helpers of `examples/types.blood`
  gave way to direct calls of the trait's functions.

### Changed
- The core's byte sample is `RawSample` (`writer`, `sn`, `payload`, `kind`); the name `Sample`
  now belongs to the typed API's `Sample<T>` (`data`, `info`).
- `blood_dds` depends on the published packages by tag — `blood_cdr` v0.1.1 (`f8ea2f4`),
  `blood_rtps` v0.2.0 (`6a8a6c7`) and `blood_udp` v0.2.0 (`bebf8b2`), from
  `https://github.com/mzet97/…` — so the release is consumable from GitHub by anyone; before,
  the dependencies were the sibling repositories through `file://` sources.
- `blood_rtps` moved from 0.1.0 to 0.2.0: reliability as pure transitions, a late reader
  that starts after the history began (`reader_starts_from`), samples that keep the kind of
  their change (`Sample.kind`, `on_change`, `write_change`, `STATUS_INFO` in a `DATA`), and an
  ACKNACK whose bitmap asks for the numbers the reader lacks. Its user ports are those of
  Tables 9.15 and 9.16 — as at 0.1.0 (a commit of that repository exchanged d2 and d3 on a
  misdiagnosis during this work; it was undone before the tag, and the matrix passes with the
  clauses' mapping).
- `blood_cdr` moved from 0.1.0 to 0.1.1 (`f8ea2f4`): the padding count in the encapsulation
  options is read (XTypes 1.3 § 7.6.3.1.2), which every sample of CycloneDDS carries.
- `docs/conformance.md`: the SPDP and SEDP clauses cited as RTPS 2.5 §§ 8.5.3 and 8.5.4 (they
  were cited as §§ 10.3 and 10.4, which are the serialized-payload sections).

### Added (M1)
- `blood_dds.incoming(datagram, stats)`: every DATA submessage of an RTPS datagram that
  carries a data value, as `Incoming { writer, writer_sn, payload }` with an owned payload.
- `blood_dds.data_datagram(prefix, writer, sn, payload, rep)` and `datagram_message`: one DATA
  submessage for all readers, encoded in either byte order; byte for byte the 64-octet test
  vector for the vector's inputs.
- Examples with explicit destinations ("RTPS with explicit destinations"): `explicit_pub`
  sends a `TestMessage` (`long id; long value; string text<64>`) and a second type
  (`SensorReading`) under two writer entities plus the end marker; `explicit_sub` binds the
  given address, checks sequence numbers per writer and decodes each type by the writer's
  entity. Exit status 0/1/2 with the reason on stderr.
- Tests: the 64-octet vector end to end, byte-for-byte rebuild, truncation sweep, two writers
  over a real loopback socket, seeded samples in both byte orders.
- Documents: `docs/evidence/` with the M1 gate, the two-process exchange, the independence
  audit and the publication record, all reproducible with `run-m1.sh`.
- `blood_dds` depends on the published `blood_cdr`, `blood_rtps` and `blood_udp` (commit pins
  in `package.lock`) and grants `blood_udp` the host capabilities it needs
  (`caps: [.Net, .Clock]`).

## [0.0.0] — M0

- Package scaffold: manifest pinned to Blood 0.0.26, consumer example, tests.
