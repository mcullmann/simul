//! Prueft den Dienst `brieftraeger` (rust/examples) als eigenen Prozess gegen
//! den lokalen Testserver. Claude, ffmpeg und Whisper sind hier Attrappen.
#![recursion_limit = "256"]

mod common;

use std::{
    io::{Read, Write},
    net::TcpListener,
    os::unix::fs::PermissionsExt,
    path::{Path, PathBuf},
    process::{Child, Command, Stdio},
    sync::{Arc, Mutex},
};

use common::{eventually, homeserver, new_account, register_test_user, temp_dir, unique};
use serde_json::Value;

type Auftraege = Arc<Mutex<Vec<Value>>>;

/// Nimmt Aufrufe an wie die Schnittstelle fuer geplante Aufgaben. Der erste
/// wird mit 503 abgewiesen, der Dienst muss ihn wiederholen.
fn claude_attrappe() -> (String, Auftraege) {
    let server = TcpListener::bind("127.0.0.1:0").unwrap();
    let url = format!("http://{}/fire", server.local_addr().unwrap());
    let auftraege = Auftraege::default();
    let ablage = auftraege.clone();
    std::thread::spawn(move || {
        for (nummer, verbindung) in server.incoming().enumerate() {
            let mut verbindung = verbindung.unwrap();
            let mut daten = Vec::new();
            let mut stueck = [0; 4096];
            let koerper = loop {
                let n = verbindung.read(&mut stueck).unwrap();
                daten.extend_from_slice(&stueck[..n]);
                let text = String::from_utf8_lossy(&daten).to_string();
                let Some((kopf, koerper)) = text.split_once("\r\n\r\n") else {
                    continue;
                };
                let kopf = kopf.to_lowercase();
                assert!(kopf.contains("authorization: bearer test-token"));
                let laenge: usize = kopf
                    .lines()
                    .find_map(|z| z.strip_prefix("content-length: "))
                    .unwrap()
                    .parse()
                    .unwrap();
                if koerper.len() >= laenge {
                    break koerper.to_owned();
                }
            };
            let status = if nummer == 0 {
                "503 Busy\r\nretry-after: 1"
            } else {
                let koerper: Value = serde_json::from_str(&koerper).unwrap();
                let auftrag = serde_json::from_str(koerper["text"].as_str().unwrap()).unwrap();
                ablage.lock().unwrap().push(auftrag);
                "200 OK"
            };
            let antwort =
                format!("HTTP/1.1 {status}\r\ncontent-length: 2\r\nconnection: close\r\n\r\n{{}}");
            verbindung.write_all(antwort.as_bytes()).unwrap();
        }
    });
    (url, auftraege)
}

fn skript(pfad: &Path, inhalt: &str) {
    std::fs::write(pfad, format!("#!/bin/sh\n{inhalt}\n")).unwrap();
    std::fs::set_permissions(pfad, std::fs::Permissions::from_mode(0o755)).unwrap();
}

struct Dienst(Child);

impl Drop for Dienst {
    fn drop(&mut self) {
        let _ = self.0.kill();
        let _ = self.0.wait();
    }
}

fn werkzeug(name: &str, umgebung: &[(&str, String)]) -> Command {
    let mut programm = std::env::current_exe().unwrap();
    programm.pop();
    programm.pop();
    let mut befehl = Command::new(programm.join("examples").join(name));
    befehl.envs(umgebung.iter().map(|(k, v)| (*k, v)));
    befehl
}

fn fragen(umgebung: &[(&str, String)], text: &str) -> String {
    let mut prozess = werkzeug("rueckfrage", umgebung)
        .args(["frage", "t1", "Farbwahl"])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    let mut eingabe = prozess.stdin.take().unwrap();
    eingabe.write_all(text.as_bytes()).unwrap();
    drop(eingabe);
    let ende = prozess.wait_with_output().unwrap();
    assert!(ende.status.success());
    String::from_utf8(ende.stdout).unwrap().trim().to_owned()
}

#[tokio::test(flavor = "multi_thread", worker_threads = 4)]
async fn reicht_text_antworten_und_sprache_weiter() {
    let (michael, _, name, _) = new_account("michael").await;
    let bot = unique("claude");
    register_test_user(&bot, "pw-test").await;
    let (url, auftraege) = claude_attrappe();
    let ordner: PathBuf = temp_dir("brieftraeger");
    skript(
        &ordner.join("ffmpeg"),
        "for z; do :; done; echo wav > \"$z\"",
    );
    skript(
        &ordner.join("whisper"),
        "echo ' Bitte die Farbe'; echo ' aendern.'",
    );
    let pfad = format!("{}:{}", ordner.display(), std::env::var("PATH").unwrap());
    let umgebung = [
        ("RUECKFRAGE_HOMESERVER", homeserver()),
        ("RUECKFRAGE_BENUTZER", bot),
        ("RUECKFRAGE_PASSWORT", "pw-test".to_owned()),
        ("RUECKFRAGE_SCHLUESSEL", "nur-ein-testschluessel".to_owned()),
        ("RUECKFRAGE_EMPFAENGER", format!("@{name}:matrix.test")),
        (
            "RUECKFRAGE_ORDNER",
            ordner.join("fragen").display().to_string(),
        ),
        ("BRIEFTRAEGER_URL", url),
        ("BRIEFTRAEGER_TOKEN", "test-token".to_owned()),
        (
            "BRIEFTRAEGER_ORDNER",
            ordner.join("dienst").display().to_string(),
        ),
        (
            "BRIEFTRAEGER_WHISPER",
            ordner.join("whisper").display().to_string(),
        ),
        ("BRIEFTRAEGER_MODELL", "attrappe".to_owned()),
        ("PATH", pfad),
    ];

    // Die erste Frage legt den Raum an.
    let frage = fragen(&umgebung, "Blau oder Gruen?");
    let raum = eventually("Einladung", || async {
        michael.rooms().await.into_iter().find(|r| r.is_invite)
    })
    .await
    .id;
    michael.join(&raum).await.unwrap();
    michael
        .send_text(&raum, "Vor dem Start", &[])
        .await
        .unwrap();
    eventually("Frage lesbar", || async {
        let _ = michael.load_older(&raum).await;
        let verlauf = michael.messages(&raum).await.ok()?;
        let gesendet = verlauf
            .iter()
            .any(|m| m.body == "Vor dem Start" && m.event_id.is_some());
        (gesendet
            && verlauf
                .iter()
                .any(|m| m.event_id.as_deref() == Some(&frage)))
        .then_some(())
    })
    .await;

    let starten = || {
        let prozess = werkzeug("brieftraeger", &umgebung)
            .stdout(Stdio::null())
            .spawn()
            .unwrap();
        Dienst(prozess)
    };
    let dienst = starten();
    eventually("Dienst bereit", || async {
        let marke = ordner.join("dienst/matrix-sdk-state.sqlite3");
        marke.exists().then_some(())
    })
    .await;
    // Bis die Marke steht, gilt eine Nachricht noch als "vor dem Start".
    tokio::time::sleep(std::time::Duration::from_secs(8)).await;

    // Diese Frage kann der Dienst lesen, er ist beim Senden schon angemeldet.
    let frage = fragen(&umgebung, "Rund oder eckig?");
    eventually("Zweite Frage lesbar", || async {
        let verlauf = michael.messages(&raum).await.ok()?;
        verlauf
            .iter()
            .any(|m| m.event_id.as_deref() == Some(&frage))
            .then_some(())
    })
    .await;
    michael
        .send_text(&raum, "Projekt Garten: Beete planen", &[])
        .await
        .unwrap();
    michael
        .send_reply(&raum, &frage, "Rund", &[])
        .await
        .unwrap();
    warten(&auftraege, 2).await;
    drop(dienst);

    // Was waehrend eines Ausfalls kommt, geht nicht verloren.
    let ton = ordner.join("ton.ogg");
    std::fs::write(&ton, b"kein echter Ton").unwrap();
    michael
        .send_voice(&raum, &ton, 1000, &[1, 2, 3], None)
        .await
        .unwrap();
    eventually("Aufnahme gesendet", || async {
        let verlauf = michael.messages(&raum).await.ok()?;
        verlauf.last()?.event_id.as_ref().map(|_| ())
    })
    .await;
    let _dienst = starten();
    warten(&auftraege, 3).await;

    let auftraege = auftraege.lock().unwrap().clone();
    assert_eq!(auftraege[0]["text"], "Projekt Garten: Beete planen");
    assert_eq!(auftraege[0]["art"], "text");
    assert_eq!(auftraege[0]["bezieht_sich_auf"], Value::Null);
    assert_eq!(auftraege[0]["letzte_frage"]["kennung"], frage.as_str());
    assert_eq!(auftraege[1]["text"], "Rund");
    assert_eq!(auftraege[1]["bezieht_sich_auf"]["kennung"], frage.as_str());
    let bezug = auftraege[1]["bezieht_sich_auf"]["text"].as_str().unwrap();
    assert!(bezug.contains("Rund oder eckig?"), "{bezug}");
    assert_eq!(auftraege[2]["text"], "Bitte die Farbe aendern.");
    assert_eq!(auftraege[2]["art"], "sprache");
    eventually("Verstanden-Notiz", || async {
        let verlauf = michael.messages(&raum).await.ok()?;
        verlauf
            .iter()
            .any(|m| {
                m.body
                    .contains("Verstanden habe ich: Bitte die Farbe aendern.")
            })
            .then_some(())
    })
    .await;
}

async fn warten(auftraege: &Auftraege, anzahl: usize) {
    eventually("Weitergereicht", || async {
        (auftraege.lock().unwrap().len() >= anzahl).then_some(())
    })
    .await;
}
