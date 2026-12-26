//! Ein eigenes Konto je Bereich: Nichts daraus geht ueber das private. Laeuft
//! durch die Schnittstelle der Oberflaeche, weil dort das Konto gewaehlt wird.

#![recursion_limit = "256"]

mod common;

use common::*;
use rust_lib_messenger::{
    api::{
        account::{
            join_room, leave_room, login, logout, mark_read, send_text, start_direct_chat, suspend,
            SessionInfo,
        },
        area::{
            area_value, create_board, join_board, set_area_value, start_area_chat, BoardAccessInfo,
        },
        people::{own_profile, set_display_name},
    },
    core::Account,
};

const AREA: &str = "dating";

async fn sign_in(area: Option<&str>, name: &str, password: &str) -> Result<SessionInfo, String> {
    login(
        area.map(ToOwned::to_owned),
        homeserver(),
        name.to_owned(),
        password.to_owned(),
        temp_dir("slot").to_string_lossy().into_owned(),
        PASSPHRASE.to_owned(),
    )
    .await
    .map(|result| result.session)
}

async fn sender_in(account: &Account, room: &str, text: &str) -> Option<String> {
    let messages = account.messages(room).await.unwrap_or_default();
    messages
        .into_iter()
        .find(|m| m.body == text)
        .map(|m| m.sender)
}

async fn new_board(name: &str) -> Result<String, String> {
    create_board(
        AREA.to_owned(),
        None,
        BoardAccessInfo::Open,
        name.to_owned(),
        String::new(),
        "{}".to_owned(),
        true,
    )
    .await
    .map(|board| board.id)
}

#[tokio::test(flavor = "multi_thread")]
async fn bereich_mit_eigenem_konto_benutzt_nie_das_private() {
    use_call_homeserver();
    let (clara, _, clara_name, _) = new_account("clara").await;
    let clara_id = format!("@{clara_name}:matrix.test");
    let (private_name, side_name) = (unique("anna"), unique("leise"));
    for name in [&private_name, &side_name] {
        register_test_user(name, "nur-ein-test").await;
    }
    let area = || Some(AREA.to_owned());

    let private = sign_in(None, &private_name, "nur-ein-test").await.unwrap();
    // Vor dem eigenen Konto laeuft der Bereich ueber das private.
    let old_board = new_board("Vorher").await.unwrap();
    assert_eq!(own_profile(area()).await.unwrap().user_id, private.user_id);

    // Dasselbe Konto zweimal waere keine Trennung.
    assert!(sign_in(Some(AREA), &private_name, "nur-ein-test")
        .await
        .is_err());
    assert_eq!(own_profile(area()).await.unwrap().user_id, private.user_id);

    let side = sign_in(Some(AREA), &side_name, "nur-ein-test")
        .await
        .unwrap();
    assert_ne!(side.user_id, private.user_id);
    assert_eq!(own_profile(area()).await.unwrap().user_id, side.user_id);
    assert_eq!(own_profile(None).await.unwrap().user_id, private.user_id);
    set_display_name(area(), "Leise".to_owned()).await.unwrap();
    assert_ne!(
        own_profile(None).await.unwrap().name.as_deref(),
        Some("Leise")
    );

    // Gespraech im Bereich: Clara sieht nur das eigene Konto des Bereichs.
    let chat = start_area_chat(AREA.to_owned(), clara_id.clone(), "{}".to_owned())
        .await
        .unwrap()
        .id;
    eventually("Einladung aus dem Bereich", || async {
        clara
            .rooms()
            .await
            .into_iter()
            .find(|r| r.id == chat && r.is_invite)
    })
    .await;
    clara.join(&chat).await.unwrap();
    send_text(chat.clone(), "Aus dem Bereich".to_owned(), Vec::new())
        .await
        .unwrap();
    let sender = eventually("Nachricht aus dem Bereich", || {
        sender_in(&clara, &chat, "Aus dem Bereich")
    })
    .await;
    assert_eq!(sender, side.user_id);

    // Privat bleibt privat.
    let direct = start_direct_chat(clara_id).await.unwrap();
    eventually("private Einladung", || async {
        clara.rooms().await.into_iter().find(|r| r.id == direct)
    })
    .await;
    clara.join(&direct).await.unwrap();
    send_text(direct.clone(), "Privat".to_owned(), Vec::new())
        .await
        .unwrap();
    let sender = eventually("private Nachricht", || sender_in(&clara, &direct, "Privat")).await;
    assert_eq!(sender, private.user_id);

    // Eine Tafel des Bereichs aus der Zeit davor nimmt nichts mehr an, sonst
    // stuende dort das private Konto.
    assert!(send_text(old_board.clone(), "x".to_owned(), Vec::new())
        .await
        .is_err());
    assert!(mark_read(old_board.clone(), false).await.is_err());
    join_board(AREA.to_owned(), old_board.clone(), None)
        .await
        .unwrap();
    let new = new_board("Nachher").await.unwrap();
    leave_room(new).await.unwrap();

    // Die Ablage gehoert zum Konto.
    let key = || "profil".to_owned();
    set_area_value(AREA.to_owned(), key(), Some("1".to_owned()))
        .await
        .unwrap();

    // Laeuft das Konto gerade nicht, scheitert alles, statt privat zu gehen.
    suspend(AREA.to_owned()).await;
    assert!(new_board("Nie").await.is_err());
    assert!(own_profile(area()).await.is_err());
    assert!(send_text(chat.clone(), "Nie".to_owned(), Vec::new())
        .await
        .is_err());
    assert!(send_text(old_board.clone(), "Nie".to_owned(), Vec::new())
        .await
        .is_err());
    assert!(join_room(chat).await.is_err());
    // Andere Bereiche und private Chats laufen weiter.
    assert_eq!(
        own_profile(Some("market".to_owned()))
            .await
            .unwrap()
            .user_id,
        private.user_id
    );
    send_text(direct, "Weiter".to_owned(), Vec::new())
        .await
        .unwrap();

    // Ohne eigenes Konto ist wieder das private dran.
    logout(area()).await.unwrap();
    assert_eq!(
        area_value(AREA.to_owned(), key()).await.unwrap(),
        None,
        "die Ablage des anderen Kontos bleibt dort"
    );
    send_text(old_board, "Wieder da".to_owned(), Vec::new())
        .await
        .unwrap();
    logout(None).await.unwrap();
}
