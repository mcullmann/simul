//! Stellt Rueckfragen aus einer Claude-Sitzung per Matrix zu und holt die
//! Antworten ab. Kein Teil der App. Anleitung: docs/rueckfragen.md.
//!
//! Aufruf (Text der Frage kommt ueber die Standardeingabe):
//!   rueckfrage frage    <vorgang> <thema>      gibt die Kennung der Frage aus
//!   rueckfrage antwort  <vorgang> <kennung>    gibt die Antwort aus; Ende-Code 3: noch keine
//!   rueckfrage erledigt <vorgang> <kennung>    schreibt eine kurze Notiz zur Frage
//!   rueckfrage melde    <vorgang> <kennung>    antwortet auf eine Nachricht des Empfaengers
//!   rueckfrage zuruecksetzen <vorgang>         ersetzt eine fremde Identitaet des Bot-Kontos
//!   rueckfrage abmelden <vorgang>              meldet das Geraet dieses Vorgangs ab
//!
//! Jeder Vorgang (Thread) ist ein eigenes Geraet des Bot-Kontos. Sein Zustand
//! liegt verschluesselt in RUECKFRAGE_ORDNER und uebersteht so einen neuen
//! Container. Zugangsdaten kommen nur aus der Umgebung und werden nie ausgegeben.

mod bot;

use std::{
    collections::BTreeMap,
    ffi::OsString,
    fs,
    io::{ErrorKind, Read},
    path::{Path, PathBuf},
    process::ExitCode,
    time::{Duration, SystemTime},
};

use bot::{raum_finden, verbinden, verlauf_ab, vertrauenswuerdig, Ergebnis, Umgebung};
use matrix_sdk::{
    deserialized_responses::TimelineEvent,
    ruma::{
        events::{
            reaction::ReactionEventContent,
            relation::Annotation,
            room::{member::MembershipState, message::RoomMessageEventContent},
            Mentions,
        },
        EventId, OwnedEventId, UserId,
    },
    Client,
};
use serde_json::Value;

const NOCH_KEINE_ANTWORT: u8 = 3;

#[tokio::main(flavor = "current_thread")]
async fn main() -> ExitCode {
    match ausfuehren().await {
        Ok(code) => code,
        Err(fehler) => {
            eprintln!("Fehler: {fehler}");
            ExitCode::FAILURE
        }
    }
}

async fn ausfuehren() -> Ergebnis<ExitCode> {
    let argumente: Vec<String> = std::env::args().skip(1).collect();
    let argumente: Vec<&str> = argumente.iter().map(String::as_str).collect();
    let vorgang = match argumente.as_slice() {
        ["frage", v, _] | ["antwort" | "erledigt" | "melde", v, _] | ["abmelden" | "zuruecksetzen", v] => *v,
        _ => {
            return Err(
                "Aufruf: rueckfrage frage <vorgang> <thema> | antwort <vorgang> \
                        <kennung> | erledigt <vorgang> <kennung> | melde <vorgang> <kennung> | zuruecksetzen <vorgang> | abmelden <vorgang>"
                    .into(),
            )
        }
    };
    if vorgang.is_empty()
        || !vorgang
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || "-_".contains(c))
    {
        return Err("Der Vorgang darf nur Buchstaben, Ziffern, - und _ enthalten".into());
    }

    let mut umgebung = Umgebung::lesen()?;
    umgebung.zuruecksetzen = argumente[0] == "zuruecksetzen";
    let ordner = bot::variable("RUECKFRAGE_ORDNER")
        .unwrap_or_else(|_| "/mnt/project-files/rueckfragen".to_owned());
    let ablage = Path::new(&ordner).join(vorgang);
    if !matches!(argumente[0], "frage" | "melde" | "zuruecksetzen") && !ablage.exists() {
        return Err("Zu diesem Vorgang gibt es keinen gespeicherten Zustand".into());
    }
    // SQLite vertraegt sich schlecht mit einem Netzlaufwerk. Gearbeitet wird
    // deshalb auf einer lokalen Kopie, die danach zurueckgeschrieben wird.
    let arbeit = Arbeitskopie::holen(&ablage)?;
    let client = verbinden(&umgebung, vorgang, &arbeit.0).await?;
    // Der Zustand wird auch nach einem Fehler gesichert: Mit dem Abgleich sind
    // Schluessel angekommen, die der Server kein zweites Mal liefert.
    let ergebnis = match argumente.as_slice() {
        ["frage", _, thema] => frage(&client, &umgebung, thema).await,
        ["antwort", _, kennung] => antwort(&client, &umgebung, kennung).await,
        ["erledigt", _, kennung] => {
            let text = "Erledigt, diese Frage braucht keine Antwort mehr.";
            notiz(&client, &umgebung, kennung, text).await
        }
        ["zuruecksetzen", _] => {
            println!("Das Bot-Konto ist eingerichtet");
            Ok(ExitCode::SUCCESS)
        }
        ["melde", _, kennung] => match eingabe() {
            Ok(text) => notiz(&client, &umgebung, kennung, &text).await,
            Err(fehler) => Err(fehler),
        },
        _ => {
            client.matrix_auth().logout().await?;
            client.pause().await?;
            fs::remove_dir_all(&ablage)?;
            println!("Abgemeldet");
            return Ok(ExitCode::SUCCESS);
        }
    };
    // Schliesst die Datenbank; erst danach ist die Kopie vollstaendig.
    client.pause().await?;
    arbeit.sichern(&ablage)?;
    ergebnis
}

/// Lokales Verzeichnis, das am Ende geloescht wird.
struct Arbeitskopie(PathBuf);

impl Arbeitskopie {
    fn holen(ablage: &Path) -> Ergebnis<Self> {
        let nanos = SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)?
            .as_nanos();
        let name = format!("rueckfrage-{}-{nanos}", std::process::id());
        let kopie = Self(std::env::temp_dir().join(name));
        if ablage.exists() {
            kopieren(ablage, &kopie.0)?;
        } else {
            fs::create_dir_all(&kopie.0)?;
        }
        Ok(kopie)
    }

    /// Schreibt erst daneben und tauscht dann, damit ein Abbruch den alten
    /// Stand nicht zerstoert.
    fn sichern(&self, ablage: &Path) -> Ergebnis<()> {
        let neu = ablage.with_extension("neu");
        let alt = ablage.with_extension("alt");
        for rest in [&neu, &alt] {
            if rest.exists() {
                fs::remove_dir_all(rest)?;
            }
        }
        kopieren(&self.0, &neu)?;
        if ablage.exists() {
            fs::rename(ablage, &alt)?;
        }
        fs::rename(&neu, ablage)?;
        if alt.exists() {
            fs::remove_dir_all(&alt)?;
        }
        Ok(())
    }
}

impl Drop for Arbeitskopie {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

/// Kopiert die Dateien der Datenbank. SQLite raeumt seine Nebendateien erst kurz
/// nach dem Schliessen weg, und eine Kopie von mittendrin waere unvollstaendig.
/// Deshalb zaehlt sie nur, wenn sich waehrenddessen nichts geaendert hat.
fn kopieren(von: &Path, nach: &Path) -> Ergebnis<()> {
    for _ in 0..50 {
        let vorher = inhalt(von)?;
        if nach.exists() {
            fs::remove_dir_all(nach)?;
        }
        fs::create_dir_all(nach)?;
        let kopiert = vorher.keys().try_for_each(|name| {
            // Nur der Inhalt: Rechte lassen sich auf dem Netzlaufwerk nicht immer setzen.
            fs::write(nach.join(name), fs::read(von.join(name))?)
        });
        match kopiert {
            Ok(()) if inhalt(von)? == vorher => return Ok(()),
            Err(fehler) if fehler.kind() != ErrorKind::NotFound => return Err(fehler.into()),
            _ => std::thread::sleep(Duration::from_millis(100)),
        }
    }
    Err("Die Datenbank kommt nicht zur Ruhe".into())
}

/// Name, Groesse und Aenderungszeit jeder Datei.
fn inhalt(ordner: &Path) -> Ergebnis<BTreeMap<OsString, (u64, SystemTime)>> {
    let mut dateien = BTreeMap::new();
    for eintrag in fs::read_dir(ordner)? {
        let eintrag = eintrag?;
        match eintrag.metadata() {
            Ok(daten) if daten.is_file() => {
                dateien.insert(eintrag.file_name(), (daten.len(), daten.modified()?));
            }
            Err(fehler) if fehler.kind() != ErrorKind::NotFound => return Err(fehler.into()),
            _ => {}
        }
    }
    Ok(dateien)
}

fn eingabe() -> Ergebnis<String> {
    let mut text = String::new();
    std::io::stdin().read_to_string(&mut text)?;
    if text.trim().is_empty() {
        return Err("Der Text kommt ueber die Standardeingabe und darf nicht leer sein".into());
    }
    Ok(text.trim().to_owned())
}

async fn frage(client: &Client, umgebung: &Umgebung, thema: &str) -> Ergebnis<ExitCode> {
    let text = eingabe()?;
    let raum = match raum_finden(client, umgebung) {
        Some(raum) => raum,
        None => client.create_dm(&umgebung.empfaenger).await?,
    };
    // Lieber gar nicht fragen als unverschluesselt.
    if !raum.latest_encryption_state().await?.is_encrypted() {
        return Err("Der Raum ist nicht verschluesselt, es wurde nichts gesendet".into());
    }
    let mitglied = raum.get_member(&umgebung.empfaenger).await?;
    let dabei = mitglied.is_some_and(|m| {
        matches!(
            m.membership(),
            MembershipState::Join | MembershipState::Invite
        )
    });
    if !dabei {
        raum.invite_user_by_id(&umgebung.empfaenger).await?;
    }

    let nachricht = RoomMessageEventContent::text_plain(format!(
        "❓ {thema}\n\n{}\n\nAntworte einfach hier. Sind mehrere Fragen offen, \
         antworte bitte direkt auf diese Nachricht.",
        text
    ))
    .add_mentions(Mentions::with_user_ids([umgebung.empfaenger.clone()]));
    let gesendet = raum.send(nachricht).await?;
    println!("{}", gesendet.response.event_id);
    Ok(ExitCode::SUCCESS)
}

async fn antwort(client: &Client, umgebung: &Umgebung, kennung: &str) -> Ergebnis<ExitCode> {
    let kennung = EventId::parse(kennung)?;
    let raum = raum_finden(client, umgebung).ok_or("Der Raum fuer Rueckfragen fehlt")?;
    let ich = client.user_id().ok_or("Nicht angemeldet")?;

    let verlauf = verlauf_ab(&raum, &kennung).await?;
    let gefunden = zuordnen(&verlauf, &kennung, ich, &umgebung.empfaenger);
    if gefunden.unlesbar > 0 {
        eprintln!(
            "{} Antwort(en) noch nicht lesbar oder von einem nicht verifizierten Geraet",
            gefunden.unlesbar
        );
    }
    let Some((letzte, _)) = gefunden.antworten.last() else {
        return Ok(ExitCode::from(NOCH_KEINE_ANTWORT));
    };
    for (_, text) in &gefunden.antworten {
        println!("{text}");
    }
    // Das Haekchen zeigt, dass die Antwort angekommen ist. Beim zweiten
    // Abholen lehnt der Server es als doppelt ab, das ist in Ordnung.
    let haken = ReactionEventContent::new(Annotation::new(letzte.clone(), "✅".to_owned()));
    let _ = raum.send(haken).await;
    Ok(ExitCode::SUCCESS)
}

/// Schreibt mit Bezug auf eine Nachricht. Ohne Bezug wuerde der Text als neue
/// Frage zaehlen.
async fn notiz(
    client: &Client,
    umgebung: &Umgebung,
    kennung: &str,
    text: &str,
) -> Ergebnis<ExitCode> {
    let kennung = EventId::parse(kennung)?;
    let raum = raum_finden(client, umgebung).ok_or("Der Raum fuer Rueckfragen fehlt")?;
    bot::notiz(&raum, &kennung, text).await?;
    println!("Notiz gesendet");
    Ok(ExitCode::SUCCESS)
}

#[derive(Default)]
struct Gefunden {
    antworten: Vec<(OwnedEventId, String)>,
    unlesbar: usize,
}

/// Ordnet Nachrichten einer Frage zu. Eine Antwort auf die Frage (oder in ihrer
/// Unterhaltung) gehoert immer dazu. Eine Nachricht ohne Bezug gehoert zur
/// zuletzt gestellten Frage; nur Fragen schickt der Bot ohne Bezug.
/// Der Bezug steht auch bei verschluesselten Nachrichten offen, deshalb klappt
/// das selbst mit Fragen, die dieses Geraet nicht lesen kann.
fn zuordnen(
    verlauf: &[TimelineEvent],
    frage: &EventId,
    bot: &UserId,
    empfaenger: &UserId,
) -> Gefunden {
    let mut gefunden = Gefunden::default();
    let mut frage_ist_letzte = true;
    for ereignis in verlauf {
        let (Some(absender), Some(kennung)) = (ereignis.sender(), ereignis.event_id()) else {
            continue;
        };
        let Ok(roh) = ereignis.raw().deserialize_as_unchecked::<Value>() else {
            continue;
        };
        let art = roh["type"].as_str().unwrap_or_default();
        if !matches!(art, "m.room.message" | "m.room.encrypted") {
            continue;
        }
        let inhalt = &roh["content"];
        let bezug = &inhalt["m.relates_to"];
        if absender == bot {
            frage_ist_letzte &= !bezug.is_null();
            continue;
        }
        // Geloeschte Nachrichten haben keinen Inhalt mehr.
        if absender != empfaenger || inhalt.as_object().is_none_or(|i| i.is_empty()) {
            continue;
        }

        let auf = bezug["m.in_reply_to"]["event_id"].as_str();
        let ziel = bezug["event_id"].as_str();
        let ersetzt = match bezug["rel_type"].as_str() {
            Some("m.replace") => match gefunden
                .antworten
                .iter()
                .position(|(id, _)| Some(id.as_str()) == ziel)
            {
                Some(stelle) => Some(stelle),
                None => continue,
            },
            Some("m.thread") if ziel == Some(frage.as_str()) => None,
            _ if auf == Some(frage.as_str()) => None,
            _ if bezug.is_null() && frage_ist_letzte => None,
            _ => continue,
        };
        if !vertrauenswuerdig(ereignis) {
            gefunden.unlesbar += 1;
            continue;
        }
        let inhalt = if ersetzt.is_some() {
            &inhalt["m.new_content"]
        } else {
            inhalt
        };
        let text = match inhalt["msgtype"].as_str() {
            Some("m.text" | "m.notice" | "m.emote") => {
                inhalt["body"].as_str().unwrap_or_default().to_owned()
            }
            andere => format!("[Nachricht ohne Text: {}]", andere.unwrap_or("unbekannt")),
        };
        match ersetzt {
            Some(stelle) => gefunden.antworten[stelle].1 = text,
            None => gefunden.antworten.push((kennung.to_owned(), text)),
        }
    }
    gefunden
}
