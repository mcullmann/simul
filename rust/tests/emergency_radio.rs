//! Funkwege gegen echte Gegenstellen: Meshtastic-Geraete oder deren Simulator
//! (`meshtasticd`) und Funkmodems wie Dire Wolf. Laeuft nur auf Wunsch:
//!
//! `FUNK_LORA=rechner:4403,rechner:4404 cargo test --test emergency_radio -- --ignored`
//! Mit `FUNK_MODEM` ebenso fuer zwei Funkmodems.

use std::time::Duration;

use rust_lib_messenger::core::emergency::{Net, Packet, Priority, Way, WayState, Ways};

async fn carries(variable: &str, way: Way, ways: fn(String) -> Ways) {
    let stations = std::env::var(variable).expect(variable);
    let (one, two) = stations.split_once(',').expect("zwei Adressen");
    let nets = [one, two].map(|address| {
        let net = Net::new(None);
        net.configure(Some(&ways(address.to_owned())));
        net
    });
    let wait = async {
        while !nets
            .iter()
            .all(|n| n.status().ways == [(way, WayState::Ready)])
        {
            tokio::time::sleep(Duration::from_millis(200)).await;
        }
    };
    tokio::time::timeout(Duration::from_secs(60), wait)
        .await
        .expect("beide Funkgeraete bereit");
    let now = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH);
    let mut arrivals = nets[1].arrivals();
    // Einmal in einem Rahmen, einmal zerlegt, mit allen Bytewerten.
    for length in [90, 500] {
        let packet = Packet {
            priority: Priority::Text,
            hops: 5,
            created: now.as_ref().unwrap().as_secs() as u32,
            tag: [length as u8; 8],
            body: (0..length).map(|n| n as u8).collect(),
        };
        let sent = std::time::Instant::now();
        nets[0].publish(packet.clone());
        let arrival = tokio::time::timeout(Duration::from_secs(240), arrivals.recv())
            .await
            .expect("Paket kommt an")
            .unwrap();
        assert_eq!((arrival.way, arrival.packet.id()), (way, packet.id()));
        println!("{length} Byte Inhalt nach {:?}", sent.elapsed());
    }
}

#[tokio::test]
#[ignore = "braucht zwei Meshtastic-Geraete"]
async fn lora() {
    carries("FUNK_LORA", Way::Lora, |address| Ways {
        lora: Some(address),
        ..Default::default()
    })
    .await;
}

#[tokio::test]
#[ignore = "braucht zwei Funkmodems"]
async fn funkmodem() {
    carries("FUNK_MODEM", Way::Modem, |address| Ways {
        modem: Some(address),
        ..Default::default()
    })
    .await;
}
