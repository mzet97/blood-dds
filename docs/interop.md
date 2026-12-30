# Interoperability

Commands, pinned references and results of the matrix A–F between BloodDDS and CycloneDDS
through the `cyclonedds-rust` binding. This page is filled as each case is executed; a case
never appears here as passed without its log under `docs/evidence/`. **Current state: A passed
(the control), B–F not run yet; the independent capture of case D is blocked on a permission
only the owner can grant (below).**

## Pinned references

| Item | Value |
|---|---|
| Binding | `https://github.com/mzet97/cyclonedds-rust` at `e3d368df1b1f3975f2f280d0b260a7a62c77f48a` |
| `vendor/cyclonedds` submodule at that revision | `5131ff35269f66829d641973b9b2592de5ce4c04` (`0.5.1-2902-g5131ff35`) — **not** the library the examples use |
| C library actually linked | built by the crate `cyclonedds-src` 1.0.3 (`Cargo.lock`): `libddsc.so.11`, which announces itself on the wire as `pc/11.0.1/Linux/Linux` |
| Lab copy | `~/blooddds-lab/cyclonedds-rust` inside WSL, cloned from GitHub on 2026-12-29 (isolated; the owner's research checkouts under `D:\TI\git\tese\…` and `C:\Users\mathe\cyclonedds-rust` are never touched) |
| Build | `cargo build --locked -p cyclonedds-test-suite --example interop_pub --example interop_sub` |
| Runtime | `LD_LIBRARY_PATH` must point at `target/debug/build/cyclonedds-rust-sys/6fe74d110dd648ea/out/cyclonedds-build/cyclonedds/lib`; `~/blooddds-lab/env.sh` exports it as `BLOODDDS_LAB_LIB` |

The deviation to the local commit `81144c48` foreseen in M1 was not needed: the pinned commit
was fetched.

## Contract (§7.1 of the master prompt)

- DDS type name `InteropTestMessage` (Rust struct `TestMessage`), no key. Fields in order:
  `id: i32`, `value: i32`, `text: bounded string<64>` (`adr_bst(8, 64)`), sent as a CDR string
  with length and NUL — never as a 64-byte array; at most 63 bytes of text.
- Environment: `DDS_DOMAIN_ID` (lab default 37), `DDS_TOPIC_NAME` (unique per run),
  `DDS_PUB_COUNT` (default 10). Same values in both processes.
- Data: for `i` in `0..N`: `id = i`, `value = i * 10`, `text = "hello"`. Then the end marker
  `id = -1`, `value = -1`, `text = "done"` (not counted in `N`).
- Order: subscriber first, publisher second. The Rust publisher sleeps 500 ms before sending;
  the Rust subscriber times out after 30 s. The Blood side waits for the match with a deadline.
- The Rust subscriber counts samples until `id == -1`; it does not check `value` or `text`.

## Commands

```sh
# inside WSL, from the BloodDDS repository
bash docs/evidence/run-m2.sh lab        # writes the CycloneDDS configs; records clone, library, routes, tshark
bash docs/evidence/run-m2.sh case-a     # Rust -> Rust with both interface choices
```

Both Rust programs read `DDS_DOMAIN_ID`, `DDS_TOPIC_NAME`, `DDS_PUB_COUNT` and `CYCLONEDDS_URI`.
The working configuration, `~/blooddds-lab/cyclonedds-lab.xml`, selects the interface by the
address `10.255.255.254`, which belongs to `lo` on this host:

```xml
<CycloneDDS xmlns="https://cdds.io/config">
  <Domain id="any">
    <General>
      <Interfaces>
        <NetworkInterface address="10.255.255.254"/>
      </Interfaces>
    </General>
  </Domain>
</CycloneDDS>
```

## Matrix

| Case | Publisher → subscriber | Runs | Result | Evidence |
|---|---|---|---|---|
| A | Rust → Rust (control) | 1 | **PASS** — publisher exit 0, subscriber exit 0, `OK: received all 10 samples` | `docs/evidence/m2-case-a.log` |
| B | Blood → Blood | ×3 | NOT RUN | — |
| C | Rust → Blood | ×3 | NOT RUN | — |
| D | Blood → Rust (+ independent capture) | ×3 | NOT RUN — the capture is **BLOCKED** (below) | — |
| E | Blood ↔ incompatible peer (domain, topic, type, QoS) | — | NOT RUN | — |
| F | Blood ↔ restarted peer | — | NOT RUN | — |

Discovery mode observed so far (CycloneDDS alone): SPDP multicast on `lo`, participant index
defaulting to `none` (ephemeral unicast ports), and a unicast SPDP sent back to the sender of
every accepted announcement. BloodDDS cannot share port 16650 with it (ENV-14), so in cases
C–F the Blood side announces itself by unicast to the port and locators the peer publishes;
that this is accepted is verified in case C, not assumed.

### Why `127.0.0.1` does not work as the CycloneDDS interface here (case A0)

With `<NetworkInterface address="127.0.0.1"/>` the subscriber prints `TIMEOUT` (exit 1) while the
publisher exits 0 — reproduced in `m2-case-a.log`. The cause is a platform fact
(`docs/environment.md`, "Loopback routing in mirrored mode"): the kernel routes `127.0.0.1`
through `loopback0` (interface index 3), and CycloneDDS silently drops every SPDP that arrives
through an interface it did not enable (`handle_spdp_alive` → `accept_packet_from_interface` →
`FIIIR_NO_MATCH`, `ddsi_discovery_spdp.c`). The subscriber's unicast reply therefore never
creates a proxy participant in the publisher, and its next multicast announcement comes 30 s
later, past the subscriber's timeout. Packets addressed to `10.255.255.254` are delivered on
`lo`, which CycloneDDS accepts; with that interface the same run passes.

### Case D capture — BLOCKED (owner action)

```text
$ tshark -i lo -c 1 -a duration:2
tshark: You do not have permission to capture on device "lo".
(socket: Operation not permitted)
```

User `zet` is not in the `wireshark` group and `sudo` is not available to the agent. To
unblock, the owner runs once inside WSL, answering "Yes" to the question:

```sh
sudo usermod -aG wireshark zet && sudo dpkg-reconfigure wireshark-common
```

then restarts the session (`wsl --shutdown` from Windows) so the group takes effect. Until
then, case D is recorded as "exit 0 and validated by the recipient" only, never as "seen on the
wire".

## Constraints established before the first run (M1, revised in M2)

These are platform facts, each measured and recorded in `docs/environment.md`; they shape how
the matrix is run.

- **Same host, same domain: no shared multicast port.** `bind_udp` in Blood 0.0.26 sets no
  `SO_REUSEADDR`, and a second bind on a port CycloneDDS already holds fails `EADDRINUSE`
  (code 98) — the SPDP multicast port `7410 + 250·D` (16650 for `D = 37`) cannot be shared.
  For cases C and D on one host the Blood side discovers through **unicast**: it sends its SPDP
  to the CycloneDDS participant and addresses the locators the peer announces.
- **Interface address `10.255.255.254`, not `127.0.0.1`** (ENV-20): CycloneDDS drops what
  arrives through `loopback0`, and `127.0.0.1` is routed exactly there on this host.
- **Datagram ceiling of 1472 octets** on any MTU-1500 path, the loopback included; a larger
  UDP datagram is dropped silently. The matrix uses samples of a few dozen octets; anything
  larger needs RTPS fragmentation (M3).
- **No global arrival order** between two sockets; the subscriber checks sequence numbers per
  writer and the set of samples, never the interleaving.
- **Vendor id `VENDORID_UNKNOWN {0,0}`** and protocol version 2.3 on the wire until the OMG
  assigns a vendor id (owner action). Whether CycloneDDS accepts vendor 0 in SPDP/SEDP data is
  itself an observation of case D; if it refuses, the case is recorded as BLOCKED on that
  condition, not worked around.
- The Blood side cannot `exit` from a library and does not spawn processes; `tshark` (case D)
  is started by the test harness around the Blood programs, never by them.
