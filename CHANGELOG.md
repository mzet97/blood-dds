# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses
[SemVer](https://semver.org/).

## [Unreleased]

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
