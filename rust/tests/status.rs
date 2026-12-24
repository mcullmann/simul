//! Integrationstest fuer den Status. Er laeuft gegen Synapse aus der
//! Anruf-Testumgebung, denn Conduit kennt keine eigenen Profilfelder.

#![recursion_limit = "256"]

mod common;

use common::{eventually, pair, use_call_homeserver};
use rust_lib_messenger::core::Status;

#[tokio::test(flavor = "multi_thread")]
async fn status_setzen_sehen_entfernen() {
    use_call_homeserver();
    let (anna, bert, room_id) = pair().await;
    let anna_id = anna.session().user_id;
    let room = eventually("Chat zu zweit", || async {
        let rooms = bert.rooms().await;
        rooms
            .into_iter()
            .find(|r| r.id == room_id && r.peer.is_some())
    })
    .await;
    assert_eq!(room.peer.as_ref(), Some(&anna_id));

    assert_eq!(bert.status(&anna_id).await.unwrap(), None);
    anna.set_status("🌴", " Urlaub bis\nMontag ").await.unwrap();
    let expected = Status {
        emoji: "🌴".to_owned(),
        text: "Urlaub bis Montag".to_owned(),
    };
    assert_eq!(bert.status(&anna_id).await.unwrap(), Some(expected));
    anna.set_status("", "").await.unwrap();
    assert_eq!(bert.status(&anna_id).await.unwrap(), None);
}
