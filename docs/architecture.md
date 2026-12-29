# Architecture

BloodDDS is a DDS 1.4 implementation speaking DDSI-RTPS 2.5 over UDP/IPv4, written only in Blood.
This document records the decisions that are in force and the limits that are enforced; it is
updated as each decision is backed by running code.

## Package graph

```
blood_dds  ──►  blood_cdr   (XCDR serialization)
           ──►  blood_rtps  (wire types, submessages, parameters, reliability state)
           ──►  blood_udp   (UDP/IPv4 transport, readiness loop, in-memory transport)
           ──►  blood_idl   (M5: IDL subset parser)
```

- Each library is an independent public repository under `D:\TI\git\<repo>` with the library at
  the root (`package.blood`) and a `workspace.blood` whose members are `"."` and `"examples"`.
  Consumers add `blood pkg add github:mzet97/<repo>@vX.Y.Z --name <package>`.
- During development the dependencies are `.Git { url: "file:///mnt/d/TI/git/<repo>", branch: "main" }`
  sources pinned by `package.lock`; `blood pkg update <name>` moves a pin after a library commit.
- No library needs host capabilities of its own: `caps` is omitted everywhere (allowed = all)
  and each program entry declares what it `provide`s. Test types (`InteropTestMessage`, the
  second example type) live only in `blood_dds/examples`.
- Package rules that constrain the layout (observed with Blood 0.0.26): `toolchain` is a
  root-only field; a `.Path` dependency must be a workspace member; only `main` may carry
  `needs` as a binary entry; a fetched package must not ship programs in the library package.

## Layering: pure transitions, effectful adapter

- **Core = transitions.** Protocol logic is written as pure functions over an explicit state:
  `step(state, event, now_ns) -> (state, actions)` with no `needs`. Events are a received
  datagram, a `write`, an API call or a due timer. Actions are send datagram, arm or cancel a
  timer, deliver a sample, signal a match or removal, bump a counter. The same transitions run
  in production, in the examples and in the simulator; nothing in the core touches a socket.
- **Adapter = effects.** The runtime adapter owns the sockets, the readiness queue and the
  timers, and executes the actions: `needs { std.sys.Net, std.sys.Poll, std.sys.Clock }`.
  One single-threaded event loop waits in `Poll.wait_timers` with a `std.sys.TimerHeap` until a
  descriptor is ready or the next timer is due; there is no busy waiting.
- **Injection.** `blood_udp` defines a `Transport` service with a `.Live` layer over
  `std.sys.Net` and a `.Memory` layer (in-memory network with programmable loss, duplication,
  delay, reordering and saturation, plus a virtual clock). Deadline time always comes from the
  monotonic clock (`std.sys.Clock.now`); the wall clock (`std.sys.Clock.wall`) is read only for
  sample timestamps. GUID prefixes come from an injected id source so tests are deterministic.
- **Typing.** `blood_dds` exposes `pub trait TypeSupport<T>` (type name, key flag, maximum
  serialized size, encode/decode over `blood_cdr`) and the generic entities `Topic<T>`,
  `DataWriter<T>`, `DataReader<T>`. The core deals in bytes; no core code recognizes a test
  type by name.

## Resources and limits

- `std.os.Fd` is linear. The `DomainParticipant` is a `linear struct` that owns its sockets
  (metatraffic unicast, user unicast and, when multicast is available, the shared multicast
  socket) and exposes `close(move p)`. Sockets are registered with `Poll` through
  `Fd.borrow()`, which never consumes the owner.
- The receive buffer is always sized to the maximum datagram (65536 bytes). `Net.recv_from`
  fails `EMSGSIZE` **and consumes** a datagram larger than `max` (see `docs/environment.md`),
  so a buffer smaller than the peer's datagram would silently drop it; truncation into a sample
  is impossible by construction.
- Loopback delivery is asynchronous with `send_to`; the adapter never blocks in `recv_from`
  expecting a datagram it just sent — it waits for readiness and maps `WouldBlock` to "nothing".
- Every queue is bounded (reader history `KeepLast(n)`, writer history, per-peer repair state,
  timer slots); the behaviour at saturation is defined per queue before it is implemented
  (drop oldest with a counter, or a typed error) and tested in the simulator.
- Port sharing is unavailable (`bind_udp` has no `SO_REUSEADDR`): each participant on a host
  binds its own unicast ports from its participant index; the multicast port is bound by one
  socket per process.

## Platform boundary

Only official `std` services are used: `std.bytes`, `std.sys.Net`, `std.sys.Poll`,
`std.sys.TimerHeap`, `std.sys.Clock`, `std.sys.Stdio`, `std.sys.Env`, `std.crypto.md5` (key
hashes, M4), `std.sim` (virtual time in tests). The compiler, linker and runtime are the
official Blood 0.0.26 release. No `extern service`, no `ffi`, no `std.os.Libc`, no subprocess.
The audit procedure is described in `docs/conformance.md` (AUDIT rows).

## Conventions in force

- Identifiers are octet sequences where the norm says so: `EntityId` is three key octets plus
  a kind octet (the 64-byte test vector carries writer kind `0x03`, user writer without key).
- Payload endianness is independent from submessage endianness; the encapsulation identifier
  selects the payload decoder.
- Public names, code, examples and this documentation are English; status reports to the
  owner are in Brazilian Portuguese.
