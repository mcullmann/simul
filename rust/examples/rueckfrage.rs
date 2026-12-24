//! Stellt Rueckfragen aus einer Claude-Sitzung per Matrix zu und holt die
//! Antworten ab. Kein Teil der App. Anleitung: docs/rueckfragen.md.
//!
//! Aufruf (Text der Frage kommt ueber die Standardeingabe):
//!   rueckfrage frage    <vorgang> <thema>      gibt die Kennung der Frage aus
//!   rueckfrage antwort  <vorgang> <kennung>    gibt die Antwort aus; Ende-Code 3: noch keine
//!   rueckfrage erledigt <vorgang> <kennung>    schreibt eine kurze Notiz zur Frage
//!   rueckfrage abmelden <vorgang>              meldet das Geraet dieses Vorgangs ab
//!
//! Jeder Vorgang (Thread) ist ein eigenes Geraet des Bot-Kontos. Sein Zustand
//! liegt verschluesselt in RUECKFRAGE_ORDNER und uebersteht so einen neuen
//! Container. Zugangsdaten kommen nur aus der Umgebung und werden nie ausgegeben.

use std::{
    error::Error,
    fs,
    io::Read,
    path::{Path, PathBuf},
    process::ExitCode,
    time::Duration,
};

use matrix_sdk::{
    authentication::matrix::MatrixSession,
    config::SyncSettings,
    deserialized_responses::{TimelineEvent, VerificationLevel, VerificationState},
    encryption::{recovery::RecoveryState, BackupDownloadStrategy, EncryptionSettings},
    room::MessagesOptions,
    ruma::{
        api::client::uiaa,
        events::{
            reaction::ReactionEventContent,
            relation::{Annotation, InReplyTo},
            room::{
                member::MembershipState,
                message::{Relation, RoomMessageEventContent},
            },
            Mentions,
        },
        EventId, OwnedEventId, OwnedUserId, UserId,
    },
    Client, Room,
};
use serde_json::Value;

type Ergebnis<T> = Result<T, Box<dyn Error>>;

const SITZUNG: &[u8] = b"rueckfrage.sitzung";
const NOCH_KEINE_ANTWORT: u8 = 3;
/// So viele Seiten zu 100 Nachrichten geht die Suche nach der Frage zurueck.
const SEITEN: usize = 20;

struct Umgebung {
    homeserver: String,
    benutzer: String,
    passwort: String,
    schluessel: String,
    empfaenger: OwnedUserId,
    ordner: PathBuf,
}

impl Umgebung {
    fn lesen() -> Ergebnis<Self> {
        let homeserver = variable("RUECKFRAGE_HOMESERVER")
            .unwrap_or_else(|_| "https://matrix-client.matrix.org".to_owned());
        let lokal = ["http://127.0.0.1:", "http://localhost:"];
        if !homeserver.starts_with("https://") && !lokal.iter().any(|l| homeserver.starts_with(l)) {
            return Err("RUECKFRAGE_HOMESERVER muss mit https:// beginnen".into());
        }
        Ok(Self {
            homeserver,
            benutzer: variable("RUECKFRAGE_BENUTZER")?,
            passwort: variable("RUECKFRAGE_PASSWORT")?,
            schluessel: variable("RUECKFRAGE_SCHLUESSEL")?,
            empfaenger: UserId::parse(variable("RUECKFRAGE_EMPFAENGER")?)
                .map_err(|_| "RUECKFRAGE_EMPFAENGER muss wie @name:server aussehen")?,
            ordner: variable("RUECKFRAGE_ORDNER")
                .unwrap_or_else(|_| "/mnt/project-files/rueckfragen".to_owned())
                .into(),
        })
    }
}

fn variable(name: &str) -> Ergebnis<String> {
    match std::env::var(name) {
        Ok(wert) if !wert.trim().is_empty() => Ok(wert.trim().to_owned()),
        _ => Err(format!("Umgebungsvariable {name} fehlt").into()),
    }
}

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
        ["frage", v, _] | ["antwort" | "erledigt", v, _] | ["abmelden", v] => *v,
        _ => {
            return Err(
                "Aufruf: rueckfrage frage <vorgang> <thema> | antwort <vorgang> \
                        <kennung> | erledigt <vorgang> <kennung> | abmelden <vorgang>"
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

    let umgebung = Umgebung::lesen()?;
    let ablage = umgebung.ordner.join(vorgang);
    if argumente[0] != "frage" && !ablage.exists() {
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
        ["erledigt", _, kennung] => erledigt(&client, &umgebung, kennung).await,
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
        let nanos = std::time::SystemTime::now()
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

fn kopieren(von: &Path, nach: &Path) -> Ergebnis<()> {
    fs::create_dir_all(nach)?;
    for eintrag in fs::read_dir(von)? {
        let eintrag = eintrag?;
        if eintrag.file_type()?.is_file() {
            // Nur der Inhalt: Rechte lassen sich auf dem Netzlaufwerk nicht immer setzen.
            fs::write(nach.join(eintrag.file_name()), fs::read(eintrag.path())?)?;
        }
    }
    Ok(())
}

/// Stellt die Sitzung des Vorgangs wieder her oder meldet ihn als neues,
/// verifiziertes Geraet an, und gleicht einmal ab.
async fn verbinden(umgebung: &Umgebung, vorgang: &str, daten: &Path) -> Ergebnis<Client> {
    let client = Client::builder()
        .homeserver_url(&umgebung.homeserver)
        .sqlite_store(daten, Some(&umgebung.schluessel))
        .with_encryption_settings(EncryptionSettings {
            auto_enable_cross_signing: false,
            auto_enable_backups: false,
            backup_download_strategy: BackupDownloadStrategy::AfterDecryptionFailure,
        })
        .build()
        .await?;

    if let Some(sitzung) = client.state_store().get_custom_value(SITZUNG).await? {
        let sitzung: MatrixSession = serde_json::from_slice(&sitzung)?;
        client.restore_session(sitzung).await?;
        abgleichen(&client).await?;
        return Ok(client);
    }

    client
        .matrix_auth()
        .login_username(&umgebung.benutzer, &umgebung.passwort)
        .initial_device_display_name(&format!("Claude ({vorgang})"))
        .send()
        .await?;
    if let Err(fehler) = geraet_einrichten(&client, umgebung).await {
        // Kein halb eingerichtetes Geraet im Konto zuruecklassen.
        let _ = client.matrix_auth().logout().await;
        return Err(fehler);
    }
    let sitzung = client
        .matrix_auth()
        .session()
        .ok_or("Anmeldung ohne Sitzung")?;
    client
        .state_store()
        .set_custom_value(SITZUNG, serde_json::to_vec(&sitzung)?)
        .await?;
    Ok(client)
}

async fn abgleichen(client: &Client) -> Ergebnis<()> {
    client
        .sync_once(SyncSettings::new().timeout(Duration::ZERO))
        .await?;
    Ok(())
}

/// Verifiziert das neue Geraet mit dem Schluessel des Bot-Kontos. Beim
/// allerersten Mal entstehen dabei Identitaet und Schluessel-Sicherung.
async fn geraet_einrichten(client: &Client, umgebung: &Umgebung) -> Ergebnis<()> {
    abgleichen(client).await?;
    let krypto = client.encryption();
    krypto.wait_for_e2ee_initialization_tasks().await;

    if krypto.recovery().state() == RecoveryState::Disabled {
        let ich = client.user_id().ok_or("Nicht angemeldet")?;
        if krypto.request_user_identity(ich).await?.is_some() {
            return Err("Das Bot-Konto ist schon anderswo eingerichtet, aber ohne \
                        Schluessel-Sicherung. Bitte ein frisches Konto nehmen."
                .into());
        }
        if let Err(fehler) = krypto.bootstrap_cross_signing(None).await {
            let Some(rueckfrage) = fehler.as_uiaa_response() else {
                return Err(fehler.into());
            };
            let mut passwort = uiaa::Password::new(
                uiaa::UserIdentifier::Matrix(uiaa::MatrixUserIdentifier::new(ich.to_string())),
                umgebung.passwort.clone(),
            );
            passwort.session = rueckfrage.session.clone();
            krypto
                .bootstrap_cross_signing(Some(uiaa::AuthData::Password(passwort)))
                .await?;
        }
        krypto
            .recovery()
            .enable()
            .with_passphrase(&umgebung.schluessel)
            .await?;
    } else {
        krypto
            .recovery()
            .recover(&umgebung.schluessel)
            .await
            .map_err(|_| "RUECKFRAGE_SCHLUESSEL passt nicht zum Bot-Konto")?;
    }

    let geraet = krypto.get_own_device().await?.ok_or("Geraet unbekannt")?;
    if !geraet.is_cross_signed_by_owner() {
        return Err("Das neue Geraet liess sich nicht verifizieren".into());
    }
    Ok(())
}

async fn frage(client: &Client, umgebung: &Umgebung, thema: &str) -> Ergebnis<ExitCode> {
    let mut text = String::new();
    std::io::stdin().read_to_string(&mut text)?;
    if text.trim().is_empty() {
        return Err("Die Frage kommt ueber die Standardeingabe und darf nicht leer sein".into());
    }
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
        text.trim()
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

async fn erledigt(client: &Client, umgebung: &Umgebung, kennung: &str) -> Ergebnis<ExitCode> {
    let kennung = EventId::parse(kennung)?;
    let raum = raum_finden(client, umgebung).ok_or("Der Raum fuer Rueckfragen fehlt")?;
    let mut notiz =
        RoomMessageEventContent::notice_plain("Erledigt, diese Frage braucht keine Antwort mehr.");
    notiz.relates_to = Some(Relation::Reply(
        matrix_sdk::ruma::events::relation::Reply::new(InReplyTo::new(kennung)),
    ));
    raum.send(notiz).await?;
    println!("Notiz gesendet");
    Ok(ExitCode::SUCCESS)
}

fn raum_finden(client: &Client, umgebung: &Umgebung) -> Option<Room> {
    client
        .get_dm_rooms(&umgebung.empfaenger)
        .find(|raum| raum.state() == matrix_sdk::RoomState::Joined)
}

/// Alles nach der Frage, aelteste Nachricht zuerst.
async fn verlauf_ab(raum: &Room, frage: &EventId) -> Ergebnis<Vec<TimelineEvent>> {
    let mut verlauf = Vec::new();
    let mut ab: Option<String> = None;
    for _ in 0..SEITEN {
        let mut optionen = MessagesOptions::backward().from(ab.as_deref());
        optionen.limit = 100u32.into();
        let seite = raum.messages(optionen).await?;
        for ereignis in seite.chunk {
            if ereignis.event_id() == Some(frage) {
                verlauf.reverse();
                return Ok(verlauf);
            }
            verlauf.push(ereignis);
        }
        ab = seite.end;
        if ab.is_none() {
            break;
        }
    }
    Err("Die Frage steht nicht im Verlauf des Raums".into())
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

/// Zaehlt nur, was verschluesselt von einem Geraet kam, das der Absender selbst
/// verifiziert hat. Sonst koennte der Server eine Antwort unterschieben.
fn vertrauenswuerdig(ereignis: &TimelineEvent) -> bool {
    ereignis.encryption_info().is_some_and(|info| {
        matches!(
            info.verification_state,
            VerificationState::Verified
                | VerificationState::Unverified(VerificationLevel::UnverifiedIdentity)
        )
    })
}
