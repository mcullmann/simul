//! Integrationstests fuer Gemeinsames im Chat und offene Tueren gegen den
//! lokalen Testserver (Conduit).

#![recursion_limit = "256"]

mod common;

use common::{eventually, new_account, pair};
use futures_util::StreamExt;
use rust_lib_messenger::core::{Account, MessageKind, Together};

fn card(data: &str, opens_ms: Option<u64>) -> Together {
    Together {
        kind: "vier".to_owned(),
        title: "Vier gewinnt".to_owned(),
        data: Some(data.to_owned()),
        opens_ms,
    }
}

fn now_ms() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap()
        .as_millis() as u64
}

async fn find_card(account: &Account, room_id: &str) -> String {
    eventually("Karte", || async {
        let all = account.messages(room_id).await.unwrap();
        let found = all.into_iter().find(|m| m.kind == MessageKind::Together)?;
        found.event_id
    })
    .await
}

async fn datas(account: &Account, room_id: &str, card: &str) -> Vec<Option<String>> {
    let moves = account.moves(room_id, card).await.unwrap().moves;
    moves.into_iter().map(|m| m.data).collect()
}

#[tokio::test(flavor = "multi_thread")]
async fn zuege_kommen_bei_allen_gleich_an() {
    let (anna, bert, room_id) = pair().await;
    assert!(anna
        .start_together(&room_id, card("kaputt", None), "x")
        .await
        .is_err());
    anna.start_together(&room_id, card(r#"{"a":1.5}"#, None), "Vier gewinnt")
        .await
        .unwrap();
    let id = find_card(&bert, &room_id).await;
    assert_eq!(id, find_card(&anna, &room_id).await);
    assert_eq!(
        bert.together(&room_id, &id).await.unwrap(),
        card(r#"{"a":1.5}"#, None)
    );

    // Bert sieht zu, dann zieht Anna.
    bert.load_moves(&room_id, &id).await.unwrap();
    assert!(bert.moves(&room_id, &id).await.unwrap().complete);
    let mut hints = Box::pin(bert.notifications());
    let bert_id = bert.session().user_id;
    let sent = anna
        .send_move(&room_id, &id, r#"{"n":1}"#, &[bert_id], "Du bist dran")
        .await
        .unwrap();
    eventually("Zug bei Bert", || async {
        (datas(&bert, &room_id, &id).await == [Some(r#"{"n":1}"#.to_owned())]).then_some(())
    })
    .await;
    let hint = tokio::time::timeout(std::time::Duration::from_secs(20), async {
        loop {
            let hint = hints.next().await.unwrap();
            if hint.body.as_deref() == Some("Du bist dran") {
                return hint;
            }
        }
    })
    .await
    .expect("Meldung zum Zug");
    assert_eq!(hint.room_id, room_id);

    // Der eigene Zug steht sofort da und nach dem Senden nur einmal.
    let own = eventually("eigener Zug gesendet", || async {
        let moves = anna.moves(&room_id, &id).await.unwrap().moves;
        assert_eq!(moves.len(), 1);
        moves[0].sent.then(|| moves[0].clone())
    })
    .await;
    assert_eq!(own.id, sent);

    bert.send_move(&room_id, &id, r#"{"n":2}"#, &[], "")
        .await
        .unwrap();
    let expected = [Some(r#"{"n":1}"#.to_owned()), Some(r#"{"n":2}"#.to_owned())];
    for account in [&anna, &bert] {
        eventually("beide Zuege", || async {
            let moves = account.moves(&room_id, &id).await.unwrap().moves;
            let data: Vec<_> = moves.iter().map(|m| m.data.clone()).collect();
            (data == expected && moves.iter().all(|m| m.sent)).then_some(())
        })
        .await;
    }

    // Zuege stehen nicht im Verlauf und nicht in der Chatliste.
    let shown = bert.messages(&room_id).await.unwrap();
    let shown: Vec<_> = shown
        .iter()
        .filter(|m| !matches!(m.kind, MessageKind::DayDivider | MessageKind::Notice))
        .collect();
    assert_eq!(shown.len(), 1);
    let rooms = bert.rooms().await;
    let preview = rooms.iter().find(|r| r.id == room_id).unwrap();
    assert_eq!(preview.preview.as_ref().unwrap().text, "Vier gewinnt");
}

#[tokio::test(flavor = "multi_thread")]
async fn wer_spaeter_nachsieht_bekommt_alle_zuege() {
    let (anna, bert, room_id) = pair().await;
    anna.start_together(&room_id, card("{}", None), "Vier gewinnt")
        .await
        .unwrap();
    let id = find_card(&bert, &room_id).await;
    for n in 0..120 {
        anna.send_move(&room_id, &id, &format!(r#"{{"n":{n}}}"#), &[], "")
            .await
            .unwrap();
    }
    // Bei so vielen auf einmal laesst der Server beim Abgleich welche aus,
    // `load_moves` holt sie nach.
    eventually("alle gesendet", || async {
        anna.load_moves(&room_id, &id).await.unwrap();
        let moves = anna.moves(&room_id, &id).await.unwrap().moves;
        (moves.len() == 120 && moves.iter().all(|m| m.sent)).then_some(())
    })
    .await;
    // Mehr als eine Seite, also auch Blaettern.
    eventually("alle bei Bert", || async {
        bert.load_moves(&room_id, &id).await.unwrap();
        (datas(&bert, &room_id, &id).await.len() == 120).then_some(())
    })
    .await;
    let read = datas(&bert, &room_id, &id).await;
    assert_eq!(read, datas(&anna, &room_id, &id).await);
}

#[tokio::test(flavor = "multi_thread")]
async fn ein_brief_oeffnet_sich_erst_zu_seiner_zeit() {
    let (anna, bert, room_id) = pair().await;
    let opens = now_ms() + 12_000;
    anna.start_together(
        &room_id,
        card(r#"{"t":"geheim"}"#, Some(opens)),
        "Ein Brief",
    )
    .await
    .unwrap();
    let id = find_card(&bert, &room_id).await;
    anna.send_move(&room_id, &id, r#"{"t":"auch geheim"}"#, &[], "")
        .await
        .unwrap();
    bert.load_moves(&room_id, &id).await.unwrap();
    let sealed = eventually("versiegelter Zug", || async {
        let all = datas(&bert, &room_id, &id).await;
        (!all.is_empty()).then_some(all)
    })
    .await;
    if now_ms() < opens {
        assert_eq!(sealed, [None]);
        assert_eq!(bert.together(&room_id, &id).await.unwrap().data, None);
        assert_eq!(anna.together(&room_id, &id).await.unwrap().data, None);
        let letters = bert.letters().await;
        assert_eq!(letters.len(), 1);
        assert_eq!((letters[0].is_own, &letters[0].card.data), (false, &None));
        let found = bert.search_messages("geheim").await.unwrap();
        assert!(found.is_empty());
    }
    eventually("offener Brief", || async {
        bert.together(&room_id, &id).await.unwrap().data
    })
    .await;
    assert_eq!(
        datas(&bert, &room_id, &id).await,
        [Some(r#"{"t":"auch geheim"}"#.to_owned())]
    );
}

#[tokio::test(flavor = "multi_thread")]
async fn eine_offene_tuer_sehen_nur_die_gewaehlten() {
    let (anna, bert, _) = pair().await;
    let (clara, _, _, _) = new_account("clara").await;
    let (anna_id, bert_id) = (anna.session().user_id, bert.session().user_id);
    // Ohne Chat zu zweit geht es in keine Richtung.
    let until = now_ms() + 60 * 60 * 1000;
    let stranger = clara.session().user_id;
    assert!(anna.open_door(&[stranger], until, "").await.is_err());
    assert!(clara
        .open_door(std::slice::from_ref(&anna_id), until, "")
        .await
        .is_err());

    let missed = anna
        .open_door(std::slice::from_ref(&bert_id), until, "beim Kochen")
        .await
        .unwrap();
    assert!(missed.is_empty());
    assert_eq!(anna.own_door().await.unwrap().unwrap().users, [bert_id]);
    let door = eventually("Tuer bei Bert", || async {
        bert.doors().await.unwrap().into_iter().next()
    })
    .await;
    assert_eq!(
        (door.user_id.as_str(), door.until_ms, door.note.as_str()),
        (anna_id.as_str(), until, "beim Kochen")
    );
    assert!(bert.own_door().await.unwrap().is_none());

    anna.close_door().await.unwrap();
    eventually("Tuer zu", || async {
        bert.doors().await.unwrap().is_empty().then_some(())
    })
    .await;
    assert!(anna.own_door().await.unwrap().is_none());
}
