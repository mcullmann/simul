//! Hoert im Raum fuer Rueckfragen staendig mit und reicht jede Nachricht des
//! Empfaengers sofort an Claude weiter. Sprachnachrichten wandelt er vorher
//! lokal in Text um. Laeuft als Dienst auf einem eigenen Rechner und oeffnet
//! keinen Zugang von aussen. Kein Teil der App. Anleitung: docs/rueckfragen.md.
//!
//! Zusaetzlich zu den RUECKFRAGE_-Variablen:
//!   BRIEFTRAEGER_URL, BRIEFTRAEGER_TOKEN   API-Ausloeser der geplanten Aufgabe
//!   BRIEFTRAEGER_ORDNER                    Ablage der Sitzung (lokale Platte)
//!   BRIEFTRAEGER_WHISPER, BRIEFTRAEGER_MODELL   whisper-cli und Modelldatei
//!
//! Inhalte und Zugangsdaten stehen nie im Protokoll.

mod bot;

use std::{
    fs,
    path::{Path, PathBuf},
    process::{Command, ExitCode},
    time::{Duration, SystemTime, UNIX_EPOCH},
};

use bot::{raum_finden, variable, verbinden, verlauf_ab, vertrauenswuerdig, Ergebnis, Umgebung};
use matrix_sdk::{
    config::SyncSettings,
    deserialized_responses::TimelineEvent,
    media::{MediaFormat, MediaRequestParameters},
    reqwest,
    room::MessagesOptions,
    ruma::{
        events::{
            reaction::ReactionEventContent, relation::Annotation, room::message::MessageType,
        },
        EventId, OwnedEventId,
    },
    Client, Room,
};
use serde_json::{json, Value};

/// Bis hierher ist alles weitergereicht.
const MARKE: &[u8] = b"brieftraeger.marke";
/// Die zuletzt gestellte Frage; nur Fragen schickt der Bot ohne Bezug.
const LETZTE_FRAGE: &[u8] = b"brieftraeger.letzte-frage";
/// So lange darf der Schluessel zu einer Nachricht auf sich warten lassen.
const GEDULD: Duration = Duration::from_secs(120);
/// Die Schnittstelle nimmt hoechstens 65536 Zeichen, Rahmen eingerechnet.
const HOECHSTLAENGE: usize = 50_000;

struct Ziel {
    url: String,
    token: String,
    http: reqwest::Client,
}

struct Sprache {
    whisper: String,
    modell: String,
}

#[tokio::main(flavor = "current_thread")]
async fn main() -> ExitCode {
    // Der Dienst startet nach einem Fehler neu (systemd), die Marke bleibt.
    match dienst().await {
        Ok(()) => ExitCode::SUCCESS,
        Err(fehler) => {
            eprintln!("Fehler: {fehler}");
            ExitCode::FAILURE
        }
    }
}

async fn dienst() -> Ergebnis<()> {
    let umgebung = Umgebung::lesen()?;
    let url = variable("BRIEFTRAEGER_URL")?;
    if !url.starts_with("https://api.anthropic.com/") && !url.starts_with("http://127.0.0.1:") {
        return Err("BRIEFTRAEGER_URL muss mit https://api.anthropic.com/ beginnen".into());
    }
    let ziel = Ziel {
        url,
        token: variable("BRIEFTRAEGER_TOKEN")?,
        http: reqwest::Client::builder()
            .timeout(Duration::from_secs(60))
            .build()?,
    };
    let sprache = match (
        variable("BRIEFTRAEGER_WHISPER"),
        variable("BRIEFTRAEGER_MODELL"),
    ) {
        (Ok(whisper), Ok(modell)) => Some(Sprache { whisper, modell }),
        _ => None,
    };
    let ordner = PathBuf::from(variable("BRIEFTRAEGER_ORDNER")?);
    fs::create_dir_all(&ordner)?;

    let client = verbinden(&umgebung, "Brieftraeger", &ordner).await?;
    println!("Verbunden, Sprachnachrichten: {}", sprache.is_some());
    loop {
        if let Some(raum) = raum_finden(&client, &umgebung) {
            nachsehen(&client, &raum, &umgebung, &ziel, sprache.as_ref()).await?;
        }
        client
            .sync_once(SyncSettings::new().timeout(Duration::from_secs(30)))
            .await?;
    }
}

/// Reicht alles weiter, was seit der Marke kam. Die Marke rueckt erst nach
/// dem Weiterreichen vor, damit ein Ausfall nichts verschluckt.
async fn nachsehen(
    client: &Client,
    raum: &Room,
    umgebung: &Umgebung,
    ziel: &Ziel,
    sprache: Option<&Sprache>,
) -> Ergebnis<()> {
    let speicher = client.state_store();
    let mut optionen = MessagesOptions::backward();
    optionen.limit = 1u32.into();
    let neueste = raum.messages(optionen).await?.chunk;
    let Some(neueste) = neueste.first().and_then(|e| e.event_id()) else {
        return Ok(());
    };
    let Some(marke) = speicher.get_custom_value(MARKE).await? else {
        // Erster Start: Aelteres wurde nicht fuer diesen Dienst geschrieben.
        speicher
            .set_custom_value(MARKE, neueste.as_bytes().to_vec())
            .await?;
        return Ok(());
    };
    let marke = EventId::parse(String::from_utf8(marke)?)?;
    if marke == neueste {
        return Ok(());
    }

    for ereignis in verlauf_ab(raum, &marke).await? {
        let Some(kennung) = ereignis.event_id().map(ToOwned::to_owned) else {
            continue;
        };
        if ereignis.sender().as_deref() == client.user_id() && ist_frage(&ereignis) {
            speicher
                .set_custom_value(LETZTE_FRAGE, kennung.as_bytes().to_vec())
                .await?;
        }
        if ereignis.sender().as_ref() == Some(&umgebung.empfaenger)
            && !bearbeiten(client, raum, &ereignis, &kennung, ziel, sprache).await?
        {
            // Der Schluessel fehlt noch: spaeter hier weitermachen.
            return Ok(());
        }
        speicher
            .set_custom_value(MARKE, kennung.as_bytes().to_vec())
            .await?;
    }
    Ok(())
}

fn ist_frage(ereignis: &TimelineEvent) -> bool {
    let Ok(roh) = ereignis.raw().deserialize_as_unchecked::<Value>() else {
        return false;
    };
    matches!(
        roh["type"].as_str(),
        Some("m.room.message" | "m.room.encrypted")
    ) && roh["content"]["m.relates_to"].is_null()
}

/// `false`, wenn die Nachricht noch nicht lesbar ist und warten soll.
async fn bearbeiten(
    client: &Client,
    raum: &Room,
    ereignis: &TimelineEvent,
    kennung: &OwnedEventId,
    ziel: &Ziel,
    sprache: Option<&Sprache>,
) -> Ergebnis<bool> {
    let roh: Value = ereignis.raw().deserialize_as_unchecked()?;
    let inhalt = &roh["content"];
    let art = roh["type"].as_str().unwrap_or_default();
    let nachricht = matches!(art, "m.room.message" | "m.room.encrypted");
    if !nachricht || inhalt.as_object().is_none_or(|i| i.is_empty()) {
        return Ok(true);
    }
    if art == "m.room.encrypted" {
        let gesendet = Duration::from_millis(roh["origin_server_ts"].as_u64().unwrap_or(0));
        let alter = SystemTime::now()
            .duration_since(UNIX_EPOCH)?
            .saturating_sub(gesendet);
        if alter < GEDULD {
            return Ok(false);
        }
        bot::notiz(
            raum,
            kennung,
            "Das konnte ich nicht entschlüsseln. Bitte noch einmal senden.",
        )
        .await?;
        return Ok(true);
    }
    if !vertrauenswuerdig(ereignis) {
        let text = "Nicht weitergereicht: Dein Gerät ist nicht verifiziert oder die Nachricht \
                    war nicht verschlüsselt.";
        bot::notiz(raum, kennung, text).await?;
        return Ok(true);
    }

    let bezug = &inhalt["m.relates_to"];
    let bearbeitet = bezug["rel_type"] == "m.replace";
    let kern = if bearbeitet {
        &inhalt["m.new_content"]
    } else {
        inhalt
    };
    let (text, quelle) = match kern["msgtype"].as_str() {
        Some("m.text" | "m.emote") => {
            (kern["body"].as_str().unwrap_or_default().to_owned(), "text")
        }
        Some("m.audio") => {
            let Some(sprache) = sprache else {
                bot::notiz(
                    raum,
                    kennung,
                    "Sprachnachrichten sind hier nicht eingerichtet.",
                )
                .await?;
                return Ok(true);
            };
            match abhoeren(client, kern, sprache).await {
                Ok(text) if !text.is_empty() => (text, "sprache"),
                ergebnis => {
                    if let Err(fehler) = ergebnis {
                        eprintln!("Sprachnachricht nicht umgewandelt: {fehler}");
                    }
                    bot::notiz(
                        raum,
                        kennung,
                        "Die Sprachnachricht konnte ich nicht verstehen.",
                    )
                    .await?;
                    return Ok(true);
                }
            }
        }
        _ => {
            bot::notiz(
                raum,
                kennung,
                "Ich kann nur Text und Sprachnachrichten weiterreichen.",
            )
            .await?;
            return Ok(true);
        }
    };
    if text.chars().count() > HOECHSTLAENGE {
        bot::notiz(raum, kennung, "Die Nachricht ist zu lang. Bitte aufteilen.").await?;
        return Ok(true);
    }

    let auf = if bezug["rel_type"] == "m.thread" || bearbeitet {
        bezug["event_id"].as_str()
    } else {
        bezug["m.in_reply_to"]["event_id"].as_str()
    };
    let letzte_frage = client.state_store().get_custom_value(LETZTE_FRAGE).await?;
    let auftrag = json!({
        "kennung": kennung,
        "art": quelle,
        "bearbeitet": bearbeitet,
        "text": text,
        "bezieht_sich_auf": match auf {
            Some(auf) => bezugstext(raum, auf).await,
            None => Value::Null,
        },
        "letzte_frage": match letzte_frage {
            Some(frage) => bezugstext(raum, &String::from_utf8(frage)?).await,
            None => Value::Null,
        },
    });
    weiterreichen(ziel, &auftrag).await?;
    if quelle == "sprache" {
        bot::notiz(raum, kennung, &format!("Verstanden habe ich: {text}")).await?;
    }
    // Das Auge zeigt: angekommen und weitergereicht.
    let auge = ReactionEventContent::new(Annotation::new(kennung.clone(), "👀".to_owned()));
    let _ = raum.send(auge).await;
    println!("Weitergereicht ({quelle})");
    Ok(true)
}

/// Kennung und Text der Nachricht, auf die sich eine andere bezieht.
async fn bezugstext(raum: &Room, kennung: &str) -> Value {
    let mut text = Value::Null;
    if let Ok(id) = EventId::parse(kennung) {
        if let Ok(ereignis) = raum.event(&id, None).await {
            if let Ok(roh) = ereignis.raw().deserialize_as_unchecked::<Value>() {
                let body = roh["content"]["body"].as_str().unwrap_or_default();
                text = body.chars().take(1000).collect::<String>().into();
            }
        }
    }
    json!({ "kennung": kennung, "text": text })
}

async fn weiterreichen(ziel: &Ziel, auftrag: &Value) -> Ergebnis<()> {
    let mut pause = 5;
    loop {
        let antwort = ziel
            .http
            .post(&ziel.url)
            .bearer_auth(&ziel.token)
            .header("anthropic-version", "2026-10-21")
            .header("content-type", "application/json")
            .body(json!({ "text": auftrag.to_string() }).to_string())
            .send()
            .await;
        // Hier nur wiederholen, was sicher nicht angekommen ist: Jeder Aufruf,
        // der durchgeht, startet eine Sitzung. Bei allem anderen versucht es
        // der Dienst nach dem Neustart erneut; doppelte Auftraege erkennt
        // Claude an der Kennung.
        let warten = match antwort {
            Ok(antwort) if antwort.status().is_success() => return Ok(()),
            Ok(antwort) if matches!(antwort.status().as_u16(), 429 | 503) => antwort
                .headers()
                .get("retry-after")
                .and_then(|w| w.to_str().ok()?.parse().ok())
                .unwrap_or(pause),
            Ok(antwort) => {
                return Err(format!("Claude lehnt ab: HTTP {}", antwort.status().as_u16()).into())
            }
            Err(fehler) if fehler.is_connect() => pause,
            Err(fehler) => return Err(fehler.without_url().into()),
        };
        eprintln!("Claude gerade nicht erreichbar, neuer Versuch in {warten} s");
        tokio::time::sleep(Duration::from_secs(warten)).await;
        pause = (pause * 2).min(300);
    }
}

/// Laedt die Aufnahme, wandelt sie in 16-kHz-WAV und laesst Whisper zuhoeren.
/// Alles bleibt auf diesem Rechner, die Dateien werden danach geloescht.
async fn abhoeren(client: &Client, inhalt: &Value, sprache: &Sprache) -> Ergebnis<String> {
    let MessageType::Audio(audio) = serde_json::from_value(inhalt.clone())? else {
        return Err("keine Tonaufnahme".into());
    };
    let anfrage = MediaRequestParameters {
        source: audio.source,
        format: MediaFormat::File,
    };
    let daten = client.media().get_media_content(&anfrage, false).await?;

    let nanos = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos();
    let ordner = Ordner(std::env::temp_dir().join(format!("brieftraeger-{nanos}")));
    fs::create_dir(&ordner.0)?;
    let (roh, wav) = (ordner.0.join("aufnahme"), ordner.0.join("aufnahme.wav"));
    fs::write(&roh, daten)?;

    let mut ffmpeg = Command::new("ffmpeg");
    ffmpeg
        .args(["-nostdin", "-loglevel", "error", "-i"])
        .arg(&roh);
    ffmpeg.args(["-ar", "16000", "-ac", "1"]).arg(&wav);
    ausgabe(ffmpeg)?;
    let mut whisper = Command::new(&sprache.whisper);
    whisper.args(["-m", &sprache.modell, "-l", "auto", "-nt", "-np", "-f"]);
    whisper.arg(&wav);
    let text = ausgabe(whisper)?;
    Ok(text.split_whitespace().collect::<Vec<_>>().join(" "))
}

struct Ordner(PathBuf);

impl Drop for Ordner {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(Path::new(&self.0));
    }
}

/// Laesst ein Programm hoechstens zehn Minuten laufen und liefert seine Ausgabe.
fn ausgabe(befehl: Command) -> Ergebnis<String> {
    let name = befehl.get_program().to_string_lossy().into_owned();
    let mut begrenzt = Command::new("timeout");
    begrenzt.arg("600").arg(&name).args(befehl.get_args());
    // Whisper rechnet lange; der Dienst muss dabei nichts anderes tun.
    let ende = begrenzt.output().map_err(|e| format!("{name}: {e}"))?;
    if !ende.status.success() {
        return Err(format!("{name} endet mit {}", ende.status).into());
    }
    Ok(String::from_utf8_lossy(&ende.stdout).into_owned())
}
