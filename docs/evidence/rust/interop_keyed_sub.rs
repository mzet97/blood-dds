//! The keyed subscriber of BloodDDS's M4 interoperability contract — the CycloneDDS side of
//! case L1. A Blood `interop_keyed_pub` writes `KeyedTestMessage` samples — an `id` key and a
//! value — disposes id 2, writes it again, disposes id 3 and unregisters it. This reader takes
//! the whole contract and checks it:
//!
//!   DDS_DOMAIN_ID       domain of both sides            (default 0; the laboratory uses 37)
//!   DDS_TOPIC_NAME      topic of both sides             (default interop_keyed)
//!   DDS_PUB_COUNT       alive samples before the marker (default 4)
//!   DDS_TIMEOUT_MS      how long to wait for the marker (default 30000)
//!
//! The alive samples 1..count with value id * 10, then id 2 once more carrying
//! `disposed_generation_count` 1 — the proof the dispose was seen — and the marker id -1. The
//! changes of instance state carry no value through the plain take, so they are checked on the
//! Blood side of the case; here `take_next` gives the info of every valid sample. Exit status:
//! 0 when the contract was seen whole, 1 otherwise, 2 on bad configuration.

use cyclonedds::*;
use std::time::{Duration, Instant};

/// `module interop { struct KeyedTestMessage { @key long id; long value; }; }`
#[derive(DdsTypeDerive, Clone, Debug)]
struct KeyedTestMessage {
    #[key]
    id: i32,
    value: i32,
}

fn number(name: &str, fallback: u64) -> Result<u64, String> {
    match std::env::var(name) {
        Ok(s) => s.parse::<u64>().map_err(|_| format!("{name} is not a number")),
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
    let topic_name = text("DDS_TOPIC_NAME", "interop_keyed");
    let count = match number("DDS_PUB_COUNT", 4) {
        Ok(c) if c >= 3 => c,
        Ok(_) => return complain("DDS_PUB_COUNT must be at least 3 for the contract"),
        Err(m) => return complain(&m),
    };
    let timeout_ms = match number("DDS_TIMEOUT_MS", 30_000) {
        Ok(t) => t,
        Err(m) => return complain(&m),
    };

    let qos = match QosBuilder::new()
        .reliability(Reliability::Reliable, 100_000_000)
        .history(History::KeepLast(16))
        .build()
    {
        Ok(q) => q,
        Err(e) => return complain(&format!("QoS refused: {e:?}")),
    };
    let participant = match DomainParticipant::new(domain) {
        Ok(p) => p,
        Err(e) => return complain(&format!("cannot create the participant: {e:?}")),
    };
    let topic = match participant.create_topic_with_qos::<KeyedTestMessage>(&topic_name, &qos) {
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
    println!(
        "interop_keyed_sub: domain {domain} topic \"{topic_name}\" type KeyedTestMessage keyed, waiting for {count} alive samples, the reborn of 2 and the marker"
    );

    let start = Instant::now();
    let mut seen: Vec<(i32, i32, u32)> = Vec::new();
    let mut marker = false;
    let mut rejections: Vec<String> = Vec::new();
    while !marker && start.elapsed() < Duration::from_millis(timeout_ms) {
        // One sample at a time, with its info: the disposed generation of the reborn is the
        // proof a foreign reader holds that it saw the dispose. A sample that only tells of a
        // change of instance state is consumed here and answers None.
        match reader.take_next() {
            Ok(Some(sample)) => {
                let m = sample.data;
                let dgc = sample.info.disposed_generation_count;
                if m.id == -1 {
                    marker = true;
                    continue;
                }
                println!(
                    "interop_keyed_sub: id={} value={} dgc={dgc}",
                    m.id, m.value
                );
                if m.value != m.id * 10 {
                    rejections.push(format!("id {} carries value {}", m.id, m.value));
                }
                seen.push((m.id, m.value, dgc));
            },
            Ok(None) => std::thread::sleep(Duration::from_millis(20)),
            Err(e) => {
                rejections.push(format!("cannot take: {e:?}"));
                break;
            },
        }
    }

    if !marker {
        rejections.push("the marker never came".to_string());
    }
    if seen.len() != (count + 1) as usize {
        rejections.push(format!(
            "saw {} alive samples, {count} + the reborn expected",
            seen.len()
        ));
    } else {
        for (i, (id, value, dgc)) in seen.iter().enumerate() {
            let expected = if i < count as usize { i as i32 + 1 } else { 2 };
            let want_dgc = if i < count as usize { 0 } else { 1 };
            if *id != expected || *value != expected * 10 || *dgc != want_dgc {
                rejections.push(format!(
                    "alive #{}: id {id} value {value} dgc {dgc}, id {expected} value {} dgc {want_dgc} expected",
                    i + 1,
                    expected * 10
                ));
            }
        }
    }
    if rejections.is_empty() {
        println!("OK: {} alive samples, the reborn of id 2 a generation older and the marker", seen.len());
        0
    } else {
        for r in &rejections {
            eprintln!("interop_keyed_sub: {r}");
        }
        1
    }
}

fn complain(message: &str) -> i32 {
    eprintln!("interop_keyed_sub: {message}");
    if message.starts_with("DDS_") {
        2
    } else {
        1
    }
}
