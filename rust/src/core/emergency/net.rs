//! Das Netz aus Geraeten, die Pakete weitertragen. Kennt weder Konten noch
//! Matrix und laeuft deshalb auch als Ortsknoten ohne Anmeldung.
//!
//! Auf Wegen mit Verbindung (WLAN, Bluetooth) gleichen zwei Geraete ab, was dem
//! anderen fehlt. Auf Funkwegen hoeren alle mit, siehe `radio`.

use std::{
    collections::{BTreeMap, HashSet},
    path::PathBuf,
    sync::{
        atomic::{AtomicBool, AtomicU64, Ordering},
        Arc, Mutex,
    },
    time::Duration,
};

use tokio::{
    sync::{broadcast, mpsc, watch},
    task::JoinHandle,
};

use super::{
    depot::{self, Depot, Held},
    lan,
    packet::{now_s, Packet, PacketId},
    radio,
};

/// Woher ein Paket kam.
#[derive(
    Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, serde::Serialize, serde::Deserialize,
)]
pub enum Way {
    /// Dieses Geraet selbst.
    Own,
    Lan,
    Bluetooth,
    Lora,
    /// Ein Funkmodem, etwa fuer CB-Funk.
    Modem,
    File,
    /// QR-Code oder weitergegebener Text.
    Code,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum WayState {
    /// Noch keine Verbindung zum Funkgeraet.
    Connecting,
    Ready,
    /// Der Weg steht hier nicht zur Verfuegung.
    Unavailable,
}

/// Welche Wege laufen sollen.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Ways {
    /// Andere Geraete im selben Netz finden und verbinden.
    pub lan: bool,
    /// Feste Gegenstellen als `Rechner:Port`, etwa ein Ortsknoten.
    pub peers: Vec<String>,
    /// Meshtastic-Geraet im Netz als `Rechner` oder `Rechner:Port`.
    pub lora: Option<String>,
    /// KISS-Funkmodem als `Rechner:Port`, etwa Dire Wolf.
    pub modem: Option<String>,
    /// Auch Pakete anderer weitertragen.
    pub relay: bool,
}

/// Ein Paket, das gerade neu eingetroffen ist.
#[derive(Debug, Clone)]
pub struct Arrival {
    pub packet: Packet,
    pub way: Way,
}

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct NetStatus {
    pub running: bool,
    /// Wege mit eigenem Zustand.
    pub ways: Vec<(Way, WayState)>,
    /// Verbundene Geraete je Weg.
    pub links: Vec<(Way, u32)>,
    pub own: u32,
    pub foreign: u32,
    /// Unter diesem Port ist das Geraet im WLAN erreichbar.
    pub port: Option<u16>,
}

const HELLO: u8 = 1;
const HAVE: u8 = 2;
const PACKET: u8 = 3;
const PROTOCOL: u8 = 1;
const IDS_PER_FRAME: usize = 60;
/// Groesster Rahmen auf einer Verbindung.
pub const MAX_FRAME: usize = 1100;
const MAX_LINKS: usize = 24;
const PING: Duration = Duration::from_secs(25);
const SILENCE: Duration = Duration::from_secs(80);

pub struct Net {
    /// Neu bei jedem Start: Niemand soll ein Geraet daran wiedererkennen.
    pub(super) node: u64,
    depot: Mutex<Depot>,
    relay: AtomicBool,
    arrivals: broadcast::Sender<Arrival>,
    links: Mutex<BTreeMap<u64, (Way, Option<u64>)>>,
    next_link: AtomicU64,
    states: Mutex<BTreeMap<Way, WayState>>,
    pub(super) port: Mutex<Option<u16>>,
    tasks: Mutex<Vec<JoinHandle<()>>>,
    changed: watch::Sender<u64>,
    stop: watch::Sender<u64>,
}

/// Traegt eine Verbindung ein, solange es sie gibt.
struct LinkGuard<'a> {
    net: &'a Net,
    id: u64,
}

impl Drop for LinkGuard<'_> {
    fn drop(&mut self) {
        self.net.links.lock().unwrap().remove(&self.id);
        self.net.touch();
    }
}

impl Net {
    /// `path` nimmt auf, was dieses Geraet traegt. Es ist verschluesselt.
    pub fn new(path: Option<PathBuf>) -> Arc<Self> {
        Arc::new(Self {
            node: random_u64(),
            depot: Mutex::new(Depot::open(path)),
            relay: AtomicBool::new(true),
            arrivals: broadcast::channel(1024).0,
            links: Default::default(),
            next_link: AtomicU64::new(1),
            states: Default::default(),
            port: Default::default(),
            tasks: Default::default(),
            changed: watch::channel(0).0,
            stop: watch::channel(0).0,
        })
    }

    /// Startet genau diese Wege und beendet alle anderen. `None` haelt an.
    pub fn configure(self: &Arc<Self>, ways: Option<&Ways>) {
        let mut tasks = self.tasks.lock().unwrap();
        for task in tasks.drain(..) {
            task.abort();
        }
        self.stop.send_modify(|n| *n += 1);
        self.states.lock().unwrap().clear();
        *self.port.lock().unwrap() = None;
        if let Some(ways) = ways {
            self.relay.store(ways.relay, Ordering::Relaxed);
            tasks.push(tokio::spawn(housekeeping(self.clone())));
            if ways.lan {
                tasks.push(tokio::spawn(lan::discover(self.clone())));
            }
            for peer in &ways.peers {
                tasks.push(tokio::spawn(lan::keep_connected(
                    self.clone(),
                    peer.clone(),
                )));
            }
            if let Some(address) = ways.lora.clone() {
                tasks.push(tokio::spawn(radio::meshtastic(self.clone(), address)));
            }
            if let Some(address) = ways.modem.clone() {
                tasks.push(tokio::spawn(radio::kiss(self.clone(), address)));
            }
        }
        drop(tasks);
        self.touch();
    }

    pub fn is_running(&self) -> bool {
        !self.tasks.lock().unwrap().is_empty()
    }

    /// Nimmt ein eigenes Paket auf und gibt es ueber alle Wege weiter.
    pub fn publish(&self, packet: Packet) -> PacketId {
        let id = packet.id();
        self.add(packet, Way::Own);
        self.save();
        id
    }

    /// Nimmt ein Paket von anderswo auf. `true`, wenn es neu ist.
    pub fn receive(&self, mut packet: Packet, way: Way) -> bool {
        packet.hops = packet.hops.saturating_sub(1);
        self.add(packet, way)
    }

    fn add(&self, packet: Packet, way: Way) -> bool {
        let new = {
            let mut depot = self.depot.lock().unwrap();
            depot.insert(packet.clone(), way == Way::Own)
        };
        if new {
            let _ = self.arrivals.send(Arrival { packet, way });
            self.touch();
        }
        new
    }

    /// Alle Empfaenger haben es: Funkwege muessen es nicht wiederholen.
    pub fn settle(&self, id: &PacketId) {
        self.depot.lock().unwrap().settle(id);
    }

    pub fn arrivals(&self) -> broadcast::Receiver<Arrival> {
        self.arrivals.subscribe()
    }

    /// Meldet sich bei jeder Aenderung am Zustand.
    pub fn changes(&self) -> watch::Receiver<u64> {
        self.changed.subscribe()
    }

    pub(super) fn touch(&self) {
        self.changed.send_modify(|n| *n += 1);
    }

    pub fn status(&self) -> NetStatus {
        let mut links = BTreeMap::new();
        for (way, _) in self.links.lock().unwrap().values() {
            *links.entry(*way).or_insert(0) += 1;
        }
        let depot = self.depot.lock().unwrap();
        NetStatus {
            running: self.is_running(),
            ways: self
                .states
                .lock()
                .unwrap()
                .iter()
                .map(|(way, state)| (*way, *state))
                .collect(),
            links: links.into_iter().collect(),
            own: depot.len(true) as u32,
            foreign: depot.len(false) as u32,
            port: *self.port.lock().unwrap(),
        }
    }

    pub(super) fn set_state(&self, way: Way, state: WayState) {
        if self.states.lock().unwrap().insert(way, state) != Some(state) {
            self.touch();
        }
    }

    pub(super) fn relays(&self) -> bool {
        self.relay.load(Ordering::Relaxed)
    }

    pub(super) fn to_share(&self) -> Vec<(PacketId, Held)> {
        self.depot.lock().unwrap().to_share(self.relays())
    }

    /// Auch, was nicht mehr weitergegeben wird.
    pub(super) fn to_share_all(&self) -> Vec<(PacketId, Held)> {
        self.depot.lock().unwrap().all()
    }

    pub(super) fn held(&self, id: &PacketId) -> Option<Held> {
        self.depot.lock().unwrap().get(id).cloned()
    }

    /// Eigene Pakete, die noch nicht alle haben, neueste zuerst.
    pub fn waiting(&self) -> Vec<Packet> {
        let mut own: Vec<Packet> = self
            .to_share()
            .into_iter()
            .filter(|(_, h)| h.own && !h.settled)
            .map(|(_, h)| h.packet)
            .collect();
        own.sort_by_key(|p| std::cmp::Reverse(p.created));
        own
    }

    /// Alles zum Mitnehmen auf einem Datentraeger, und wie viel es ist.
    pub fn export(&self) -> (Vec<u8>, u32) {
        let packets = self.to_share();
        let count = packets.len() as u32;
        let file = depot::to_file(packets.iter().map(|(_, h)| (0, &h.packet)));
        (file, count)
    }

    /// Liest eine solche Datei ein und liefert, wie viel davon neu war. `None`,
    /// wenn es keine ist.
    pub fn import(&self, bytes: &[u8]) -> Option<u32> {
        let packets = depot::from_file(bytes)?;
        let mut new = 0;
        for (_, packet) in packets {
            new += u32::from(self.receive(packet, Way::File));
        }
        self.save();
        Some(new)
    }

    /// Wie [`Net::import`], fuer Text aus QR-Codes oder SMS.
    pub fn import_text(&self, text: &str) -> Option<u32> {
        let packets = Packet::from_text(text);
        if packets.is_empty() {
            return None;
        }
        let mut new = 0;
        for packet in packets {
            new += u32::from(self.receive(packet, Way::Code));
        }
        self.save();
        Some(new)
    }

    pub fn save(&self) {
        // Scheitert das, fehlt nach einem Neustart, was gerade dazukam. Beim
        // naechsten Mal wird es wieder versucht.
        let _ = self.depot.lock().unwrap().save();
    }

    /// Gleicht mit einem anderen Geraet ab, bis die Verbindung endet. Rahmen
    /// muessen vollstaendig und in der richtigen Reihenfolge ankommen.
    pub async fn run_link(
        &self,
        way: Way,
        mut incoming: mpsc::Receiver<Vec<u8>>,
        outgoing: mpsc::Sender<Vec<u8>>,
    ) {
        let id = self.next_link.fetch_add(1, Ordering::Relaxed);
        let mut stop = self.stop.subscribe();
        {
            let mut links = self.links.lock().unwrap();
            if links.len() >= MAX_LINKS {
                return;
            }
            links.insert(id, (way, None));
        }
        let _guard = LinkGuard { net: self, id };
        let mut arrivals = self.arrivals();
        let mut hello = vec![HELLO, PROTOCOL];
        hello.extend(self.node.to_be_bytes());
        let mut opening = vec![hello.clone()];
        let ids: Vec<PacketId> = self.depot_ids();
        let mut chunks = ids.chunks(IDS_PER_FRAME).peekable();
        if chunks.peek().is_none() {
            opening.push(vec![HAVE, 1]);
        }
        while let Some(chunk) = chunks.next() {
            // Das zweite Byte sagt, ob das die letzte Liste ist.
            let mut frame = vec![HAVE, u8::from(chunks.peek().is_none())];
            frame.extend(chunk.concat());
            opening.push(frame);
        }
        // Senden und Empfangen laufen getrennt: Zwei Geraete, die beide erst
        // alles loswerden wollen, blockierten sich sonst gegenseitig.
        let (queue, mut queued) = mpsc::unbounded_channel::<Vec<u8>>();
        for frame in opening {
            let _ = queue.send(frame);
        }
        let sending = async {
            while let Some(frame) = queued.recv().await {
                if outgoing.send(frame).await.is_err() {
                    break;
                }
            }
        };
        let receiving = async {
            let mut theirs: HashSet<PacketId> = HashSet::new();
            let mut listed = false;
            let mut ping = tokio::time::interval(PING);
            ping.reset();
            let mut heard = tokio::time::Instant::now();
            loop {
                tokio::select! {
                    frame = incoming.recv() => {
                        let Some(frame) = frame else { break };
                        heard = tokio::time::Instant::now();
                        match frame.as_slice() {
                            [HELLO, PROTOCOL, node @ ..] => {
                                let Ok(node) = node.try_into().map(u64::from_be_bytes) else {
                                    break;
                                };
                                // Sich selbst oder doppelt verbunden.
                                if !self.greet(id, node) {
                                    break;
                                }
                            }
                            [HAVE, last, ids @ ..] if theirs.len() < 5000 => {
                                theirs.extend(
                                    ids.chunks_exact(16).map(|id| PacketId::try_from(id).unwrap()),
                                );
                                if *last == 1 && !listed {
                                    listed = true;
                                    for (id, held) in self.to_share() {
                                        if theirs.insert(id) {
                                            let _ = queue.send(packet_frame(&held.packet));
                                        }
                                    }
                                }
                            }
                            [PACKET, bytes @ ..] => {
                                if let Some(packet) = Packet::from_bytes(bytes) {
                                    theirs.insert(packet.id());
                                    self.receive(packet, way);
                                }
                            }
                            // Neuere Fassungen duerfen mehr sagen.
                            [HELLO, ..] | [] => break,
                            _ => {}
                        }
                    }
                    arrival = arrivals.recv() => match arrival {
                        Ok(Arrival { packet, .. }) => {
                            let id = packet.id();
                            let may = self.held(&id).is_some_and(|h| {
                                h.own || self.relays() && h.packet.hops > 0
                            });
                            if listed && may && theirs.insert(id) {
                                let _ = queue.send(packet_frame(&packet));
                            }
                        }
                        Err(broadcast::error::RecvError::Lagged(_)) => {
                            for (id, held) in self.to_share() {
                                if listed && theirs.insert(id) {
                                    let _ = queue.send(packet_frame(&held.packet));
                                }
                            }
                        }
                        Err(broadcast::error::RecvError::Closed) => break,
                    },
                    _ = ping.tick() => {
                        if heard.elapsed() > SILENCE {
                            break;
                        }
                        let _ = queue.send(hello.clone());
                    }
                    _ = stop.changed() => break,
                }
            }
        };
        tokio::select! {
            () = sending => {}
            () = receiving => {}
        }
    }

    fn depot_ids(&self) -> Vec<PacketId> {
        self.depot.lock().unwrap().ids()
    }

    /// Merkt sich, wer am anderen Ende ist. `false`: Die Verbindung ist
    /// ueberfluessig.
    fn greet(&self, link: u64, node: u64) -> bool {
        if node == self.node {
            return false;
        }
        let mut links = self.links.lock().unwrap();
        let Some(way) = links.get(&link).map(|(way, _)| *way) else {
            return false;
        };
        // Haben sich beide zugleich verbunden, beendet nur einer die zweite
        // Verbindung. Sonst schloesse jeder die, die der andere behaelt.
        let twice = self.node < node
            && links
                .iter()
                .any(|(id, l)| *id < link && *l == (way, Some(node)));
        if !twice {
            links.insert(link, (way, Some(node)));
        }
        drop(links);
        self.touch();
        !twice
    }

    pub(super) fn is_linked(&self, node: u64) -> bool {
        let links = self.links.lock().unwrap();
        links.values().any(|(_, other)| *other == Some(node))
    }
}

fn packet_frame(packet: &Packet) -> Vec<u8> {
    let mut frame = vec![PACKET];
    frame.extend(packet.to_bytes());
    frame
}

async fn housekeeping(net: Arc<Net>) {
    loop {
        tokio::time::sleep(Duration::from_secs(5)).await;
        net.depot.lock().unwrap().prune(now_s());
        net.save();
    }
}

pub(super) fn random_bytes<const N: usize>() -> [u8; N] {
    let mut bytes = [0; N];
    // Ohne Zufall aus dem System gaebe es auch keine Verschluesselung.
    getrandom::fill(&mut bytes).expect("Zufallszahlen");
    bytes
}

fn random_u64() -> u64 {
    u64::from_be_bytes(random_bytes())
}

#[cfg(test)]
pub(super) mod tests {
    use super::{
        super::packet::{tests::packet, Priority},
        *,
    };

    pub(crate) async fn until(what: &str, check: impl Fn() -> bool) {
        for _ in 0..200 {
            if check() {
                return;
            }
            tokio::time::sleep(Duration::from_millis(50)).await;
        }
        panic!("Zeit abgelaufen: {what}");
    }

    /// Verbindet zwei Geraete wie ein Kabel.
    fn connect(a: &Arc<Net>, b: &Arc<Net>) -> [JoinHandle<()>; 2] {
        let (to_a, from_b) = mpsc::channel(4);
        let (to_b, from_a) = mpsc::channel(4);
        let (a, b) = (a.clone(), b.clone());
        [
            tokio::spawn(async move { a.run_link(Way::Bluetooth, from_b, to_b).await }),
            tokio::spawn(async move { b.run_link(Way::Bluetooth, from_a, to_a).await }),
        ]
    }

    #[tokio::test]
    async fn pakete_wandern_ueber_ein_drittes_geraet_auch_nacheinander() {
        let [anna, bote, bert] = [(); 3].map(|()| Net::new(None));
        let message = packet(Priority::Help, 1);
        anna.publish(message.clone());
        let first = connect(&anna, &bote);
        until("beim Boten", || bote.status().foreign == 1).await;
        for link in first {
            link.abort();
        }
        // Anna ist weg, der Bote trifft Bert.
        let mut arrivals = bert.arrivals();
        let _second = connect(&bote, &bert);
        let arrival = arrivals.recv().await.unwrap();
        assert_eq!(arrival.packet.id(), message.id());
        assert_eq!(arrival.packet.hops, message.hops - 2);
        assert_eq!(arrival.way, Way::Bluetooth);
        // Was spaeter entsteht, geht ueber die stehende Verbindung zurueck.
        let answer = packet(Priority::Text, 2);
        bert.publish(answer.clone());
        until("Antwort", || bote.held(&answer.id()).is_some()).await;
    }

    #[tokio::test]
    async fn viele_pakete_in_beide_richtungen_zugleich() {
        let [a, b] = [(); 2].map(|()| Net::new(None));
        for n in 0..200u8 {
            let mut one = packet(Priority::Text, n);
            a.publish(one.clone());
            one.priority = Priority::Alive;
            b.publish(one);
        }
        let _link = connect(&a, &b);
        until("alles da", || {
            a.status().foreign == 200 && b.status().foreign == 200
        })
        .await;
    }

    #[tokio::test]
    async fn ohne_erlaubnis_und_ohne_stationen_wird_nichts_weitergetragen() {
        let [bote, bert] = [(); 2].map(|()| Net::new(None));
        let mut last = packet(Priority::Text, 1);
        last.hops = 1;
        bote.receive(last, Way::Lan);
        bote.receive(packet(Priority::Text, 2), Way::Lan);
        assert_eq!(bote.to_share().len(), 1);
        bote.relay.store(false, Ordering::Relaxed);
        let own = packet(Priority::Text, 3);
        bote.publish(own.clone());
        let _link = connect(&bote, &bert);
        until("eigenes kommt an", || bert.held(&own.id()).is_some()).await;
        assert_eq!(bert.status().foreign, 1);
    }

    #[tokio::test]
    async fn datei_und_text_tragen_dasselbe() {
        let [a, b] = [(); 2].map(|()| Net::new(None));
        a.publish(packet(Priority::Text, 1));
        a.publish(packet(Priority::Help, 2));
        let (file, count) = a.export();
        assert_eq!(count, 2);
        assert_eq!(b.import(&file), Some(2));
        assert_eq!(b.import(&file), Some(0));
        assert_eq!(b.import(b"Foto"), None);
        let text: Vec<_> = a.waiting().iter().map(Packet::to_text).collect();
        assert_eq!(b.import_text(&text.join("\n")), Some(0));
        assert_eq!(b.import_text("Hallo"), None);
    }

    #[tokio::test]
    async fn mit_sich_selbst_spricht_niemand() {
        let a = Net::new(None);
        let [one, two] = connect(&a, &a);
        let ended = tokio::time::timeout(Duration::from_secs(5), async {
            let _ = one.await;
            let _ = two.await;
        });
        ended.await.expect("Verbindung endet");
        assert!(a.status().links.is_empty());
    }
}
