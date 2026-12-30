# BloodDDS

Data Distribution Service (OMG DDS 1.4) publication and subscription for
[Blood](https://github.com/anomalyco/blood), speaking DDSI-RTPS 2.5 over UDP/IPv4 and
interoperating with CycloneDDS. The core DDS, the protocol, the discovery and the
serialization are **100% Blood** — no DDS library is linked, no FFI, no subprocess bridge.

Built on three reusable Blood packages, each written for this project and published:

| Package | Role |
|---|---|
| [`blood_cdr`](https://github.com/mzet97/blood-cdr) | CDR / XCDR1 serialization (little and big endian, alignment, bounded strings, sequences) |
| [`blood_rtps`](https://github.com/mzet97/blood-rtps) | DDSI-RTPS 2.5 wire layer: GUIDs, locators, submessages, parameter lists, default ports |
| [`blood_udp`](https://github.com/mzet97/blood-udp) | UDP/IPv4 receive with classification, drain with packet offsets, socket/timer reactor |

## Status

Pre-alpha, milestone **M1** done: the wire layer, the serialization and the transport are
implemented and tested, and two processes exchange RTPS user data with explicit destinations.
Discovery (SPDP/SEDP), reliability and the typed API are milestone M2. Nothing here is a
conformance claim; requirement-by-requirement evidence lives in
[docs/conformance.md](docs/conformance.md), the current state in [STATUS.md](STATUS.md).

## What works now

`blood_dds` sits between the three libraries and a program:

```blood
// A reader that already knows the writer's address (no discovery yet)
let samples: Result<Vec<blood_dds.Incoming>, blood_rtps.Error> =
    blood_dds.incoming(datagram_bytes, mut blood_rtps.ParseStats.new())
match samples {
    .Ok(list) => for s in list {
        // s.writer: the writer's GUID · s.writer_sn: its sequence number
        // s.payload: the serialized sample, encapsulation header included
        let r: Result<blood_cdr.Reader, blood_cdr.Error> = try blood_cdr.Reader.new(s.payload)
    },
    .Err(e) => std.sys.Stdio.eprintln("malformed datagram: $e"),
}

// A writer: one DATA submessage for all readers, little or big endian
let datagram: Result<Vec<u8>, blood_rtps.Error> =
    blood_dds.data_datagram(prefix, writer_entity, sequence, cdr_bytes, .LittleEndian)
```

`incoming` delivers only DATA submessages that carry a data value; key payloads, unknown and
invalid submessages are not samples and are counted in `ParseStats`; a truncated or malformed
datagram delivers nothing. Everything above the bytes — types, samples — is the caller's; the
core never recognizes a type by name.

## Install

The libraries are published at `v0.1.0`; `blood_dds` itself is tagged with milestone M2. Until
then the examples resolve it from this repository (`examples/package.blood` uses `.Path`), and
a program adds the libraries with:

```sh
blood pkg add github:mzet97/blood-cdr@v0.1.0 --name blood_cdr
blood pkg add github:mzet97/blood-rtps@v0.1.0 --name blood_rtps
blood pkg add github:mzet97/blood-udp@v0.1.0 --name blood_udp --caps .Net,.Clock
blood pkg lock
```

`--name` is needed because repository names use a dash and package names an underscore.
`blood_udp` uses host services (sockets, `Poll`, the clock), so it must be granted them with
`--caps`, and `blood pkg lock` records the grant; `blood check` refuses the dependency until it
has. A clean consumer doing exactly this is in [docs/evidence/m1-publish.log](docs/evidence/m1-publish.log).

## RTPS with explicit destinations (M1 examples)

Two programs under `examples/`: a subscriber that binds an address and a publisher that sends
to it, for two types — no discovery, best effort, each writer's sequence numbers checked.

```sh
cd examples
blood build blood_dds_examples.explicit_sub.main -o /tmp/explicit_sub
blood build blood_dds_examples.explicit_pub.main -o /tmp/explicit_pub

BLOOD_DDS_PORT=17411 /tmp/explicit_sub &        # binds 127.0.0.1:17411, waits up to 10 s
BLOOD_DDS_PORT=17411 BLOOD_DDS_COUNT=5 /tmp/explicit_pub
```

The publisher sends five `TestMessage` samples (`id = i`, `value = i·10`, `text = "hello"`)
and five `SensorReading` samples under a second writer entity, then the marker
`id = -1, value = -1, text = "done"`. The subscriber prints one line per sample and ends on
the marker:

```
explicit_sub: listening on 127.0.0.1:17411
#1 test sn=1 id=0 value=0 text=hello
#1 sensor sn=1 sensor=7 centi_celsius=20000
…
#6 test sn=6 id=-1 value=-1 text=done
explicit_sub: marker received: 6 test samples, 5 sensor readings, 11 datagrams
```

Environment: `BLOOD_DDS_HOST` (default `127.0.0.1`), `BLOOD_DDS_PORT` (default `17411`),
`BLOOD_DDS_COUNT` (publisher, default 5), `BLOOD_DDS_TIMEOUT_MS` (subscriber, default 10000).
Exit status: 0 on success; 1 when the timeout passed, a sample was rejected or the address
could not be bound (the kernel's reason is printed); 2 when a variable is wrong (named on
stderr). Three runs with fresh processes and the negative paths are recorded in
[docs/evidence/m1-loopback.log](docs/evidence/m1-loopback.log).

## Development

Requires Linux x86-64 (x86-64-v3), Blood 0.0.26 (pinned in `workspace.blood`) and Clang 16+.
See [docs/environment.md](docs/environment.md) for the verified platform facts.

```sh
blood check
blood lint
blood test                      # 8 tests: 6 of the core, 2 of the example types
blood test --seeds 0:64
blood test --engine native
blood test --release
bash docs/evidence/run-m1.sh all   # gate of the four packages, two-process exchange, audit
```

## Known limitations

- No discovery and no reliability yet; nothing larger than a UDP datagram; no keys, no QoS.
- A datagram above 1472 octets does not cross a MTU-1500 path (the loopback included) and is
  dropped silently; fragmentation comes with M3.
- Blood 0.0.26 cannot share a UDP port between two sockets, so a Blood participant and another
  DDS implementation on one host cannot share the SPDP multicast port; discovery on one host
  will use unicast peers.
- The vendor id on the wire is `VENDORID_UNKNOWN {0,0}` until the OMG assigns one.

## Documentation

- [Architecture](docs/architecture.md) — dependencies, resources, transitions, limits, decisions.
- [Conformance](docs/conformance.md) — requirement, clause, module, test, state, evidence.
- [Interoperability](docs/interop.md) — pinned references, commands, matrix A–F results.
- [Environment](docs/environment.md) — platform capabilities observed by compiled probes.
- [Evidence](docs/evidence/) — logs of every gate, exchange, audit and publication.

## License

MIT — see [LICENSE](LICENSE).
