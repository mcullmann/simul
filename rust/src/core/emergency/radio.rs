//! Funkwege, auf denen alle mithoeren: LoRa ueber ein Meshtastic-Geraet und
//! Funkmodems mit KISS, etwa Dire Wolf an einem CB-Funkgeraet.
//!
//! Die Sendezeit ist knapp. Deshalb gibt es hier keinen Abgleich: Eigenes geht
//! hinaus und wird einige Male wiederholt, bis alle Empfaenger es bestaetigt
//! haben. Fremdes geht einmal weiter, wenn es ueber einen anderen Weg kam.

use std::{
    collections::{BTreeMap, HashMap},
    io,
    sync::Arc,
    time::Duration,
};

use tokio::{
    io::{AsyncReadExt, AsyncWriteExt},
    net::TcpStream,
    sync::{broadcast, mpsc},
    time::Instant,
};

use super::{
    lan::with_port,
    net::{random_bytes, Arrival, Net, Way, WayState},
    packet::{Packet, PacketId, MAX_PACKET},
};

const PART: u8 = 0xE2;
const PART_HEADER: usize = 6;
const MAX_PARTS: usize = 15;
const MAX_OPEN: usize = 32;
const PART_WAIT: Duration = Duration::from_secs(20 * 60);
/// Eigenes geht nach diesen Pausen noch einmal hinaus.
const REPEATS: [Duration; 3] = [
    Duration::from_secs(3 * 60),
    Duration::from_secs(20 * 60),
    Duration::from_secs(2 * 60 * 60),
];
const RETRY: Duration = Duration::from_secs(10);
const CONNECT_WAIT: Duration = Duration::from_secs(8);

/// Was ein Funkweg auf einmal uebertraegt und wie lange er danach schweigt.
#[derive(Clone, Copy)]
struct Limits {
    frame: usize,
    pause: Duration,
}

/// 233 Byte sind die Grenze von Meshtastic. Ein voller Rahmen belegt im
/// ueblichen Modus etwa zwei Sekunden; mit der Pause bleibt die Sendezeit
/// deutlich unter den in Europa erlaubten zehn Prozent.
const LORA: Limits = Limits {
    frame: 230,
    pause: Duration::from_secs(30),
};
/// Bei 1.200 bit/s dauert ein voller Rahmen knapp zwei Sekunden.
/// Dauersendungen sind im CB-Funk verboten.
const MODEM: Limits = Limits {
    frame: 240,
    pause: Duration::from_secs(20),
};

/// Zerlegt ein Paket, wenn es nicht in einen Rahmen passt.
fn split(packet: &Packet, frame: usize) -> Vec<Vec<u8>> {
    let bytes = packet.to_bytes();
    if bytes.len() <= frame {
        return vec![bytes];
    }
    let id = packet.id();
    let parts: Vec<_> = bytes.chunks(frame - PART_HEADER).collect();
    let count = parts.len();
    debug_assert!(count <= MAX_PARTS);
    parts
        .into_iter()
        .enumerate()
        .map(|(index, part)| {
            let mut frame = vec![PART];
            frame.extend(&id[..4]);
            frame.push((index << 4 | count) as u8);
            frame.extend(part);
            frame
        })
        .collect()
}

struct Partial {
    parts: BTreeMap<u8, Vec<u8>>,
    since: Instant,
}

/// Setzt Teile wieder zusammen, auch wenn sie durcheinander oder erst mit der
/// Wiederholung kommen.
#[derive(Default)]
struct Joiner(HashMap<([u8; 4], u8), Partial>);

impl Joiner {
    fn add(&mut self, frame: &[u8]) -> Option<Packet> {
        if let Some(packet) = Packet::from_bytes(frame) {
            return Some(packet);
        }
        if frame.len() <= PART_HEADER || frame[0] != PART {
            return None;
        }
        let id: [u8; 4] = frame[1..5].try_into().ok()?;
        let (index, count) = (frame[5] >> 4, frame[5] & 0x0F);
        if index >= count || count < 2 {
            return None;
        }
        self.0.retain(|_, p| p.since.elapsed() < PART_WAIT);
        if self.0.len() >= MAX_OPEN && !self.0.contains_key(&(id, count)) {
            let oldest = self.0.iter().min_by_key(|(_, p)| p.since).map(|(k, _)| *k);
            self.0.remove(&oldest?);
        }
        let partial = self.0.entry((id, count)).or_insert_with(|| Partial {
            parts: BTreeMap::new(),
            since: Instant::now(),
        });
        partial.parts.insert(index, frame[PART_HEADER..].to_vec());
        if partial.parts.len() < count.into() {
            return None;
        }
        let bytes: Vec<u8> = self
            .0
            .remove(&(id, count))?
            .parts
            .into_values()
            .flatten()
            .collect();
        (bytes.len() <= MAX_PACKET).then_some(())?;
        Packet::from_bytes(&bytes).filter(|p| p.id()[..4] == id)
    }
}

/// Was noch zu senden ist und wann.
struct Outbox {
    way: Way,
    due: HashMap<PacketId, (Instant, usize)>,
}

impl Outbox {
    fn new(net: &Net, way: Way) -> Self {
        let mut outbox = Self {
            way,
            due: HashMap::new(),
        };
        // Fremdes von frueher bleibt liegen: Nach jedem Start alles noch einmal
        // zu funken, kostete mehr Sendezeit, als es nuetzt.
        for (id, held) in net.to_share() {
            if held.own && !held.settled {
                outbox.due.insert(id, (Instant::now(), 0));
            }
        }
        outbox
    }

    fn arrived(&mut self, arrival: &Arrival) {
        let id = arrival.packet.id();
        if arrival.way == self.way {
            // Ueber diesen Weg haben es die anderen auch schon gehoert.
            self.due.remove(&id);
        } else {
            self.due.insert(id, (Instant::now(), 0));
        }
    }

    /// Das dringendste faellige Paket.
    fn next(&mut self, net: &Net) -> Option<Packet> {
        let now = Instant::now();
        for (id, held) in net.to_share() {
            let Some((at, sent)) = self.due.get(&id).copied() else {
                continue;
            };
            if held.settled {
                self.due.remove(&id);
                continue;
            }
            if at > now {
                continue;
            }
            match REPEATS.get(sent).filter(|_| held.own) {
                Some(pause) => self.due.insert(id, (now + *pause, sent + 1)),
                None => self.due.remove(&id),
            };
            return Some(held.packet);
        }
        None
    }
}

/// Bedient einen Funkweg, bis eine Seite der Rahmen endet.
async fn run(
    net: &Net,
    way: Way,
    limits: Limits,
    mut incoming: mpsc::Receiver<Vec<u8>>,
    outgoing: mpsc::Sender<Vec<u8>>,
) {
    let mut arrivals = net.arrivals();
    let mut outbox = Outbox::new(net, way);
    let mut joiner = Joiner::default();
    let mut frames: Vec<Vec<u8>> = Vec::new();
    let mut free = Instant::now();
    loop {
        let mut look = Duration::from_secs(5);
        if free <= Instant::now() {
            if frames.is_empty() {
                if let Some(packet) = outbox.next(net) {
                    frames = split(&packet, limits.frame);
                    frames.reverse();
                }
            }
            if let Some(frame) = frames.pop() {
                if outgoing.send(frame).await.is_err() {
                    return;
                }
                // Ein wenig Zufall, damit nicht zwei immer zugleich senden.
                let [jitter] = random_bytes::<1>();
                free = Instant::now() + limits.pause.mul_f32(1.0 + f32::from(jitter) / 512.0);
            }
        } else {
            look = look.min(free - Instant::now());
        }
        tokio::select! {
            frame = incoming.recv() => {
                let Some(frame) = frame else { return };
                if let Some(packet) = joiner.add(&frame) {
                    outbox.due.remove(&packet.id());
                    net.receive(packet, way);
                }
            }
            arrival = arrivals.recv() => match arrival {
                Ok(arrival) => outbox.arrived(&arrival),
                Err(broadcast::error::RecvError::Lagged(_)) => {}
                Err(broadcast::error::RecvError::Closed) => return,
            },
            () = tokio::time::sleep(look) => {}
        }
    }
}

async fn open(address: &str, port: u16) -> io::Result<TcpStream> {
    let attempt = TcpStream::connect(with_port(address, port));
    tokio::time::timeout(CONNECT_WAIT, attempt).await?
}

pub(super) async fn meshtastic(net: Arc<Net>, address: String) {
    net.set_state(Way::Lora, WayState::Connecting);
    loop {
        if let Ok(stream) = open(&address, 4403).await {
            let _ = meshtastic_session(&net, stream).await;
        }
        net.set_state(Way::Lora, WayState::Connecting);
        tokio::time::sleep(RETRY).await;
    }
}

async fn meshtastic_session(net: &Net, stream: TcpStream) -> io::Result<()> {
    let (mut reader, mut writer) = stream.into_split();
    let (to_net, incoming) = mpsc::channel(16);
    let (outgoing, mut from_net) = mpsc::channel::<Vec<u8>>(1);
    let [a, b, c, _] = random_bytes::<4>();
    let ask = u32::from_be_bytes([0, a, b, c]) | 1;
    writer
        .write_all(&mesh::frame(&mesh::want_config(ask)))
        .await?;
    let read = async {
        let mut decoder = mesh::Decoder::default();
        let mut buffer = [0; 1024];
        loop {
            // Das Geraet meldet sich auf Lebenszeichen, sonst ist es weg.
            let read = tokio::time::timeout(Duration::from_secs(10 * 60), reader.read(&mut buffer));
            let length = read.await??;
            if length == 0 {
                return Ok::<_, io::Error>(());
            }
            for message in decoder.add(&buffer[..length]) {
                match mesh::read(&message) {
                    Some(mesh::FromRadio::Ready(id)) if id == ask => {
                        net.set_state(Way::Lora, WayState::Ready);
                    }
                    Some(mesh::FromRadio::Data(data)) => {
                        if to_net.send(data).await.is_err() {
                            return Ok(());
                        }
                    }
                    _ => {}
                }
            }
        }
    };
    let write = async {
        let mut beat = tokio::time::interval(Duration::from_secs(120));
        loop {
            let message = tokio::select! {
                data = from_net.recv() => match data {
                    Some(data) => mesh::send(&data, u32::from_be_bytes(random_bytes())),
                    None => return Ok::<_, io::Error>(()),
                },
                _ = beat.tick() => mesh::heartbeat(),
            };
            writer.write_all(&mesh::frame(&message)).await?;
        }
    };
    tokio::select! {
        ended = read => ended,
        ended = write => ended,
        () = run(net, Way::Lora, LORA, incoming, outgoing) => Ok(()),
    }
}

pub(super) async fn kiss(net: Arc<Net>, address: String) {
    net.set_state(Way::Modem, WayState::Connecting);
    loop {
        if let Ok(stream) = open(&address, 8001).await {
            net.set_state(Way::Modem, WayState::Ready);
            let _ = kiss_session(&net, stream, MODEM).await;
        }
        net.set_state(Way::Modem, WayState::Connecting);
        tokio::time::sleep(RETRY).await;
    }
}

async fn kiss_session(net: &Net, stream: TcpStream, limits: Limits) -> io::Result<()> {
    let (mut reader, mut writer) = stream.into_split();
    let (to_net, incoming) = mpsc::channel(16);
    let (outgoing, mut from_net) = mpsc::channel::<Vec<u8>>(1);
    let read = async {
        let mut decoder = ax25::Decoder::default();
        let mut buffer = [0; 1024];
        loop {
            let length = reader.read(&mut buffer).await?;
            if length == 0 {
                return Ok::<_, io::Error>(());
            }
            for data in decoder.add(&buffer[..length]) {
                if to_net.send(data).await.is_err() {
                    return Ok(());
                }
            }
        }
    };
    let write = async {
        while let Some(data) = from_net.recv().await {
            writer.write_all(&ax25::encode(&data)).await?;
        }
        Ok::<_, io::Error>(())
    };
    tokio::select! {
        ended = read => ended,
        ended = write => ended,
        () = run(net, Way::Modem, limits, incoming, outgoing) => Ok(()),
    }
}

/// Das Wenige, was Simul vom Protokoll eines Meshtastic-Geraets braucht
/// (`mesh.proto`): Protobuf-Nachrichten hinter einem Vorspann aus vier Byte.
mod mesh {
    const START: [u8; 2] = [0x94, 0xC3];
    const MAX_MESSAGE: usize = 512;
    /// `PRIVATE_APP`: Andere Programme beachten diese Nachrichten nicht.
    const PORT: u64 = 256;
    const EVERYONE: u32 = u32::MAX;
    const HOPS: u64 = 3;

    fn varint(mut value: u64, out: &mut Vec<u8>) {
        while value >= 0x80 {
            out.push(value as u8 | 0x80);
            value >>= 7;
        }
        out.push(value as u8);
    }

    fn number(field: u64, value: u64, out: &mut Vec<u8>) {
        varint(field << 3, out);
        varint(value, out);
    }

    fn bytes(field: u64, value: &[u8], out: &mut Vec<u8>) {
        varint(field << 3 | 2, out);
        varint(value.len() as u64, out);
        out.extend(value);
    }

    fn fixed(field: u64, value: u32, out: &mut Vec<u8>) {
        varint(field << 3 | 5, out);
        out.extend(value.to_le_bytes());
    }

    pub fn frame(message: &[u8]) -> Vec<u8> {
        let mut out = START.to_vec();
        out.extend((message.len() as u16).to_be_bytes());
        out.extend(message);
        out
    }

    pub fn want_config(id: u32) -> Vec<u8> {
        let mut out = Vec::new();
        number(3, id.into(), &mut out);
        out
    }

    pub fn heartbeat() -> Vec<u8> {
        let mut out = Vec::new();
        bytes(7, &[], &mut out);
        out
    }

    pub fn send(payload: &[u8], id: u32) -> Vec<u8> {
        let mut data = Vec::new();
        number(1, PORT, &mut data);
        bytes(2, payload, &mut data);
        let mut packet = Vec::new();
        fixed(2, EVERYONE, &mut packet);
        bytes(4, &data, &mut packet);
        fixed(6, id, &mut packet);
        number(9, HOPS, &mut packet);
        let mut out = Vec::new();
        bytes(1, &packet, &mut out);
        out
    }

    #[derive(Debug, PartialEq, Eq)]
    pub enum FromRadio {
        /// Das Geraet hat alles ueber sich gesagt und hoert zu.
        Ready(u32),
        Data(Vec<u8>),
    }

    enum Value<'a> {
        Number(u64),
        Bytes(&'a [u8]),
    }

    /// Die Felder einer Nachricht. Bricht bei Unlesbarem ab.
    fn fields(mut rest: &[u8]) -> Vec<(u64, Value<'_>)> {
        fn read(rest: &mut &[u8]) -> Option<u64> {
            let mut value = 0;
            for shift in (0..64).step_by(7) {
                let (first, tail) = rest.split_first()?;
                *rest = tail;
                value |= u64::from(first & 0x7F) << shift;
                if first & 0x80 == 0 {
                    return Some(value);
                }
            }
            None
        }
        fn take<'a>(rest: &mut &'a [u8], length: usize) -> Option<&'a [u8]> {
            let (value, tail) = rest.split_at_checked(length)?;
            *rest = tail;
            Some(value)
        }
        let mut fields = Vec::new();
        while let Some(key) = read(&mut rest) {
            let value = match key & 7 {
                0 => read(&mut rest).map(Value::Number),
                1 => take(&mut rest, 8).map(Value::Bytes),
                2 => read(&mut rest)
                    .and_then(|length| take(&mut rest, usize::try_from(length).ok()?))
                    .map(Value::Bytes),
                5 => take(&mut rest, 4).map(Value::Bytes),
                _ => None,
            };
            let Some(value) = value else { break };
            fields.push((key >> 3, value));
        }
        fields
    }

    pub fn read(message: &[u8]) -> Option<FromRadio> {
        for (field, value) in fields(message) {
            match (field, value) {
                (7, Value::Number(id)) => return Some(FromRadio::Ready(id as u32)),
                (2, Value::Bytes(packet)) => return data(packet).map(FromRadio::Data),
                _ => {}
            }
        }
        None
    }

    fn data(packet: &[u8]) -> Option<Vec<u8>> {
        let data = fields(packet).into_iter().find_map(|f| match f {
            (4, Value::Bytes(data)) => Some(data),
            _ => None,
        })?;
        let mut ours = false;
        let mut payload = None;
        for field in fields(data) {
            match field {
                (1, Value::Number(port)) => ours = port == PORT,
                (2, Value::Bytes(bytes)) => payload = Some(bytes.to_vec()),
                _ => {}
            }
        }
        payload.filter(|_| ours)
    }

    /// Trennt den Strom des Geraets in Nachrichten. Dazwischen steht manchmal
    /// Text zur Fehlersuche.
    #[derive(Default)]
    pub struct Decoder(Vec<u8>);

    impl Decoder {
        pub fn add(&mut self, bytes: &[u8]) -> Vec<Vec<u8>> {
            self.0.extend(bytes);
            let mut messages = Vec::new();
            loop {
                let start = self.0.iter().position(|b| *b == START[0]);
                self.0.drain(..start.unwrap_or(self.0.len()));
                let [_, second, high, low, rest @ ..] = self.0.as_slice() else {
                    break;
                };
                let length = usize::from(u16::from_be_bytes([*high, *low]));
                if *second != START[1] || length > MAX_MESSAGE {
                    self.0.drain(..1);
                    continue;
                }
                if rest.len() < length {
                    break;
                }
                messages.push(rest[..length].to_vec());
                self.0.drain(..4 + length);
            }
            messages
        }
    }

    #[cfg(test)]
    mod tests {
        use super::*;

        #[test]
        fn eigene_nachrichten_lassen_sich_lesen() {
            // Vom Geraet kommt das Paket in Feld 2 statt 1, sonst gleich.
            let mut message = send(b"Paket", 7);
            message[0] = 2 << 3 | 2;
            assert_eq!(read(&message), Some(FromRadio::Data(b"Paket".to_vec())));
            // Abgeschnittenes und Fremdes stoert nicht.
            for end in 0..message.len() {
                assert_eq!(read(&message[..end]), None);
            }
            let mut ready = Vec::new();
            number(7, 9, &mut ready);
            assert_eq!(read(&ready), Some(FromRadio::Ready(9)));
        }

        #[test]
        fn der_strom_darf_zerstueckelt_und_verrauscht_sein() {
            let mut stream = b"INFO start\x94\x00".to_vec();
            stream.extend(frame(b"eins"));
            stream.extend([0x94, 0xC3, 0xFF, 0xFF]);
            stream.extend(frame(b"zwei"));
            let mut decoder = Decoder::default();
            let found: Vec<_> = stream.chunks(3).flat_map(|c| decoder.add(c)).collect();
            assert_eq!(found, [b"eins", b"zwei"]);
        }
    }
}

/// KISS und AX.25: So sprechen Programme mit einem Packet-Radio-Modem.
mod ax25 {
    const END: u8 = 0xC0;
    const ESCAPE: u8 = 0xDB;
    /// Empfaenger und Absender. Beide sagen nur, dass es Simul ist: Eine eigene
    /// Kennung machte jede Station verfolgbar.
    const NAME: &[u8; 6] = b"SIMUL ";
    const HEADER: usize = 16;
    const MAX_FRAME: usize = 512;

    fn header() -> Vec<u8> {
        let mut out = Vec::with_capacity(HEADER);
        for last in [0, 1] {
            out.extend(NAME.map(|c| c << 1));
            out.push(0x60 | last);
        }
        // Rahmen ohne Verbindung, kein hoeheres Protokoll.
        out.extend([0x03, 0xF0]);
        out
    }

    pub fn encode(data: &[u8]) -> Vec<u8> {
        let mut out = vec![END, 0];
        for byte in header().iter().chain(data) {
            match *byte {
                END => out.extend([ESCAPE, 0xDC]),
                ESCAPE => out.extend([ESCAPE, 0xDD]),
                byte => out.push(byte),
            }
        }
        out.push(END);
        out
    }

    #[derive(Default)]
    pub struct Decoder {
        frame: Vec<u8>,
        escaped: bool,
    }

    impl Decoder {
        pub fn add(&mut self, bytes: &[u8]) -> Vec<Vec<u8>> {
            let mut found = Vec::new();
            for byte in bytes {
                match (*byte, self.escaped) {
                    (END, _) => {
                        self.escaped = false;
                        found.extend(content(&std::mem::take(&mut self.frame)));
                    }
                    (ESCAPE, false) => self.escaped = true,
                    (byte, escaped) => {
                        self.escaped = false;
                        let byte = match (byte, escaped) {
                            (0xDC, true) => END,
                            (0xDD, true) => ESCAPE,
                            _ => byte,
                        };
                        // Ueberlanges wird am Ende verworfen.
                        if self.frame.len() <= MAX_FRAME {
                            self.frame.push(byte);
                        }
                    }
                }
            }
            found
        }
    }

    fn content(frame: &[u8]) -> Option<Vec<u8>> {
        let (kind, frame) = frame.split_first()?;
        // Das untere Halbbyte 0 heisst Daten, das obere nennt den Anschluss.
        if kind & 0x0F != 0 || frame.len() <= HEADER || frame.len() >= MAX_FRAME {
            return None;
        }
        let (head, data) = frame.split_at(HEADER);
        let ours = head[..6] == NAME.map(|c| c << 1) && head[14..] == [0x03, 0xF0];
        ours.then(|| data.to_vec())
    }

    #[cfg(test)]
    mod tests {
        use super::*;

        #[test]
        fn hin_und_zurueck_mit_sonderzeichen() {
            let data = [1, END, ESCAPE, 0xDC, 0xDD, 0];
            let mut stream = encode(&data);
            stream.extend(encode(b"zwei"));
            let mut decoder = Decoder::default();
            let found: Vec<_> = stream.chunks(2).flat_map(|c| decoder.add(c)).collect();
            assert_eq!(found, [data.to_vec(), b"zwei".to_vec()]);
        }

        #[test]
        fn fremde_stationen_werden_uebergangen() {
            let mut other = encode(b"x");
            other[2] ^= 2;
            assert!(Decoder::default().add(&other).is_empty());
            assert!(Decoder::default().add(&[END, 0, 1, END]).is_empty());
        }
    }
}

#[cfg(test)]
mod tests {
    use tokio::net::TcpListener;

    use super::{
        super::{
            net::{tests::until, Ways},
            packet::{tests::packet, Priority},
        },
        *,
    };

    #[test]
    fn grosse_pakete_kommen_auch_durcheinander_an() {
        let mut large = packet(Priority::Text, 1);
        large.body = (0..900u32).map(|n| (n * 7) as u8).collect();
        let mut frames = split(&large, LORA.frame);
        assert_eq!(frames.len(), 5);
        assert!(frames.iter().all(|f| f.len() <= LORA.frame));
        frames.reverse();
        let mut joiner = Joiner::default();
        let last = frames.pop().unwrap();
        for frame in &frames {
            assert_eq!(joiner.add(frame), None);
            assert_eq!(joiner.add(frame), None);
        }
        assert_eq!(joiner.add(&last), Some(large.clone()));
        assert!(joiner.0.is_empty());
        // Ein vertauschtes Teil ergibt kein Paket.
        let mut wrong = split(&large, LORA.frame);
        wrong[1][50] ^= 1;
        assert!(wrong.iter().all(|f| joiner.add(f).is_none()));
    }

    #[tokio::test(start_paused = true)]
    async fn eigenes_wird_wiederholt_bis_es_alle_haben() {
        let net = Net::new(None);
        let (_keep, incoming) = mpsc::channel(4);
        let (outgoing, mut sent) = mpsc::channel(64);
        let radio = net.clone();
        tokio::spawn(async move { run(&radio, Way::Lora, LORA, incoming, outgoing).await });
        tokio::task::yield_now().await;
        let own = packet(Priority::Text, 1);
        let foreign = packet(Priority::Text, 2);
        net.publish(own.clone());
        net.receive(foreign, Way::Lan);
        tokio::time::sleep(Duration::from_secs(60 * 60)).await;
        let mut count = [0; 2];
        while let Ok(frame) = sent.try_recv() {
            count[usize::from(frame[6] - 1)] += 1;
        }
        assert_eq!(count, [3, 1]);
        net.settle(&own.id());
        tokio::time::sleep(Duration::from_secs(3 * 60 * 60)).await;
        assert!(sent.try_recv().is_err());
    }

    /// Ein Kanal, auf dem jede Station alle anderen hoert.
    async fn channel() -> String {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let address = listener.local_addr().unwrap().to_string();
        let (air, _) = broadcast::channel::<(u16, Vec<u8>)>(64);
        tokio::spawn(async move {
            while let Ok((stream, from)) = listener.accept().await {
                let (mut reader, mut writer) = stream.into_split();
                let (air, mut heard) = (air.clone(), air.subscribe());
                tokio::spawn(async move {
                    let mut buffer = [0; 2048];
                    while let Ok(length @ 1..) = reader.read(&mut buffer).await {
                        let _ = air.send((from.port(), buffer[..length].to_vec()));
                    }
                });
                tokio::spawn(async move {
                    while let Ok((sender, bytes)) = heard.recv().await {
                        if sender != from.port() && writer.write_all(&bytes).await.is_err() {
                            break;
                        }
                    }
                });
            }
        });
        address
    }

    #[tokio::test]
    async fn zwei_stationen_am_funkmodem() {
        let address = channel().await;
        let [a, b] = [(); 2].map(|()| Net::new(None));
        for net in [&a, &b] {
            net.configure(Some(&Ways {
                modem: Some(address.clone()),
                ..Default::default()
            }));
        }
        until("bereit", || {
            [&a, &b]
                .iter()
                .all(|n| n.status().ways == [(Way::Modem, WayState::Ready)])
        })
        .await;
        tokio::time::sleep(Duration::from_millis(200)).await;
        a.publish(packet(Priority::Help, 0xC0));
        until("gehoert", || b.status().foreign == 1).await;
    }
}
