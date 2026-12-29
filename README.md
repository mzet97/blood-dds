# BloodDDS

Data Distribution Service (OMG DDS 1.4) publication and subscription for
[Blood](https://github.com/anomalyco/blood), speaking DDSI-RTPS 2.5 over UDP/IPv4 and
interoperating with CycloneDDS. The core DDS, the protocol, the discovery and the
serialization are **100% Blood** — no DDS library is linked, no FFI, no subrocess bridge.

Built on three reusable Blood packages, each written for this project:

| Package | Role |
|---|---|
| [`blood_cdr`](https://github.com/mzet97/blood-cdr) | CDR / XCDR serialization |
| [`blood_rtps`](https://github.com/mzet97/blood-rtps) | DDSI-RTPS wire types, submessages, parameters, reliability state |
| [`blood_udp`](https://github.com/mzet97/blood-udp) | UDP/IPv4 transport, readiness loop, in-memory transport for tests |

## Status

Pre-alpha, under construction (milestone M0: environment and scaffolds). Nothing here is a
conformance claim. The current state, the verified milestone and the next command live in
[STATUS.md](STATUS.md); requirement-by-requirement evidence lives in
[docs/conformance.md](docs/conformance.md).

## Install

Not published yet. During development the examples depend on the sibling packages by `file://`
git sources; the tagged release will use:

```sh
blood pkg add github:mzet97/blood-dds@v0.1.0 --name blood_dds
blood pkg lock
```

## Development

Requires Linux x86-64 (x86-64-v3), Blood 0.0.26 (pinned in `workspace.blood`) and Clang 16+.
See [docs/environment.md](docs/environment.md) for the verified platform facts.

```sh
blood check
blood test
blood test --seeds 0:64
blood test --engine native
```

## Documentation

- [Architecture](docs/architecture.md) — dependencies, resource lifetimes, transitions, limits.
- [Conformance](docs/conformance.md) — requirement, clause, module, test, state, evidence.
- [Interoperability](docs/interop.md) — pinned references, commands, matrix A–F results.
- [Environment](docs/environment.md) — platform capabilities observed by compiled probes.

## License

MIT — see [LICENSE](LICENSE).
