# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses
[SemVer](https://semver.org/).

## [Unreleased]

### Added (M2, in progress)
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
  and the control of the interop matrix (`m2-case-a.log`).
- `docs/environment.md`: loopback routing in WSL2 mirrored mode (ENV-20), the language facts
  observed in M2.

### Changed
- The core's byte sample is `RawSample` (`writer`, `sn`, `payload`, `kind`); the name `Sample`
  now belongs to the typed API's `Sample<T>` (`data`, `info`).
- `blood_rtps` pin moved to 0.2.0 (`b40d3c6`): reliability as pure transitions, a late reader
  that starts after the history began (`reader_starts_from`), and samples that keep the kind of
  their change (`Sample.kind`, `on_change`, `write_change`, `STATUS_INFO` in a `DATA`).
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

### Changed
- `blood_dds` depends on the published `blood_cdr`, `blood_rtps` and `blood_udp` 0.1.0 (commit
  pins in `package.lock`) and grants `blood_udp` the host capabilities it needs
  (`caps: [.Net, .Clock]`).

## [0.0.0] — M0

- Package scaffold: manifest pinned to Blood 0.0.26, consumer example, tests.
