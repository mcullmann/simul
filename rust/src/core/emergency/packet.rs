//! Das kleine Format fuer schmale Wege. Ein Paket ist eine verschluesselte
//! Nachricht mit dem Wenigen, was zum Weitertragen noetig ist.
//!
//! | Byte | Inhalt |
//! | --- | --- |
//! | 0 | Kennung und Version |
//! | 1 | Vorrang (2 Bit), verbleibende Stationen (6 Bit) |
//! | 2 bis 5 | Zeitpunkt in Sekunden seit 1970 |
//! | 6 bis 13 | Marke: Nur wer den Schluessel hat, erkennt daran den Absender |
//! | ab 14 | Megolm-Nachricht |

use std::time::{SystemTime, UNIX_EPOCH};

use sha2::{Digest, Sha256};

const MAGIC: u8 = 0xE1;
const HEADER: usize = 14;
pub const MAX_PACKET: usize = 1024;
/// So viele Geraete gibt ein Paket hoechstens nacheinander weiter.
pub const MAX_HOPS: u8 = 12;
/// Danach traegt es niemand mehr weiter.
pub const LIFETIME_S: u32 = 3 * 24 * 60 * 60;
/// Um so viel darf die Uhr eines anderen Geraets vorgehen.
const CLOCK_S: u32 = 6 * 60 * 60;
const TEXT_PREFIX: &str = "simul:n:";

pub type PacketId = [u8; 16];

/// Was zuerst weitergegeben wird und bei Platzmangel zuletzt weicht.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub enum Priority {
    Text = 0,
    Alive = 1,
    Help = 2,
}

impl Priority {
    fn from_bits(bits: u8) -> Option<Self> {
        [Self::Text, Self::Alive, Self::Help]
            .into_iter()
            .find(|p| *p as u8 == bits)
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Packet {
    pub priority: Priority,
    pub hops: u8,
    pub created: u32,
    pub tag: [u8; 8],
    pub body: Vec<u8>,
}

pub fn now_s() -> u32 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| u32::try_from(d.as_secs()).unwrap_or(u32::MAX))
}

impl Packet {
    pub fn to_bytes(&self) -> Vec<u8> {
        let mut bytes = Vec::with_capacity(HEADER + self.body.len());
        bytes.push(MAGIC);
        bytes.push((self.priority as u8) << 6 | self.hops.min(MAX_HOPS));
        bytes.extend(self.created.to_be_bytes());
        bytes.extend(self.tag);
        bytes.extend(&self.body);
        bytes
    }

    /// Fremde Bytes. `None`, wenn es kein brauchbares Paket ist.
    pub fn from_bytes(bytes: &[u8]) -> Option<Self> {
        if bytes.len() <= HEADER || bytes.len() > MAX_PACKET || bytes[0] != MAGIC {
            return None;
        }
        Some(Self {
            priority: Priority::from_bits(bytes[1] >> 6)?,
            hops: (bytes[1] & 0x3F).min(MAX_HOPS),
            created: u32::from_be_bytes(bytes[2..6].try_into().ok()?),
            tag: bytes[6..HEADER].try_into().ok()?,
            body: bytes[HEADER..].to_vec(),
        })
    }

    /// Dieselbe Kennung auf jedem Geraet, gleich ueber welchen Weg es kam.
    pub fn id(&self) -> PacketId {
        let mut same = self.to_bytes();
        same[1] &= 0xC0;
        Sha256::digest(&same)[..16].try_into().unwrap()
    }

    pub fn is_current(&self, now: u32) -> bool {
        self.created <= now.saturating_add(CLOCK_S) && self.created.saturating_add(LIFETIME_S) > now
    }

    /// Als Text, fuer QR-Codes, SMS und andere Messenger.
    pub fn to_text(&self) -> String {
        format!("{TEXT_PREFIX}{}", vodozemac::base64_encode(self.to_bytes()))
    }

    /// Alle Pakete, die irgendwo in einem Text stehen.
    pub fn from_text(text: &str) -> Vec<Self> {
        text.split(TEXT_PREFIX)
            .skip(1)
            .filter_map(|rest| {
                let end = rest
                    .find(|c: char| !(c.is_ascii_alphanumeric() || c == '+' || c == '/'))
                    .unwrap_or(rest.len());
                Self::from_bytes(&vodozemac::base64_decode(&rest[..end]).ok()?)
            })
            .collect()
    }
}

#[cfg(test)]
pub(super) mod tests {
    use super::*;

    pub(crate) fn packet(priority: Priority, seed: u8) -> Packet {
        Packet {
            priority,
            hops: 5,
            created: now_s(),
            tag: [seed; 8],
            body: vec![seed; 90],
        }
    }

    #[test]
    fn hin_und_zurueck() {
        let packet = packet(Priority::Help, 7);
        assert_eq!(Packet::from_bytes(&packet.to_bytes()), Some(packet.clone()));
        let text = format!("Bitte weitergeben: {}. Danke", packet.to_text());
        assert_eq!(Packet::from_text(&text), [packet]);
    }

    #[test]
    fn stationen_aendern_die_kennung_nicht() {
        let one = packet(Priority::Text, 1);
        let mut two = one.clone();
        two.hops = 1;
        assert_eq!(one.id(), two.id());
        two.priority = Priority::Help;
        assert_ne!(one.id(), two.id());
    }

    #[test]
    fn fremdes_wird_abgelehnt() {
        assert_eq!(Packet::from_bytes(&[]), None);
        assert_eq!(Packet::from_bytes(&[MAGIC; HEADER]), None);
        assert_eq!(Packet::from_bytes(&[0; 40]), None);
        assert_eq!(Packet::from_bytes(&vec![MAGIC; MAX_PACKET + 1]), None);
        // Den vierten Vorrang gibt es nicht.
        assert_eq!(
            Packet::from_bytes(&[MAGIC, 0xC1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1]),
            None
        );
        assert!(Packet::from_text("simul:n:???? simul:n:").is_empty());
    }

    #[test]
    fn altes_und_zukuenftiges_gilt_nicht() {
        let mut packet = packet(Priority::Text, 1);
        let now = now_s();
        assert!(packet.is_current(now));
        packet.created = now - LIFETIME_S;
        assert!(!packet.is_current(now));
        packet.created = now + CLOCK_S + 60;
        assert!(!packet.is_current(now));
    }
}
