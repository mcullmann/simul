//! Geraete im selben WLAN, auch ohne Internet: am Router ohne Leitung oder am
//! Hotspot eines Telefons.
//!
//! Jedes Geraet ruft in Abstaenden ins Netz. Von zweien, die sich hoeren, baut
//! das mit der kleineren Kennung die Verbindung auf. Der Ruf enthaelt nur die
//! Kennung dieses Starts und den Port, weder Namen noch Konto.

use std::{
    collections::BTreeSet,
    io,
    net::{IpAddr, Ipv4Addr, SocketAddr},
    sync::Arc,
    time::Duration,
};

use socket2::{Domain, Protocol, Socket, Type};
use tokio::{
    io::{AsyncReadExt, AsyncWriteExt},
    net::{TcpListener, TcpStream, UdpSocket},
    sync::mpsc,
};

use super::net::{Net, Way, WayState, MAX_FRAME};

/// Unter diesem Port nimmt Simul Verbindungen an, wenn er frei ist.
pub const PORT: u16 = 47710;
const CALL_PORT: u16 = 47711;
const GROUP: Ipv4Addr = Ipv4Addr::new(239, 255, 71, 17);
const CALL: &[u8] = b"SIMULNOT1";
const CALL_PAUSE: Duration = Duration::from_secs(6);
const CONNECT_WAIT: Duration = Duration::from_secs(8);
/// Von einem Geraet, das nichts mehr annimmt, ist nichts mehr zu erwarten.
const WRITE_WAIT: Duration = Duration::from_secs(30);

pub(super) async fn discover(net: Arc<Net>) {
    net.set_state(Way::Lan, WayState::Connecting);
    loop {
        if run(&net).await.is_err() {
            net.set_state(Way::Lan, WayState::Unavailable);
        }
        tokio::time::sleep(Duration::from_secs(10)).await;
    }
}

async fn listen() -> io::Result<TcpListener> {
    match TcpListener::bind((Ipv4Addr::UNSPECIFIED, PORT)).await {
        Ok(listener) => Ok(listener),
        Err(_) => TcpListener::bind((Ipv4Addr::UNSPECIFIED, 0)).await,
    }
}

fn call_socket() -> io::Result<UdpSocket> {
    let socket = Socket::new(Domain::IPV4, Type::DGRAM, Some(Protocol::UDP))?;
    // Laeuft Simul zweimal auf einem Rechner, sollen beide zuhoeren.
    socket.set_reuse_address(true)?;
    #[cfg(unix)]
    socket.set_reuse_port(true)?;
    socket.set_broadcast(true)?;
    socket.set_nonblocking(true)?;
    socket.bind(&SocketAddr::from((Ipv4Addr::UNSPECIFIED, CALL_PORT)).into())?;
    UdpSocket::from_std(socket.into())
}

/// Eigene Adressen mit der Rundrufadresse ihres Netzes.
fn networks() -> Vec<(Ipv4Addr, Option<Ipv4Addr>)> {
    let all = if_addrs::get_if_addrs().unwrap_or_default();
    all.into_iter()
        .filter_map(|interface| match interface.addr {
            if_addrs::IfAddr::V4(v4) => Some((v4.ip, v4.broadcast)),
            if_addrs::IfAddr::V6(_) => None,
        })
        .collect()
}

/// Adressen, unter denen andere dieses Geraet im WLAN erreichen.
pub fn addresses() -> Vec<String> {
    networks()
        .into_iter()
        .filter(|(ip, _)| !ip.is_loopback() && !ip.is_link_local())
        .map(|(ip, _)| ip.to_string())
        .collect()
}

async fn run(net: &Arc<Net>) -> io::Result<()> {
    let listener = listen().await?;
    let port = listener.local_addr()?.port();
    let calls = call_socket()?;
    *net.port.lock().unwrap() = Some(port);
    net.set_state(Way::Lan, WayState::Ready);
    net.touch();
    let mut call = CALL.to_vec();
    call.extend(net.node.to_be_bytes());
    call.extend(port.to_be_bytes());
    let mut joined = BTreeSet::new();
    let mut pause = tokio::time::interval(CALL_PAUSE);
    let mut buffer = [0; 64];
    // Endet mit dieser Aufgabe, also auch beim Abschalten.
    let mut links = tokio::task::JoinSet::new();
    let mut connecting = BTreeSet::new();
    loop {
        tokio::select! {
            accepted = listener.accept() => {
                // Ein einzelner Fehlversuch beendet den Dienst nicht.
                if let Ok((stream, _)) = accepted {
                    let net = net.clone();
                    links.spawn(async move { talk(&net, stream).await; 0 });
                } else {
                    tokio::time::sleep(Duration::from_millis(200)).await;
                }
            }
            Some(ended) = links.join_next() => {
                if let Ok(node) = ended {
                    connecting.remove(&node);
                }
            }
            _ = pause.tick() => shout(&calls, &call, &mut joined).await,
            heard = calls.recv_from(&mut buffer) => {
                let Ok((length, from)) = heard else {
                    // Windows meldet hier, dass ein frueherer Ruf niemanden traf.
                    tokio::time::sleep(Duration::from_millis(200)).await;
                    continue;
                };
                let Some((node, port)) = read_call(&buffer[..length]) else { continue };
                if node == net.node || net.is_linked(node) {
                    continue;
                }
                if net.node > node {
                    // Der andere baut auf. Vielleicht hoert er unsere Rufe nicht.
                    let _ = calls.send_to(&call, from).await;
                } else if connecting.insert(node) {
                    let net = net.clone();
                    let target = SocketAddr::new(from.ip(), port);
                    links.spawn(async move {
                        connect(&net, target).await;
                        node
                    });
                }
            }
        }
    }
}

/// Ruft in jedes Netz, an dem das Geraet haengt. Ohne Internet gibt es keinen
/// Standardweg, deshalb zaehlt jede Schnittstelle einzeln.
async fn shout(calls: &UdpSocket, call: &[u8], joined: &mut BTreeSet<Ipv4Addr>) {
    for (ip, broadcast) in networks() {
        if !joined.contains(&ip) && calls.join_multicast_v4(GROUP, ip).is_ok() {
            joined.insert(ip);
        }
        if let Some(target) = broadcast {
            let _ = calls.send_to(call, (target, CALL_PORT)).await;
        }
        let socket = socket2::SockRef::from(calls);
        if socket.set_multicast_if_v4(&ip).is_ok() {
            let _ = calls.send_to(call, (GROUP, CALL_PORT)).await;
        }
    }
}

fn read_call(bytes: &[u8]) -> Option<(u64, u16)> {
    let rest = bytes.strip_prefix(CALL)?;
    let node = u64::from_be_bytes(rest.get(..8)?.try_into().ok()?);
    let port = u16::from_be_bytes(rest.get(8..10)?.try_into().ok()?);
    (port != 0).then_some((node, port))
}

/// Haelt die Verbindung zu einer festen Gegenstelle.
pub(super) async fn keep_connected(net: Arc<Net>, address: String) {
    let mut pause = Duration::from_secs(5);
    loop {
        let started = tokio::time::Instant::now();
        if let Ok(targets) = tokio::net::lookup_host(with_port(&address, PORT)).await {
            for target in targets.take(4) {
                if connect(&net, target).await {
                    break;
                }
            }
        }
        // Hielt die Verbindung, war es nur eine Unterbrechung.
        pause = if started.elapsed() > Duration::from_secs(60) {
            Duration::from_secs(5)
        } else {
            (pause * 2).min(Duration::from_secs(120))
        };
        tokio::time::sleep(pause).await;
    }
}

/// Ergaenzt den ueblichen Port, wenn keiner dabeisteht.
pub(super) fn with_port(address: &str, port: u16) -> String {
    let address = address.trim();
    if let Ok(ip) = address.parse::<IpAddr>() {
        return SocketAddr::new(ip, port).to_string();
    }
    match address.rsplit_once(':') {
        Some((_, given)) if given.parse::<u16>().is_ok() => address.to_owned(),
        _ => format!("{address}:{port}"),
    }
}

/// `true`, wenn eine Verbindung zustande kam. Kehrt nach ihrem Ende zurueck.
async fn connect(net: &Arc<Net>, target: SocketAddr) -> bool {
    let attempt = tokio::time::timeout(CONNECT_WAIT, TcpStream::connect(target));
    match attempt.await {
        Ok(Ok(stream)) => {
            talk(net, stream).await;
            true
        }
        _ => false,
    }
}

async fn talk(net: &Net, stream: TcpStream) {
    let _ = stream.set_nodelay(true);
    let (mut reader, mut writer) = stream.into_split();
    let (to_net, incoming) = mpsc::channel(16);
    let (outgoing, mut from_net) = mpsc::channel::<Vec<u8>>(16);
    let read = async {
        loop {
            let Ok(length) = reader.read_u16().await else {
                break;
            };
            let mut frame = vec![0; length.into()];
            if frame.len() > MAX_FRAME || reader.read_exact(&mut frame).await.is_err() {
                break;
            }
            if to_net.send(frame).await.is_err() {
                break;
            }
        }
    };
    let write = async {
        while let Some(frame) = from_net.recv().await {
            let mut bytes = (frame.len() as u16).to_be_bytes().to_vec();
            bytes.extend(frame);
            let sent = tokio::time::timeout(WRITE_WAIT, writer.write_all(&bytes)).await;
            if !matches!(sent, Ok(Ok(()))) {
                break;
            }
        }
    };
    tokio::select! {
        () = read => {}
        () = write => {}
        () = net.run_link(Way::Lan, incoming, outgoing) => {}
    }
}

#[cfg(test)]
mod tests {
    use super::{
        super::{
            net::{tests::until, Ways},
            packet::{tests::packet, Priority},
        },
        *,
    };

    #[tokio::test]
    async fn geraete_finden_sich_selbst_und_gleichen_ab() {
        let [a, b] = [(); 2].map(|()| Net::new(None));
        let ways = Ways {
            lan: true,
            ..Default::default()
        };
        a.publish(packet(Priority::Text, 1));
        a.configure(Some(&ways));
        b.configure(Some(&ways));
        until("gefunden", || b.status().foreign == 1).await;
        until("je eine Verbindung", || {
            a.status().links == [(Way::Lan, 1)] && b.status().links == [(Way::Lan, 1)]
        })
        .await;
        // Abschalten trennt sofort.
        a.configure(None);
        until("getrennt", || b.status().links.is_empty()).await;
        assert!(!a.status().running);
        b.configure(None);
    }

    #[tokio::test]
    async fn feste_gegenstelle_und_unsinn_am_port() {
        let server = Net::new(None);
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let address = listener.local_addr().unwrap();
        let accepting = server.clone();
        tokio::spawn(async move {
            while let Ok((stream, _)) = listener.accept().await {
                let net = accepting.clone();
                tokio::spawn(async move { talk(&net, stream).await });
            }
        });
        // Ein Browser oder Portscanner bringt nichts durcheinander.
        let mut noise = TcpStream::connect(address).await.unwrap();
        noise.write_all(b"GET / HTTP/1.1\r\n\r\n").await.unwrap();
        let mut rest = Vec::new();
        let _ = tokio::time::timeout(Duration::from_secs(5), noise.read_to_end(&mut rest))
            .await
            .expect("Verbindung wird beendet");

        let client = Net::new(None);
        client.publish(packet(Priority::Alive, 1));
        client.configure(Some(&Ways {
            peers: vec![address.to_string()],
            ..Default::default()
        }));
        until("uebertragen", || server.status().foreign == 1).await;
        client.configure(None);
    }

    #[test]
    fn der_port_wird_ergaenzt() {
        assert_eq!(with_port(" knoten.lan ", 1), "knoten.lan:1");
        assert_eq!(with_port("knoten.lan:9", 1), "knoten.lan:9");
        assert_eq!(with_port("192.168.4.1", 1), "192.168.4.1:1");
        assert_eq!(with_port("fe80::1", 1), "[fe80::1]:1");
    }

    #[test]
    fn nur_eigene_rufe_zaehlen() {
        let mut call = CALL.to_vec();
        call.extend(7u64.to_be_bytes());
        call.extend(80u16.to_be_bytes());
        assert_eq!(read_call(&call), Some((7, 80)));
        assert_eq!(read_call(&call[..12]), None);
        assert_eq!(read_call(b"M-SEARCH * HTTP/1.1"), None);
    }
}
