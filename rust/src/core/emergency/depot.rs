//! Was dieses Geraet bei sich traegt: eigene Pakete und, wenn erlaubt, fremde,
//! die es nicht lesen kann.

use std::{
    collections::HashMap,
    path::{Path, PathBuf},
};

use super::packet::{now_s, Packet, PacketId, Priority, MAX_PACKET};

/// Rund ein Megabyte, wenn alle Pakete die volle Groesse haben.
const MAX_FOREIGN: usize = 1000;
/// Fremde Hilferufe duerfen nicht alles andere verdraengen: Ob einer echt ist,
/// kann beim Weitertragen niemand pruefen.
const MAX_PER_PRIORITY: usize = 600;
const MAX_REMEMBERED: usize = 20_000;
const FILE_MAGIC: &[u8] = b"SIMUL-NOTFALL-1\n";
/// Mehr passt nicht in ein Depot, mehr liest auch niemand ein.
pub const MAX_FILE: u64 = 4 * 1024 * 1024;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Held {
    pub packet: Packet,
    /// Von diesem Geraet geschrieben.
    pub own: bool,
    /// Alle Empfaenger haben den Empfang bestaetigt.
    pub settled: bool,
}

#[derive(Default)]
pub struct Depot {
    held: HashMap<PacketId, Held>,
    /// Schon Bekanntes mit seinem Zeitpunkt, damit Verdraengtes nicht
    /// wiederkommt.
    known: HashMap<PacketId, u32>,
    path: Option<PathBuf>,
    changed: bool,
}

impl Depot {
    pub fn open(path: Option<PathBuf>) -> Self {
        let mut depot = Self {
            path,
            ..Default::default()
        };
        let stored = depot
            .path
            .as_deref()
            .and_then(read_file)
            .unwrap_or_default();
        for (flags, packet) in stored {
            let own = flags & 1 != 0;
            if depot.insert(packet.clone(), own) && flags & 2 != 0 {
                depot.settle(&packet.id());
            }
        }
        depot.changed = false;
        depot
    }

    /// `true`, wenn das Paket neu und brauchbar ist.
    pub fn insert(&mut self, packet: Packet, own: bool) -> bool {
        let now = now_s();
        self.prune(now);
        let id = packet.id();
        if !packet.is_current(now) || self.known.contains_key(&id) {
            return false;
        }
        if self.known.len() >= MAX_REMEMBERED {
            let oldest = self.known.iter().min_by_key(|(_, at)| **at);
            if let Some(oldest) = oldest.map(|(id, _)| *id) {
                self.known.remove(&oldest);
            }
        }
        self.known.insert(id, packet.created);
        let priority = packet.priority;
        self.held.insert(
            id,
            Held {
                packet,
                own,
                settled: false,
            },
        );
        if self.foreign(Some(priority)) > MAX_PER_PRIORITY {
            self.evict(Some(priority));
        }
        if self.foreign(None) > MAX_FOREIGN {
            self.evict(None);
        }
        self.changed = true;
        true
    }

    fn foreign(&self, priority: Option<Priority>) -> usize {
        let counts = |h: &&Held| !h.own && priority.is_none_or(|p| h.packet.priority == p);
        self.held.values().filter(counts).count()
    }

    fn evict(&mut self, priority: Option<Priority>) {
        let least = self
            .held
            .iter()
            .filter(|(_, h)| !h.own && priority.is_none_or(|p| h.packet.priority == p))
            .min_by_key(|(_, h)| (h.packet.priority, h.packet.created));
        if let Some(id) = least.map(|(id, _)| *id) {
            self.held.remove(&id);
        }
    }

    /// Entfernt Abgelaufenes.
    pub fn prune(&mut self, now: u32) {
        let before = self.held.len();
        self.held.retain(|_, h| h.packet.is_current(now));
        self.changed |= self.held.len() != before;
        self.known
            .retain(|_, at| at.saturating_add(super::packet::LIFETIME_S) > now);
    }

    pub fn settle(&mut self, id: &PacketId) {
        if let Some(held) = self.held.get_mut(id) {
            self.changed |= !held.settled;
            held.settled = true;
        }
    }

    pub fn all(&self) -> Vec<(PacketId, Held)> {
        self.held.iter().map(|(id, h)| (*id, h.clone())).collect()
    }

    pub fn ids(&self) -> Vec<PacketId> {
        self.held.keys().copied().collect()
    }

    pub fn get(&self, id: &PacketId) -> Option<&Held> {
        self.held.get(id)
    }

    pub fn len(&self, own: bool) -> usize {
        self.held.values().filter(|h| h.own == own).count()
    }

    /// Alles, was weitergegeben werden darf: das Dringende zuerst, darin das
    /// Neueste.
    pub fn to_share(&self, relay: bool) -> Vec<(PacketId, Held)> {
        let mut all: Vec<_> = self
            .held
            .iter()
            .filter(|(_, h)| h.own || relay && h.packet.hops > 0)
            .map(|(id, h)| (*id, h.clone()))
            .collect();
        all.sort_by_key(|(id, h)| {
            std::cmp::Reverse((h.packet.priority, h.own, h.packet.created, *id))
        });
        all
    }

    /// Schreibt den Stand, wenn sich etwas geaendert hat.
    pub fn save(&mut self) -> std::io::Result<()> {
        let (Some(path), true) = (&self.path, self.changed) else {
            return Ok(());
        };
        let records = self.held.values().map(|h| {
            let flags = u8::from(h.own) | u8::from(h.settled) << 1;
            (flags, &h.packet)
        });
        let draft = path.with_extension("neu");
        std::fs::write(&draft, to_file(records))?;
        std::fs::rename(&draft, path)?;
        self.changed = false;
        Ok(())
    }
}

pub fn to_file<'a>(packets: impl Iterator<Item = (u8, &'a Packet)>) -> Vec<u8> {
    let mut bytes = FILE_MAGIC.to_vec();
    for (flags, packet) in packets {
        let packet = packet.to_bytes();
        bytes.push(flags);
        bytes.extend((packet.len() as u16).to_be_bytes());
        bytes.extend(packet);
    }
    bytes
}

/// `None`, wenn es keine solche Datei ist. Was am Ende fehlt, etwa auf einem zu
/// frueh abgezogenen Stick, kostet nur das letzte Paket.
pub fn from_file(bytes: &[u8]) -> Option<Vec<(u8, Packet)>> {
    let mut rest = bytes.strip_prefix(FILE_MAGIC)?;
    let mut packets = Vec::new();
    while let [flags, high, low, tail @ ..] = rest {
        let length = usize::from(u16::from_be_bytes([*high, *low]));
        if length > MAX_PACKET || length > tail.len() {
            break;
        }
        if let Some(packet) = Packet::from_bytes(&tail[..length]) {
            packets.push((*flags, packet));
        }
        rest = &tail[length..];
    }
    Some(packets)
}

pub fn read_file(path: &Path) -> Option<Vec<(u8, Packet)>> {
    if std::fs::metadata(path).ok()?.len() > MAX_FILE {
        return None;
    }
    from_file(&std::fs::read(path).ok()?)
}

#[cfg(test)]
mod tests {
    use super::{super::packet::tests::packet, *};

    fn numbered(priority: Priority, n: u32) -> Packet {
        let mut packet = packet(priority, 0);
        packet.body[..4].copy_from_slice(&n.to_be_bytes());
        packet
    }

    #[test]
    fn jedes_paket_nur_einmal_und_das_dringende_zuerst() {
        let mut depot = Depot::default();
        assert!(depot.insert(packet(Priority::Text, 1), true));
        assert!(!depot.insert(packet(Priority::Text, 1), false));
        assert!(depot.insert(packet(Priority::Help, 2), false));
        let shared = depot.to_share(true);
        assert_eq!(shared[0].1.packet.priority, Priority::Help);
        assert_eq!(shared.len(), 2);
        assert_eq!(depot.to_share(false).len(), 1);
    }

    #[test]
    fn wer_flutet_verdraengt_weder_eigenes_noch_alles_andere() {
        let mut depot = Depot::default();
        depot.insert(numbered(Priority::Text, 1), true);
        depot.insert(numbered(Priority::Alive, 2), false);
        for n in 10..3000 {
            depot.insert(numbered(Priority::Help, n), false);
        }
        assert_eq!(depot.len(true), 1);
        assert_eq!(depot.foreign(Some(Priority::Help)), MAX_PER_PRIORITY);
        assert_eq!(depot.foreign(Some(Priority::Alive)), 1);
        for n in 3000..4000 {
            depot.insert(numbered(Priority::Alive, n), false);
        }
        assert_eq!(depot.foreign(None), MAX_FOREIGN);
        assert_eq!(depot.foreign(Some(Priority::Help)), MAX_PER_PRIORITY);
    }

    #[test]
    fn der_stand_ueberlebt_einen_neustart() {
        let path = std::env::temp_dir().join(format!("depot-{}", std::process::id()));
        let _ = std::fs::remove_file(&path);
        let mut depot = Depot::open(Some(path.clone()));
        let own = packet(Priority::Alive, 1);
        depot.insert(own.clone(), true);
        depot.insert(packet(Priority::Text, 2), false);
        depot.settle(&own.id());
        depot.save().unwrap();
        let again = Depot::open(Some(path.clone()));
        assert_eq!((again.len(true), again.len(false)), (1, 1));
        assert!(again.get(&own.id()).unwrap().settled);
        std::fs::remove_file(path).unwrap();
    }

    #[test]
    fn abgeschnittene_datei_verliert_nur_das_ende() {
        let packets = [packet(Priority::Text, 1), packet(Priority::Text, 2)];
        let bytes = to_file(packets.iter().map(|p| (0, p)));
        assert_eq!(from_file(&bytes).unwrap().len(), 2);
        assert_eq!(from_file(&bytes[..bytes.len() - 5]).unwrap().len(), 1);
        assert_eq!(from_file(b"etwas anderes"), None);
    }
}
