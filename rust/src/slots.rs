//! Welche Konten gerade angemeldet sind: das private und dazu hoechstens eines
//! je Bereich.
//!
//! Der Weg zum richtigen Konto steht nur hier. Hat ein Bereich ein eigenes
//! Konto, geht nichts aus diesem Bereich ueber das private, auch nicht in
//! Raeumen, denen das private Konto frueher beigetreten ist.

use std::{
    collections::{BTreeMap, BTreeSet},
    sync::Arc,
};

use tokio::sync::{watch, RwLock};

use crate::{
    api::account::{text, SessionInfo},
    core::Account,
};

struct Active {
    account: Arc<Account>,
    /// Wird beim Abmelden ausgeloest und beendet alle laufenden Beobachter.
    shutdown: watch::Sender<bool>,
}

/// Das private Konto unter `None`, die der Bereiche unter deren Namen.
static ACTIVE: RwLock<BTreeMap<Option<String>, Active>> = RwLock::const_new(BTreeMap::new());

/// Bereiche, die ein eigenes Konto haben, auch wenn es gerade nicht laeuft. Fuer
/// sie springt nie das private ein.
static RESERVED: RwLock<BTreeSet<String>> = RwLock::const_new(BTreeSet::new());

const MISSING: &str = "Das eigene Konto dieses Bereichs ist nicht angemeldet";

pub(crate) async fn reserve(area: &str, reserved: bool) {
    let mut all = RESERVED.write().await;
    if reserved {
        all.insert(area.to_owned());
    } else {
        all.remove(area);
    }
}

/// Ein angemeldetes Konto.
pub(crate) struct Slot {
    pub account: Arc<Account>,
    pub shutdown: watch::Receiver<bool>,
    area: Option<String>,
}

/// Trennt in Bildadressen den Bereich, dessen Konto sie kennt, von der Adresse.
const PICTURE_SEPARATOR: char = '|';

impl Slot {
    fn new(area: &Option<String>, active: &Active) -> Self {
        Self {
            account: active.account.clone(),
            shutdown: active.shutdown.subscribe(),
            area: area.clone(),
        }
    }

    /// Merkt in der Adresse eines Bildes, ueber welches Konto es zu laden ist.
    /// Sonst fragte das private Konto seinen Server nach Bildern aus Bereichen.
    pub fn picture(&self, url: Option<String>) -> Option<String> {
        match &self.area {
            Some(area) => url.map(|url| format!("{area}{PICTURE_SEPARATOR}{url}")),
            None => url,
        }
    }
}

/// Nimmt ein Konto in Betrieb und beendet das bisherige an dieser Stelle.
pub(crate) async fn activate(
    area: Option<String>,
    account: Account,
) -> Result<SessionInfo, String> {
    let session = account.session();
    let mut active = ACTIVE.write().await;
    let taken = active
        .iter()
        .any(|(other, a)| *other != area && a.account.session().user_id == session.user_id);
    if taken {
        account.stop().await;
        return Err("Dieses Konto benutzt du in Simul schon. Nimm ein anderes.".to_owned());
    }
    if let Some(area) = &area {
        reserve(area, true).await;
    }
    account.start_sync();
    let (shutdown, _) = watch::channel(false);
    let previous = active.insert(
        area,
        Active {
            account: Arc::new(account),
            shutdown,
        },
    );
    drop(active);
    if let Some(previous) = previous {
        let _ = previous.shutdown.send(true);
        previous.account.stop().await;
    }
    Ok(session.into())
}

/// Nimmt ein Konto ausser Betrieb, ohne es beim Server abzumelden.
pub(crate) async fn take(area: &Option<String>) -> Option<Arc<Account>> {
    let active = ACTIVE.write().await.remove(area)?;
    let _ = active.shutdown.send(true);
    Some(active.account)
}

/// Das private Konto (`None`) oder genau das eines Bereichs.
pub(crate) async fn slot(area: Option<String>) -> Result<Slot, String> {
    ACTIVE
        .read()
        .await
        .get(&area)
        .map(|active| Slot::new(&area, active))
        .ok_or_else(|| "Nicht angemeldet".to_owned())
}

/// Das private Konto.
pub(crate) async fn account() -> Result<Arc<Account>, String> {
    slot(None).await.map(|slot| slot.account)
}

/// Alle Konten, die gerade laufen.
pub(crate) async fn accounts() -> Vec<Arc<Account>> {
    let active = ACTIVE.read().await;
    active.values().map(|a| a.account.clone()).collect()
}

/// Das Konto, mit dem man in einem Bereich ist: das eigene des Bereichs, sonst
/// das private.
pub(crate) async fn slot_for_area(area: &str) -> Result<Slot, String> {
    match slot(Some(area.to_owned())).await {
        Ok(slot) => Ok(slot),
        Err(_) if RESERVED.read().await.contains(area) => Err(MISSING.to_owned()),
        Err(_) => slot(None).await,
    }
}

pub(crate) async fn for_area(area: &str) -> Result<Arc<Account>, String> {
    slot_for_area(area).await.map(|slot| slot.account)
}

/// Das Konto, dem ein Chat gehoert.
pub(crate) async fn slot_for_room(chat: &str) -> Result<Slot, String> {
    let active = ACTIVE.read().await;
    for (area, side) in active.iter() {
        if area.is_some() && side.account.room_area(chat) == *area {
            return Ok(Slot::new(area, side));
        }
    }
    let main = active
        .get(&None)
        .ok_or_else(|| "Nicht angemeldet".to_owned())?;
    if let Some(area) = main.account.room_area(chat) {
        if RESERVED.read().await.contains(&area) {
            return Err(
                "Dieser Chat gehört zu deinem privaten Konto, der Bereich hat ein eigenes"
                    .to_owned(),
            );
        }
    }
    // Ein eben angelegter Raum nennt seinen Bereich erst nach dem Abgleich.
    let fresh = active
        .iter()
        .find(|(area, side)| area.is_some() && side.account.knows_room(chat));
    if let (Some((area, side)), false) = (fresh, main.account.knows_room(chat)) {
        return Ok(Slot::new(area, side));
    }
    Ok(Slot::new(&None, main))
}

pub(crate) async fn for_room(chat: &str) -> Result<Arc<Account>, String> {
    slot_for_room(chat).await.map(|slot| slot.account)
}

/// Laedt ein Bild ueber das Konto, von dem seine Adresse stammt.
pub(crate) async fn load_picture(url: &str) -> Result<Vec<u8>, String> {
    let (account, url) = match url.split_once(PICTURE_SEPARATOR) {
        Some((area, url)) => (slot(Some(area.to_owned())).await?.account, url),
        None => (account().await?, url),
    };
    account.picture(url).await.map_err(text)
}
