//! „Tuer offen“: Man zeigt ausgewaehlten Menschen, dass man gerade gern redet.
//!
//! Das geht verschluesselt von Geraet zu Geraet und steht in keinem Raum. Der
//! Server sieht, dass etwas an diese Menschen ging, aber nicht was. Jede offene
//! Tuer schliesst von selbst. Angenommen wird sie nur von Menschen, mit denen
//! man schon einen Chat zu zweit hat.

use std::{collections::BTreeMap, sync::Arc};

use futures_util::{Stream, StreamExt};
use matrix_sdk::{
    deserialized_responses::EncryptionInfo,
    encryption::identities::Device,
    ruma::{
        events::{AnyToDeviceEventContent, ToDeviceEventType},
        serde::Raw,
        MilliSecondsSinceUnixEpoch, OwnedUserId, UserId,
    },
    Client, RoomState,
};
use matrix_sdk_base::crypto::CollectStrategy;
use serde::{de::DeserializeOwned, Deserialize, Serialize};
use tokio::{
    sync::{broadcast, Mutex},
    task::JoinHandle,
};

use super::{area, Account, CoreError};

const DOOR_EVENT: &str = "app.simul.door";
const OTHERS_KEY: &[u8] = b"app.simul.door.others";
const OWN_KEY: &[u8] = b"app.simul.door.own";
const MAX_NOTE: usize = 80;
const MAX_USERS: usize = 200;
/// Laenger steht keine Tuer offen.
const MAX_OPEN_MS: u64 = 12 * 60 * 60 * 1000;
/// So weit duerfen Uhren auseinandergehen.
const CLOCK_MS: u64 = 10 * 60 * 1000;

/// Die offene Tuer eines anderen.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Door {
    pub user_id: String,
    pub until_ms: u64,
    /// Worum es gehen darf, etwa „beim Kochen“. Kann leer sein.
    pub note: String,
}

/// Die eigene offene Tuer.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OwnDoor {
    pub until_ms: u64,
    pub note: String,
    /// Wer sie sieht.
    pub users: Vec<String>,
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
struct Notice {
    v: u32,
    sent_ms: u64,
    /// 0 heisst: zu.
    until_ms: u64,
    #[serde(default)]
    note: String,
    /// Nur an die eigenen Geraete: wer die Tuer sieht.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    users: Vec<OwnedUserId>,
}

impl Notice {
    /// Kuerzt und begrenzt. `None`: unbrauchbar oder veraltet.
    fn cleaned(mut self, now: u64) -> Option<Self> {
        let valid = self.v == 1
            && self.sent_ms <= now + CLOCK_MS
            && self.sent_ms + MAX_OPEN_MS + CLOCK_MS >= now
            && self.users.len() <= MAX_USERS;
        self.until_ms = self.until_ms.min(self.sent_ms.saturating_add(MAX_OPEN_MS));
        let note = self.note.split_whitespace().collect::<Vec<_>>().join(" ");
        self.note = note.chars().take(MAX_NOTE).collect();
        valid.then_some(self)
    }

    fn is_open(&self, now: u64) -> bool {
        self.until_ms > now
    }
}

fn now_ms() -> u64 {
    MilliSecondsSinceUnixEpoch::now().get().into()
}

async fn load<T: DeserializeOwned + Default>(
    client: &Client,
    key: &'static [u8],
) -> Result<T, CoreError> {
    let value = client
        .state_store()
        .get_custom_value(key)
        .await
        .map_err(|_| CoreError::Store)?;
    Ok(value
        .and_then(|v| serde_json::from_slice(&v).ok())
        .unwrap_or_default())
}

pub(super) struct Doors {
    changed: broadcast::Sender<()>,
    /// Haelt Lesen und Schreiben zusammen.
    lock: Arc<Mutex<()>>,
    listener: JoinHandle<()>,
}

impl Doors {
    pub(super) fn start(client: &Client) -> Self {
        let (changed, _) = broadcast::channel(8);
        let lock = Arc::new(Mutex::new(()));
        let messages = client
            .subscribe_to_custom_to_device_messages(vec![ToDeviceEventType::from(DOOR_EVENT)]);
        let listener = tokio::spawn({
            let (client, changed, lock) = (client.clone(), changed.clone(), lock.clone());
            async move {
                let mut messages = Box::pin(messages);
                while let Some(message) = messages.next().await {
                    let (Some(info), Ok(Some(notice))) = (
                        &message.encryption_info,
                        message.raw.get_field::<Notice>("content"),
                    ) else {
                        continue;
                    };
                    let _guard = lock.lock().await;
                    if receive(&client, info, notice).await.is_some() {
                        let _ = changed.send(());
                    }
                }
            }
        });
        Self {
            changed,
            lock,
            listener,
        }
    }

    pub(super) fn stop(&self) {
        self.listener.abort();
    }
}

/// Prueft eine Nachricht und legt sie ab. `None`: Es bleibt alles, wie es war.
async fn receive(client: &Client, info: &EncryptionInfo, notice: Notice) -> Option<()> {
    let mut notice = notice.cleaned(now_ms())?;
    let own = client.user_id() == Some(&info.sender);
    if !own && (!knows(client, &info.sender) || client.is_user_ignored(&info.sender).await) {
        return None;
    }
    if !area::is_from_sender(client, info).await {
        return None;
    }
    if own {
        let known: Notice = load(client, OWN_KEY).await.ok()?;
        (notice.sent_ms > known.sent_ms).then_some(())?;
        return area::write_value(client, OWN_KEY, &notice).await.ok();
    }
    notice.users.clear();
    let mut others: BTreeMap<OwnedUserId, Notice> = load(client, OTHERS_KEY).await.ok()?;
    enter(&mut others, info.sender.clone(), notice, now_ms()).then_some(())?;
    area::write_value(client, OTHERS_KEY, &others).await.ok()
}

/// Traegt eine Tuer ein. `false`, wenn schon etwas Neueres bekannt ist.
fn enter(
    others: &mut BTreeMap<OwnedUserId, Notice>,
    user: OwnedUserId,
    notice: Notice,
    now: u64,
) -> bool {
    if others
        .get(&user)
        .is_some_and(|known| known.sent_ms >= notice.sent_ms)
    {
        return false;
    }
    others.insert(user, notice);
    // Geschlossene bleiben eine Weile, damit eine verspaetete Nachricht sie
    // nicht wieder oeffnet.
    others.retain(|_, n| n.sent_ms + MAX_OPEN_MS + 2 * CLOCK_MS >= now);
    true
}

/// Alle Geraete einer Person ausser diesem hier.
async fn devices_of(client: Client, user: OwnedUserId) -> (OwnedUserId, Vec<Device>) {
    let encryption = client.encryption();
    // Aus gemeinsamen Chats sind die Geraete meist schon bekannt.
    let known = encryption.get_user_devices(&user).await.ok();
    let mut devices: Vec<Device> = known.iter().flat_map(|all| all.devices()).collect();
    if devices.is_empty() {
        let _ = encryption.request_user_identity(&user).await;
        let known = encryption.get_user_devices(&user).await.ok();
        devices = known.iter().flat_map(|all| all.devices()).collect();
    }
    devices.retain(|d| Some(d.device_id()) != client.device_id());
    (user, devices)
}

/// Ob es mit dieser Person einen Chat zu zweit gibt.
fn knows(client: &Client, user: &UserId) -> bool {
    client
        .get_dm_room(user)
        .is_some_and(|room| room.state() == RoomState::Joined && !area::is_area(&room))
}

impl Account {
    /// Oeffnet die eigene Tuer fuer `users` oder aendert sie. Wer sie vorher
    /// sah und nicht mehr dabei ist, sieht sie geschlossen. Liefert, wer mit
    /// keinem Geraet erreichbar war.
    pub async fn open_door(
        &self,
        users: &[String],
        until_ms: u64,
        note: &str,
    ) -> Result<Vec<String>, CoreError> {
        let users = users
            .iter()
            .map(|user| OwnedUserId::try_from(user.as_str()))
            .collect::<Result<Vec<_>, _>>()
            .map_err(|_| CoreError::InvalidUserId)?;
        if users.is_empty() || users.iter().any(|user| !knows(&self.client, user)) {
            return Err(CoreError::InvalidUserId);
        }
        let now = now_ms();
        let notice = Notice {
            v: 1,
            sent_ms: now,
            until_ms,
            note: note.to_owned(),
            users,
        };
        let notice = notice.cleaned(now).ok_or(CoreError::InvalidCard)?;
        if !notice.is_open(now) {
            return Err(CoreError::InvalidCard);
        }
        self.set_door(notice).await
    }

    pub async fn close_door(&self) -> Result<(), CoreError> {
        let notice = Notice {
            v: 1,
            sent_ms: now_ms(),
            ..Default::default()
        };
        self.set_door(notice).await.map(|_| ())
    }

    async fn set_door(&self, notice: Notice) -> Result<Vec<String>, CoreError> {
        let before: Notice = {
            let _guard = self.doors.lock.lock().await;
            let before = load(&self.client, OWN_KEY).await?;
            area::write_value(&self.client, OWN_KEY, &notice).await?;
            before
        };
        let _ = self.doors.changed.send(());
        let gone: Vec<OwnedUserId> = before
            .users
            .iter()
            .filter(|user| before.is_open(now_ms()) && !notice.users.contains(user))
            .cloned()
            .collect();
        let closed = Notice {
            until_ms: 0,
            note: String::new(),
            users: Vec::new(),
            ..notice.clone()
        };
        let visible = Notice {
            users: Vec::new(),
            ..notice.clone()
        };
        let own = self.client.user_id().ok_or(CoreError::InvalidSession)?;
        // Die eigenen Geraete zeigen dieselbe Tuer; gibt es keine, ist es gut.
        let _ = self.tell(&[own.to_owned()], &notice).await;
        self.tell(&gone, &closed).await?;
        self.tell(&notice.users, &visible).await
    }

    /// Schickt eine Nachricht an alle Geraete dieser Menschen und liefert, wer
    /// keines hat.
    async fn tell(&self, users: &[OwnedUserId], notice: &Notice) -> Result<Vec<String>, CoreError> {
        let encryption = self.client.encryption();
        let found: Vec<(OwnedUserId, Vec<Device>)> = futures_util::stream::iter(users.to_vec())
            .map(|user| devices_of(self.client.clone(), user))
            .buffer_unordered(8)
            .collect()
            .await;
        let devices: Vec<&Device> = found.iter().flat_map(|(_, devices)| devices).collect();
        let mut failed = Vec::new();
        if !devices.is_empty() {
            let raw: Raw<AnyToDeviceEventContent> =
                Raw::new(notice).map_err(CoreError::other)?.cast_unchecked();
            failed = encryption
                .encrypt_and_send_raw_to_device(
                    devices,
                    DOOR_EVENT,
                    raw,
                    CollectStrategy::AllDevices,
                )
                .await
                .map_err(CoreError::other)?;
        }
        Ok(found
            .iter()
            .filter(|(user, devices)| {
                devices.iter().all(|d| {
                    failed
                        .iter()
                        .any(|(u, id)| u == user && id == d.device_id())
                })
            })
            .map(|(user, _)| user.to_string())
            .collect())
    }

    /// Die eigene Tuer, wenn sie offen ist.
    pub async fn own_door(&self) -> Result<Option<OwnDoor>, CoreError> {
        let notice: Notice = load(&self.client, OWN_KEY).await?;
        Ok(notice.is_open(now_ms()).then(|| OwnDoor {
            until_ms: notice.until_ms,
            note: notice.note,
            users: notice.users.iter().map(ToString::to_string).collect(),
        }))
    }

    /// Die offenen Tueren der anderen.
    pub async fn doors(&self) -> Result<Vec<Door>, CoreError> {
        let others: BTreeMap<OwnedUserId, Notice> = load(&self.client, OTHERS_KEY).await?;
        let blocked = self.client.subscribe_to_ignore_user_list_changes().get();
        let now = now_ms();
        Ok(others
            .into_iter()
            .filter(|(user, notice)| {
                notice.is_open(now)
                    && knows(&self.client, user)
                    && !blocked.iter().any(|b| b.as_str() == user.as_str())
            })
            .map(|(user, notice)| Door {
                user_id: user.to_string(),
                until_ms: notice.until_ms,
                note: notice.note,
            })
            .collect())
    }

    /// Meldet sich, wenn eine Tuer auf- oder zugeht. Dass die Zeit ablaeuft,
    /// meldet niemand.
    pub fn door_updates(&self) -> impl Stream<Item = ()> + use<> {
        use broadcast::error::RecvError;
        futures_util::stream::unfold(self.doors.changed.subscribe(), |mut changed| async move {
            match changed.recv().await {
                Ok(()) | Err(RecvError::Lagged(_)) => Some(((), changed)),
                Err(RecvError::Closed) => None,
            }
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const NOW: u64 = 1_800_000_000_000;

    fn open(sent_ms: u64, until_ms: u64) -> Notice {
        Notice {
            v: 1,
            sent_ms,
            until_ms,
            note: " beim\nKochen ".to_owned(),
            users: Vec::new(),
        }
    }

    #[test]
    fn eine_tuer_steht_nie_ewig_offen() {
        let door = open(NOW, u64::MAX).cleaned(NOW).unwrap();
        assert_eq!(door.until_ms, NOW + MAX_OPEN_MS);
        assert_eq!(door.note, "beim Kochen");
        assert!(!door.is_open(door.until_ms));
        // Uralt, aus der Zukunft oder in unbekannter Fassung.
        assert_eq!(open(NOW - 2 * MAX_OPEN_MS, NOW + 1).cleaned(NOW), None);
        assert_eq!(open(NOW + 2 * CLOCK_MS, NOW * 2).cleaned(NOW), None);
        let other = Notice {
            v: 2,
            ..open(NOW, NOW + 1)
        };
        assert_eq!(other.cleaned(NOW), None);
    }

    #[test]
    fn verspaetetes_oeffnet_nicht_wieder() {
        let user = OwnedUserId::try_from("@a:b").unwrap();
        let mut others = BTreeMap::new();
        assert!(enter(&mut others, user.clone(), open(NOW, 0), NOW));
        let late = open(NOW - 5, NOW + 1000);
        assert!(!enter(&mut others, user.clone(), late, NOW));
        assert!(!others[&user].is_open(NOW));
        assert!(enter(
            &mut others,
            user.clone(),
            open(NOW + 1, NOW + 9),
            NOW
        ));
        assert!(others[&user].is_open(NOW + 2));
    }
}
