//! Gemeinsames der Matrix-Werkzeuge: Zugangsdaten, Anmeldung als
//! verifiziertes Geraet des Bot-Kontos und Lesen des Verlaufs.

use std::{error::Error, path::Path, time::Duration};

use matrix_sdk::{
    authentication::matrix::MatrixSession,
    config::SyncSettings,
    deserialized_responses::{TimelineEvent, VerificationLevel, VerificationState},
    encryption::{
        recovery::RecoveryState, BackupDownloadStrategy, CrossSigningResetAuthType,
        EncryptionSettings,
    },
    room::MessagesOptions,
    ruma::{
        api::client::uiaa,
        events::{
            relation::{InReplyTo, Reply},
            room::message::{Relation, RoomMessageEventContent},
        },
        EventId, OwnedUserId, UserId,
    },
    Client, Room,
};

pub type Ergebnis<T> = Result<T, Box<dyn Error>>;

const SITZUNG: &[u8] = b"rueckfrage.sitzung";
/// So viele Seiten zu 100 Nachrichten geht die Suche im Verlauf zurueck.
const SEITEN: usize = 20;

pub struct Umgebung {
    pub homeserver: String,
    pub benutzer: String,
    pub passwort: String,
    pub schluessel: String,
    pub empfaenger: OwnedUserId,
    /// Eine fremde Identitaet des Bot-Kontos ersetzen. Nur auf Befehl.
    pub zuruecksetzen: bool,
}

impl Umgebung {
    pub fn lesen() -> Ergebnis<Self> {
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
            zuruecksetzen: false,
        })
    }
}

pub fn variable(name: &str) -> Ergebnis<String> {
    match std::env::var(name) {
        Ok(wert) if !wert.trim().is_empty() => Ok(wert.trim().to_owned()),
        _ => Err(format!("Umgebungsvariable {name} fehlt").into()),
    }
}

/// Stellt die Sitzung des Vorgangs wieder her oder meldet ihn als neues,
/// verifiziertes Geraet an, und gleicht einmal ab.
pub async fn verbinden(umgebung: &Umgebung, vorgang: &str, daten: &Path) -> Ergebnis<Client> {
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

pub async fn abgleichen(client: &Client) -> Ergebnis<()> {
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
        let vorhanden = krypto.request_user_identity(ich).await?.is_some();
        if vorhanden && !umgebung.zuruecksetzen {
            return Err(
                "Das Bot-Konto hat schon eine Identitaet aus einem anderen Client, \
                        aber keine Schluessel-Sicherung. Abhilfe: rueckfrage zuruecksetzen"
                    .into(),
            );
        }
        let passwort = |sitzung: Option<String>| {
            let mut passwort = uiaa::Password::new(
                uiaa::UserIdentifier::Matrix(uiaa::MatrixUserIdentifier::new(ich.to_string())),
                umgebung.passwort.clone(),
            );
            passwort.session = sitzung;
            uiaa::AuthData::Password(passwort)
        };
        if vorhanden {
            if let Some(griff) = krypto.recovery().reset_identity().await? {
                match griff.auth_type() {
                    CrossSigningResetAuthType::Uiaa(info) => {
                        griff
                            .reset(passwort(Some(info.session().to_owned())))
                            .await?;
                    }
                    CrossSigningResetAuthType::OAuth(info) => {
                        println!("Als Bot-Konto bestaetigen: {}", info.approval_url);
                        // Das SDK wartet je Versuch zwei Minuten auf den Klick.
                        let mut versuch = 1;
                        while let Err(fehler) = griff.reset(info.as_auth_data()).await {
                            if versuch == 5 {
                                return Err(fehler.into());
                            }
                            versuch += 1;
                        }
                    }
                }
            }
        } else if let Err(fehler) = krypto.bootstrap_cross_signing(None).await {
            let Some(rueckfrage) = fehler.as_uiaa_response() else {
                return Err(fehler.into());
            };
            let anmeldung = passwort(rueckfrage.session.clone());
            krypto.bootstrap_cross_signing(Some(anmeldung)).await?;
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

pub fn raum_finden(client: &Client, umgebung: &Umgebung) -> Option<Room> {
    client
        .get_dm_rooms(&umgebung.empfaenger)
        .find(|raum| raum.state() == matrix_sdk::RoomState::Joined)
}

/// Alles nach der Frage, aelteste Nachricht zuerst.
pub async fn verlauf_ab(raum: &Room, frage: &EventId) -> Ergebnis<Vec<TimelineEvent>> {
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

/// Zaehlt nur, was verschluesselt von einem Geraet kam, das der Absender selbst
/// verifiziert hat. Sonst koennte der Server eine Antwort unterschieben.
pub fn vertrauenswuerdig(ereignis: &TimelineEvent) -> bool {
    ereignis.encryption_info().is_some_and(|info| {
        matches!(
            info.verification_state,
            VerificationState::Verified
                | VerificationState::Unverified(VerificationLevel::UnverifiedIdentity)
        )
    })
}

/// Eine Notiz mit Bezug auf eine Nachricht; nur verschluesselt.
pub async fn notiz(raum: &Room, kennung: &EventId, text: &str) -> Ergebnis<()> {
    if !raum.latest_encryption_state().await?.is_encrypted() {
        return Err("Der Raum ist nicht verschluesselt, es wurde nichts gesendet".into());
    }
    let mut notiz = RoomMessageEventContent::notice_plain(text);
    notiz.relates_to = Some(Relation::Reply(Reply::new(InReplyTo::new(
        kennung.to_owned(),
    ))));
    raum.send(notiz).await?;
    Ok(())
}
