//! Notfall-Betrieb: Nachrichten kommen an, auch wenn Internet oder Homeserver
//! ausfallen.
//!
//! Eine Nachricht wird zu einem kleinen, verschluesselten Paket. Jedes Geraet
//! traegt Pakete bei sich und gibt sie ueber jeden Weg weiter, der gerade geht.
//! `packet`, `depot`, `net`, `lan` und `radio` kennen keine Konten; `chat`
//! verbindet sie mit den privaten Chats. Aufbau: `docs/notfall-uebertragung.md`.

mod chat;
mod depot;
mod lan;
mod net;
mod packet;
mod radio;

pub(super) use chat::{describe, Emergency};
pub use chat::{EmergencyConfig, EmergencyMark, EmergencyStatus, Readiness, Urgency, MAX_TEXT};
pub use depot::MAX_FILE;
pub use lan::{addresses, PORT};
pub use net::{Arrival, Net, NetStatus, Way, WayState, Ways};
pub use packet::{Packet, Priority};
