//! Prueft das Werkzeug `rueckfrage` (rust/examples) so, wie Claude es aufruft:
//! als eigener Prozess gegen den lokalen Testserver.

#![recursion_limit = "256"]

mod common;

use std::{
    io::Write,
    path::PathBuf,
    process::{Command, Stdio},
};

use common::{eventually, example, homeserver, new_account, register_test_user, temp_dir, unique};
use matrix_sdk::ruma::{events::room::message::RoomMessageEventContent, OwnedRoomId, UserId};
use matrix_sdk::{config::SyncSettings, Client};
use rust_lib_messenger::core::Account;

struct Bot {
    name: String,
    passwort: String,
    empfaenger: String,
    ordner: PathBuf,
}

impl Bot {
    async fn neu(empfaenger: &str) -> Self {
        let bot = Self {
            name: unique("claude"),
            passwort: unique("pw-"),
            empfaenger: format!("@{empfaenger}:matrix.test"),
            ordner: temp_dir("rueckfrage"),
        };
        register_test_user(&bot.name, &bot.passwort).await;
        bot
    }

    /// Ruft das Werkzeug auf und liefert Ende-Code, Ausgabe und Fehlertext.
    async fn ruf(&self, argumente: &[&str], eingabe: &str) -> (i32, String, String) {
        self.ruf_mit(argumente, eingabe, "nur-ein-testschluessel")
            .await
    }

    async fn ruf_mit(
        &self,
        argumente: &[&str],
        eingabe: &str,
        schluessel: &str,
    ) -> (i32, String, String) {
        let mut befehl = Command::new(example("rueckfrage"));
        befehl
            .args(argumente)
            .env("RUECKFRAGE_HOMESERVER", homeserver())
            .env("RUECKFRAGE_BENUTZER", &self.name)
            .env("RUECKFRAGE_PASSWORT", &self.passwort)
            .env("RUECKFRAGE_SCHLUESSEL", schluessel)
            .env("RUECKFRAGE_EMPFAENGER", &self.empfaenger)
            .env("RUECKFRAGE_ORDNER", &self.ordner)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped());
        let eingabe = eingabe.to_owned();
        tokio::task::spawn_blocking(move || {
            let mut prozess = befehl.spawn().expect("rueckfrage starten");
            let mut stdin = prozess.stdin.take().unwrap();
            // Bei fehlerhaftem Aufruf liest das Werkzeug die Eingabe nicht.
            let _ = stdin.write_all(eingabe.as_bytes());
            drop(stdin);
            let ende = prozess.wait_with_output().unwrap();
            (
                ende.status.code().unwrap_or(-1),
                String::from_utf8(ende.stdout).unwrap().trim().to_owned(),
                String::from_utf8(ende.stderr).unwrap(),
            )
        })
        .await
        .unwrap()
    }

    async fn frage(&self, vorgang: &str, thema: &str, text: &str) -> String {
        let (code, kennung, fehler) = self.ruf(&["frage", vorgang, thema], text).await;
        assert_eq!(code, 0, "{fehler}");
        assert!(kennung.starts_with('$'), "{kennung}");
        kennung
    }
}

async fn beitreten(konto: &Account) -> String {
    let einladung = eventually("Einladung vom Bot", || async {
        konto.rooms().await.into_iter().find(|r| r.is_invite)
    })
    .await;
    konto.join(&einladung.id).await.unwrap();
    einladung.id
}

async fn lesbar(konto: &Account, raum: &str, text: &str) -> String {
    eventually(text, || async {
        // Vor dem Beitritt Gesendetes kommt erst beim Zurueckblaettern.
        let _ = konto.load_older(raum).await;
        konto
            .messages(raum)
            .await
            .ok()?
            .into_iter()
            .find(|m| format!("{m:?}").contains(text))
            .and_then(|m| m.event_id)
    })
    .await
}

#[tokio::test(flavor = "multi_thread")]
async fn frage_kommt_an_und_antwort_kommt_zurueck() {
    let (maintainer, _, name, _) = new_account("maintainer").await;
    let bot = Bot::neu(&name).await;

    let farbe = bot.frage("t1", "Farbwahl", "Blau oder Gruen?").await;
    let raum = beitreten(&maintainer).await;
    let farbe_bei_maintainer = lesbar(&maintainer, &raum, "Blau oder Gruen?").await;
    assert_eq!(bot.ruf(&["antwort", "t1", &farbe], "").await.0, 3);

    // Einfach geantwortet, ohne Bezug: gehoert zur letzten Frage.
    maintainer
        .send_text(&raum, "Blau bitte", &[])
        .await
        .unwrap();
    let (code, text, fehler) = warten(&bot, "t1", &farbe).await;
    assert_eq!((code, text.as_str()), (0, "Blau bitte"), "{fehler}");

    // Zweiter Vorgang: neues Geraet, derselbe Raum.
    let name_frage = bot.frage("t2", "Name", "Welcher Name?").await;
    lesbar(&maintainer, &raum, "Welcher Name?").await;
    assert_eq!(maintainer.rooms().await.len(), 1);
    maintainer.send_text(&raum, "Simul", &[]).await.unwrap();
    // Gezielte Antwort auf die aeltere Frage.
    maintainer
        .send_reply(&raum, &farbe_bei_maintainer, "Doch Gruen", &[])
        .await
        .unwrap();
    assert_eq!(warten(&bot, "t2", &name_frage).await.1, "Simul");
    eventually("Antwort auf die aeltere Frage", || async {
        (bot.ruf(&["antwort", "t1", &farbe], "").await.1 == "Blau bitte\nDoch Gruen").then_some(())
    })
    .await;

    // Eine Notiz ist keine Frage: Text danach gehoert weiter zu t2.
    assert_eq!(bot.ruf(&["erledigt", "t1", &farbe], "").await.0, 0);
    maintainer.send_text(&raum, "Oder Duo", &[]).await.unwrap();
    eventually("Nachtrag", || async {
        (bot.ruf(&["antwort", "t2", &name_frage], "").await.1 == "Simul\nOder Duo").then_some(())
    })
    .await;

    assert_eq!(bot.ruf(&["abmelden", "t2"], "").await.0, 0);
    assert!(!bot.ordner.join("t2").exists());
    assert_eq!(bot.ruf(&["antwort", "t2", &name_frage], "").await.0, 1);
}

async fn warten(bot: &Bot, vorgang: &str, frage: &str) -> (i32, String, String) {
    eventually("Antwort", || async {
        let ergebnis = bot.ruf(&["antwort", vorgang, frage], "").await;
        (ergebnis.0 != 3).then_some(ergebnis)
    })
    .await
}

/// Ein Geraet, das der Maintainer nicht verifiziert hat, zaehlt nicht. Sonst koennte
/// der Server eine Antwort unterschieben.
#[tokio::test(flavor = "multi_thread")]
async fn nicht_verifiziertes_geraet_zaehlt_nicht() {
    let name = unique("maintainer");
    let passwort = unique("pw-");
    register_test_user(&name, &passwort).await;
    let bot = Bot::neu(&name).await;
    let client = Client::builder()
        .homeserver_url(homeserver())
        .build()
        .await
        .unwrap();
    client
        .matrix_auth()
        .login_username(&name, &passwort)
        .await
        .unwrap();
    client.sync_once(SyncSettings::new()).await.unwrap();

    let frage = bot.frage("t1", "Thema", "Ja oder nein?").await;
    client.sync_once(SyncSettings::new()).await.unwrap();
    let raum: OwnedRoomId = client.invited_rooms()[0].room_id().to_owned();
    client.join_room_by_id(&raum).await.unwrap();
    client.sync_once(SyncSettings::new()).await.unwrap();
    let raum = client.get_room(&raum).unwrap();
    raum.send(RoomMessageEventContent::text_plain("Ja"))
        .await
        .unwrap();

    let (code, text, fehler) = bot.ruf(&["antwort", "t1", &frage], "").await;
    assert_eq!((code, text.as_str()), (3, ""));
    assert!(fehler.contains("nicht verifizierten"), "{fehler}");
    assert!(UserId::parse(&bot.empfaenger).is_ok());
}

#[tokio::test(flavor = "multi_thread")]
async fn falscher_schluessel_und_falsche_aufrufe_werden_abgelehnt() {
    let (_maintainer, _, name, _) = new_account("maintainer").await;
    let bot = Bot::neu(&name).await;
    bot.frage("t1", "Thema", "Frage?").await;

    let (code, _, fehler) = bot
        .ruf_mit(&["frage", "t2", "Thema"], "Frage?", "falsch")
        .await;
    assert_eq!(code, 1);
    assert!(fehler.contains("RUECKFRAGE_SCHLUESSEL"), "{fehler}");
    assert!(!fehler.contains(&bot.passwort));
    assert!(!bot.ordner.join("t2").exists());

    assert_eq!(bot.ruf(&["frage", "../t3", "Thema"], "Frage?").await.0, 1);
    assert_eq!(bot.ruf(&["frage", "t3", "Thema"], "  ").await.0, 1);
}

/// Ein Client wie Element legt beim Anlegen des Kontos eine Identitaet an.
#[tokio::test(flavor = "multi_thread")]
async fn fremde_identitaet_wird_nur_auf_befehl_ersetzt() {
    let (_michael, _, name, _) = new_account("michael").await;
    let mut bot = Bot::neu(&name).await;
    bot.name = unique("fremd");
    register_test_user(&bot.name, &bot.passwort).await;
    let ordner = temp_dir("fremd");
    Account::login(&homeserver(), &bot.name, &bot.passwort, &ordner, "test")
        .await
        .map(|(konto, _)| konto.start_sync())
        .unwrap();

    let fehler = eventually("Fremde Identitaet", || async {
        let (code, _, fehler) = bot.ruf(&["frage", "t1", "Thema"], "Frage?").await;
        (code == 1).then_some(fehler)
    })
    .await;
    assert!(fehler.contains("zuruecksetzen"), "{fehler}");
    let (code, _, fehler) = bot.ruf(&["zuruecksetzen", "t1"], "").await;
    assert_eq!(code, 0, "{fehler}");
    bot.frage("t1", "Thema", "Frage?").await;
    bot.frage("t2", "Thema", "Neues Geraet?").await;
}
