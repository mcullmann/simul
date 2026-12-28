//! Ortsknoten fuer den Notfall-Betrieb: ein Rechner, der immer laeuft, Pakete
//! aufhebt und weitergibt. Er braucht kein Konto und kann nichts davon lesen.
//!
//! Bauen: `cargo build --release --example notfallknoten`

use std::{path::PathBuf, process::ExitCode};

use rust_lib_messenger::core::emergency::{addresses, Net, Ways, PORT};

const HELP: &str = "\
Ortsknoten fuer den Notfall-Betrieb von Simul

  --datei PFAD         Hier liegen die Pakete zwischen zwei Starts
  --lora RECHNER       Meshtastic-Geraet im Netz (Port 4403)
  --funkmodem RECHNER  KISS-Funkmodem, etwa Dire Wolf (Port 8001)
  --gegenstelle ADRESSE  Ein anderer Knoten, mehrfach moeglich (Port 47710)
  --ohne-wlan          Keine Geraete im eigenen Netz suchen
";

#[tokio::main(flavor = "current_thread")]
async fn main() -> ExitCode {
    let mut path = None;
    let mut ways = Ways {
        lan: true,
        relay: true,
        ..Default::default()
    };
    let mut args = std::env::args().skip(1);
    while let Some(arg) = args.next() {
        let mut value = || args.next();
        let known = match arg.as_str() {
            "--datei" => value().map(|v| path = Some(PathBuf::from(v))),
            "--lora" => value().map(|v| ways.lora = Some(v)),
            "--funkmodem" => value().map(|v| ways.modem = Some(v)),
            "--gegenstelle" => value().map(|v| ways.peers.push(v)),
            "--ohne-wlan" => {
                ways.lan = false;
                Some(())
            }
            _ => None,
        };
        if known.is_none() {
            eprint!("{HELP}");
            return ExitCode::from(2);
        }
    }
    let net = Net::new(path);
    net.configure(Some(&ways));
    println!(
        "Knoten laeuft. Im WLAN: {}, Port {PORT}",
        addresses().join(", ")
    );
    let mut changes = net.changes();
    let mut shown = String::new();
    loop {
        let status = net.status();
        let line = format!(
            "{} Pakete, Wege {:?}, verbunden {:?}",
            status.foreign, status.ways, status.links
        );
        if line != shown {
            println!("{line}");
            shown = line;
        }
        tokio::select! {
            _ = changes.changed() => {}
            _ = tokio::signal::ctrl_c() => break,
        }
    }
    net.save();
    ExitCode::SUCCESS
}
