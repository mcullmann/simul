//! Bereiche der Plugins gegen den Testserver. Synapse, weil Conduit das
//! Verzeichnis nicht nach Raumtypen filtert.

#![recursion_limit = "256"]

mod common;

use common::*;
use futures_util::StreamExt;
use rust_lib_messenger::core::{
    Access, Account, AreaKind, Card, CardImage, CoreError, Message, MessageKind, Notify, Presence,
    Role, RoomSummary,
};

const MARKET: &str = "market";

fn card(data: &str, images: Vec<CardImage>) -> Card {
    Card {
        area: MARKET.to_owned(),
        kind: "listing".to_owned(),
        data: data.to_owned(),
        images,
    }
}

fn mxid(name: &str) -> String {
    format!("@{name}:matrix.test")
}

async fn room(account: &Account, id: &str) -> Option<RoomSummary> {
    account.rooms().await.into_iter().find(|r| r.id == id)
}

async fn cards(account: &Account, id: &str) -> Vec<Message> {
    let mut all = account.messages(id).await.unwrap_or_default();
    all.retain(|m| m.kind == MessageKind::Card && m.event_id.is_some());
    all
}

/// Ein kleines JPEG mit Ortsangabe.
fn photo() -> Vec<u8> {
    let mut bytes = vec![0xFF, 0xD8, 0xFF, 0xE1, 0, 12];
    bytes.extend(b"Exif\0\0GPS!");
    bytes.extend([0xFF, 0xDA, 0, 4, 1, 2, 9, 9, 0xFF, 0xD9]);
    bytes
}

#[tokio::test(flavor = "multi_thread")]
async fn offene_tafel_mit_karten_und_bild() {
    use_call_homeserver();
    let (anna, _, anna_name, _) = new_account("anna").await;
    let (bert, _, _, _) = new_account("bert").await;
    let name = unique("Fahrräder ");
    let board = anna
        .create_board(
            MARKET,
            None,
            Access::Open,
            &name,
            "Alles mit Rad",
            r#"{"region":"31"}"#,
            true,
        )
        .await
        .unwrap();
    assert!(board.is_listed);

    let found = bert.find_boards(MARKET, None, &name, None).await.unwrap();
    assert_eq!(found.len(), 1);
    assert_eq!(
        (found[0].access, found[0].room.is_joined),
        (Access::Open, false)
    );
    // Weder andere Bereiche noch die Suche nach Foren finden sie.
    assert!(bert
        .find_boards("dating", None, &name, None)
        .await
        .unwrap()
        .is_empty());
    assert!(bert
        .find_boards(MARKET, Some("x"), &name, None)
        .await
        .unwrap()
        .is_empty());
    assert!(bert.find_forums(&name, None).await.unwrap().is_empty());
    let direct = bert
        .find_boards(MARKET, None, &board.address, None)
        .await
        .unwrap();
    assert_eq!(direct[0].room.id, board.id);

    let image = anna
        .upload_card_image(&board.id, &photo(), Some((4, 3)))
        .await
        .unwrap();
    anna.post_card(
        &board.id,
        card(r#"{"price":12.5}"#, vec![image]),
        "Rad, 12,50 €",
    )
    .await
    .unwrap();
    bert.join_board(&board.id, None).await.unwrap();
    let summary = eventually("Tafel bei Bert samt Angaben", || async {
        room(&bert, &board.id)
            .await
            .filter(|r| r.area.as_ref().is_some_and(|a| a.about.is_some()))
    })
    .await;
    let area = summary.area.unwrap();
    assert_eq!(area.kind, AreaKind::Board(Access::Open, None));
    assert_eq!(area.about.as_deref(), Some(r#"{"region":"31"}"#));
    assert_eq!(area.topic, "Alles mit Rad");
    assert!(!area.can_moderate && !area.is_founder);
    let own = room(&anna, &board.id).await.unwrap().area.unwrap();
    assert!(own.can_moderate && own.is_founder);
    eventually("Tafel meldet nichts", || async {
        room(&bert, &board.id)
            .await
            .filter(|r| r.notify == Notify::Nothing)
    })
    .await;

    let seen = eventually("Karte von vor dem Beitritt", || async {
        let _ = bert.load_older(&board.id).await;
        cards(&bert, &board.id).await.pop()
    })
    .await;
    let shown = seen.card.unwrap();
    assert_eq!(
        (seen.body.as_str(), shown.data.as_str()),
        ("Rad, 12,50 €", r#"{"price":12.5}"#)
    );
    let bytes = bert
        .card_image(&shown.images[0].source, false)
        .await
        .unwrap();
    assert!(!bytes.windows(3).any(|w| w == b"GPS"));

    // Bearbeiten darf nur, wem die Karte gehoert; loeschen auch die Aufsicht.
    let id = seen.event_id.unwrap();
    let newer = card(r#"{"price":10}"#, Vec::new());
    let denied = bert.edit_card(&board.id, &id, newer.clone(), "x").await;
    assert!(matches!(denied, Err(CoreError::MessageNotFound)));
    anna.edit_card(&board.id, &id, newer.clone(), "Rad, 10 €")
        .await
        .unwrap();
    eventually("geaenderte Karte", || async {
        let card = cards(&bert, &board.id).await.pop()?;
        (card.edited && card.card.as_ref() == Some(&newer)).then_some(())
    })
    .await;
    bert.post_card(&board.id, card("{}", Vec::new()), "Von Bert")
        .await
        .unwrap();
    eventually("Anna fuehrt die Aufsicht", || async {
        room(&anna, &board.id)
            .await?
            .area?
            .can_moderate
            .then_some(())
    })
    .await;
    let foreign = eventually("Berts Karte bei Anna", || async {
        cards(&anna, &board.id)
            .await
            .into_iter()
            .find(|c| !c.is_own)
    })
    .await;
    anna.delete_message(&board.id, &foreign.event_id.unwrap())
        .await
        .unwrap();
    eventually("Berts Karte ist weg", || async {
        (cards(&bert, &board.id).await.len() == 1).then_some(())
    })
    .await;

    // Ein anderes Plugin kommt hier nicht hinein.
    let mut other = card("{}", Vec::new());
    other.area = "dating".to_owned();
    assert!(anna.post_card(&board.id, other, "x").await.is_err());
    assert!(anna_name.starts_with("anna"));
}

#[tokio::test(flavor = "multi_thread")]
async fn verschluesselte_und_geschlossene_tafel() {
    use_call_homeserver();
    let (anna, _, _, _) = new_account("anna").await;
    let (bert, _, bert_name, _) = new_account("bert").await;
    let name = unique("Region ");
    let sealed = anna
        .create_board(
            "dating",
            Some("nord"),
            Access::Sealed,
            &name,
            "",
            "{}",
            true,
        )
        .await
        .unwrap();
    let mut before = card(r#"{"n":1}"#, Vec::new());
    before.area = "dating".to_owned();
    let mut after = before.clone();
    after.data = r#"{"n":2}"#.to_owned();
    anna.post_card(&sealed.id, before, "Vorher").await.unwrap();

    let found = bert
        .find_boards("dating", Some("nord"), &name, None)
        .await
        .unwrap();
    assert_eq!(
        (found[0].access, found[0].kind.as_deref()),
        (Access::Sealed, Some("nord"))
    );
    bert.join_board(&sealed.id, None).await.unwrap();
    eventually("verschluesselt bei Bert", || async {
        let area = room(&bert, &sealed.id).await?.area?;
        (area.kind == AreaKind::Board(Access::Sealed, Some("nord".to_owned()))).then_some(())
    })
    .await;
    eventually("Anna sieht Bert", || async {
        (anna.joined_member_count(&sealed.id).await == Some(2)).then_some(())
    })
    .await;
    anna.post_card(&sealed.id, after, "Nachher").await.unwrap();
    eventually("neue Karte bei Bert", || async {
        cards(&bert, &sealed.id)
            .await
            .into_iter()
            .find(|c| c.body == "Nachher")
    })
    .await;
    let _ = bert.load_older(&sealed.id).await;
    assert!(cards(&bert, &sealed.id)
        .await
        .iter()
        .all(|c| c.body != "Vorher"));

    let closed = anna
        .create_board(MARKET, None, Access::Closed, "Haus 7", "", "{}", true)
        .await
        .unwrap();
    assert!(bert.join_board(&closed.id, None).await.is_err());
    anna.invite(&closed.id, &mxid(&bert_name)).await.unwrap();
    let invite = eventually("Einladung aufs Brett", || async {
        room(&bert, &closed.id).await.filter(|r| r.is_invite)
    })
    .await;
    let area = invite.area.unwrap();
    assert_eq!(area.area, MARKET);
    assert_eq!(area.kind, AreaKind::Board(Access::Closed, None));
    bert.join_board(&closed.id, None).await.unwrap();
    eventually("Bert auf dem Brett", || async {
        room(&bert, &closed.id)
            .await
            .filter(|r| !r.is_invite && r.is_encrypted)
    })
    .await;
}

#[tokio::test(flavor = "multi_thread")]
async fn gespraeche_bleiben_von_privaten_getrennt() {
    use_call_homeserver();
    let (anna, _, anna_name, _) = new_account("anna").await;
    let (bert, _, bert_name, _) = new_account("bert").await;
    let bert_id = mxid(&bert_name);
    let about = r#"{"listing":"$rad"}"#;
    let (chat, new) = anna.start_area_chat(MARKET, &bert_id, about).await.unwrap();
    assert!(new);
    let request = eventually("Anfrage bei Bert", || async {
        room(&bert, &chat)
            .await
            .filter(|r| r.is_invite && r.peer.is_some())
    })
    .await;
    assert_eq!(request.area.unwrap().area, MARKET);
    assert_eq!(request.peer, Some(mxid(&anna_name)));
    assert_eq!(request.name, anna_name);
    bert.join(&chat).await.unwrap();
    let mut hints = Box::pin(bert.notifications());
    let joined = eventually("Gespraech bei Bert samt Angaben", || async {
        room(&bert, &chat).await.filter(|r| {
            !r.is_invite && r.is_encrypted && r.area.as_ref().is_some_and(|a| a.about.is_some())
        })
    })
    .await;
    assert_eq!(joined.area.unwrap().about.as_deref(), Some(about));

    // Dieselbe Anzeige fuehrt ins selbe Gespraech, eine andere in ein neues.
    eventually("Bert im Raum", || async {
        (anna.joined_member_count(&chat).await == Some(2)).then_some(())
    })
    .await;
    let again = anna
        .start_area_chat(MARKET, &bert_id, r#"{ "listing": "$rad" }"#)
        .await
        .unwrap();
    assert_eq!(again, (chat.clone(), false));
    let other = anna
        .start_area_chat(MARKET, &bert_id, r#"{"listing":"$sofa"}"#)
        .await
        .unwrap();
    assert!(other.1 && other.0 != chat);

    // Der private Chat mit derselben Person ist ein anderer Raum.
    let private = anna.start_direct_chat(&bert_id).await.unwrap();
    assert!(private != chat && private != other.0);
    let private = eventually("privater Chat", || room(&anna, &private)).await;
    assert_eq!(private.area, None);

    anna.send_text(&chat, "Geheimwort Pastinake", &[])
        .await
        .unwrap();
    // Die Einladung ins zweite Gespraech meldet sich auch, je nach Laufzeit zuerst.
    let hint = tokio::time::timeout(std::time::Duration::from_secs(30), async {
        loop {
            let hint = hints.next().await.unwrap();
            assert_eq!(hint.area.is_some(), hint.room_id != private.id);
            if !hint.is_invite {
                break hint;
            }
        }
    })
    .await
    .unwrap();
    assert_eq!(
        (hint.area.as_deref(), hint.room_id),
        (Some(MARKET), chat.clone())
    );
    eventually("Text bei Bert", || async {
        let all = bert.messages(&chat).await.ok()?;
        all.into_iter().find(|m| m.body.contains("Pastinake"))
    })
    .await;
    assert!(bert.search_messages("Pastinake").await.unwrap().is_empty());

    // Auch ein gewoehnlich gesendetes Foto verraet hier keinen Ort.
    let path = temp_dir("foto").join("rad.jpg");
    std::fs::write(&path, photo()).unwrap();
    anna.send_file(&chat, &path, None, None, None)
        .await
        .unwrap();
    let id = eventually("Foto bei Bert", || async {
        let all = bert.messages(&chat).await.ok()?;
        let photo = all.into_iter().find(|m| m.kind == MessageKind::Image)?;
        photo.event_id
    })
    .await;
    let bytes = bert.attachment_bytes(&chat, &id, false).await.unwrap();
    assert!(bytes.len() > 10 && !bytes.windows(3).any(|w| w == b"GPS"));

    // Ein Video ebenso: Kopf, dann der Kasten mit dem Aufnahmeort.
    let path = temp_dir("video").join("rad.mp4");
    let film = b"\0\0\0\x0cftypisom\0\0\0\x18moov\0\0\0\x10udta+52.5200";
    std::fs::write(&path, film).unwrap();
    anna.send_file(&chat, &path, None, None, None)
        .await
        .unwrap();
    let id = eventually("Video bei Bert", || async {
        let all = bert.messages(&chat).await.ok()?;
        let video = all.into_iter().find(|m| m.kind == MessageKind::Video)?;
        video.event_id
    })
    .await;
    let bytes = bert.attachment_bytes(&chat, &id, false).await.unwrap();
    assert_eq!(bytes.len(), film.len());
    assert!(bytes.starts_with(b"\0\0\0\x0cftypisom") && !bytes.ends_with(b"5200"));
}

#[tokio::test(flavor = "multi_thread")]
async fn zeichen_an_fremde_und_ablage() {
    use_call_homeserver();
    let (anna, _, anna_name, _) = new_account("anna").await;
    let (bert, _, bert_name, _) = new_account("bert").await;
    let mut changes = Box::pin(bert.signal_updates());
    // Bert muss einmal abgeglichen haben, sonst kennt der Server sein Geraet nicht.
    eventually("Berts Geraet", || async { bert.sync_mode() }).await;
    eventually("Zeichen geht hinaus", || async {
        anna.send_signal("dating", &mxid(&bert_name), "like", r#"{"a":1}"#)
            .await
            .ok()
    })
    .await;
    let area = tokio::time::timeout(std::time::Duration::from_secs(30), changes.next())
        .await
        .unwrap();
    assert_eq!(area.as_deref(), Some("dating"));
    let signals = bert.signals("dating").await.unwrap();
    assert_eq!(signals.len(), 1);
    assert_eq!(signals[0].sender, mxid(&anna_name));
    assert_eq!(
        (signals[0].kind.as_str(), signals[0].data.as_str()),
        ("like", r#"{"a":1}"#)
    );
    assert!(bert.signals(MARKET).await.unwrap().is_empty());
    bert.forget_signal("dating", &signals[0].id).await.unwrap();
    assert!(bert.signals("dating").await.unwrap().is_empty());

    let unknown = anna
        .send_signal("dating", "@gibtesnicht:matrix.test", "like", "{}")
        .await;
    assert!(matches!(unknown, Err(CoreError::NotReachable)));

    anna.set_area_value(MARKET, "k", Some("1")).await.unwrap();
    assert_eq!(
        anna.area_value(MARKET, "k").await.unwrap().as_deref(),
        Some("1")
    );
    assert_eq!(anna.area_value("dating", "k").await.unwrap(), None);
    anna.set_area_value(MARKET, "k", None).await.unwrap();
    assert_eq!(anna.area_value(MARKET, "k").await.unwrap(), None);
}

#[tokio::test(flavor = "multi_thread")]
async fn gruppe_nur_im_bereich() {
    use_call_homeserver();
    let (anna, _, anna_name, _) = new_account("anna").await;
    let (bert, _, bert_name, _) = new_account("bert").await;
    let (cleo, _, cleo_name, _) = new_account("cleo").await;
    let about = r#"{"round":"abc"}"#;
    let group = anna
        .create_area_group("meet", " Spieleabend ", about, &[mxid(&bert_name)], false)
        .await
        .unwrap();
    let invite = eventually("Einladung bei Bert", || async {
        room(&bert, &group)
            .await
            .filter(|r| r.is_invite && r.peer.is_some())
    })
    .await;
    assert_eq!(invite.name, "Spieleabend");
    assert_eq!(invite.peer, Some(mxid(&anna_name)));
    assert_eq!(invite.area.unwrap().kind, AreaKind::Group);

    // Vor dem Beitritt gesendet, nach der Einladung: Bert liest es trotzdem.
    let address = Card {
        area: "meet".to_owned(),
        kind: "address".to_owned(),
        data: "{}".to_owned(),
        images: Vec::new(),
    };
    anna.post_card(&group, address, "Marktplatz 1")
        .await
        .unwrap();
    bert.join(&group).await.unwrap();
    let joined = eventually("Gruppe bei Bert samt Angaben", || async {
        room(&bert, &group).await.filter(|r| {
            !r.is_invite && r.is_encrypted && r.area.as_ref().is_some_and(|a| a.about.is_some())
        })
    })
    .await;
    assert!(!joined.is_direct && joined.peer.is_none());
    assert!(joined.notify != Notify::Nothing);
    let area = joined.area.unwrap();
    assert_eq!(area.about.as_deref(), Some(about));
    assert_eq!(area.creator.as_deref(), Some(&*mxid(&anna_name)));
    assert!(!area.can_moderate);
    eventually("Karte von vor dem Beitritt", || async {
        let _ = bert.load_older(&group).await;
        cards(&bert, &group)
            .await
            .into_iter()
            .find(|m| m.body == "Marktplatz 1")
    })
    .await;

    anna.invite(&group, &mxid(&cleo_name)).await.unwrap();
    eventually("Einladung bei Cleo", || async {
        room(&cleo, &group).await.filter(|r| r.is_invite)
    })
    .await;
    cleo.join(&group).await.unwrap();
    let people = eventually("drei Leute", || async {
        let people = anna.people(&group).await.ok()?.people;
        let joined = people.iter().filter(|p| p.presence == Presence::Joined);
        (joined.count() == 3).then_some(people)
    })
    .await;
    assert!(people[0].is_own && people[0].role != Role::Member);

    // Gaeste holen niemanden an der Aufsicht vorbei hinein.
    let (_dora, _, dora_name, _) = new_account("dora").await;
    assert!(cleo.invite(&group, &mxid(&dora_name)).await.is_err());

    // Aufsicht geben und nehmen.
    let bert_id = mxid(&bert_name);
    anna.set_role(&group, &bert_id, Role::Moderator)
        .await
        .unwrap();
    eventually("Bert hat die Aufsicht", || async {
        let area = room(&bert, &group).await?.area?;
        area.can_moderate.then_some(())
    })
    .await;

    // Ein Gespraech zu zweit findet nie die Gruppe, die Suche auch nicht.
    let (chat, is_new) = anna.start_area_chat("meet", &bert_id, about).await.unwrap();
    assert!(is_new && chat != group);
    let private = anna.start_direct_chat(&bert_id).await.unwrap();
    assert_ne!(private, group);
    anna.send_text(&group, "Geheimwort Topinambur", &[])
        .await
        .unwrap();
    eventually("Text bei Bert", || async {
        let all = bert.messages(&group).await.ok()?;
        all.into_iter().find(|m| m.body.contains("Topinambur"))
    })
    .await;
    assert!(bert.search_messages("Topinambur").await.unwrap().is_empty());
    assert!(matches!(
        anna.create_area_group("meet", " ", "{}", &[], false).await,
        Err(CoreError::NameMissing)
    ));
}

#[tokio::test(flavor = "multi_thread")]
async fn tafel_auf_anfrage() {
    use_call_homeserver();
    let (anna, _, _, _) = new_account("anna").await;
    let (bert, _, bert_name, _) = new_account("bert").await;
    let (cora, _, cora_name, _) = new_account("cora").await;
    let name = unique("Haus ");
    let board = anna
        .create_board(MARKET, None, Access::OnRequest, &name, "", "{}", true)
        .await
        .unwrap();
    let kind = AreaKind::Board(Access::OnRequest, None);
    let waiting = |expected: usize| {
        let (anna, id) = (&anna, &board.id);
        move || async move {
            let area = room(anna, id).await?.area?;
            (area.waiting.len() == expected).then_some(area.waiting)
        }
    };

    let found = bert.find_boards(MARKET, None, &name, None).await.unwrap();
    assert_eq!(found[0].access, Access::OnRequest);
    assert!(!found[0].room.is_asked);
    let by_address = bert
        .find_boards(MARKET, None, &board.address, None)
        .await
        .unwrap();
    assert_eq!(by_address[0].access, Access::OnRequest);

    // Ohne Zusage kommt niemand hinein.
    assert!(bert.join_board(&board.id, None).await.is_err());
    bert.ask_to_join(&board.id, None, " Dritter Stock ")
        .await
        .unwrap();
    let found = bert.find_boards(MARKET, None, &name, None).await.unwrap();
    assert!(found[0].room.is_asked);
    assert!(bert.join_board(&board.id, None).await.is_err());
    // Eine offene Anfrage ist noch kein Raum in der Liste.
    assert!(room(&bert, &board.id).await.is_none());

    let asked = eventually("Anfrage bei Anna", waiting(1)).await;
    assert_eq!(asked[0].user_id, mxid(&bert_name));
    assert_eq!(asked[0].reason, "Dritter Stock");
    anna.invite(&board.id, &mxid(&bert_name)).await.unwrap();
    eventually("Zusage bei Bert", || async {
        room(&bert, &board.id).await.filter(|r| r.is_invite)
    })
    .await;
    bert.join_board(&board.id, None).await.unwrap();
    eventually("Bert auf der Tafel", || async {
        let area = room(&bert, &board.id)
            .await
            .filter(|r| !r.is_invite)?
            .area?;
        (area.kind == kind).then_some(())
    })
    .await;
    eventually("keine Anfrage mehr", waiting(0)).await;

    // Mitglieder holen niemanden an der Aufsicht vorbei und sehen Anfragen nicht.
    assert!(bert.invite(&board.id, &mxid(&cora_name)).await.is_err());
    cora.ask_to_join(&board.id, None, "").await.unwrap();
    eventually("Anfrage von Cora", waiting(1)).await;
    let seen = room(&bert, &board.id).await.unwrap().area.unwrap();
    assert!(seen.waiting.is_empty());

    // Abgelehnt, erneut angefragt und selbst zurueckgezogen.
    anna.remove_member(&board.id, &mxid(&cora_name))
        .await
        .unwrap();
    eventually("abgelehnt", waiting(0)).await;
    assert!(cora.join_board(&board.id, None).await.is_err());
    cora.ask_to_join(&board.id, None, "").await.unwrap();
    eventually("zweite Anfrage", waiting(1)).await;
    cora.leave(&board.id).await.unwrap();
    eventually("zurueckgezogen", waiting(0)).await;
}

#[tokio::test(flavor = "multi_thread")]
async fn offene_verschluesselte_tafel_auf_anfrage_umstellen() {
    use_call_homeserver();
    let (anna, _, _, _) = new_account("anna").await;
    let (bert, _, _, _) = new_account("bert").await;
    let (cora, _, _, _) = new_account("cora").await;
    let name = unique("Treff ");
    let board = anna
        .create_board(MARKET, None, Access::Sealed, &name, "", "{}", true)
        .await
        .unwrap();
    bert.join_board(&board.id, None).await.unwrap();
    eventually("Bert dabei", || async {
        (anna.joined_member_count(&board.id).await == Some(2)).then_some(())
    })
    .await;
    assert!(bert.require_request(&board.id).await.is_err());
    anna.require_request(&board.id).await.unwrap();
    eventually("umgestellt bei Bert", || async {
        let area = room(&bert, &board.id).await?.area?;
        (area.kind == AreaKind::Board(Access::OnRequest, None)).then_some(())
    })
    .await;
    assert!(cora.join_board(&board.id, None).await.is_err());
    let found = cora.find_boards(MARKET, None, &name, None).await.unwrap();
    assert_eq!(found[0].access, Access::OnRequest);

    let open = anna
        .create_board(
            MARKET,
            None,
            Access::Open,
            &unique("Markt "),
            "",
            "{}",
            true,
        )
        .await
        .unwrap();
    assert!(anna.require_request(&open.id).await.is_err());
}

/// Der Abgleich liefert einen neuen Raum mitunter in Teilen, die Rechte zuletzt.
#[tokio::test(flavor = "multi_thread")]
async fn wer_dabei_ist_steht_sofort_nach_dem_anlegen_fest() {
    use_call_homeserver();
    let (anna, _, _, _) = new_account("anna").await;
    for _ in 0..5 {
        let board = anna
            .create_board(MARKET, None, Access::Closed, "Haus 7", "", "{}", true)
            .await
            .unwrap();
        let people = anna.people(&board.id).await.unwrap();
        assert!(people.people.iter().any(|p| p.is_own));
    }
}

/// Sonst rechnete ein Bereich kurz mit dem alten Stand weiter und bearbeitete
/// die Karte noch einmal.
#[tokio::test(flavor = "multi_thread")]
async fn bearbeitete_karte_zeigt_nie_wieder_den_alten_stand() {
    use_call_homeserver();
    let (anna, _, _, _) = new_account("anna").await;
    let board = anna
        .create_board(MARKET, None, Access::Closed, "Haus 7", "", "{}", true)
        .await
        .unwrap();
    anna.post_card(&board.id, card(r#"{"n":0}"#, Vec::new()), "Karte")
        .await
        .unwrap();
    let sent = eventually("Karte gesendet", || async {
        cards(&anna, &board.id)
            .await
            .into_iter()
            .find_map(|m| m.event_id)
    })
    .await;
    let (_, stream) = anna.subscribe_messages(&board.id).await.unwrap();
    let mut stream = Box::pin(stream);
    for n in 1..=5 {
        let new = format!(r#"{{"n":{n}}}"#);
        anna.edit_card(&board.id, &sent, card(&new, Vec::new()), "Karte")
            .await
            .unwrap();
        let mut reached = false;
        while let Ok(Some(messages)) =
            tokio::time::timeout(std::time::Duration::from_secs(2), stream.next()).await
        {
            let shown = messages.into_iter().find_map(|m| m.card).unwrap().data;
            assert!(!reached || shown == new, "{shown} nach {new}");
            reached |= shown == new;
            assert!(reached || shown == format!(r#"{{"n":{}}}"#, n - 1));
        }
        assert!(reached);
    }
}

/// Die ersten Bytes einer Aufnahme reichen, abgespielt wird hier nichts.
fn sound() -> Vec<u8> {
    [b"OggS".as_slice(), &[7; 400]].concat()
}

#[tokio::test(flavor = "multi_thread")]
async fn aufnahmen_nur_verschluesselt() {
    use_call_homeserver();
    let (anna, _, _, _) = new_account("anna").await;
    let (bert, _, bert_name, _) = new_account("bert").await;
    let (cora, _, _, _) = new_account("cora").await;
    let open = anna
        .create_board(
            MARKET,
            None,
            Access::Open,
            &unique("Markt "),
            "",
            "{}",
            true,
        )
        .await
        .unwrap();
    let denied = anna.upload_card_sound(&open.id, &sound()).await;
    assert!(matches!(denied, Err(CoreError::SoundNeedsEncryption)));

    let board = anna
        .create_board(MARKET, None, Access::Closed, "Haus 7", "", "{}", true)
        .await
        .unwrap();
    let source = anna.upload_card_sound(&board.id, &sound()).await.unwrap();
    assert!(source.contains("\"file\""), "{source}");
    assert_eq!(anna.card_sound(&source).await.unwrap(), sound());
    // Was der Server hat, ist nicht lesbar. Es fragt jemand Drittes,
    // weil der Zwischenspeicher des SDK nur die Adresse unterscheidet.
    let file: serde_json::Value = serde_json::from_str(&source).unwrap();
    let plain = serde_json::json!({ "url": file["file"]["url"] }).to_string();
    let raw = cora.card_image(&plain, false).await.unwrap();
    assert!(!raw.windows(4).any(|w| w == b"OggS"));

    // Einfache Adressen und anderes als Aufnahmen spielt niemand ab.
    let denied = anna.card_sound(&plain).await;
    assert!(matches!(denied, Err(CoreError::SoundNotReadable)));
    assert!(anna.card_sound("mxc://matrix.test/abc").await.is_err());
    let denied = anna.upload_card_sound(&board.id, &photo()).await;
    assert!(matches!(denied, Err(CoreError::SoundNotReadable)));
    let image = anna
        .upload_card_image(&board.id, &photo(), None)
        .await
        .unwrap();
    let denied = anna.card_sound(&image.source).await;
    assert!(matches!(denied, Err(CoreError::SoundNotReadable)));
    let long = [sound(), vec![0; 10 * 1024 * 1024]].concat();
    let denied = anna.upload_card_sound(&board.id, &long).await;
    assert!(matches!(denied, Err(CoreError::SoundTooLarge)));

    anna.invite(&board.id, &mxid(&bert_name)).await.unwrap();
    eventually("Einladung", || async { room(&bert, &board.id).await }).await;
    bert.join_board(&board.id, None).await.unwrap();
    assert_eq!(bert.card_sound(&source).await.unwrap(), sound());
}

#[tokio::test(flavor = "multi_thread")]
async fn einladen_nur_durch_die_aufsicht() {
    use_call_homeserver();
    let (anna, _, _, _) = new_account("anna").await;
    let (bert, _, bert_name, _) = new_account("bert").await;
    let (_cora, _, cora_name, _) = new_account("cora").await;
    let board = anna
        .create_board(
            MARKET,
            Some("book"),
            Access::Closed,
            "Buch",
            "",
            "{}",
            false,
        )
        .await
        .unwrap();
    anna.invite(&board.id, &mxid(&bert_name)).await.unwrap();
    eventually("Einladung", || async { room(&bert, &board.id).await }).await;
    bert.join_board(&board.id, None).await.unwrap();
    eventually("Bert dabei", || async {
        (bert.joined_member_count(&board.id).await == Some(2)).then_some(())
    })
    .await;
    assert!(bert.invite(&board.id, &mxid(&cora_name)).await.is_err());
    anna.invite(&board.id, &mxid(&cora_name)).await.unwrap();
}
