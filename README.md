# BloodDDS

Data Distribution Service (OMG DDS 1.4) publication and subscription for
[Blood](https://github.com/anomalyco/blood), speaking DDSI-RTPS 2.5 over UDP/IPv4 and
interoperating with CycloneDDS. The core DDS, the protocol, the discovery and the
serialization are **100% Blood** — no DDS library is linked, no FFI, no subprocess bridge.

Built on three reusable Blood packages, each written for this project and published:

| Package | Role |
|---|---|
| [`blood_cdr`](https://github.com/mzet97/blood-cdr) | CDR / XCDR1 serialization (little and big endian, alignment, bounded strings, sequences) |
| [`blood_rtps`](https://github.com/mzet97/blood-rtps) | DDSI-RTPS 2.5 wire layer and the reliability protocol as pure state transitions |
| [`blood_udp`](https://github.com/mzet97/blood-udp) | UDP/IPv4 receive with classification, a socket/timer reactor, and a simulated network for tests |

## Status

Pre-alpha, milestone **M4** done: everything M3 did — discovery, matching, reliable and
best-effort typed samples, restart under a new GUID, `DATA_FRAG` with repair, TRANSIENT_LOCAL
late readers — plus keyed types with instances and their states (`dispose`, `unregister`,
generation counts, KeyHash by `KeyWriter`), the timed policies `DEADLINE`, `LIVELINESS` (with
the Writer Liveliness Protocol of RTPS 2.5 § 8.4.13) and `LIFESPAN`, the communication statuses
with their changes readable, conditions and a `WaitSet`, and a capture-free listener. The keyed
lifecycle crosses the wire with CycloneDDS 0.11 in both directions, and so does everything else.
Nothing here is a conformance claim: requirement-by-requirement evidence lives in
[docs/conformance.md](docs/conformance.md), the interop matrix in [docs/interop.md](docs/interop.md),
the current state in [STATUS.md](STATUS.md).

## Quick start

A publisher and a subscriber on one host, both in Blood:

```sh
cd examples
blood build blood_dds_examples.interop_sub.main -o /tmp/interop_sub
blood build blood_dds_examples.interop_pub.main -o /tmp/interop_pub

export DDS_DOMAIN_ID=37 DDS_TOPIC_NAME=hello-readme-2 DDS_PUB_COUNT=10 DDS_ADDRESS=127.0.0.1
DDS_PARTICIPANT_INDEX=0 /tmp/interop_sub &      # binds the metatraffic and user ports of index 0
sleep 1
DDS_PARTICIPANT_INDEX=1 /tmp/interop_pub        # waits for the reader, writes, leaves with 0
```

Each program announces itself to the first eleven participant indexes of the domain on the
given address, so two Blood programs on one host find each other with any two distinct indexes
below eleven. The output of that run:

```
interop_pub: domain 37 topic "hello-readme-2" type InteropTestMessage participant 8761b9caa252381ae3601f7100000103 index 1
interop_pub: matched a reader
#1 id=0 value=0 text=hello
…
#10 id=9 value=90 text=hello
OK: wrote 10 samples and the marker
interop_sub: domain 37 topic "hello-readme-2" type InteropTestMessage waiting for 10 samples and the marker
interop_sub: writer 8761b9caa252381ae3601f7100000103 participant 8761b9caa252381ae3601f71000001c1
#1 id=0 value=0 text=hello
…
OK: received all 10 samples (0 restart(s))
```

Exit status: 0 when everything was written or received and checked; 1 on a timeout, a mismatch
or a rejected sample; 2 on bad configuration (the variable is named on stderr).

## Using the library

A type is an encoder and a decoder to CDR, with a name; the writer and the reader carry the
type, and the compiler refuses a value of another type at `write`.

```blood
pub struct Reading {
    pub sensor: i32
    pub text: str
}

impl blood_dds.TypeSupport for Reading {
    fn type_name() -> str {
        "Reading"
    }
    fn encode(value: Reading) -> Result<Vec<u8>, str> {
        let w = blood_cdr.Writer.new(.LittleEndian)
        w.write_i32(value.sensor)
        let written: Result<Vec<u8>, blood_cdr.Error> = try {
            w.write_string(value.text, 64)?
            w.into_vec()
        }
        blood_dds.or_cdr_text(move written)
    }
    fn decode(bytes: Vec<u8>) -> Result<Reading, str> {
        blood_dds.or_cdr_text(move reading_decode(bytes))
    }
}

// a participant: two UDP ports of its index and one readiness loop; peers are optional
let no_peers: Vec<blood_rtps.Locator> = []
let opts = blood_dds.Options { domain: 0, address: std.sys.Ipv4Addr.LOCALHOST, first_index: 0, lease_s: 20, announce_every_ns: 100000000, heartbeat_every_ns: 200000000, response_delay_ns: blood_rtps.HEARTBEAT_RESPONSE_DELAY_NS }
let p = match blood_dds.DomainParticipant.open(opts, move no_peers) {
    .Ok(p) => p,
    .Err(m) => { std.sys.Stdio.eprintln("cannot open: $m"); return 1u8 },
}
defer blood_dds.DomainParticipant.close(move p)

// a writer of Reading, RELIABLE, VOLATILE, KEEP_LAST 8
let publisher = blood_dds.DomainParticipant.create_publisher(p)
let writer = match blood_dds.Publisher.create_writer<blood_dds_examples.reading.Reading>(publisher, mut p,
        move blood_dds.Topic.new<blood_dds_examples.reading.Reading>(move "readings"), blood_dds.Qos { reliable: true, transient_local: false, depth: 8 }) {
    .Ok(w) => w,
    .Err(m) => { std.sys.Stdio.eprintln("cannot create: $m"); return 1u8 },
}
// waits for a reader (pumping the participant meanwhile), then writes
if !blood_dds.DomainParticipant.wait_for_writer(mut p, writer, 10_000_000_000) {
    std.sys.Stdio.eprintln("no reader matched")
}
match blood_dds.DomainParticipant.write(mut p, writer, blood_dds_examples.reading.Reading { sensor: 7, text: "warm" }) {
    .Ok(_) => (),
    .Err(m) => std.sys.Stdio.eprintln("cannot write: $m"),
}

// the reader's side of the same API: take what arrived, decoded
let samples = blood_dds.DomainParticipant.take<blood_dds_examples.reading.Reading>(mut p, reader)
match samples {
    .Ok(list) => for s in move list {
        let r = s.data
        std.sys.Stdio.eprintln("#${r.sensor} ${r.text} from ${blood_rtps.Guid.text(s.info.publication_handle)}")
    },
    .Err(m) => std.sys.Stdio.eprintln("cannot take: $m"),
}
```

`read` keeps what `take` removes. `Options` names the domain, the interface address, the first
participant index, the lease, the periods of announcement and HEARTBEAT, and
`response_delay_ns` — `R::heartbeatResponseDelay` of the readers of user data
(`blood_rtps.HEARTBEAT_RESPONSE_DELAY_NS`, the norm's 500 ms): how long a reader waits before
answering a HEARTBEAT, with what is missing at the end of it, so that the last datagrams of a
large sample, which a small HEARTBEAT can overtake, are in before it asks; 0 answers at once.
`Options.defaults()` is domain 0 on `127.0.0.1`, index 0, a 20 s lease, an announcement every 3 s
and a HEARTBEAT every second. `write` returns `Err` naming the policy when the QoS of the two
ends do not fit. A function that calls these declares the host services it needs — `needs {
std.sys.Net, std.sys.Poll, std.sys.Clock, std.sys.Stdio }` — and a program that runs two
participants on one thread pumps each of them in turn; the examples do exactly that.

A sample may be as large as 1 MiB. One that does not fit a datagram travels as `DATA_FRAG`s of
1344 octets, one a datagram, and is re-assembled by the reader whatever the arrival order; a
fragment that does not arrive is asked for by `NACK_FRAG` and the sample arrives whole and once.
A `TRANSIENT_LOCAL` writer (depth `KEEP_LAST n`) keeps its last `n` samples for a reader that
matches later; a `VOLATILE` one owes a late reader nothing from before the match.

## Interoperating with CycloneDDS

The examples speak the contract of the interoperability test (type `InteropTestMessage`:
`id: i32`, `value: i32`, `text: string<64>`; the variables `DDS_DOMAIN_ID`, `DDS_TOPIC_NAME`,
`DDS_PUB_COUNT`). On a host where the SPDP multicast port cannot be shared, CycloneDDS needs a
fixed participant index and the Blood port as a peer; [docs/interop.md](docs/interop.md) has
the configuration, the variables of the examples and the results of the matrix (Blood → Blood,
CycloneDDS → Blood, Blood → CycloneDDS, what must not match, a restarted peer, and — with the
`large_pub`/`large_sub` examples — samples of 5000 and 40000 octets and a late TRANSIENT_LOCAL
reader, in every pairing).

## Install

`blood_dds` is published at `v0.2.0` and depends on the published libraries by tag, so
everything resolves from GitHub:

```sh
blood pkg add github:mzet97/blood-udp@v0.2.0 --name blood_udp --caps .Net,.Clock
blood pkg add github:mzet97/blood-dds@v0.2.0 --name blood_dds --caps .Net,.Clock
blood pkg add github:mzet97/blood-rtps@v0.3.0 --name blood_rtps
blood pkg add github:mzet97/blood-cdr@v0.1.1 --name blood_cdr
blood pkg lock
```

`--name` is needed because repository names use a dash and package names an underscore.
`blood_dds` and `blood_udp` use host services (sockets, `Poll`, the clock), so a consumer
grants them with `--caps`. **Add `blood_udp` first, as a direct dependency:** `blood_dds`
depends on it, and `blood pkg add` of a package whose transitive dependency needs capabilities
stops with "authority approval required (no files modified)" — it prints the `Grant` it wants
and adds nothing. Declared directly, no `Grant` is needed (a direct dependency cannot also have
one). `blood_rtps` and `blood_cdr` are direct dependencies too: the API shows `blood_rtps.Guid`
and `Locator`, a type is implemented over `blood_cdr`, and Blood 0.0.26 refuses a reference to
a package that is not declared. A clean consumer doing exactly this, from GitHub, is in
[docs/evidence/m3-publish.log](docs/evidence/m3-publish.log).

The other form the language accepts is a hand-written manifest: `Dep { name: "blood_dds", …,
caps: [.Clock, .Net] }` with `grants: [Grant { via: ["blood_dds", "blood_udp"], caps: [.Clock,
.Net] }]` next to the direct dependencies on `blood_rtps` and `blood_cdr`; `blood pkg lock`
verifies the same four packages.

## RTPS with explicit destinations (M1 examples)

Two programs under `examples/` that need no discovery: a subscriber that binds an address and
a publisher that sends to it, for two types — best effort, each writer's sequence numbers
checked (`explicit_sub`, `explicit_pub`; `BLOOD_DDS_HOST`, `BLOOD_DDS_PORT`,
`BLOOD_DDS_COUNT`, `BLOOD_DDS_TIMEOUT_MS`). Their record is
[docs/evidence/m1-loopback.log](docs/evidence/m1-loopback.log).

## Development

Requires Linux x86-64 (x86-64-v3), Blood 0.0.26 (pinned in `workspace.blood`) and Clang 16+.
See [docs/environment.md](docs/environment.md) for the verified platform facts.

```sh
blood check
blood lint
blood test                      # 46 tests: 42 of the library, 4 of the example types
blood test --seeds 0:64
blood test --engine native
blood test --release
bash docs/evidence/run-m3.sh gate       # the gate of the four packages
bash docs/evidence/run-m3.sh case-g     # Blood -> Blood, 5000 and 40000 octets, three times each (run build first)
```

## Known limitations

- A writer packs one fragment a datagram (1344 octets; § 8.4.14.1 recommends concatenating as
  many as fit — the reader takes any number), and no datagram exceeds 1472 octets, the most an
  MTU-1500 path carries. Re-assembly holds at most 4 incomplete samples at once, for 30 s.
- No keys, no instances, no dispose through the typed API (M4). QoS are reliability, durability
  and KEEP_LAST depth; there are no conditions, no `WaitSet`, no listeners.
- Only a `TRANSIENT_LOCAL` writer serves a reader that matches after it began: a `VOLATILE` one
  owes a late reader nothing from before the match.
- The ACKNACK a reader sends at once when a gap appears can ask for fragments still on the way
  when a small sample overtakes a large one; the next HEARTBEAT, answered after the response
  delay, asks for what is really missing.
- Discovery is by unicast: a Blood participant announces to configured peers and to the
  participants it has learned; it does not listen on the SPDP multicast port (Blood 0.0.26
  cannot share a UDP port between two sockets, ENV-14).
- Single thread: one `poll` drives a participant; `wait_for_*` pumps only its own participant.
- A withdrawal (dispose/unregister) applied before the announcement it withdraws has been
  repaired is not tracked.
- The wire version announced is 2.3 and the vendor id is `VENDORID_UNKNOWN {0,0}` until the
  OMG assigns one.

## Documentation

- [Architecture](docs/architecture.md) — dependencies, resources, transitions, limits, decisions.
- [Conformance](docs/conformance.md) — requirement, clause, module, test, state, evidence.
- [Interoperability](docs/interop.md) — pinned references, commands, matrix A–K results.
- [Environment](docs/environment.md) — platform capabilities observed by compiled probes.
- [Evidence](docs/evidence/) — logs of every gate, exchange, audit and publication.

## License

MIT — see [LICENSE](LICENSE).
