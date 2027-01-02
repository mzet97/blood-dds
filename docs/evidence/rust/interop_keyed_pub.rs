//! The keyed publisher of BloodDDS's M4 interoperability contract — the CycloneDDS side of
//! case L2, the writer. It puts the same instances through the same lifecycle the Blood
//! `interop_keyed_pub` does, and a Blood `interop_keyed_sub` — or a CycloneDDS reader, or this
//! very program against itself — checks what arrives:
//!
//!   DDS_DOMAIN_ID       domain of both sides            (default 0; the laboratory uses 37)
//!   DDS_TOPIC_NAME      topic of both sides             (default interop_keyed)
//!   DDS_PUB_COUNT       alive samples before the marker (default 4)
//!   DDS_INTERVAL_MS     between two operations          (default 50)
//!   DDS_SETTLE_MS       pumping after the marker        (default 500)
//!
//! The contract, by id: the samples 1..count alive (value id * 10), dispose id 2, write id 2
//! again (reborn), dispose id 3, unregister id 3 — an instance already disposed, so the
//! unregister is the plain kind and the reader keeps it NOT_ALIVE_DISPOSED (§ 2.2.2.5.1.3) —
//! and the marker id -1 alive. Exit status: 0 when the contract was written after a reader
//! matched, 1 when no reader matched or an operation failed, 2 on bad configuration.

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
    let interval = Duration::from_millis(match number("DDS_INTERVAL_MS", 50) {
        Ok(m) => m,
        Err(m) => return complain(&m),
    });
    let settle = Duration::from_millis(match number("DDS_SETTLE_MS", 500) {
        Ok(m) => m,
        Err(m) => return complain(&m),
    });
    let match_ms = match number("DDS_MATCH_MS", 15_000) {
        Ok(m) => m,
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
    let publisher = match participant.create_publisher() {
        Ok(s) => s,
        Err(e) => return complain(&format!("cannot create the publisher: {e:?}")),
    };
    let writer = match publisher.create_writer_with_qos(&topic, &qos) {
        Ok(r) => r,
        Err(e) => return complain(&format!("cannot create the writer: {e:?}")),
    };
    println!(
        "interop_keyed_pub: domain {domain} topic \"{topic_name}\" type KeyedTestMessage keyed"
    );

    // A reader of the topic must be there before the contract starts, as § 7.1 asks.
    let start = Instant::now();
    let mut matched = false;
    while start.elapsed() < Duration::from_millis(match_ms) {
        if writer.matched_subscriptions().map(|m| !m.is_empty()).unwrap_or(false) {
            matched = true;
            break;
        }
        std::thread::sleep(Duration::from_millis(50));
    }
    if !matched {
        eprintln!("interop_keyed_pub: TIMEOUT: no reader matched within {match_ms} ms");
        return 1;
    }
    println!("interop_keyed_pub: matched a reader");

    let mut failed = false;
    // One operation of the contract: written, or the failure named and remembered.
    macro_rules! op {
        ($what:expr, $step:expr) => {
            if failed {
                return 1;
            }
            match $step {
                Ok(()) => println!("interop_keyed_pub: {}", $what),
                Err(e) => {
                    eprintln!("interop_keyed_pub: {} failed: {e:?}", $what);
                    failed = true;
                },
            }
        };
    }
    let two = KeyedTestMessage { id: 2, value: 0 };
    let three = KeyedTestMessage { id: 3, value: 0 };
    for i in 1..=count as i32 {
        let sample = KeyedTestMessage { id: i, value: i * 10 };
        op!(format!("#{i} id={i} value={} alive", i * 10), writer.write(&sample));
        std::thread::sleep(interval);
    }
    op!("disposed id=2", writer.dispose(&two));
    std::thread::sleep(interval);
    let reborn = KeyedTestMessage { id: 2, value: 20 };
    op!("#reborn id=2 value=20 alive", writer.write(&reborn));
    std::thread::sleep(interval);
    op!("disposed id=3", writer.dispose(&three));
    std::thread::sleep(interval);
    op!("unregistered id=3", writer.unregister_instance(&three));
    std::thread::sleep(interval);
    let marker = KeyedTestMessage { id: -1, value: -10 };
    op!("#marker id=-1", writer.write(&marker));
    std::thread::sleep(settle);
    if failed {
        1
    } else {
        println!("OK: wrote the keyed contract");
        0
    }
}

fn complain(message: &str) -> i32 {
    eprintln!("interop_keyed_pub: {message}");
    if message.starts_with("DDS_") {
        2
    } else {
        1
    }
}
