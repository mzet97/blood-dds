//! Large data from CycloneDDS — the publisher side of cases H, I and J of BloodDDS's M3 matrix.
//!
//! Writes `count` samples of `LargeTestMessage` — an id and a sequence of `len` octets, octet `i`
//! being `(id + i) & 0xff` — and then the marker: id -1 with no payload. The same environment as
//! the Blood `large_pub` example, so that every pair of the two runs the same contract:
//!
//!   DDS_DOMAIN_ID      domain of both sides               (default 0; the laboratory uses 37)
//!   DDS_TOPIC_NAME     topic of both sides                (default interop_large)
//!   DDS_PUB_COUNT      samples before the marker          (default 3)
//!   DDS_PAYLOAD_BYTES  octets of payload per sample       (default 5000, 1 to 1048576)
//!   DDS_RELIABILITY    reliable or best-effort            (default reliable)
//!   DDS_DURABILITY     volatile or transient-local        (default volatile): with TRANSIENT_LOCAL a
//!                      reader that matches after the writes gets the history
//!   DDS_MATCH_MS       how long to wait for a reader      (default 15000; 0: do not wait — the
//!                      samples are written at once, and the history of a TRANSIENT_LOCAL writer
//!                      is what a reader that comes later gets)
//!   DDS_INTERVAL_MS    between two samples                (default 200)
//!   DDS_HOLD_MS        how long to keep running after the marker (default 3000)
//!
//! Exit status: 0 when the samples and the marker were written — after a reader matched, unless
//! DDS_MATCH_MS is 0 —, 1 when no reader matched in time or a write failed, 2 on bad configuration.

use cyclonedds::*;
use std::time::{Duration, Instant};

/// The type on the wire: the derive names it `LargeTestMessage` and encodes it as XCDR —
/// an `i32`, then a sequence of octets: `u32` length and the octets.
#[derive(DdsTypeDerive, Clone, Debug)]
struct LargeTestMessage {
    id: i32,
    data: Vec<u8>,
}

const MAX_BYTES: usize = 1_048_576;

/// Octet `i` of the payload of sample `id`: `(id + i) & 0xff`.
fn payload(id: i32, len: usize) -> Vec<u8> {
    (0..len).map(|i| ((id as usize + i) & 0xff) as u8).collect()
}

fn number(name: &str, fallback: u64) -> Result<u64, String> {
    match std::env::var(name) {
        Ok(s) => s
            .parse::<u64>()
            .map_err(|_| format!("{name} is not a number")),
        Err(_) => Ok(fallback),
    }
}

fn text(name: &str, fallback: &str) -> String {
    std::env::var(name).unwrap_or_else(|_| fallback.to_string())
}

fn main() {
    std::process::exit(run());
}

fn run() -> i32 {
    let domain: u32 = match number("DDS_DOMAIN_ID", 0) {
        Ok(d) if d <= 232 => d as u32,
        Ok(_) => return complain("DDS_DOMAIN_ID must be at most 232"),
        Err(m) => return complain(&m),
    };
    let topic_name = text("DDS_TOPIC_NAME", "interop_large");
    let count = match number("DDS_PUB_COUNT", 3) {
        Ok(c) => c,
        Err(m) => return complain(&m),
    };
    let bytes = match number("DDS_PAYLOAD_BYTES", 5000) {
        Ok(b) if b >= 1 && b <= MAX_BYTES as u64 => b as usize,
        Ok(_) => return complain("DDS_PAYLOAD_BYTES must be between 1 and 1048576"),
        Err(m) => return complain(&m),
    };
    let reliable = match text("DDS_RELIABILITY", "reliable").as_str() {
        "reliable" => true,
        "best-effort" => false,
        other => return complain(&format!("DDS_RELIABILITY must be reliable or best-effort, not {other}")),
    };
    let transient_local = match text("DDS_DURABILITY", "volatile").as_str() {
        "volatile" => false,
        "transient-local" => true,
        other => return complain(&format!("DDS_DURABILITY must be volatile or transient-local, not {other}")),
    };
    let match_ms = match number("DDS_MATCH_MS", 15_000) {
        Ok(m) => m,
        Err(m) => return complain(&m),
    };
    let interval_ms = match number("DDS_INTERVAL_MS", 200) {
        Ok(m) => m,
        Err(m) => return complain(&m),
    };
    let hold_ms = match number("DDS_HOLD_MS", 3000) {
        Ok(m) => m,
        Err(m) => return complain(&m),
    };

    // RELIABLE (or BEST_EFFORT), KEEP_LAST 16, TRANSIENT_LOCAL when asked — the QoS of the Blood
    // side. The history keeps the samples and the marker for a reader that arrives late. In
    // CycloneDDS the depth of a TRANSIENT_LOCAL writer's durable history is the one of the
    // DurabilityService, 1 by default: without the last line a reader that joined late would
    // find the marker alone.
    let mut builder = QosBuilder::new().history(History::KeepLast(16));
    builder = if reliable {
        builder.reliability(Reliability::Reliable, 100_000_000)
    } else {
        builder.reliability(Reliability::BestEffort, 0)
    };
    if transient_local {
        builder = builder
            .durability(Durability::TransientLocal)
            .durability_service(History::KeepLast(16), -1, -1, -1);
    }
    let qos = match builder.build() {
        Ok(q) => q,
        Err(e) => return complain(&format!("QoS refused: {e:?}")),
    };

    let participant = match DomainParticipant::new(domain) {
        Ok(p) => p,
        Err(e) => return complain(&format!("cannot create the participant: {e:?}")),
    };
    let topic = match participant.create_topic_with_qos::<LargeTestMessage>(&topic_name, &qos) {
        Ok(t) => t,
        Err(e) => return complain(&format!("cannot create the topic: {e:?}")),
    };
    let publisher = match participant.create_publisher() {
        Ok(p) => p,
        Err(e) => return complain(&format!("cannot create the publisher: {e:?}")),
    };
    let writer = match publisher.create_writer_with_qos(&topic, &qos) {
        Ok(w) => w,
        Err(e) => return complain(&format!("cannot create the writer: {e:?}")),
    };

    let durability = if transient_local { "TRANSIENT_LOCAL" } else { "VOLATILE" };
    let reliability = if reliable { "RELIABLE" } else { "BEST_EFFORT" };
    println!(
        "interop_large_pub: domain {domain} topic \"{topic_name}\" type LargeTestMessage {count} samples of {bytes} octets, {reliability} {durability} KEEP_LAST 16"
    );

    // A reader of the same type and a compatible QoS, in `match_ms` — unless the wait is
    // waived, and then the samples go out at once.
    if match_ms > 0 {
        let start = Instant::now();
        loop {
            match writer.matched_subscriptions() {
                Ok(readers) if !readers.is_empty() => break,
                Ok(_) => (),
                Err(e) => return complain(&format!("cannot read the matched readers: {e:?}")),
            }
            if start.elapsed() > Duration::from_millis(match_ms) {
                return complain(&format!("TIMEOUT: no reader matched within {match_ms} ms"));
            }
            std::thread::sleep(Duration::from_millis(20));
        }
        println!("interop_large_pub: matched a reader");
    } else {
        println!("interop_large_pub: DDS_MATCH_MS is 0 — writing without waiting for a reader");
    }

    for i in 0..count {
        let id = i as i32;
        let sample = LargeTestMessage { id, data: payload(id, bytes) };
        if let Err(e) = writer.write(&sample) {
            return complain(&format!("cannot write: {e:?}"));
        }
        println!("#{} id={id} bytes={bytes}", i + 1);
        std::thread::sleep(Duration::from_millis(interval_ms));
    }
    let marker = LargeTestMessage { id: -1, data: Vec::new() };
    if let Err(e) = writer.write(&marker) {
        return complain(&format!("cannot write the marker: {e:?}"));
    }
    println!("interop_large_pub: wrote the marker; holding for {hold_ms} ms");
    // The answers go out meanwhile, and a reader that joins late and finds a TRANSIENT_LOCAL
    // writer is served the history in this window.
    std::thread::sleep(Duration::from_millis(hold_ms));
    println!("OK: wrote {count} samples of {bytes} octets and the marker");
    0
}

/// Prints the failure on stderr; `2` for a bad configuration, `1` for a runtime failure.
fn complain(message: &str) -> i32 {
    eprintln!("interop_large_pub: {message}");
    if message.starts_with("DDS_") {
        2
    } else {
        1
    }
}
