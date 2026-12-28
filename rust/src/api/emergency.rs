//! Notfall-Betrieb fuer die Oberflaeche.

use std::{collections::HashMap, sync::Mutex, time::Duration};

use futures_util::StreamExt;
use tokio::sync::mpsc;

use crate::{
    core::emergency as core,
    frb_generated::StreamSink,
    slots::{account, slot, Slot},
};

/// Woher ein Paket kam oder worueber es geht.
#[derive(Clone, Copy, PartialEq, Eq)]
pub enum EmergencyWay {
    Own,
    Lan,
    Bluetooth,
    Lora,
    Modem,
    File,
    Code,
}

pub enum EmergencyWayState {
    Connecting,
    Ready,
    Unavailable,
}

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Urgency {
    Text,
    Alive,
    Help,
}

/// Was der Notfall-Betrieb ueber eine Nachricht weiss.
pub struct EmergencyInfo {
    pub urgency: Urgency,
    /// Der Weg, ueber den sie ohne Server kam.
    pub way: Option<EmergencyWay>,
    /// Auf dem Server noch nicht zu finden.
    pub pending: bool,
    /// Matrix-IDs derer, die den Empfang ohne Server bestaetigt haben.
    pub received_by: Vec<String>,
}

pub struct EmergencySetup {
    pub enabled: bool,
    pub always: bool,
    pub lan: bool,
    pub relay: bool,
    pub peers: Vec<String>,
    pub lora: Option<String>,
    pub modem: Option<String>,
}

pub struct EmergencyWayInfo {
    pub way: EmergencyWay,
    /// Fehlt bei Wegen ohne eigenen Zustand.
    pub state: Option<EmergencyWayState>,
    /// Gerade verbundene Geraete.
    pub devices: u32,
}

/// Wie gut ein Chat vorbereitet ist.
pub struct ReadinessInfo {
    pub room_id: String,
    /// Matrix-IDs derer, die ohne Server erreichbar waeren.
    pub ready: Vec<String>,
    pub people: u32,
}

pub struct EmergencyStatusInfo {
    pub enabled: bool,
    /// Fehlt, solange noch nicht nachgesehen wurde.
    pub online: Option<bool>,
    /// Die Wege werden gerade benutzt.
    pub running: bool,
    pub ways: Vec<EmergencyWayInfo>,
    pub own_packets: u32,
    pub foreign_packets: u32,
    /// Unter diesen Adressen ist das Geraet im WLAN erreichbar.
    pub addresses: Vec<String>,
    pub rooms: Vec<ReadinessInfo>,
}

impl From<core::Way> for EmergencyWay {
    fn from(way: core::Way) -> Self {
        match way {
            core::Way::Own => Self::Own,
            core::Way::Lan => Self::Lan,
            core::Way::Bluetooth => Self::Bluetooth,
            core::Way::Lora => Self::Lora,
            core::Way::Modem => Self::Modem,
            core::Way::File => Self::File,
            core::Way::Code => Self::Code,
        }
    }
}

impl From<core::EmergencyMark> for EmergencyInfo {
    fn from(mark: core::EmergencyMark) -> Self {
        Self {
            urgency: match mark.urgency {
                core::Urgency::Text => Urgency::Text,
                core::Urgency::Alive => Urgency::Alive,
                core::Urgency::Help => Urgency::Help,
            },
            way: mark.way.map(Into::into),
            pending: mark.pending,
            received_by: mark.received_by,
        }
    }
}

impl From<core::EmergencyStatus> for EmergencyStatusInfo {
    fn from(status: core::EmergencyStatus) -> Self {
        let net = status.net;
        let mut ways: Vec<EmergencyWayInfo> = net
            .ways
            .into_iter()
            .map(|(way, state)| EmergencyWayInfo {
                way: way.into(),
                state: Some(match state {
                    core::WayState::Connecting => EmergencyWayState::Connecting,
                    core::WayState::Ready => EmergencyWayState::Ready,
                    core::WayState::Unavailable => EmergencyWayState::Unavailable,
                }),
                devices: 0,
            })
            .collect();
        for (way, devices) in net.links {
            let way = way.into();
            match ways.iter_mut().find(|w| w.way == way) {
                Some(known) => known.devices = devices,
                None => ways.push(EmergencyWayInfo {
                    way,
                    state: None,
                    devices,
                }),
            }
        }
        let addresses = net.port.map_or_else(Vec::new, |port| {
            let shown = |ip: String| {
                if port == core::PORT {
                    ip
                } else {
                    format!("{ip}:{port}")
                }
            };
            core::addresses().into_iter().map(shown).collect()
        });
        Self {
            enabled: status.enabled,
            online: status.online,
            running: net.running,
            ways,
            own_packets: net.own,
            foreign_packets: net.foreign,
            addresses,
            rooms: status
                .rooms
                .into_iter()
                .map(|r| ReadinessInfo {
                    room_id: r.room_id,
                    ready: r.ready,
                    people: r.people,
                })
                .collect(),
        }
    }
}

fn filled(address: Option<String>) -> Option<String> {
    address
        .map(|a| a.trim().to_owned())
        .filter(|a| !a.is_empty())
}

pub async fn configure_emergency(setup: EmergencySetup) -> Result<(), String> {
    let config = core::EmergencyConfig {
        enabled: setup.enabled,
        always: setup.always,
        ways: core::Ways {
            lan: setup.lan,
            peers: setup
                .peers
                .into_iter()
                .filter_map(|p| filled(Some(p)))
                .collect(),
            lora: filled(setup.lora),
            modem: filled(setup.modem),
            relay: setup.relay,
        },
    };
    account().await?.configure_emergency(config).await;
    Ok(())
}

/// Der Zustand des Notfall-Betriebs, bei jeder Aenderung neu.
pub async fn watch_emergency(sink: StreamSink<EmergencyStatusInfo>) -> Result<(), String> {
    let Slot {
        account,
        mut shutdown,
        ..
    } = slot(None).await?;
    let mut changes = Box::pin(account.emergency_changes());
    loop {
        if sink.add(account.emergency_status().await.into()).is_err() {
            return Ok(());
        }
        // Kommen viele Pakete auf einmal, genuegt der letzte Stand.
        tokio::time::sleep(Duration::from_millis(200)).await;
        tokio::select! {
            _ = shutdown.changed() => return Ok(()),
            change = changes.next() => if change.is_none() { return Ok(()) },
        }
    }
}

/// Sendet ein Lebenszeichen oder einen Hilferuf.
pub async fn send_urgent(room_id: String, text: String, urgency: Urgency) -> Result<(), String> {
    let urgency = match urgency {
        Urgency::Text => core::Urgency::Text,
        Urgency::Alive => core::Urgency::Alive,
        Urgency::Help => core::Urgency::Help,
    };
    let account = account().await?;
    let sent = account.send_urgent(&room_id, &text, urgency).await;
    sent.map_err(|e| e.to_string())
}

/// Schreibt alles, was dieses Geraet traegt, in eine Datei, und liefert, wie
/// viele Pakete es sind.
pub async fn export_packets(path: String) -> Result<u32, String> {
    let (bytes, count) = account().await?.emergency_net().export();
    std::fs::write(path, bytes).map_err(|_| "Die Datei kann nicht gespeichert werden")?;
    Ok(count)
}

/// Liest eine solche Datei und liefert, wie viele Pakete neu waren.
pub async fn import_packets(path: String) -> Result<u32, String> {
    let net = account().await?.emergency_net();
    let size = std::fs::metadata(&path).map(|m| m.len());
    let bytes = match size {
        Ok(size) if size <= core::MAX_FILE => std::fs::read(&path).ok(),
        Ok(_) => return Err("Das ist keine Datei mit Notfall-Nachrichten".to_owned()),
        Err(_) => None,
    };
    net.import(&bytes.ok_or("Die Datei kann nicht gelesen werden")?)
        .ok_or_else(|| "Das ist keine Datei mit Notfall-Nachrichten".to_owned())
}

/// Die eigenen Pakete, die noch nicht alle haben, als Text fuer QR-Codes und
/// SMS. Das neueste zuerst.
pub async fn waiting_packets() -> Result<Vec<String>, String> {
    let waiting = account().await?.emergency_net().waiting();
    Ok(waiting.iter().map(core::Packet::to_text).collect())
}

/// Liest Pakete aus einem Text und liefert, wie viele neu waren.
pub async fn import_packet_text(text: String) -> Result<u32, String> {
    let net = account().await?.emergency_net();
    net.import_text(&text)
        .ok_or_else(|| "Darin steht keine Notfall-Nachricht".to_owned())
}

/// Die Texte aller QR-Codes in einem Bild aus Helligkeitswerten.
pub fn read_qr_codes(width: u32, height: u32, luma: Vec<u8>) -> Vec<String> {
    let (width, height) = (width as usize, height as usize);
    if width == 0 || height == 0 || width.checked_mul(height) != Some(luma.len()) {
        return Vec::new();
    }
    let mut image =
        rqrr::PreparedImage::prepare_from_greyscale(width, height, |x, y| luma[y * width + x]);
    let grids = image.detect_grids();
    grids
        .iter()
        .filter_map(|grid| grid.decode().ok().map(|(_, text)| text))
        .collect()
}

/// Verbindungen, deren Funk die Oberflaeche bedient (Bluetooth).
static LINKS: Mutex<Option<HashMap<u32, mpsc::Sender<Vec<u8>>>>> = Mutex::new(None);

/// Gleicht ueber eine bestehende Bluetooth-Verbindung ab. Der Strom liefert,
/// was zu senden ist, und endet mit der Verbindung.
pub async fn run_emergency_link(id: u32, sink: StreamSink<Vec<u8>>) -> Result<(), String> {
    let Slot {
        account,
        mut shutdown,
        ..
    } = slot(None).await?;
    let (to_net, incoming) = mpsc::channel(64);
    let (outgoing, mut from_net) = mpsc::channel(4);
    LINKS
        .lock()
        .unwrap()
        .get_or_insert_default()
        .insert(id, to_net);
    let net = account.emergency_net();
    let send = async {
        while let Some(frame) = from_net.recv().await {
            if sink.add(frame).is_err() {
                break;
            }
        }
    };
    tokio::select! {
        () = net.run_link(core::Way::Bluetooth, incoming, outgoing) => {}
        () = send => {}
        _ = shutdown.changed() => {}
    }
    close_emergency_link(id);
    Ok(())
}

/// Gibt weiter, was ueber die Verbindung ankam. Ein Aufruf, ein Rahmen.
pub async fn feed_emergency_link(id: u32, frame: Vec<u8>) {
    let link = LINKS
        .lock()
        .unwrap()
        .as_ref()
        .and_then(|links| links.get(&id).cloned());
    if let Some(link) = link {
        let _ = link.send(frame).await;
    }
}

#[flutter_rust_bridge::frb(sync)]
pub fn close_emergency_link(id: u32) {
    if let Some(links) = LINKS.lock().unwrap().as_mut() {
        links.remove(&id);
    }
}
