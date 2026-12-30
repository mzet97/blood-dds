# Environment

Verified platform facts for BloodDDS. Every line below was observed by a compiled probe or a
recorded command; nothing is assumed. Re-run the probes with the commands at the end to
reproduce them on another machine.

## Host and toolchain

| Item | Observed value |
|---|---|
| Host OS | Windows 11 build 26300, x64 |
| Execution environment | WSL2, distro `Ubuntu`, kernel `6.18.33.2-microsoft-standard-WSL2`, `x86_64` |
| Distro | Ubuntu 24.04.4 LTS (noble), user `zet` (uid 1000), `sudo` available |
| CPU | AMD Ryzen 9 5900X 12-Core, flags include `avx2` → x86-64-v3 baseline met |
| Network mode | WSL2 **mirrored**: `eth0` = `192.168.1.11/24` (LAN address), `lo` = `127.0.0.1/8` and `10.255.255.254/32`, plus a `loopback0` (index 3, MTU 1500) through which `127.0.0.1` is routed (see below); `ip route` default via `192.168.1.1 dev eth0` |
| Clang | `Ubuntu clang version 18.1.3 (1ubuntu1)` at `/usr/bin/clang` (Blood needs 16+) |
| Linker | `lld`/`ld.lld` installed with `apt-get install lld` (Ubuntu 24.04 package) |
| C toolchain | gcc, cmake 3.28.3, make, ninja, pkg-config, binutils (`readelf`) — preinstalled |
| Rust (external peers only) | `cargo 1.100.0`, rustup, stable toolchain — preinstalled under `~/.cargo` |
| tshark (external observer) | `TShark (Wireshark) 4.2.2` installed with `apt-get install tshark` |
| Blood | `blood 0.0.26 (#9278c48e, store vintage #33f2e756)` |
| Blood artifact | `blood-0.0.26-linux-x86_64.tar.gz` from the v0.0.26 GitHub release, SHA-256 `48d8559540831112ae35d5699db990eec5176566eee8e3ac29505fd34e62c1e6` verified with `sha256sum -c` |
| Blood install scope | user only: extracted to `~/.local/opt/blood-0.0.26`, `blood` and `blood-dev` symlinked into `~/.local/bin` (already on `PATH`) |
| Blood cache | `~/.cache/blood` (default, outside the projects) |
| Compiler binary deps | `readelf -d blood` → `libm.so.6`, `libdl.so.2`, `libpthread.so.0`, `libc.so.6` only |

The Windows-native Blood 0.0.25 install on the same host is left untouched; Windows runs are a
separate portability check planned for M6.

### Toolchain pin

Every package pins the compiler in its root `workspace.blood`:

```blood
Workspace {
    members: [".", "examples"]
    toolchain: "0.0.26"
}
```

`toolchain` is a root-only field: putting it in a member `package.blood` is refused with
`field 'toolchain' is root-only and must be declared in workspace.blood`. With the pinned
version already on `PATH`, no download happens (`BLOOD_TOOLCHAIN_AUTO=1` only silences the
"download a missing version?" question; it was never needed here).

## Package layout (validated with a scratch repository)

- Each repository has the library at the root (`package.blood` with `name` and `version`) and a
  `workspace.blood` whose members are `"."` and `"examples"`. The `examples` package depends on
  the library with `Dep { name: "blood_udp", source: .Path { path: ".." } }`.
- A `.Path` dependency must resolve to a workspace member: an `examples/` folder that points at
  `..` **without** a workspace is refused (`does not resolve to a workspace member; declare both
  packages in a workspace at their common ancestor`).
- Only `main` (or `<ns>.main`) may carry `needs` as a binary entry, so every example program
  lives in its own namespace (`examples/probes/<name>.blood`).
- Consumers add a released package with
  `blood pkg add github:owner/repo@vX.Y.Z --name package_name` (`--name` is required because
  repository names use dashes and package names underscores; without it: `package name
  mismatch: expected 'repo', but fetched package.blood declares 'package'`). The fetch copies the
  root package only; `examples/` and `workspace.blood` content are not consumed.
- Between the sibling repositories during development, `blood_dds` depends on `blood_cdr`,
  `blood_rtps` and `blood_udp` through `Dep { name, source: .Git { url: "file:///mnt/d/TI/git/<repo>", branch: "main" } }`.
  `blood pkg lock` pins the commit; `blood pkg update <name>` moves the pin after a commit in the
  library repository. `file://` sources need no credential; `github:` sources of public
  repositories clone anonymously (a private or missing repository asks for credentials).
- **A tagged release declares its dependencies by tag instead**: `.Git { url: "https://github.com/mzet97/<repo>.git", tag: "vX.Y.Z" }`,
  written by hand in `package.blood` (or by `blood pkg add github:mzet97/<repo>@vX.Y.Z --name <package>`),
  and `blood pkg lock` resolves the tags from GitHub. Every tagged release of `blood-dds`
  does so for `blood-cdr@v0.1.1`, `blood-rtps@v0.2.0` and `blood-udp@v0.2.0`; a package whose
  manifest names `file://` paths can be fetched by no one else.
- `package.lock` records `name`, `url`, `version`, `ref`, `commit` and a `blake3:` content hash.
- **Capability grants live in the lock.** A dependency that uses host services must be
  granted them by its consumer: `Dep { name: "blood_udp", source: …, caps: [.Net, .Clock] }`.
  `blood check` keeps refusing the dependency ("which its external package was not granted")
  until `blood pkg lock` has written `caps: [.Clock, .Net]` into that dependency's `LockedDep`;
  `blood pkg update <name>` keeps the grant. `std.sys.Poll` is satisfied by `.Net` (or `.Fs`,
  `.Process`, `.Tty`); `Reactor.wait` also reads `std.sys.Clock`, hence `.Clock`.
- **A transitive dependency that uses host services stops `blood pkg add`.** Adding
  `blood-dds` to a program that does not declare `blood_udp` exits 3 with "authority approval
  required (no files modified)": the tool prints `Grant { via: ["blood_dds", "blood_udp"],
  caps: [.Clock, .Net] }` and changes nothing, and a `Grant` whose `via` does not start at a
  root `Dep` is refused ("the grant's via must start at a root Dep"). Two ways work: declare
  `blood_udp` as a direct dependency with `--caps .Net,.Clock` **before** adding `blood-dds`
  (no `Grant` then; a direct dependency cannot also have one) — what the README and the clean
  consumer do — or write the `Dep` on `blood_dds` and the `Grant` by hand in `package.blood`
  and run `blood pkg lock`.
- **A fetched package's transitive dependencies may not use `file://` URLs**: "`blood_cdr` of
  `blood_dds` uses local Git URL … only direct root dependencies may use local paths or file://
  URLs (use an https:// URL, or set `BLOOD_PKG_ALLOW_LOCAL=1` for local testing)". A release
  therefore declares its dependencies by GitHub tag (above).
- **A reference to a package that is not declared is refused** (`undeclared_dep`): a program
  that names `blood_rtps.Guid` or `blood_cdr.Error` declares those packages, even through
  `blood_dds`.
- `blood build` takes the entry as a positional argument: `blood build <ns>.main -o <out>
  [--release]` (`--entry` is not a flag).
- From GitHub, the published form is what a consumer writes:
  `blood pkg add github:mzet97/blood-udp@v0.1.0 --name blood_udp --caps .Net,.Clock`, which
  yields `Dep { name: "blood_udp", source: .Git { url: "https://github.com/mzet97/blood-udp.git", tag: "v0.1.0" }, caps: [.Clock, .Net] }`.
- `/tmp` of the WSL2 distro does not survive between harness invocations (the VM is recycled);
  binaries and clones that must persist live under `~/blooddds-lab/`.

## Ecosystem check (why the packages exist)

```
$ blood pkg search udp        → no first-party packages match 'udp'
$ blood pkg search rtps       → no first-party packages match 'rtps'
$ blood pkg search cdr        → no first-party packages match 'cdr'
$ blood pkg search dds        → no first-party packages match 'dds'
$ blood pkg search serializ   → no first-party packages match 'serializ'
```

Relevant std surface (`blood map --sig`): `std.sys.bind_udp`, `std.sys.dial_udp`,
`std.sys.Net.send_to/recv_from/set_nonblocking/local_port/local_addrs/join_multicast_v4/
close_quiet`, `std.sys.Poll` (with `Poll.wait_timers` and `std.sys.TimerHeap`),
`std.sys.Clock` (`now`, `wall`, `sleep`; layers `Live`, `Fixed`, `Test`), `std.crypto.md5`.

## Platform probes (compiled, executed)

Sources: [`blood-udp/examples/probes`](https://github.com/mzet97/blood-udp). Each probe is a
native binary built with `blood build`; each prints one line per check and exits `1` when an
expectation fails. Outputs below are verbatim from the M0 run.

### Bytes, integers, hash, environment — `probe_bytes` (exit 0)

```
bytes push_u32_le=true push_u16_be=true len=6
bytes put_u32_be=true
ints narrow=true sign_extend=true widen=true swap_bytes=true
ints shift_and_arith=true
md5 abc=900150983cd24fb0d6963f7d28e17f72 ok=true
env HOME_set=true
```

`std.bytes.Bytes` writes little- and big-endian 16/32-bit values in place; `to_u8`/`to_i8` keep
the low byte and `to_i32` sign-extends a signed source; `swap_bytes`, shifts and arithmetic
shifts behave as documented; `std.crypto.md5` matches the RFC 1321 vector for `abc`;
`std.sys.Env.var` reads the environment.

### Clock — `probe_clock` (exit 0)

```
clock monotonic=true delta_ns=5073672 after_sleep_ms=5
clock wall_ns=1798582946253753124
```

`std.sys.Clock.now()` is monotonic in nanoseconds (deadline clock); `std.sys.Clock.wall()`
gives the wall-clock timestamp for sample `source_timestamp`. A 5 ms `Clock.sleep` measured
5.07 ms.

### UDP loopback — `probe_udp` (exit 0, three consecutive runs identical)

```
udp bind_ephemeral=true port_a=46099 port_b=46997
udp oversize_datagram=other:90 buffer_untouched=true emsgsize=90 oversize_consumed=true
udp recv appends_at_end=true len=true peer_addr_and_port=true data=30313233343536373839
udp empty_datagram_len=0 valid=true
```

- `bind_udp` with port `0` yields distinct ephemeral ports; `Net.local_port` reads them.
- **Truncation:** `recv_from(fd, buf, 8)` on a 10-byte datagram fails with `EMSGSIZE`
  (`IoKind.Other`, code 90) and leaves `buf` untouched — and the **datagram is consumed**
  (the following receive on a non-blocking socket fails `WouldBlock`). Consequence for the
  transport: the receive buffer is always sized to the maximum datagram (65536 bytes); a
  datagram above the configured `max_message_size` is dropped, never truncated into a sample.
- `recv_from` **appends at the end** of `into`; `DatagramInfo.len` is the datagram length and
  `DatagramInfo.addr` carries the sender address and port.
- A zero-length datagram is valid (`len == 0`), not end of stream.
- **Loopback delivery is not synchronous with `send_to`:** a blocking `recv_from` immediately
  after `send_to` on the same host failed with `EAGAIN` in one run. The transport always waits
  for readiness (`Poll`) and treats `WouldBlock` as "nothing yet".

### Non-blocking receive and readiness — `probe_nonblocking` (exit 0)

```
nonblocking recv_without_data_would_block=true
poll timeout_events=0 waited_ns=50141313 requested_ns=50000000
poll after_send events=1 readable=true token=1 recv_len=4 data=70696e67
```

`set_nonblocking(fd, true)` makes an empty receive fail `IoKind.WouldBlock`; `Poll.register_fd`
takes a borrowed descriptor (`Fd.borrow`, the linear `Fd` stays owned by the caller); `Poll.wait`
honours a 50 ms timeout (measured 50.14 ms) and reports readability with the registered token.

### Multicast and port sharing — `probe_multicast` (exit 0; reports, does not assert)

```
multicast bind_port_7400=ok
multicast second_bind_same_port=other:98
multicast join_interface_loopback=ok
multicast local_addr=127.0.0.1
multicast local_addr=10.255.255.254
multicast local_addr=192.168.1.11
multicast local_addr=172.20.0.1
... (docker bridges 172.17–172.24.0.1)
multicast join_interface_10.255.255.254=other:98
multicast join_interface_192.168.1.11=ok
multicast join_interface_172.20.0.1=ok
...
multicast received_from=127.0.0.1:43707 len=5 data=6d63617374
```

- `join_multicast_v4` is **implemented** on Linux (the `_`-prefixed parameters in the signature
  are not a stub here): joining `239.255.0.1` succeeded on `lo` and on the LAN address
  `192.168.1.11`.
- **Port sharing is not available:** a second `bind_udp` on the same port fails `EADDRINUSE`
  (code 98); `bind_udp` exposes no `SO_REUSEADDR`/`SO_REUSEPORT`. Two participants on one host
  therefore need distinct ports (the RTPS participant index `P` already gives each its own
  unicast ports; the shared multicast port can be bound by only one socket per process group).
- **Same-host multicast delivery works:** a datagram sent to `239.255.0.1:7400` was received by
  the socket that joined on the loopback interface (IP multicast loop). Cross-host multicast in
  this WSL2 mirrored mode is **not yet verified** (planned for the two-machine test in M6).

### Binary independence

`readelf -d` on every probe binary lists `libc.so.6` as the only `NEEDED` entry (no RPATH/RUNPATH).
The same holds for the release builds of `explicit_sub` and `explicit_pub` (M1:
`docs/evidence/m1-loopback.log`).

### Largest datagram across the loopback — `probe_mtu` (exit 0)

```
mtu size=1000 crosses=true
mtu size=1400 crosses=true
mtu size=1471 crosses=true
mtu size=1472 crosses=true
mtu size=1473 crosses=false
mtu size=1500 crosses=false
mtu size=2000 crosses=false
mtu size=8000 crosses=false
mtu size=65507 crosses=false
mtu largest_unfragmented_loopback=1472
```

- **A datagram above 1472 octets never arrives on `127.0.0.1` of this host, and the send
  succeeds**: `send_to` returns the full length, `Poll` never reports readability, nothing is
  buffered. `ip link` shows `lo` with MTU 65536, but WSL2 in mirrored mode also has a
  `loopback0` interface with MTU 1500, and the kernel does not fragment for that path (the
  same cut-off appears with a plain Python socket, so it is not the Blood std). The first M1
  seeded test of `blood_udp` was written with datagrams up to 1503 octets and failed for this
  reason alone; it now stays under 1473.
- Any network with MTU 1500 has the same limit, so this is the universal ceiling for an
  unfragmented RTPS message. Consequences: `max_message_size` must be respected by
  fragmentation (`DATA_FRAG`, M3) rather than left to IP; the loopback is a faithful place to
  test that behaviour.
- The socket receive buffer (`SO_RCVBUF`) is 212992 octets by default; a burst of about
  200 datagrams of 1200 octets (288 KB) overflows it and the excess is lost as well.

### Loopback ordering — kernel measurement and the seeded test of `blood_udp`

| Senders | Datagrams | Inversions (global) | Inversions per sender |
|---|---|---|---|
| one socket | 3 × 20 B … 100 × 200 B, 32 × 1400 B | 0 | 0 |
| two sockets alternating | 4 × 40 B | 1 | 0 |
| two sockets alternating | 10 × 40 B | 3 | 0 |
| two sockets alternating | 32 × 200 B | 6 | 0 |
| two sockets alternating | 32 × 1400 B | 2 | 0 |
| two sockets alternating | 32 × 50 B | 7 | 0 |

UDP keeps the order **within one sending socket** on this loopback and does **not** keep it
between two sockets. The seeded test of `blood_udp` asserts exactly that (whole, once, from
its sender, in order per sender), and `explicit_sub` checks sequence numbers per writer, never
a global order. Tests must not assert a global arrival order across writers.

### Loopback routing in mirrored mode (M2, measured with `ip route`)

```
$ ip -o -4 addr show lo
1: lo    inet 127.0.0.1/8 scope host lo
1: lo    inet 10.255.255.254/32 brd 10.255.255.254 scope global lo
$ ip -o link show loopback0
3: loopback0: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 …
$ ip route show table 127
127.0.0.1 via 169.254.73.152 dev loopback0 proto kernel src 127.0.0.1 onlink
$ ip route get 127.0.0.1
127.0.0.1 via 169.254.73.152 dev loopback0 table 127 src 127.0.0.1
$ ip route get 10.255.255.254
local 10.255.255.254 dev lo table local src 10.255.255.254
$ ip route get 192.168.1.11
local 192.168.1.11 dev lo table local src 192.168.1.11
```

- **`127.0.0.1` is not delivered on `lo` here**: it leaves through `loopback0`, a second
  loopback interface of the mirrored mode (it also explains the 1472-octet ceiling: that path
  has MTU 1500). A receiver that does not care about the arriving interface (Blood's `recv_from`,
  Python) sees no difference; a receiver that filters by interface index does.
- **CycloneDDS filters by interface index and does not enumerate `loopback0`** (no IPv4 address
  of its own). With `<NetworkInterface address="127.0.0.1"/>` it enables `lo` only, and every
  SPDP arriving through `loopback0` — the unicast reply of a peer on the same host — is dropped
  in `handle_spdp_alive` by `accept_packet_from_interface` (`FIIIR_NO_MATCH`, no log). The
  peer's next multicast announcement comes 30 s later, past the 30 s timeout of `interop_sub`:
  Rust → Rust itself failed with `TIMEOUT` until the interface was changed (ENV-20,
  `docs/evidence/m2-case-a.log`).
- **`10.255.255.254` is an address of `lo` and is delivered `local … dev lo`**, so it is the
  interface address of the CycloneDDS laboratory on this host (`<NetworkInterface
  address="10.255.255.254"/>`, `~/blooddds-lab/cyclonedds-lab.xml`). The LAN address
  `192.168.1.11` is delivered the same way but would send multicast on the LAN; it is not used.
- Consequence for BloodDDS on one host: announce and address peers by `10.255.255.254` (or the
  address of a selected interface in general), never by `127.0.0.1`, when the peer is CycloneDDS.
- `tshark -i lo` needs a capture permission this user does not have (`You do not have permission
  to capture on device "lo"`); the owner's fix is in `docs/interop.md` (ENV-21).

### The ports CycloneDDS computes (M2, from its pinned source)

`src/core/ddsi/src/ddsi_portmapping.c` of the `cyclonedds-src` 1.0.3 tree, read-only:

```c
    case DDSI_PORT_MULTI_DISC:  off = map->d0; ppidx = 0;                     break;
    case DDSI_PORT_MULTI_DATA:  off = map->d2; ppidx = 0;                     break;
    case DDSI_PORT_UNI_DISC:
      if (participant_index == DDSI_PARTICIPANT_INDEX_NONE) { *port = DDSI_TRAN_RANDOM_PORT_NUMBER; return true; }
      off = map->d1; ppidx = (uint32_t) participant_index;                    break;
    case DDSI_PORT_UNI_DATA:
      if (participant_index == DDSI_PARTICIPANT_INDEX_NONE) { *port = DDSI_TRAN_RANDOM_PORT_NUMBER; return true; }
      off = map->d3; ppidx = (uint32_t) participant_index;                    break;
  ...
  const uint64_t a = (uint64_t) map->dg * domain_id;
  const uint64_t b = map->base + (uint64_t) map->pg * ppidx + off;
```

with `ports.base 7400, dg 250, pg 2, d1 10, d2 1, d3 11` (`defconfig.c`). This is the mapping of
RTPS 2.5 Tables 9.15 and 9.16 — user unicast `d3 + pg × index`, user multicast `d2` — and the
one `blood_rtps` implements (`ports.blood`); in domain 37, index 0 listens on 16660 for
metatraffic and 16661 for user data.

- **ENV-22 — the participant index "none".** With multicast available and no index configured,
  CycloneDDS answers `DDSI_TRAN_RANDOM_PORT_NUMBER` for both unicast ports: the transport picks
  them, and no other implementation can compute where it listens. The laboratory's
  configurations with CycloneDDS set `<ParticipantIndex>0</ParticipantIndex>` and a `<Peers>`
  entry pointing at the Blood subscriber's metatraffic port (`docs/interop.md`).

### Arrival order at a burst (M2, ENV-23)

The kernel measurement under "Loopback ordering" found no inversion within one sending socket
over 3 to 100 datagrams sent with a `sleep` between measurements. A test of `blood_dds`
(`dds_tests.blood`) sends **ten datagrams back to back** from one socket — five samples of a
type and five of another, alternating — to one receiver on `127.0.0.1` and asserted the arrival
order; between two runs of the same gate it failed on that order. No measurement was kept of
the permutation seen; the fact recorded is the one the test now encodes: **the loopback of this
WSL2 in mirrored mode gives no arrival order, not within one sending socket at a burst.** The
test places each sample by its own sequence number and checks, per writer, the numbers 1..5
with the sample each number carries. Nothing in the suite asserts an arrival order any more
(ENV-18 is the slower-rate observation and stays as written).

### The normative text

The RTPS clause and table numbers of these documents were read in the OMG specification, not
from memory. `curl -sSL -A Mozilla/5.0 -o rtps25.pdf https://www.omg.org/spec/DDSI-RTPS/2.5/PDF`
fetches a 7,068,231-octet PDF (206 pages, `CreationDate Fri Jul 1 21:50:56 2022`); `pdftotext
-layout` gives the text. Two numbers written from memory before that were wrong and are
corrected in the code and the documents: `AckNack` is § 8.3.8.1 (not 8.3.8.4, which is `Gap`),
`InfoDestination` is § 8.3.8.8 (not 8.3.5.3, which is `ProtocolVersion`), and the user ports are
in Table 9.16 (there is no "Table 9.8").

The DDS clause numbers are read the same way: `https://www.omg.org/spec/DDS/1.4/PDF` is a
1,830,440-octet PDF (180 pages, `CreationDate Mon Nov 9 05:45:23 2015`), kept as
`~/blooddds-lab/spec/dds14.txt`. One number written from memory was wrong: a late reader of a
TRANSIENT_LOCAL writer was cited as "§ 2.2.3.16", which is `LIFESPAN`; `DURABILITY` is § 2.2.3.4
(offered ≥ requested, `VOLATILE < TRANSIENT_LOCAL < TRANSIENT < PERSISTENT`), `RELIABILITY`
§ 2.2.3.14, `HISTORY` § 2.2.3.18. The tables read for M3 in the RTPS text: Table 8.40
(`AckNack`), 8.44 (`Heartbeat`: the Final flag says whether the Reader is required to respond),
8.45 (`HeartbeatFrag`), 8.50 (`NackFrag`), 8.77 ("Transitions for Reliable reader behavior with
respect to a matched writer": T2 on a HEARTBEAT, T5 `after(R::heartbeatResponseDelay)`, T7
`ready`), `R::heartbeatResponseDelay` default 500 ms, `W::nackResponseDelay` 200 ms; § 8.4.14.1
"Large Data" (the fragment size is fixed per writer and ≤ 65536; a `NackFrag` only in response to
a `Heartbeat` or `HeartbeatFrag`; "it is recommended that implementations concatenate as many
fragments as possible into a single DataFrag message"); § 8.4.2.1 "The timing characteristics of
all implementations must be tunable"; § 8.7.2.2 "volatile and transient-local durability do not
affect the RTPS protocol".

### Large datagrams on the address of the laboratory (M3, ENV-27)

`probe_mtu` measured 1472 octets on `127.0.0.1` (ENV-17) and the writer was sized to it. A
second probe, `blood-udp/examples/probes/burst.blood` (commit `e06288a`), sends datagrams of
1472, 5100, 13220, 13524, 13536, 40000 and 65000 octets — alone, three back to back, and three
read 200 ms late — five times each, from one address of the host to another, and reads back what
crossed:

| Address | Route | MTU | Result |
|---|---|---|---|
| `10.255.255.254` | `ip route get` → `dev lo` | 65536 | every size crosses, 5 of 5 at each, alone and three back to back; three sent and read 200 ms late all arrive |
| `127.0.0.1` | `loopback0` | 1500 | nothing above 1472 crosses while every send succeeds |

So the 1472-octet limit is the loopback interface's, not the laboratory address's: a reader on
`10.255.255.254` receives CycloneDDS's datagrams of 13536 octets whole. During a run of case H
the kernel's UDP counters (`/proc/net/snmp`, before and after) show `InDatagrams` 327 → 505 with
`InErrors`, `RcvbufErrors` and `InCsumErrors` at 0 throughout, and `rmem_default` is 212992 —
nothing is dropped by the kernel. The writer keeps 1472 all the same: what it sends must cross a
real network too.

### CycloneDDS as the other side of large data (M3, ENV-24 … ENV-26, ENV-28)

Read in the pinned source (0.11, `cyclonedds-rust/vendor/cyclonedds/src/core/ddsi/src`) and seen
on the wire of cases G–K:

- **First HEARTBEAT of a writer** (`ddsi_receive.c`, line 1317): `if (!pwr->have_seen_heartbeat)
  { gap_end_seq = lastseq + 1; … }` — a GAP is noted for everything up to `lastSN + 1`, the way
  CycloneDDS starts a VOLATILE reader. Data sent before the first HEARTBEAT is dropped. The Blood
  writer greets a reader with an empty HEARTBEAT as it matches (ENV-24).
- **History to a new reader** (`ddsi_endpoint_match.c`, `ddsi_writer_add_connection`): for a
  reliable reader `pretend_everything_acked = false` — the writer sends its history after the
  reader's ACKNACK, not on connecting; a durable writer's depth is `durability_service.history.depth`
  (`dds_whc.c`, ENV-25).
- **Heartbeat flags and delays** (`ddsi__protocol.h`: `DDSI_HEARTBEAT_FLAG_FINAL 0x02`,
  `…_LIVELINESS 0x04`; `ddsi_hbcontrol.c` sets Final when no answer is required;
  `ddsi_receive.c`: `if (!(flags & FINAL)) wn->ack_requested = 1`; on a `HeartbeatFrag` the
  acknack is rescheduled at now + `nack_delay`, "don't rush it"; `ddsi_acknack.c` sends a NACK at
  once only if `nack_delay` passed since the last one). Dumped by CycloneDDS itself at its start
  (`<Tracing><Verbosity>config</Verbosity>`, `m3-lab.log`): `FragmentSize` 1344 B,
  `MaxMessageSize` 14720 B, `MaxSampleSize` 2147483647 B, `AckDelay` 10 ms, `NackDelay` 100 ms,
  `PreEmptiveAckDelay` 10 ms, `HeartbeatInterval` 100 ms (5 ms to 8 s), `DefragReliableMaxSamples`
  16, `MaxFragsRexmitSample` 1.
- **How it fragments** (`ddsi_transmit.c`): the synchronous path packs `max_msg_size /
  fragment_size` = 10 fragments a message; the asynchronous path one a message with a
  `HeartbeatFrag` after each non-final one; `ddsi_create_fragment_message` (line 127) emits a
  **DATA** when the fragments asked for cover the sample (`fragging = (nfrags * fragment_size <
  size)`) — so a 5000-octet sample travels whole (ENV-26). A repair sends one fragment a datagram.
- **The SEDP answer** (ENV-28): the endpoint announcements of a CycloneDDS participant to a new
  reliable reader follow that reader's ACKNACK (the rule above applied to the SEDP writers). The
  Blood reader, its SEDP readers waiting `heartbeatResponseDelay` (500 ms), matched the Rust
  writer 700 ms late in case H; the trace with `DDS_TRACE=1` showed the three samples' nine
  datagrams decoded whole and `offered=0 done=0 held=0 … matched=0` while they arrived. With the
  SEDP readers answering at once, `offered=9 done=3` and `in 9 DATA_FRAGs`.

## Language facts observed in M1 (Blood 0.0.26)

Each item below cost a failed `blood check` or a probe; the probes were scratch packages and
are not part of any repository.

- **`Result` has no `unwrap`/`unwrap_err`.** The surface is `is_ok`, `is_err`, `ok` (→
  `Option<T>`), `err`, `value() fails { NotFound }`, `error() fails { NotFound }`,
  `unwrap_or`, `map`, `map_err`, `and_then`. Inside a `try`/test, `result?` raises the error.
- **`try f()` and `try { … }` without `catch` turn exactly one error type into a
  `Result`.** `std.num.parse_u64` fails with two (`std.Malformed`, `std.Overflow`), so it is
  handled with a `catch` whose body is the wanted type:
  `try { Option.Some(parse_u64(s)?) } catch { std.Malformed { .. } | std.Overflow { .. } => Option.None }`.
- **A last `catch` arm `e => …` may only read or print `e` when a single error type reaches
  it.** With several, write one arm per type; and an error enum cannot be matched as
  `Error { .. }` — every variant must be listed with `|`. Consequence for the API: public
  functions return `Result<T, Error>` (see `docs/architecture.md`).
- **`std.sys.Process.exit(code)` returns `()`, it is not "never returns".** A match arm that
  exits must still produce the arm's type. Cleaner: a `config() -> Result<Config, str>` and
  `return 2u8` inside the arm — `return` inside a match arm is accepted.
- **`std.os.Fd` is linear and must be consumed on every exit path**, including the paths a
  `?` in the middle of a block opens. Bind, then `defer std.sys.Net.close_quiet(move fd)`
  immediately; never a failing call between obtaining an `Fd` and its `defer`. A helper that
  reports why a bind failed and still hands out an `Fd` returns `Option<std.os.Fd>` through
  `Result.ok()`; the reason comes from `try { "${bound.error()?}" } catch { std.NotFound { .. } => … }`.
- **A view into an element of a `Vec` of non-`Copy` values cannot leave the function.**
  Iterating `for sub in vec` borrows each element; any field bound from it, copied into
  another `Vec` and returned, is rejected by the lowering as `BorrowedReturn` ("function
  returns a borrowed register as owned") — also through an intermediate `let`, through a
  helper function, and when the function raises instead of returning a `Result`. Moving the
  element out with `Vec.pop()` instead fails as `LenderKilled`, and the compiler's hint gives
  the rule: "keep a copy instead (`.clone()`, `.to_owned()` on a view, `.to_vec()` on a `[T]`
  slice)". Iterating a `Vec` of `Copy` values copies and is fine. Hence `blood_dds.Incoming`
  owns its payload.
- **`std.Vec.pop` returns `T` and fails with `std.NotFound`** (it is not an `Option`).
- **`??` is for `Option`-shaped enums** (one fieldless variant, one with a field); on a
  `Result<T, E>` use `unwrap_or(fallback)`.
- **`std.sys.Poll.wait` appends to the event vector and returns its length without clearing
  it**; readiness is level-triggered (a socket stays readable while datagrams wait in it).
  `blood_udp.Reactor` clears before every wait.
- **`octetsToInlineQos` in `DATA`:** every implementation writes 16 while the literal offset
  to the inline QoS is 20; the decoder accepts both (see `blood-rtps` README).
- `--entry` is not a `blood build` flag; the entry is positional and `-o` names the output.
- The runner discards stdout/stderr of passing tests; to see values, build a probe with a
  `main` (`examples/probes/*.blood` pattern) rather than printing from a test.

## Language facts observed in M2 (Blood 0.0.26)

- **Only `Type.method` functions are called with a dot.** A free helper `fn heartbeat(mut w: W)`
  is not a method ("no method `.heartbeat` on `W`"): name it `fn W.heartbeat` or call it as
  `heartbeat(mut w)`.
- **Passing a `mut` on is written at the call site:** a function that takes `mut r` and hands
  `r` to another function that takes `mut r` writes `deliver_waiting(mut r)` — and a test helper
  that mutates its parameter declares `mut w: W` in its own signature ("cannot_mutate_immutable_
  borrow"). Method calls `r.on_data(…)` need no `mut`.
- **`let out = r` borrows, it does not move** (`view_escapes` / `live_view`). To hand a `Vec`
  field out of a struct the function takes the struct with `move` and rebuilds it:
  `fn take(move r: R) -> (Vec<S>, R) { let out = r.ready; (out, R { ready: Vec.new(), … }) }`;
  destructuring `let R { ready, n } = r` is accepted too. A function that returns its own `mut`
  parameter must take it with `move` (`fn f(move out: Vec<T>) -> Vec<T>`).
- **A field of a borrowed element is a view:** `.Some(got[0].payload)` or `.Some(got[1].payload)`
  is refused (`view_escapes`); pass the view to a helper that compares it (`is_sample(got[0].
  payload, n)` with `v: Vec<u8>`), or copy it with `.view_of().to_vec()` (`Vec<u8>` has no
  `.to_vec` of its own). A local `let items = r.ahead` that must outlive a mutation of `r` is a
  copy: `r.ahead.view_of().to_vec()`.
- **A value built from a borrowed argument cannot hold a borrowed field of it:** `Submessage.
  AckNack { reader_sn_state: missing }` with `missing` bound from the argument `a` is refused;
  write `missing.cloned()`. Parameters are read borrows unless declared `move`.
- **A `fails` helper needs `?` at every call, including the last expression:** `fn receive(…)
  fails { Error } { let m = decoded(data)? … receive(mut r, d.view_of())? }`.
- **Useful `std.Vec` surface (0.0.26):** `try_pop`/`try_remove` → `Option<T>` (no `fails`);
  `remove(i)`/`pop()` fail `std.NotFound`; `drop_front(mut v, n)`; `insert(mut v, i, move x)`;
  `append_move(mut v, move more)`; `append_copy` (T: Copy); `get_view(v, i) -> Option<view T>`;
  `slice(v, from, to)` (T: Clone); `clear`, `truncate`; `map`/`filter`/`fold`/`find_index`.
- **Local `let` bindings are mutable without `mut`;** only parameters carry `mut`/`move`.
- **`Option<T>` compares with `==`** (`assert r == reader` with `Option<Guid>`); `Vec<u8>` is
  compared here through a helper, not assumed.
- **The tool that writes files from the harness truncates a call at roughly 10 KB** (and so
  does a heredoc through `wsl.exe`): a long test file is appended in pieces.

Facts added while writing the participant (M2, continued):

- **`std.mem.take(mut place)` hands out a `Vec` (or a struct) from anywhere it can be
  changed and leaves an empty one:** `let ready = std.mem.take(mut p.endpoints[i].readers[k].
  state.ready)`; `std.mem.replace(mut v[i], other)` swaps a whole element. `for x in move v`
  needs a `v` the function owns (a `let`, a `move` parameter or a field of one) — to drain a
  borrowed `Vec`, `for x in move std.mem.take(mut v)`.
- **`move` parameters for what is stored:** a `str`, a `Vec` or a struct that ends up in an
  owned result must arrive as `move topic: str` (`moved_read_param`), and the caller writes
  `f(move topic)`.
- **A helper that takes `mut x` is called with `mut` at the call site, every time** —
  `queue_to_each(mut pendings, …)` — also when `x` is a local `let`. A `mut` call on a place
  works (`p.sedp_writers[s].on_timer()`), a `mut` call through a read parameter does not
  (`pad_to_four(mut payload)` where `payload` is a `move` parameter): return the value instead.
- **A `Message` keeps views of the payloads it holds** (`SerializedPayload.bytes`): the
  payloads are collected into a local `let held: Vec<Vec<u8>>` before the message is built and
  the message is encoded before the function returns; views taken from a *parameter's* indexed
  elements are refused (`LenderKilled`), views from a local `let`'s elements are not.
- **`try { f()? }` is the only form of `try` over a raising call inside an expression:** the
  result is a `Result` to match on (`let r: Result<T, Error> = try { f()? }`). In a `test`
  block a raising call may be followed by `?` directly, which fails the test with the error.
- **`@derive(Copy)` is refused when a field is not `Copy`** (`invalid_copy`: `SequenceNumberSet`
  is not): an `Action` is copied by rebuilding it from its parts (`action_copy`).
- **A `move` of a method call on a field is not the same as binding it first:**
  `ok_sends(move l.a.write(…))` did not see the write; `let r = l.a.write(…); ok_sends(move r)`
  does. Helpers that `take`/`write` bind the result first (`a_write(mut l, n)`, `b_take(mut l)`).
- **A `mut` argument that contains another `mut` argument of the same value is avoided:**
  `send_all(mut l.net, 1, handle_one(mut l, 1))` is rewritten with a `let` between them.
- **Two branches of an `if` must have one type:** `if n > 0 { announced } else { [from] }` is
  refused (`Vec<Locator>` against `[Locator; 1]`); a helper builds the one-element list.
- **The simulated network delivers nothing until time advances:** after `send`, call
  `advance_to(net.now_ns)` — the same instant delivers what is due now.
- **Two `.Git` dependencies are only as fresh as the lock:** a function added to `blood-rtps`
  is invisible to `blood_dds` until `blood pkg update blood_rtps` moves the pin ("no method
  `.reader_starts_from`").
- **A `linear struct` cannot leave a field behind:** `close(move p)` cannot do
  `close_quiet(move p.meta)` ("an element cannot be disassembled — move the whole element");
  the whole struct is taken apart in a `match` — `match p { DomainParticipant { meta, user,
  reactor, .. } => … }` — and each linear field is consumed once. Moving one field out of a
  `move` parameter is refused for the same reason; `std.mem.take(mut place)` is for values with
  an empty one, which an `Fd` has not.
- **A `move` runs through every helper that stores the value:** `open(move peers)` passes
  `settle(…, move peers)`, and `settle` declares `move peers` as well ("cannot move out of read
  parameter `peers`"); the same for the two `Fd`s it hands over.
- **A leading-dot variant needs an expected type:** `let wait = match x { .Some(m) => .Some(…),
  .None => … }` is refused in a `let` without a type ("has no expected type here to name its
  owner"); `let wait: Option<u64> = …` names it. A `match` that is returned needs nothing.
- **`let`-bound `match` arms on an owned `Result` are fine; a read parameter's are not:** the
  tests open a `DomainParticipant` with `match DomainParticipant.open(…) { .Ok(p) => p, .Err(m)
  => { assert m == ""; return } }`; `return` is accepted inside a test block.
- **A `match` may destructure an owned struct in a `let` for tuples:** `let (writer, datagrams)
  = match add_writer(…) { .Ok(pair) => pair, … }`.
- **Disjoint fields of one struct may be passed to one call:** `handle_packets(mut p.core, p.meta,
  p.buf, packets)` is accepted; the whole `mut p` together with a field of it is not (the `let`
  rule above).
- **`Vec<u8>` has no `push_i32_le`:** a CDR payload in a test is written with
  `blood_cdr.Writer.new(.LittleEndian)`, `write_i32`, `into_vec()`.
- **On real sockets each side hears two SPDP from the other** (the periodic announcement and the
  answer to its own), where the simulated clock made them coincide: the runtime test asserts
  what the protocol promises (one remote participant on each side), not a count of datagrams.
- **`blood test --seeds 0:64` skips the socket tests** as "not a seeded test" and runs the one
  seeded test with 64 seeds; `picked=1` there is the design, not a loss.
- **Generics, traits and capabilities combine as the typed API needs:** a `trait` method may
  declare `fails { E }`; a generic function may carry `needs { … }`; a generic `struct` may
  use its type parameter only in bounds (`struct Handle<T: Trait> { name: str }` is accepted);
  explicit type arguments are written `Handle.make<Point>()`, needed when no argument names
  the type.
- **A `match` directly on a raising call is refused:** `match blood_cdr.Reader.new(bytes) { … }`
  is `unhandled_failure`; bind `let r: Result<T, E> = try { f()? }` and match that.
- **A trait's functions take their arguments by read:** `T.encode(move value)` is a
  `convention_mismatch` — the parameter is `value: T` and the call passes `value`.
- **Moving one field of an owned struct ends the struct:** `add(…, move topic.type_name, …)`
  then `topic` again is `use_after_move`; a field kept is `.clone()`d.
- **`dbg` takes a string by move:** a field of a list element is `.clone()`d first
  (`move_from_index`); a counter compared with a literal is typed (`let rounds: u64 = 0`,
  `untyped_literal`).
- **A dot-receiver method called by its full path takes the receiver explicitly:**
  `DomainParticipant.create_publisher()` with no argument is an `argument_arity_mismatch`;
  `a.create_publisher()` is the form.
- **A test filter is the whole name:** `blood test "a typed writer …"` is an unknown target;
  `blood test "blood_dds.a typed writer …" --engine native` runs one test.
- **`blood-lint.json` at the manifest root lists `affine` declarations:** a generic `Sample<T>`
  whose parameter is not `Copy` is reported by `unmarked_copy` unless listed; structs that hold
  only `Copy` values take `@derive(Copy)` (the gate is zero findings).
- **`wait_for_match` pumps only its own participant:** with two participants on one thread
  the other never answers while the first waits — a test pumps both, or performs the handshake
  first (`a` polls once, `b` a few times) so that the answer is already waiting in the socket.

Facts added while making the two implementations meet (M2, continued):

- **`let mut` is gone:** "locals are mutable until borrowed" — `let out = …` followed by
  `out.insert(…)`; the old spelling is refused as removed syntax.
- **Lint `while_push_grow`:** a loop that pushes a fixed number of times is a `Vec.filled<T>(n,
  move value)`; the count of a filled `Vec` is a `u64`.
- **`std.text.join(Vec<str>, str) -> str`** joins a list of strings with a separator; a `Vec`
  has no `join` of its own.
- **A raising call cannot be `match`ed and cannot be `?`ed by a helper that does not raise:**
  `say()` fails with `IoError`, so a function that prints in a `match` arm declares `fails {
  std.sys.IoError }` itself and the call takes `?` — which includes the last expression.
- **A generic function over one bound carries the typed handles:** `fn await_reader<T:
  blood_dds.TypeSupport>(mut p: DomainParticipant, writer: DataWriter<T>, …)` is accepted; a
  trait's static function is `T.type_name()` inside such a helper and `TestMessage.type_name()`
  on a concrete type of the namespace.
- **An empty `[]` in a `match` arm needs a type:** `Vec.new<u8>()`, not `[]`.
- **A test filter is the bare name:** `blood test "blood_dds.a typed writer …"` is an unknown
  target for the tests of `blood_dds`; the name alone runs it.
- **A bare `fn` is public API to the linter:** `bool_param_flag` on a function with two boolean
  parameters (fixed with `priv fn` on a same-namespace helper), `unwired_export` on a public
  function that only tests reach. The gate runs `blood lint` in `examples/` too.
- **The built binaries run under `env -i`:** with only `PATH`, `HOME` and the contract's
  variables, publisher and subscriber exchange ten samples — no runtime library of the
  compiler, nothing but `libc.so.6` (AUDIT-02).
- **From this harness, `$` is expanded by Git Bash before `wsl.exe` sees it:** a loop over
  `"$m"` ran the same default mode seven times; write the commands out, or put them in a script
  under `~/blooddds-lab/`. `/tmp` of the distro does not survive between invocations.
- **A commit message with an em dash is stored as UTF-8**; the console shows mojibake for it
  only after `wsl.exe` has run in the same terminal (`git log --format=%B | od -c` to check).

## Language facts observed in M3 (Blood 0.0.26)

Each cost a failed `blood check`, a failed lowering or a run that disagreed with the reading of
the code:

- **Constructors are called with a dot:** `Vec.new<T>()`, `Vec.filled<T>(n, v)`,
  `Vec.with_capacity<T>(n)`; `Vec::new` is refused as `a path uses dots`. The toolchain's
  formatter writes the dotted form; write it that way.
- **Enum variants are dotted too:** `.Ok(m)`, `.Some(x)`, `.None` — in patterns and in
  expressions. `Option<T>.None` is the fully qualified form where a type is needed.
- **`?` applies only to a call that `fails`:** a `Result` *value* cannot be `?`ed. Pattern:
  `let parsed: Result<std.sys.Ipv4Addr, std.Malformed> = try { std.sys.Ipv4Addr.parse(text)? }`
  then `match`; or make the helper `fails { … }` and let the `?` through.
- **Interpolating a call needs braces:** `"${fn(x)}"` — `"$fn(x)"` interpolates nothing useful;
  in a `let` with a string literal the same form is the only one accepted.
- **An untyped literal is refused where a type is required:** `let repeats: u64 = 5`, not
  `let repeats = 5` (`untyped_literal`).
- **Test files share one namespace with the package:** two helpers of the same name in two test
  files are `duplicate_definition`; a package-private function is reached from a test file with
  the package prefix (`blood_dds.sedp_reader_entity`, `unbound_name` otherwise).
- **Iterating a `Vec` of structs yields views:** pushing one into another `Vec` takes
  `d.clone()`; `move` on a view is `convention_mismatch`.
- **A struct is rebuilt with every field** (`missing_struct_field` otherwise) — `take()` of
  `ReliableReader` lists all of them; a struct literal needs every field too (`Options`,
  `Config`).
- **`needs` propagate to the callers** (`service_wiring`): `eprintln` in a helper puts
  `std.sys.Stdio` on everything that calls it. Diagnostics that print from inside the runtime
  make the whole API demand `Stdio`; record into a field of the participant instead.
- **An empty array literal as an argument inside a loop body fails to lower:** `f([], …)` in a
  `for` body is `[lower] unsupported ownership: LenderKilled … give a temporary value`; bind the
  action to a name before, or unroll.
- **The entry point of a package is named with its namespace:** `blood build
  blood_udp_examples.probe_burst.main`; `pub fn main` in any namespace builds as
  `<namespace>.main`.
- **`Participant.replies(p, now)` on a free function** is refused ("no trait impl providing…"):
  a free `fn` is called as `replies(mut p, now)`; only `pub fn Participant.x` is a method.
- **Changing a core signature is first an `argument_arity_mismatch` in every test that calls
  it** — the red of a TDD cycle, not a lowering error; `ReliableReader.take()` and a `@derive(Copy)`
  struct keep a field that a method on a view cannot add.
- **Harness notes:** `gate.sh <repo> --seeds 0:64` splits the mode (`$@` unquoted) and exits 2
  — use `modes.sh <repo…>`; a foreground `sleep` of 25 s or more is refused by the harness, so
  a long run goes to the background and its log is read afterwards; `perl -0pi` edits in place
  under WSL but is not idempotent — restore from a kept copy before the second run.

## Build performance on `/mnt/d` (drvfs)

`blood check && blood lint && blood test && blood build` per package took 1.6–2.3 s on the
Windows drive mounted in WSL; acceptable, so the repositories stay in `D:\TI\git` as decided.

## Reproduce

```sh
export PATH="$HOME/.local/bin:$PATH"
export BLOOD_TOOLCHAIN_AUTO=1
mkdir -p ~/blooddds-lab/bin
cd /mnt/d/TI/git/blood-udp
for p in bytes clock udp nonblocking multicast reuse mtu; do
  blood build "blood_udp_examples.probe_$p.main" -o ~/blooddds-lab/bin/probe_$p && ~/blooddds-lab/bin/probe_$p
done
```

Run each probe under `timeout` the first time on a new platform: a blocking receive with nothing
to read never returns. The M1 gate, the two-process exchange, the independence audit and the
clean-consumer check are reproduced by `bash docs/evidence/run-m1.sh [gate|loopback|audit|publish]`
(see the script for what each one records). The M2 gate of the four packages, the CycloneDDS
laboratory, the interop matrix and its audit are reproduced by `bash docs/evidence/run-m2.sh
[gate|lab|build|audit|case-a|case-b|case-c|case-d|case-e|case-f|publish]`. The M3 gate, the
large-data matrix, CycloneDDS's configuration dump and the audit are reproduced by `bash
docs/evidence/run-m3.sh [gate|lab|build|audit|case-g|case-h|case-i|case-j|case-k|publish]`. The
burst probe is `cd /mnt/d/TI/git/blood-udp/examples && blood build
blood_udp_examples.probe_burst.main -o ~/blooddds-lab/bin/probe_burst && BLOOD_PROBE_ADDR=10.255.255.254
~/blooddds-lab/bin/probe_burst`. The normative texts are fetched as described above.
