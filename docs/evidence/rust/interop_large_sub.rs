//! Large data into CycloneDDS — the subscriber side of cases H, I and J of BloodDDS's M3 matrix.
//!
//! Reads `LargeTestMessage` — an id and a sequence of octets — from a writer of the same type,
//! Blood or CycloneDDS, checks every sample against the contract and ends with the marker. The
//! same environment as the Blood `large_sub` example:
//!
//!   DDS_DOMAIN_ID       domain of both sides                    (default 0; the laboratory uses 37)
//!   DDS_TOPIC_NAME      topic of both sides                     (default interop_large)
//!   DDS_PUB_COUNT       samples expected before the marker      (default 3)
//!   DDS_PAYLOAD_BYTES   octets every sample must carry          (default 5000, 1 to 1048576)
//!   DDS_RELIABILITY     reliable or best-effort                 (default reliable)
//!   DDS_DURABILITY      volatile or transient-local             (default volatile): a
//!                       TRANSIENT_LOCAL reader that matches a TRANSIENT_LOCAL writer after it
//!                       wrote gets the history
//!   DDS_START_DELAY_MS  how long to wait before the participant is created (default 0): the way
//!                       to be a late reader
//!   DDS_TIMEOUT_MS      how long to wait for the marker          (default 30000)
//!
//! Exit status: 0 when every sample arrived whole and in order and the marker followed, 1 on a
//! timeout or a sample that does not match, 2 on bad configuration.

use cyclonedds::*;
use std::time::{Duration, Instant};

/// The type on the wire: the derive names it `LargeTestMessage` and decodes the XCDR payload
/// an `i32`, a `u32` length and that many octets.
#[derive(DdsTypeDerive, Clone, Debug)]
struct LargeTestMessage {
    id: i32,
    data: Vec<u8>,
}

const MAX_BYTES: usize = 1_048_576;

/// Octet `i` of the payload of sample `id`: `(id + i) & 0xff`.
fn expected_octet(id: i32, i: usize) -> u8 {
    ((id as usize + i) & 0xff) as u8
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

/// What the reader made of the samples so far.
struct Progress {
    ids: Vec<i32>,
    duplicates: usize,
    rejections: Vec<String>,
    marker: bool,
}

/// Checks one sample: the id in order, the payload of the expected length and content. The
/// marker ends the run.
fn take_sample(s: &mut Progress, sample: LargeTestMessage, bytes: usize) {
    if sample.id == -1 {
        s.marker = true;
        if !sample.data.is_empty() {
            s.rejections.push(format!("the marker carries {} octets", sample.data.len()));
        }
        return;
    }
    let expected = s.ids.len() as i32;
    if sample.id == expected {
        s.ids.push(sample.id);
    } else if sample.id < expected {
        s.duplicates += 1;
    } else {
        s.rejections.push(format!("id {} after id {}", sample.id, expected - 1));
        s.ids.push(sample.id);
    }
    if sample.data.len() != bytes {
        s.rejections.push(format!(
            "id {} carries {} octets, {bytes} expected",
            sample.id,
            sample.data.len()
        ));
    } else {
        let wrong = sample
            .data
            .iter()
            .enumerate()
            .filter(|(i, b)| **b != expected_octet(sample.id, *i))
            .count();
        if wrong != 0 {
            s.rejections.push(format!("id {} has {wrong} octets out of place", sample.id));
        }
    }
    println!("#{} id={} bytes={}", s.ids.len(), sample.id, sample.data.len());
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
    let delay_ms = match number("DDS_START_DELAY_MS", 0) {
        Ok(d) => d,
        Err(m) => return complain(&m),
    };
    let timeout_ms = match number("DDS_TIMEOUT_MS", 30_000) {
        Ok(t) => t,
        Err(m) => return complain(&m),
    };

    // Being late: the writer is given time to write before this participant exists.
    std::thread::sleep(Duration::from_millis(delay_ms));

    // RELIABLE (or BEST_EFFORT), KEEP_LAST 16, TRANSIENT_LOCAL when asked: the reader's history
    // has room for the samples and the marker — and, as in CycloneDDS the depth of a
    // TRANSIENT_LOCAL history is the DurabilityService's, so does the durable one.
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
    let subscriber = match participant.create_subscriber() {
        Ok(s) => s,
        Err(e) => return complain(&format!("cannot create the subscriber: {e:?}")),
    };
    let reader = match subscriber.create_reader_with_qos(&topic, &qos) {
        Ok(r) => r,
        Err(e) => return complain(&format!("cannot create the reader: {e:?}")),
    };

    let durability = if transient_local { "TRANSIENT_LOCAL" } else { "VOLATILE" };
    let reliability = if reliable { "RELIABLE" } else { "BEST_EFFORT" };
    println!(
        "interop_large_sub: domain {domain} topic \"{topic_name}\" type LargeTestMessage waiting for {count} samples of {bytes} octets and the marker, {reliability} {durability} KEEP_LAST 16"
    );

    let start = Instant::now();
    let mut s = Progress { ids: Vec::new(), duplicates: 0, rejections: Vec::new(), marker: false };
    while !s.marker && start.elapsed() < Duration::from_millis(timeout_ms) {
        match reader.take() {
            Ok(samples) => for sample in samples {
                take_sample(&mut s, sample, bytes);
            },
            Err(e) => {
                s.rejections.push(format!("cannot take: {e:?}"));
                break;
            },
        }
        if !s.marker {
            std::thread::sleep(Duration::from_millis(20));
        }
    }

    let complete = s.marker && s.ids.len() == count as usize && s.duplicates == 0 && s.rejections.is_empty();
    if complete {
        println!("OK: received all {count} samples of {bytes} octets and the marker");
        0
    } else {
        if s.marker {
            eprintln!(
                "interop_large_sub: MISMATCH: expected {count}, got {}, {} duplicate(s), {} rejection(s)",
                s.ids.len(),
                s.duplicates,
                s.rejections.len()
            );
        } else {
            eprintln!("interop_large_sub: TIMEOUT: received {} of {count} without the marker", s.ids.len());
        }
        for r in &s.rejections {
            eprintln!("interop_large_sub: {r}");
        }
        1
    }
}

/// Prints the failure on stderr; `2` for a bad configuration, `1` for a runtime failure.
fn complain(message: &str) -> i32 {
    eprintln!("interop_large_sub: {message}");
    if message.starts_with("DDS_") {
        2
    } else {
        1
    }
}
