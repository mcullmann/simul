//! Bezahlen unter Freunden gegen den lokalen Wegwerf-Testserver.
//! Es fliesst nie Geld; die IBAN ist das Beispiel aus der Norm.

#![recursion_limit = "256"]

mod common;

use common::{eventually, pair};
use rust_lib_messenger::core::{
    Account, CoreError, Ledger, Message, MessageKind, PayeeTrust, PaymentKind, PaymentProfile,
    PaymentState,
};

const IBAN: &str = "DE89 3704 0044 0532 0130 00";
const OTHER_IBAN: &str = "DE02 1203 0000 0000 2020 51";

fn profile(iban: &str) -> PaymentProfile {
    PaymentProfile {
        name: "Anna Test".to_owned(),
        iban: iban.to_owned(),
        links: vec!["paypal.me/annatest".to_owned()],
    }
}

/// Wartet auf eine gesendete Zahlung, auf die `check` zutrifft.
async fn payment(
    account: &Account,
    room_id: &str,
    what: &str,
    check: impl Fn(&Message) -> bool,
) -> Message {
    eventually(what, || async {
        let messages = account.messages(room_id).await.ok()?;
        messages
            .into_iter()
            .rev()
            .find(|m| m.kind == MessageKind::Payment && m.event_id.is_some() && check(m))
    })
    .await
}

async fn ledger(account: &Account, room_id: &str, entries: usize) -> Ledger {
    eventually("Eintraege der Gruppenkasse", || async {
        let ledger = account.ledger(room_id).await.expect("Kasse lesen");
        (ledger.entries.len() == entries).then_some(ledger)
    })
    .await
}

fn balance(ledger: &Ledger, account: &Account) -> i64 {
    let me = account.session().user_id;
    let person = ledger.people.iter().find(|p| p.user_id == me);
    person.map_or(0, |p| p.cents)
}

#[tokio::test(flavor = "multi_thread")]
async fn anfrage_wird_bezahlt_und_bestaetigt() {
    let (anna, bert, room) = pair().await;
    let bert_id = bert.session().user_id;

    let missing = anna.request_payment(&room, &bert_id, 1250, "Pizza", false);
    assert!(matches!(
        missing.await,
        Err(CoreError::PaymentProfileMissing)
    ));
    let wrong = anna.set_payment_profile(profile("DE00 1234")).await;
    assert!(matches!(wrong, Err(CoreError::InvalidIban)));
    anna.set_payment_profile(profile(IBAN)).await.unwrap();
    assert_eq!(anna.payment_profile().await.unwrap().iban, IBAN);

    anna.request_payment(&room, &bert_id, 1250, "Pizza", false)
        .await
        .expect("Anfragen");
    let request = payment(&bert, &room, "Anfrage bei Bert", |_| true).await;
    assert_eq!(request.body, "Zahlungsanfrage: 12,50 € für Pizza");
    let details = request.payment.clone().unwrap();
    assert_eq!(details.state, PaymentState::Open);
    assert_eq!(details.peer.as_deref(), Some(bert_id.as_str()));
    let transfer = details.transfer.unwrap();
    assert_eq!(transfer.iban, IBAN);
    assert!(transfer.code.unwrap().contains("EUR12.50"));
    assert_eq!(details.links[0].url, "https://paypal.me/annatest/12.50EUR");

    let id = request.event_id.unwrap();
    // In der Chatliste steht der Kurztext, nie die IBAN.
    eventually("Vorschau bei Bert", || async {
        let rooms = bert.rooms().await;
        let preview = rooms.into_iter().find(|r| r.id == room)?.preview?;
        (preview.text == "Zahlungsanfrage: 12,50 € für Pizza").then_some(())
    })
    .await;
    assert_eq!(bert.search_messages("iban").await.unwrap().len(), 0);
    assert_eq!(bert.search_messages("pizza").await.unwrap().len(), 1);
    assert_eq!(bert.payee_trust(&room, &id).await.unwrap(), PayeeTrust::New);
    // Nur der Zahler meldet „bezahlt“, nur der Empfaenger „erhalten“.
    eventually("Anfrage bei Anna", || async {
        anna.payee_trust(&room, &id).await.ok()
    })
    .await;
    assert!(anna.mark_paid(&room, &id).await.is_err());
    assert!(bert.confirm_payment(&room, &id).await.is_err());

    bert.mark_paid(&room, &id).await.expect("Bezahlt");
    let is = |state| {
        let id = id.clone();
        move |m: &Message| {
            m.event_id.as_deref() == Some(&id) && m.payment.as_ref().unwrap().state == state
        }
    };
    payment(&anna, &room, "bezahlt bei Anna", is(PaymentState::Paid)).await;
    anna.confirm_payment(&room, &id).await.expect("Erhalten");
    payment(
        &bert,
        &room,
        "erhalten bei Bert",
        is(PaymentState::Received),
    )
    .await;

    // Beim naechsten Mal ist die Verbindung bekannt, eine andere faellt auf.
    for (iban, purpose, trust) in [
        (IBAN, "Kino", PayeeTrust::Known),
        (OTHER_IBAN, "Eis", PayeeTrust::Changed),
    ] {
        anna.set_payment_profile(profile(iban)).await.unwrap();
        anna.request_payment(&room, &bert_id, 900, purpose, false)
            .await
            .unwrap();
        let next = payment(&bert, &room, purpose, |m| {
            m.payment.as_ref().unwrap().purpose == purpose
        })
        .await;
        let id = next.event_id.unwrap();
        assert_eq!(bert.payee_trust(&room, &id).await.unwrap(), trust);
    }
    // Einfache Anfragen gehoeren nicht zur Gruppenkasse.
    assert!(bert.ledger(&room).await.unwrap().entries.is_empty());
}

#[tokio::test(flavor = "multi_thread")]
async fn gruppenkasse_rechnet_bei_beiden_gleich() {
    let (anna, bert, room) = pair().await;
    let (anna_id, bert_id) = (anna.session().user_id, bert.session().user_id);
    let both = [anna_id.clone(), bert_id.clone()];

    anna.add_expense(&room, 3001, "Einkauf", &both)
        .await
        .expect("Ausgabe");
    let first = ledger(&bert, &room, 1).await;
    assert_eq!(balance(&first, &bert), -1500);
    // Zwischendurch wird geschrieben, mehr als eine Seite vom Server.
    for i in 0..110 {
        bert.send_text(&room, &format!("Nachricht {i}"), &[])
            .await
            .unwrap();
    }
    bert.add_expense(&room, 1000, "Eis", &both).await.unwrap();

    for account in [&anna, &bert] {
        let state = ledger(account, &room, 2).await;
        assert_eq!(state.unreadable, 0);
        assert_eq!(balance(&state, &anna), 1000);
        assert_eq!(balance(&state, &bert), -1000);
        assert_eq!(state.transfers.len(), 1);
        assert_eq!(state.transfers[0].from, bert_id);
        assert_eq!(state.transfers[0].cents, 1000);
    }

    // Loeschen nimmt einen Eintrag wieder heraus, auch beim anderen.
    let ice = payment(&bert, &room, "Eis", |m| {
        let p = m.payment.as_ref().unwrap();
        p.kind == PaymentKind::Expense && p.purpose == "Eis"
    })
    .await;
    bert.delete_message(&room, &ice.event_id.unwrap())
        .await
        .unwrap();
    for account in [&anna, &bert] {
        assert_eq!(balance(&ledger(account, &room, 1).await, &bert), -1500);
    }

    // Anna bekommt das Geld: einmal ueber eine Anfrage, den Rest bar.
    anna.set_payment_profile(profile(IBAN)).await.unwrap();
    anna.request_payment(&room, &bert_id, 1000, "Gruppenkasse", true)
        .await
        .unwrap();
    let request = payment(&anna, &room, "eigene Anfrage", |m| {
        m.payment.as_ref().unwrap().kind == PaymentKind::Request
    })
    .await;
    anna.confirm_payment(&room, &request.event_id.unwrap())
        .await
        .unwrap();
    ledger(&anna, &room, 2).await;
    anna.settle_debt(&room, &bert_id, 500).await.unwrap();
    for account in [&anna, &bert] {
        let state = ledger(account, &room, 3).await;
        assert!(state.transfers.is_empty());
        assert_eq!(balance(&state, &bert), 0);
    }

    let stranger = ["@niemand:matrix.test".to_owned()];
    assert!(anna.add_expense(&room, 100, "x", &stranger).await.is_err());
    assert!(anna.add_expense(&room, 0, "x", &both).await.is_err());
    let members = bert.members(&room).await.unwrap();
    assert_eq!(members.len(), 2);
    assert!(members[0].is_own);
}
