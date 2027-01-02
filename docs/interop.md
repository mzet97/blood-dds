# Interoperability

Commands, pinned references and results of the matrix A–F between BloodDDS and CycloneDDS
through the `cyclonedds-rust` binding. A case never appears here as passed without its log
under `docs/evidence/`. **Current state: every case ran — A (×1), B (×3), C (×3), D (×3, by the
recipient's validation), E (four pairs that must not match, and a control), F (×3). The one
thing not obtained is the independent capture of case D: it is blocked on a permission only the
owner can grant (below).**

## Pinned references

| Item | Value |
|---|---|
| Binding | `https://github.com/mzet97/cyclonedds-rust` at `e3d368df1b1f3975f2f280d0b260a7a62c77f48a` |
| `vendor/cyclonedds` submodule at that revision | `5131ff35269f66829d641973b9b2592de5ce4c04` (`0.5.1-2902-g5131ff35`) — **not** the library the examples use |
| C library actually linked | built by the crate `cyclonedds-src` 1.0.3 (`Cargo.lock`): `libddsc.so.11`, which announces itself on the wire as `pc/11.0.1/Linux/Linux` |
| Lab copy | `~/blooddds-lab/cyclonedds-rust` inside WSL, cloned from GitHub on 2026-12-29 (isolated; the owner's research checkouts under `D:\TI\git\tese\…` and `C:\Users\mathe\cyclonedds-rust` are never touched) |
| Build | `cargo build --locked -p cyclonedds-test-suite --example interop_pub --example interop_sub` |
| Runtime | `LD_LIBRARY_PATH` must point at `target/debug/build/cyclonedds-rust-sys/6fe74d110dd648ea/out/cyclonedds-build/cyclonedds/lib`; `~/blooddds-lab/env.sh` exports it as `BLOODDDS_LAB_LIB` |
| Normative text | OMG DDSI-RTPS 2.5, formal specification (`omg.org/spec/DDSI-RTPS/2.5/PDF`, 206 pages, 2022-07-01), from which every clause and table number below is taken |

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
  **The Blood subscriber checks more:** the count, the ids in order, `value == id * 10`,
  `text == "hello"`, no duplicate, the marker last, and it decodes every sample as the type.

## The CycloneDDS side of cases C–F: a fixed index and a peer

Two facts of this host shape the configuration. The SPDP multicast port cannot be shared
(ENV-14), so nothing arrives by multicast between the two implementations; and CycloneDDS, with
multicast available and no participant index configured, takes the index "none" — its unicast
ports are then chosen at random by the transport (`ddsi_portmapping.c`:
`DDSI_PARTICIPANT_INDEX_NONE` → `DDSI_TRAN_RANDOM_PORT_NUMBER`, ENV-22), so the Blood side has no
port to announce to. Every case with CycloneDDS therefore runs with
`~/blooddds-lab/cyclonedds-lab-fixed.xml`, written by `run-m2.sh lab`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<CycloneDDS xmlns="https://cdds.io/config">
  <Domain id="any">
    <General>
      <Interfaces>
        <NetworkInterface address="10.255.255.254"/>
      </Interfaces>
    </General>
    <Discovery>
      <ParticipantIndex>0</ParticipantIndex>
      <Peers>
        <Peer address="udp/10.255.255.254:16674"/>
      </Peers>
    </Discovery>
  </Domain>
</CycloneDDS>
```

With that, the ports are those of RTPS 2.5 Tables 9.15 and 9.16 for domain 37:

| Side | Participant index | Metatraffic unicast (SPDP, SEDP) | User unicast |
|---|---|---|---|
| CycloneDDS | 0 | 16660 | 16661 |
| Blood subscriber | 7 | 16674 | 16675 |
| Blood publisher | 8 | 16676 | 16677 |

`<Peers>` tells CycloneDDS where the Blood subscriber listens, so each side announces to the
other from its start. CycloneDDS learns a peer only when the peer's unicast SPDP arrives, so
the Blood participant announces every 100 ms and answers every SPDP it receives; the Blood
publisher waits for the match before writing.

## What the first attempts found

The matrix passed only after six defects were found against CycloneDDS 0.11 and fixed, each
with a test:

1. **The `ACKNACK` bitmap was inverted** (`blood-rtps`). § 8.3.8.1 (Table 8.40): "The sequence
   numbers that appear in the set indicate missing sequence numbers on the reader side." The
   reader set the bits of the numbers it *held*; Blood↔Blood was consistent with itself, but
   CycloneDDS read an empty bitmap as a confirmation and never resent the first SEDP
   announcement to a Blood reader that had lost it. The writer now sends exactly the numbers
   asked for and answers the pre-emptive `ACKNACK` (§ 8.4.2.3) with the first sample and a
   `HEARTBEAT`.
2. **The discovery payloads were not encapsulated as `PL_CDR_LE`** (§ 10.3, Table 10.1). CycloneDDS
   refuses plain `CDR_LE` before reading the parameter list.
3. **No `INFO_DST` at the start of a datagram** (§ 8.3.8.8). Without it CycloneDDS answered an
   `ACKNACK` with "not a connection"; every datagram now names the participant it goes to.
4. **The reliability kind on the wire** (§ 9.3.2.1, Table 9.18 footnote 3): BEST_EFFORT is 1 and
   RELIABLE is 2, not the 0 and 1 of the API; and CycloneDDS omits a policy from its writer
   announcement when it is the default. With our 1 read as BEST_EFFORT and its silence read the
   same way, nothing matched. A policy left out now has the default of its kind of endpoint.
5. **The encapsulation options of a sample** (XTypes 1.3 § 7.6.3.1.2): CycloneDDS writes
   `00 01 00 02` — the low two bits are the padding to the next four-octet boundary — and the
   CDR reader refused them (`blood-cdr` 0.1.1 reads the padding, refuses any other option bit).
6. **Timing**: a VOLATILE writer sends nothing to a reader that matched after its history began,
   and the CycloneDDS reader takes every 50 ms with KEEP_LAST 1. The announcement period went
   from 1 s to 100 ms, and the publisher paces its samples strictly, 50 ms apart.

One detour is recorded as such: a commit of `blood-rtps` (`6c067d2`) exchanged the offsets d2 and
d3 of the user ports, citing a "Table 9.8" the specification does not have. Table 9.16 gives
user unicast `PB + DG × domain + d3 + PG × participant` and user multicast `+ d2`, which is what
the library had and what CycloneDDS computes. The exchange was undone (`f8b2f28`) before any
tag, and the whole matrix below was run again with the clauses' mapping: same results — the
Blood side binds and announces the same port, so the exchange had changed nothing in what the
matrix exercises.

## Commands

Inside WSL, from the BloodDDS repository, with Blood 0.0.26 on `PATH` and the lab under
`~/blooddds-lab`:

```sh
bash docs/evidence/run-m2.sh lab        # writes the CycloneDDS configs; records clone, library, routes, tshark
bash docs/evidence/run-m2.sh build      # builds the Blood interop examples; readelf of what they link
bash docs/evidence/run-m2.sh case-a     # Rust -> Rust, both interface choices
bash docs/evidence/run-m2.sh case-b     # Blood -> Blood, three times
bash docs/evidence/run-m2.sh case-c     # Rust publisher -> Blood subscriber, three times
bash docs/evidence/run-m2.sh case-d     # Blood publisher -> Rust subscriber, three times, with a capture
bash docs/evidence/run-m2.sh case-e     # what must not match, and a control
bash docs/evidence/run-m2.sh case-f     # a restarted peer
bash docs/evidence/run-m2.sh gate       # check, lint and the four test modes of the four packages
bash docs/evidence/run-m2.sh audit      # no foreign interface; Blood -> Blood under env -i
bash docs/evidence/run-m2.sh publish    # a clean consumer adds the packages from GitHub
```

Each target writes `m2-<target>.log` next to the script with the command, its output and its
exit status. To run a pair by hand:

```sh
export DDS_DOMAIN_ID=37 DDS_TOPIC_NAME=lab-manual-1 DDS_PUB_COUNT=10 DDS_ADDRESS=10.255.255.254
DDS_PARTICIPANT_INDEX=7 ./blood_interop_sub &
sleep 1
DDS_PARTICIPANT_INDEX=8 ./blood_interop_pub
```

### Variables of the examples

| Variable | Read by | Meaning (default) |
|---|---|---|
| `DDS_DOMAIN_ID` | both | the domain (default 0; the laboratory uses 37) |
| `DDS_TOPIC_NAME` | both | the topic (default `interop_test`; unique per run in the laboratory) |
| `DDS_PUB_COUNT` | both | samples before the marker (default 10) |
| `DDS_ADDRESS` | both | the IPv4 address to bind and announce (default `10.255.255.254`) |
| `DDS_PARTICIPANT_INDEX` | both | the first participant index whose two ports bind (default 7, at most 200) |
| `DDS_RELIABILITY` | both | `reliable` or `best-effort` (`reliable`) |
| `DDS_PEER` | both | an extra unicast destination to announce to, as `ip:port` (none) |
| `DDS_LEASE_S` | both | the lease announced, 2..300 s (20) |
| `DDS_TRACE` | both | 1: counters, refusals and the last SEDP sample on stderr |
| `DDS_MATCH_MS` | publisher | how long to wait for a reader (15000) |
| `DDS_INTERVAL_MS` | publisher | between two samples (50) |
| `DDS_SETTLE_MS` | publisher | pumping after the marker, for the answers (500) |
| `DDS_FIRST_ID` | publisher | the id of the first sample (0) |
| `DDS_NO_MARKER` | publisher | 1: write the samples and leave without the marker (0) |
| `DDS_TYPE` | publisher | `interop` or `other`: the type the writer announces (`interop`) |
| `DDS_TIMEOUT_MS` | subscriber | give up after (30000) |
| `DDS_ALLOW_RESTART` | subscriber | 1: a second writer may finish the set once the first one's participant is gone (0) |

Exit status: publisher 0 when the samples and the marker were written after a reader matched,
1 when no reader matched in time or a write failed, 2 on bad configuration; subscriber 0 on
`OK: received all N samples`, 1 on `MISMATCH`, `TIMEOUT` or a rejected sample, 2 on bad
configuration.

## Matrix

| Case | Publisher → subscriber | Runs | Result | Evidence |
|---|---|---|---|---|
| A | Rust → Rust (control) | 1 | **PASS** — publisher exit 0, subscriber exit 0, `OK: received all 10 samples` (with `127.0.0.1` as the interface the same run is `TIMEOUT`, ENV-20) | `docs/evidence/m2-case-a.log` |
| B | Blood → Blood | ×3 | **PASS** — B1–B3: publisher exit 0 and `OK: wrote 10 samples and the marker`; subscriber exit 0 and `OK: received all 10 samples (0 restart(s))` | `docs/evidence/m2-case-b.log` |
| C | Rust → Blood | ×3 | **PASS** — C1–C3: Rust publisher exit 0; Blood subscriber exit 0 and `OK: received all 10 samples (0 restart(s))`, with `id`, `value`, `text`, order, duplicates and the marker checked | `docs/evidence/m2-case-c.log` |
| D | Blood → Rust (+ independent capture) | ×3 | **PARTIAL** — D1–D3: Blood publisher exit 0, Rust subscriber exit 0 and `OK: received all 10 samples`; the capture did not run: `tshark exit=1`, `0 packets captured` (ENV-21). "Seen on the wire" is **BLOCKED** on the owner's action | `docs/evidence/m2-case-d.log` |
| E | Blood ↔ incompatible peer | 4 + 1 | **PASS** — E1–E4 exchange no sample; the control E5 passes (details below) | `docs/evidence/m2-case-e.log` |
| F | Blood ↔ restarted peer | ×3 | **PASS** — the first publisher's lease ends, a second one under another GUID matches and finishes the set: `OK: received all 10 samples (1 restart(s))` | `docs/evidence/m2-case-f.log` |

Every run used fresh processes and a topic of its own (`lab-<epoch>-<pid>`), in domain 37, on
the loopback address `10.255.255.254`. The logs of B, C, E and F were produced twice: once
with the exchanged user ports of the detour above, once with the clauses' mapping.

### Case E — what must not match, and the control

A pair that must not match is proven so by the subscriber receiving nothing and, where the
publisher waits for a reader, by its waiting in vain. The subscriber is given six seconds and
the publisher three, so a negative pair ends in six seconds.

| Run | What differs | Publisher | Subscriber | Seen |
|---|---|---|---|---|
| E1 | Domain: subscriber 37, Rust publisher 38 | Rust, exit 0 (writes after its 500 ms sleep, into the void) | Blood, exit 1: `TIMEOUT: received 0 of 10 without the marker` | no sample |
| E2 | Topic: Rust publisher on `lab-other-topic` | Rust, exit 0 | Blood, exit 1: `TIMEOUT: received 0 of 10` | no sample |
| E3 | Type: Blood publisher announces `OtherTestMessage`, the same octets | Blood, exit 1: `TIMEOUT: no reader matched within 3000 ms` | Rust, exit 1: `TIMEOUT` | CycloneDDS read the announcement — its trace has `SEDP ST0 … reliable volatile writer … /OtherTestMessage NEW` — and did not pair with its reader of `InteropTestMessage` |
| E4 | QoS: Blood publisher BEST_EFFORT, Blood subscriber RELIABLE | Blood, exit 1: `TIMEOUT: no reader matched within 3000 ms` | Blood, exit 1: `TIMEOUT: received 0 of 10` | no match: offered BEST_EFFORT does not serve requested RELIABLE |
| E5 | Control: the same pair, both BEST_EFFORT | Blood, exit 0 | Blood, exit 0: `OK: received all 10 samples` | the variable itself is not what blocks the match |

### Case F — a restarted peer

The subscriber stays up with `DDS_ALLOW_RESTART=1`, `DDS_LEASE_S=4` and the trace on. A first
publisher (`DDS_PUB_COUNT=5`, `DDS_NO_MARKER=1`) writes ids 0–4 and leaves without a word;
after nine seconds a second publisher (`DDS_FIRST_ID=5`) writes 5–9 and the marker. The
subscriber's counters tell the story in order: one participant known while the first one lives,
then `known=0 expired=1 []` when its lease ends, then one known again for the second one, under
another GUID prefix; and the verdict: `OK: received all 10 samples (1 restart(s))`. Without
`DDS_ALLOW_RESTART` a sample from a second writer is a rejection.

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

then restarts the session (`wsl --shutdown` from Windows) so the group takes effect, and runs
`bash docs/evidence/run-m2.sh case-d` again: the script starts `tshark -i lo -f "udp and
portrange 7400-7699"` around each run and prints the RTPS frames and the DATA submessages
decoded by the dissector. Until then, case D is recorded as "exit 0 and validated by the
recipient", never as "seen on the wire".

## M3 — large data and a late TRANSIENT_LOCAL reader: cases G–K

The examples `large_pub`/`large_sub` exchange `LargeTestMessage` — an id and a sequence of
octets, 5000 or 40000 of them — written as `DATA_FRAG`s of `blood_dds.FRAGMENT_SIZE` (1344
octets) when the sample does not fit one datagram. The subscriber checks the id order, the
length, every octet (`octet i is (id + i) & 0xff`) and the marker, and ends by counting the
`DATA_FRAG` submessages it re-assembled from: the fragments sent, when nothing was repaired.

```sh
bash docs/evidence/run-m3.sh lab        # CycloneDDS's own dump of its configuration, and the facts of its source
bash docs/evidence/run-m3.sh build      # builds large_pub, large_sub, interop_pub, interop_sub; readelf
bash docs/evidence/run-m3.sh case-g     # Blood -> Blood, 5000 and 40000 octets, three times each
bash docs/evidence/run-m3.sh case-h     # Rust publisher -> Blood subscriber, the same
bash docs/evidence/run-m3.sh case-i     # Blood publisher -> Rust subscriber, the same; I3/40000 traced
bash docs/evidence/run-m3.sh case-j     # a TRANSIENT_LOCAL reader two seconds late, every pairing, twice; a VOLATILE control
bash docs/evidence/run-m3.sh case-k     # CycloneDDS as the fragmenter: its configuration, and the Blood reader's count
bash docs/evidence/run-m3.sh gate | audit | publish
```

Each target writes `m3-<target>.log` with the commands, the outputs and the exit statuses.
Besides the variables of the table above, the large-data examples read:

| Variable | Read by | Meaning (default) |
|---|---|---|
| `DDS_PAYLOAD_BYTES` | both | octets of payload a sample (5000; 1 to 1048576) |
| `DDS_DURABILITY` | both | `volatile` or `transient-local` (`volatile`): a TRANSIENT_LOCAL reader that matches a TRANSIENT_LOCAL writer after it wrote gets the history |
| `DDS_MATCH_MS` | publisher | how long to wait for a reader (15000; 0 writes at once — the way to write before a reader exists) |
| `DDS_INTERVAL_MS` | publisher | between two samples (200: a large sample is many datagrams) |
| `DDS_HOLD_MS` | publisher | how long to run after the marker (3000): the window in which a late reader gets the history |
| `DDS_START_DELAY_MS` | subscriber | how long to wait before its participant exists (0): the way to be a late reader |

### Matrix of M3

Every run used fresh processes and a topic of its own (`m3-<epoch>-<pid>`), in domain 37, on
`10.255.255.254`, at BloodDDS `36b1e6a` (blood-rtps `a015d61`, blood-udp `e06288a`).

| Case | Publisher → subscriber | Runs | Result | Evidence |
|---|---|---|---|---|
| G | Blood → Blood | ×3 each size | **PASS** — G1–G3/5000: publisher exit 0, `OK: wrote 3 samples of 5000 octets and the marker`; subscriber exit 0, `OK: received all 3 samples … in 12 DATA_FRAGs`. G1–G3/40000: `in 90 DATA_FRAGs` — 4 and 30 fragments a sample, nothing sent again | `docs/evidence/m3-case-g.log` |
| H | Rust → Blood | ×3 each size | **PASS** — H1–H3/5000: `in 0 DATA_FRAGs` (one DATA from CycloneDDS, ENV-26); H1–H3/40000: `in 9 DATA_FRAGs` — three datagrams of 10 fragments a sample, taken as they come: no NACK_FRAG, no retransmission | `docs/evidence/m3-case-h.log` |
| I | Blood → Rust | ×3 each size | **PASS** — I1–I3/5000 and I1–I3/40000: publisher exit 0, Rust subscriber exit 0, `OK: received all 3 samples of N octets and the marker`; I3/40000 traced at `finest`: 30 single-fragment DATAFRAGs a sample, an ACKNACK confirming after each HEARTBEAT (`F#2:2/0`, `F#3:2/0`), no NACKFRAG | `docs/evidence/m3-case-i.log` |
| J | TRANSIENT_LOCAL, reader two seconds late | 4 pairings ×2 + control | **PASS** — the publisher writes at once (`DDS_MATCH_MS=0`) and holds six seconds; the reader's participant appears two seconds after its process starts. J1.1–J1.4 and J2.1–J2.4: exit 0 and 0 in all eight, `OK: received all 3 samples of 5000 octets and the marker` (a Blood reader `in 12 DATA_FRAGs`); J5, a VOLATILE reader late: `TIMEOUT: received 0 of 3 without the marker`, exit 1 — the control | `docs/evidence/m3-case-j.log` |
| K | CycloneDDS as the fragmenter | 1 + 1 | **PASS** — K1: 40000 octets from CycloneDDS, `in 9 DATA_FRAGs`; its configuration as it dumps it: `FragmentSize` 1344 B, `MaxMessageSize` 14720 B, `NackDelay` 100 ms, `AckDelay` 10 ms, `HeartbeatInterval` 100 ms, `MaxFragsRexmitSample` 1. K2: Blood → Blood, 30 DATA_FRAGs a sample, 90 received | `docs/evidence/m3-case-k.log` |

### What the attempts found

Each finding was made against the pinned CycloneDDS 0.11 and is recorded as an ENV row in
`docs/conformance.md`; each changed the Blood side, never the peer.

- **A CycloneDDS reader starts a VOLATILE writer at its first HEARTBEAT** (ENV-24):
  `ddsi_receive.c` notes a GAP for everything up to `lastSN + 1` on the first HEARTBEAT of a
  writer, so data that precedes it is dropped. The Blood writer now greets a reader with an
  empty HEARTBEAT (firstSN = lastSN + 1) as it matches, on the reader's own locator; a
  TRANSIENT_LOCAL writer sends none, since its reader asks for the history (REL-07).
- **A CycloneDDS writer sends a new reliable reader its history only after that reader's
  ACKNACK** (ENV-25): `ddsi_writer_add_connection` pretends nothing acked for a reliable reader;
  its durable depth is `durability_service.history.depth`. The Blood reader of a TRANSIENT_LOCAL
  writer answers the greeting and gets the history (case J1.3).
- **The answer to a HEARTBEAT waits for the response delay — but not on the SEDP readers**
  (ENV-28). With `heartbeatResponseDelay` (500 ms) on every reader, the Blood reader of case H
  matched 700 ms late: the peer's endpoint announcements follow the SEDP readers' ACKNACK, and
  the samples written in the meantime reached a participant that had no reader state for the
  writer — nine datagrams decoded whole, none applied, `offered=3 done=0 held=3` after the
  repairs began, 90 DATA_FRAGs in the end. The SEDP readers now answer at once and the delay
  applies to the readers of user data: H1–H3/40000 take the nine datagrams as they come.
- **A HEARTBEAT_FRAG follows its datagram closely** (REL-06): answered at once, it produced a
  NACK_FRAG for fragments still on the way — CycloneDDS re-sent every one (a repair of 20
  fragments a sample at 40000 octets). It now arms the same deferred answer a HEARTBEAT does.
- **A pre-emptive ACKNACK answered with a sample already sent** cost a retransmission for
  every reader that matched before a write (G: 16 and 120 DATA_FRAGs instead of 12 and 90);
  the writer now records the newest number it sent each reader and answers only a reader that
  was sent none (REL-07).
- **CycloneDDS packs 10 fragments a datagram and sends a DATA for a sample that fits its
  fragment budget** (ENV-26): `MaxMessageSize` 14720 B over `FragmentSize` 1344 B, and
  `ddsi_create_fragment_message`'s `fragging = (nfrags * fragment_size < size)`. The Blood
  reader re-assembles any number of fragments a submessage (DDS-04); the Blood writer sends one
  fragment a datagram, within the 1472 octets every path carries.
- **The kernel carries more than 1472 octets on the laboratory's address** (ENV-27): every
  size up to 65000 crosses `10.255.255.254` (`lo`, MTU 65536), alone and back to back; the
  1472 limit is `loopback0`'s. The writer keeps the smaller ceiling: what it sends must cross a
  real network too.

## Constraints established before the first run (M1, revised in M2)

These are platform facts, each measured and recorded in `docs/environment.md`; they shape how
the matrix is run.

- **Same host, same domain: no shared multicast port.** `bind_udp` in Blood 0.0.26 sets no
  `SO_REUSEADDR`, and a second bind on a port CycloneDDS already holds fails `EADDRINUSE`
  (code 98) — the SPDP multicast port `7400 + 250·D` (16650 for `D = 37`) cannot be shared.
  For cases C–F on one host the Blood side discovers through **unicast**: it sends its SPDP
  to the CycloneDDS participant and addresses the locators the peer announces.
- **Interface address `10.255.255.254`, not `127.0.0.1`** (ENV-20): CycloneDDS drops what
  arrives through `loopback0`, and `127.0.0.1` is routed exactly there on this host.
- **A fixed participant index on the CycloneDDS side** (ENV-22), and a peer: see above.
- **Datagram ceiling of 1472 octets** on any MTU-1500 path, the loopback included; a larger
  UDP datagram is dropped silently there. (On `10.255.255.254`, delivered on `lo`, the kernel
  carries up to 65000 octets — ENV-27 — but the writer keeps the smaller ceiling.) Since M3 a
  sample that does not fit travels as `DATA_FRAG`s of 1344 octets, one a datagram; the matrix of
  M2 uses samples of a few dozen octets.
- **No arrival order at all, not even within one sending socket at a burst** (ENV-18, ENV-23);
  the subscriber checks sequence numbers per writer and the set of samples, never the
  interleaving.
- **Vendor id `VENDORID_UNKNOWN {0,0}`** and protocol version 2.3 on the wire until the OMG
  assigns a vendor id (owner action). Observed in cases C and D: CycloneDDS 0.11 accepts SPDP
  and SEDP data from vendor 0 at version 2.3 and matches with it.
- The Blood side cannot `exit` from a library and does not spawn processes; `tshark` (case D)
  is started by the test harness around the Blood programs, never by them.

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

## M4 — o ciclo de vida com chave contra o CycloneDDS (casos G', L1 e L2)

O contrato do M4 (`KeyedTestMessage`, um `@key long id` e um `long value`) põe as instâncias
pelo mesmo ciclo nos dois sentidos: as amostras 1..N vivas (valor id·10), dispose da instância 2,
uma escrita nova da 2 — renascida, uma geração mais velha —, dispose da 3 e unregister da 3, e o
marcador id −1. O que cada lado observa é o que a sua API expõe:

- **L1 — escritor Blood, leitor CycloneDDS** (`run-m4.sh case-l1`): o leitor Rust vê as amostras
  vivas e, na renascida da 2, `disposed_generation_count` = 1 — a prova de que o dispose atravessou
  o fio e virou estado de instância no par. Publisher exit 0, subscriber exit 0.
- **L2 — escritor CycloneDDS, leitor Blood** (`run-m4.sh case-l2`): o leitor Blood vê tudo: as
  mudanças de estado chegam como amostras sem valor nomeando a instância (dispose da 2, dispose da
  3, unregister da 3 — **dispose domina**: uma instância já descartada continua
  NOT_ALIVE_DISPOSED após o unregister simples, § 2.2.2.5.1.3), a renascida da 2 com
  `disposed_generation_count` 1 e o marcador. Exit 0 dos dois lados.
- **G' — Blood para Blood** (`run-m4.sh case-g`), o mesmo contrato antes do par estrangeiro.

O trace mais fino do CycloneDDS durante o L1 (`run-m4.sh trace`) registra o que o par vê na
descoberta: o conjunto de endpoints embutidos do participante Blood — `bes c3f`, os endpoints do
Writer Liveliness Protocol inclusos — e a liveliness que os dois lados anunciam (o Blood,
infinita nos endpoints de usuário e de 20 s no participante; o CycloneDDS, 10 s no participante e
100 s nos leitores embutidos). Nenhuma escrita descartada por falta de payload.

### O que o caso L revelou (e corrigiu)

1. **`PID_STATUS_INFO` de um octeto** (FIX-01, ENV-29): o StatusInfo_t da norma é um `u32` de
   quatro octetos com as flags no **último** (§ 9.6.4.9); o CycloneDDS o lê sempre big-endian
   (`ddsrt_fromBE4u`, `ddsi_plist.c`). Nosso valor de um octeto não disse nada a ele: cada dispose
   e cada unregister chegou como uma escrita comum com a flag K e sem carga de dados — "write
   without proper payload (data_smhdr_flags 0xb)" — e foi descartado. Corrigido no `blood-rtps`
   0.4.0; o trace depois da correção registra zero descartes e a geração 1 na renascida.
2. **Fração de `Duration_t`** (FIX-02): lida com truncamento, 400 ms voltava do fio como
   399 999 999 ns, e um escritor e um leitor com o **mesmo** DEADLINE se recusavam em sockets
   reais — a oferta um nanosegundo acima do pedido. Arredondamento ao nanosegundo mais próximo;
   política que vai e volta é o valor que saiu.

### Semânticas divergentes registradas (sem correção de lado nenhum)

- **Reclaim de instância**: uma instância sem writers e sem amostras na fila pode ser
  reivindicada pelo leitor Blood; o CycloneDDS mantém a linha. Consequência prática no contrato:
  a instância 3 não é escrita de novo após o unregister — uma vida nova depois do reclaim
  recomeçaria as gerações em zero, e nada de normativo se perde.
- **Amostras sem valor na API Rust de alto nível**: `take`/`take_next` do `cyclonedds-rust`
  descartam as amostras de mudança de estado (valid_data false); por isso o L1 prova o dispose
  pelas gerações da renascida, e o L2, que lê com a API Blood, vê as mudanças nomeadas.
