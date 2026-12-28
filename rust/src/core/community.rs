//! Communities: Matrix-Spaces, dargestellt wie Server bei Discord.
//!
//! Ein Space der obersten Ebene ist eine Community. Seine Raeume sind Kanaele,
//! Spaces darunter sind Kategorien. Was das Konto schon betreten hat, steht in
//! der lokalen Datenbank und ist sofort da. Kanaele, denen man erst noch
//! beitreten kann, kennt nur der Server; sie kommen mit `refresh_community`.

use std::collections::{HashMap, HashSet};

use futures_util::{stream, StreamExt};
use matrix_sdk::{
    deserialized_responses::SyncOrStrippedState,
    ruma::{
        api::client::{
            room::create_room::v3::{CreationContent, Request as CreateRoomRequest, RoomPreset},
            space::get_hierarchy::v1::Request as HierarchyRequest,
        },
        events::{
            room::{
                encryption::RoomEncryptionEventContent,
                join_rules::{AllowRule, JoinRule, RoomJoinRulesEventContent},
            },
            space::{child::SpaceChildEventContent, parent::SpaceParentEventContent},
            InitialStateEvent, StateEventType, SyncStateEvent,
        },
        room::{JoinRuleSummary, RoomType},
        serde::Raw,
        MilliSecondsSinceUnixEpoch, OwnedRoomId, OwnedServerName, OwnedSpaceChildOrder, RoomId,
        UserId,
    },
    Room, RoomState,
};
use tokio::sync::Mutex;

use super::{forum, Account, Caller, Channel, ChannelGroup, Community, CoreError, Notify};

/// So viele Seiten einer Community holt der Client hoechstens vom Server.
const MAX_PAGES: usize = 20;

/// Raumart fuer Sprachkanaele (MSC3417). Andere Matrix-Programme und Bruecken
/// erkennen daran ebenfalls einen Raum, der vor allem zum Sprechen da ist.
const VOICE_ROOM_TYPE: &str = "org.matrix.msc3417.call";

/// Verweis eines Space auf einen seiner Raeume.
#[derive(Debug, Clone)]
struct Child {
    id: OwnedRoomId,
    order: Option<OwnedSpaceChildOrder>,
    since: MilliSecondsSinceUnixEpoch,
    /// Server, ueber die man beitreten kann.
    via: Vec<OwnedServerName>,
}

/// Was der Server ueber einen Raum einer Community erzaehlt hat.
#[derive(Debug, Clone)]
struct Listed {
    name: Option<String>,
    topic: Option<String>,
    members: u64,
    is_space: bool,
    is_forum: bool,
    is_voice: bool,
    joinable: bool,
    children: Vec<Child>,
}

/// Zuletzt vom Server gemeldete Raeume aller geoeffneten Communities.
#[derive(Default)]
pub(super) struct Directory(Mutex<HashMap<OwnedRoomId, Listed>>);

/// Die Verweise aller bekannten Spaces.
#[derive(Default)]
struct Tree(HashMap<OwnedRoomId, Vec<Child>>);

impl Tree {
    /// Reihenfolge laut Matrix-Standard: zuerst nach `order`, dann nach Alter.
    fn insert(&mut self, space: OwnedRoomId, mut children: Vec<Child>) {
        children.sort_by(|a, b| {
            (a.order.is_none(), &a.order, a.since, &a.id).cmp(&(
                b.order.is_none(),
                &b.order,
                b.since,
                &b.id,
            ))
        });
        self.0.insert(space, children);
    }

    /// Die Spaces, die in keinem anderen der genannten stecken. Verweisen
    /// Spaces im Kreis aufeinander, bleibt einer davon oben stehen, damit
    /// keiner unerreichbar wird.
    fn top_level(&self, joined: &[OwnedRoomId]) -> Vec<OwnedRoomId> {
        let inner: HashSet<_> = joined
            .iter()
            .flat_map(|id| {
                let children = self.0.get(id).into_iter().flatten();
                children.map(|c| &c.id).filter(move |c| *c != id)
            })
            .collect();
        let (mut top, rest): (Vec<_>, Vec<_>) =
            joined.iter().cloned().partition(|id| !inner.contains(id));
        let mut reached: HashSet<_> = top.iter().flat_map(|id| self.spaces(id)).collect();
        for id in rest {
            if !reached.contains(&id) {
                reached.extend(self.spaces(&id));
                top.push(id);
            }
        }
        top
    }

    /// Der Space und alle Spaces darunter, jeder genau einmal.
    fn spaces(&self, root: &RoomId) -> Vec<OwnedRoomId> {
        let mut found = Vec::new();
        let mut open = vec![root.to_owned()];
        while let Some(id) = open.pop() {
            if found.contains(&id) {
                continue;
            }
            // Rueckwaerts, damit der erste Verweis zuerst an der Reihe ist.
            open.extend(
                self.children(&id)
                    .rev()
                    .filter(|c| self.0.contains_key(&c.id))
                    .map(|c| c.id.clone()),
            );
            found.push(id);
        }
        found
    }

    fn children(&self, space: &RoomId) -> impl DoubleEndedIterator<Item = &Child> {
        self.0.get(space).into_iter().flatten()
    }

    /// Alle Raeume unter `root`, die selbst kein Space sind.
    fn channels(&self, root: &RoomId) -> Vec<OwnedRoomId> {
        let mut seen = HashSet::new();
        self.spaces(root)
            .iter()
            .flat_map(|space| self.children(space))
            .filter(|c| !self.0.contains_key(&c.id) && seen.insert(c.id.clone()))
            .map(|c| c.id.clone())
            .collect()
    }
}

/// Rechte in einem neuen Kanal: wie vom Server vorgesehen, nur dass alle
/// Mitglieder an Anrufen teilnehmen duerfen. Die Angabe ersetzt die Liste
/// des Servers ganz, deshalb stehen hier auch die ueblichen Werte.
pub(super) fn channel_power_levels() -> serde_json::Value {
    serde_json::json!({
        "events": {
            "m.room.name": 50,
            "m.room.avatar": 50,
            "m.room.canonical_alias": 50,
            "m.room.power_levels": 100,
            "m.room.history_visibility": 100,
            "m.room.encryption": 100,
            "m.room.server_acl": 100,
            "m.room.tombstone": 100,
            super::call::MEMBER_EVENT: 0,
        }
    })
}

impl Account {
    /// Offene Einladungen in Communities, danach die betretenen.
    pub async fn communities(&self) -> Vec<Community> {
        let spaces: Vec<_> = self.client.rooms();
        let invited = spaces
            .iter()
            .filter(|r| r.is_space() && r.state() == RoomState::Invited);
        let mut result: Vec<_> = stream::iter(invited)
            .then(|room| self.community(room, Vec::new()))
            .collect()
            .await;
        result.sort_by(|a, b| a.name.cmp(&b.name));

        let tree = self.tree().await;
        let mut joined = Vec::new();
        for id in tree.top_level(&self.joined_spaces()) {
            if let Some(room) = self.client.get_room(&id) {
                joined.push(self.community(&room, tree.channels(&id)).await);
            }
        }
        joined.sort_by_cached_key(|c| (c.name.to_lowercase(), c.id.clone()));
        result.extend(joined);
        result
    }

    /// Die Kanaele einer Community nach Kategorien. Die erste Gruppe ist die
    /// Community selbst. Kanaele, denen man weder angehoert noch beitreten
    /// kann, fehlen.
    pub async fn channels(&self, community_id: &str) -> Result<Vec<ChannelGroup>, CoreError> {
        let community = self.room(community_id)?;
        let tree = self.tree().await;
        let mut seen = HashSet::new();
        let mut groups = Vec::new();
        for space in tree.spaces(community.room_id()) {
            let is_community = space == community.room_id();
            let Some(category) = self.channel(&space).await else {
                continue;
            };
            let mut channels = Vec::new();
            for child in tree.children(&space) {
                if tree.0.contains_key(&child.id) || !seen.insert(child.id.clone()) {
                    continue;
                }
                channels.extend(self.channel(&child.id).await);
            }
            groups.push(ChannelGroup {
                id: space.to_string(),
                name: (!is_community).then_some(category.name),
                can_manage: match self.entered(&space) {
                    Some(room) => self.allowed(&room).await.0,
                    None => false,
                },
                channels,
            });
        }
        Ok(groups)
    }

    /// Holt vom Server, welche Kanaele es in der Community noch gibt.
    pub async fn refresh_community(&self, community_id: &str) -> Result<(), CoreError> {
        let community = self.room(community_id)?;
        let mut from = None;
        for _ in 0..MAX_PAGES {
            let mut request = HierarchyRequest::new(community.room_id().to_owned());
            request.from = from.take();
            let response = self.client.send(request).await.map_err(CoreError::other)?;
            let mut directory = self.directory.0.lock().await;
            for room in response.rooms {
                let summary = room.summary;
                let children = room.children_state.iter().filter_map(|raw| {
                    let event = raw.deserialize().ok()?;
                    (!event.content.via.is_empty()).then_some(Child {
                        id: event.state_key,
                        order: event.content.order,
                        since: event.origin_server_ts,
                        via: event.content.via,
                    })
                });
                directory.insert(
                    summary.room_id,
                    Listed {
                        children: children.collect(),
                        name: summary.name,
                        topic: summary.topic,
                        members: summary.num_joined_members.into(),
                        is_space: summary.room_type == Some(RoomType::Space),
                        is_forum: has_type(summary.room_type.as_ref(), forum::ROOM_TYPE),
                        is_voice: has_type(summary.room_type.as_ref(), VOICE_ROOM_TYPE),
                        joinable: matches!(
                            summary.join_rule,
                            JoinRuleSummary::Public
                                | JoinRuleSummary::Restricted(_)
                                | JoinRuleSummary::KnockRestricted(_)
                        ),
                    },
                );
            }
            drop(directory);
            from = response.next_batch;
            if from.is_none() {
                break;
            }
        }
        Ok(())
    }

    /// Tritt einem Kanal bei, und vorher den Kategorien darueber. So bleibt der
    /// Kanal auch ohne Verbindung zum Server seiner Community zugeordnet.
    pub async fn join_channel(
        &self,
        community_id: &str,
        channel_id: &str,
    ) -> Result<(), CoreError> {
        let channel_id = RoomId::parse(channel_id).map_err(|_| CoreError::RoomNotFound)?;
        let community = self.room(community_id)?;
        let tree = self.tree().await;

        // Vom Kanal nach oben bis zur Community.
        let spaces = tree.spaces(community.room_id());
        let mut path = vec![channel_id];
        loop {
            let last = &path[path.len() - 1];
            let parent = spaces
                .iter()
                .find(|s| !path.contains(s) && tree.children(s).any(|c| c.id == *last));
            match parent {
                Some(parent) if parent != community.room_id() => path.push(parent.clone()),
                Some(_) => break,
                None => return Err(CoreError::RoomNotFound),
            }
        }

        for id in path.iter().rev() {
            if self.entered(id).is_some() {
                continue;
            }
            let via = spaces
                .iter()
                .flat_map(|s| tree.children(s))
                .find(|c| c.id == *id)
                .map(|c| c.via.clone())
                .unwrap_or_default();
            let joined = self
                .client
                .join_room_by_id_or_alias(id.as_str().try_into().map_err(CoreError::other)?, &via)
                .await;
            // Eine verschlossene Kategorie verhindert den Beitritt zum Kanal nicht.
            if *id == path[0] {
                let room = joined.map_err(CoreError::other)?;
                let listed = self.directory.0.lock().await;
                let forum = listed.get(id).is_some_and(|l| l.is_forum);
                drop(listed);
                if forum || is_forum(&room) {
                    self.quiet_forum(id.as_str()).await;
                }
            }
        }
        Ok(())
    }

    /// Legt eine private Community an: Beitreten kann nur, wer eingeladen ist.
    pub async fn create_community(&self, name: &str) -> Result<String, CoreError> {
        let room = self.create_space(name, Vec::new()).await?;
        Ok(room.room_id().to_string())
    }

    /// Legt eine Kategorie an. Wer in der Community ist, sieht sie.
    pub async fn create_category(
        &self,
        community_id: &str,
        name: &str,
    ) -> Result<String, CoreError> {
        let community = self.room(community_id)?;
        let state = self.member_state(community.room_id(), community.room_id())?;
        let category = self.create_space(name, state).await?;
        self.add_child(&community, category.room_id()).await?;
        Ok(category.room_id().to_string())
    }

    /// Legt einen verschluesselten Kanal an, in der Community selbst oder in
    /// einer ihrer Kategorien. Beitreten kann, wer in der Community ist.
    pub async fn create_channel(
        &self,
        community_id: &str,
        group_id: &str,
        name: &str,
    ) -> Result<String, CoreError> {
        self.create_room_in(community_id, group_id, name, None, true)
            .await
    }

    /// Legt einen verschluesselten Sprachkanal an, wo auch ein Kanal stehen
    /// koennte.
    pub async fn create_voice_channel(
        &self,
        community_id: &str,
        group_id: &str,
        name: &str,
    ) -> Result<String, CoreError> {
        let room_type = Some(RoomType::from(VOICE_ROOM_TYPE));
        self.create_room_in(community_id, group_id, name, room_type, true)
            .await
    }

    /// Legt ein Forum an, wo auch ein Kanal stehen koennte. In einem
    /// verschluesselten kann niemand lesen, was vor seinem Beitritt geschrieben
    /// wurde; in einem unverschluesselten liest der Server mit.
    pub async fn create_forum(
        &self,
        community_id: &str,
        group_id: &str,
        name: &str,
        encrypted: bool,
    ) -> Result<String, CoreError> {
        let room_type = Some(RoomType::from(forum::ROOM_TYPE));
        let id = self
            .create_room_in(community_id, group_id, name, room_type, encrypted)
            .await?;
        self.quiet_forum(&id).await;
        Ok(id)
    }

    /// In einem Forum melden sich nur Antworten an einen selbst, sonst kaeme
    /// jeder Kommentar als Nachricht. Wer mehr will, stellt es um.
    pub(super) async fn quiet_forum(&self, room_id: &str) {
        // Klappt es nicht, meldet das Forum eben alles.
        let _ = self.set_notify(room_id, Notify::Mentions).await;
    }

    async fn create_room_in(
        &self,
        community_id: &str,
        group_id: &str,
        name: &str,
        room_type: Option<RoomType>,
        encrypted: bool,
    ) -> Result<String, CoreError> {
        let community = self.room(community_id)?;
        let group = self.room(group_id)?;
        let mut state = self.member_state(community.room_id(), group.room_id())?;
        if encrypted {
            state.push(
                InitialStateEvent::with_empty_state_key(
                    RoomEncryptionEventContent::with_recommended_defaults(),
                )
                .to_raw_any(),
            );
        }
        let mut creation = CreationContent::new();
        creation.room_type = room_type;
        let mut request = CreateRoomRequest::new();
        request.creation_content = Some(Raw::new(&creation).map_err(CoreError::other)?);
        request.name = Some(name.trim().to_owned());
        request.preset = Some(RoomPreset::PrivateChat);
        request.power_level_content_override = Some(
            Raw::new(&channel_power_levels())
                .map_err(CoreError::other)?
                .cast_unchecked(),
        );
        request.initial_state = state;
        let channel = self
            .client
            .create_room(request)
            .await
            .map_err(CoreError::other)?;
        self.add_child(&group, channel.room_id()).await?;
        Ok(channel.room_id().to_string())
    }

    /// Laedt jemanden in eine Community oder einen Raum ein.
    pub async fn invite(&self, room_id: &str, user_id: &str) -> Result<(), CoreError> {
        let user_id = UserId::parse(user_id.trim()).map_err(|_| CoreError::InvalidUserId)?;
        self.room(room_id)?
            .invite_user_by_id(&user_id)
            .await
            .map_err(CoreError::other)
    }

    /// Verlaesst eine Community mit allen ihren Kanaelen. Direktchats und
    /// Kanaele, die auch zu einer anderen Community gehoeren, bleiben.
    pub async fn leave_community(&self, community_id: &str) -> Result<(), CoreError> {
        let community = self.room(community_id)?;
        let tree = self.tree().await;
        let mut kept = HashSet::new();
        for other in tree.top_level(&self.joined_spaces()) {
            if other != community.room_id() {
                kept.extend(tree.spaces(&other));
                kept.extend(tree.channels(&other));
            }
        }
        let mut rooms = tree.channels(community.room_id());
        rooms.extend(tree.spaces(community.room_id()).into_iter().rev());
        let mut failed = None;
        for id in rooms {
            let Some(room) = self.entered(&id) else {
                continue;
            };
            let is_community = id == community.room_id();
            if !is_community && (kept.contains(&id) || room.is_direct().await.unwrap_or(false)) {
                continue;
            }
            // Haengt ein Kanal, bleibt man in der Community und kann es
            // noch einmal versuchen.
            if is_community && failed.is_some() {
                break;
            }
            if let Err(e) = room.leave().await {
                failed = Some(CoreError::other(e));
            }
        }
        failed.map_or(Ok(()), Err)
    }

    /// Vergisst, was der Server ueber Communities erzaehlt hat. Nur fuer Tests.
    #[doc(hidden)]
    pub async fn forget_directory_for_test(&self) {
        self.directory.0.lock().await.clear();
    }

    fn entered(&self, id: &RoomId) -> Option<Room> {
        let room = self.client.get_room(id)?;
        (room.state() == RoomState::Joined).then_some(room)
    }

    fn joined_spaces(&self) -> Vec<OwnedRoomId> {
        let spaces = self.client.joined_space_rooms();
        let mut ids: Vec<_> = spaces.iter().map(|r| r.room_id().to_owned()).collect();
        ids.sort();
        ids
    }

    /// Alle bekannten Spaces. Fuer betretene gilt die lokale Datenbank, fuer
    /// die uebrigen die letzte Auskunft des Servers.
    async fn tree(&self) -> Tree {
        let mut tree = Tree::default();
        for (id, listed) in self.directory.0.lock().await.iter() {
            if listed.is_space {
                tree.insert(id.clone(), listed.children.clone());
            }
        }
        for room in self.client.joined_space_rooms() {
            tree.insert(room.room_id().to_owned(), local_children(&room).await);
        }
        tree
    }

    async fn community(&self, room: &Room, rooms: Vec<OwnedRoomId>) -> Community {
        let is_invite = room.state() == RoomState::Invited;
        let (can_manage, can_invite) = if is_invite {
            (false, false)
        } else {
            self.allowed(room).await
        };
        Community {
            id: room.room_id().to_string(),
            name: display_name(room).await,
            topic: room.topic().filter(|t| !t.is_empty()),
            member_count: room.joined_members_count(),
            is_invite,
            can_manage,
            can_invite,
            rooms: rooms.iter().map(ToString::to_string).collect(),
        }
    }

    /// Ob das Konto den Raum betreten hat oder ihm beitreten koennte, sonst
    /// `None`.
    async fn channel(&self, id: &RoomId) -> Option<Channel> {
        if let Some(room) = self.entered(id) {
            return Some(Channel {
                id: id.to_string(),
                name: display_name(&room).await,
                topic: room.topic().filter(|t| !t.is_empty()),
                member_count: room.joined_members_count(),
                is_joined: true,
                is_forum: is_forum(&room),
                is_voice: is_voice(&room),
                callers: callers(&room).await,
            });
        }
        let directory = self.directory.0.lock().await;
        let listed = directory.get(id).filter(|l| l.joinable)?;
        Some(Channel {
            id: id.to_string(),
            name: listed.name.clone().unwrap_or_else(|| id.to_string()),
            topic: listed.topic.clone().filter(|t| !t.is_empty()),
            member_count: listed.members,
            is_joined: false,
            is_forum: listed.is_forum,
            is_voice: listed.is_voice,
            callers: Vec::new(),
        })
    }

    /// Ob das Konto Kanaele anlegen und ob es Leute einladen darf.
    async fn allowed(&self, room: &Room) -> (bool, bool) {
        match (room.power_levels().await, self.client.user_id()) {
            (Ok(levels), Some(me)) => (
                levels.user_can_send_state(me, StateEventType::SpaceChild),
                levels.user_can_invite(me),
            ),
            _ => (false, false),
        }
    }

    async fn create_space(
        &self,
        name: &str,
        state: Vec<Raw<matrix_sdk::ruma::events::AnyInitialStateEvent>>,
    ) -> Result<Room, CoreError> {
        let mut creation = CreationContent::new();
        creation.room_type = Some(RoomType::Space);
        let mut request = CreateRoomRequest::new();
        request.name = Some(name.trim().to_owned());
        request.preset = Some(RoomPreset::PrivateChat);
        request.creation_content = Some(Raw::new(&creation).map_err(CoreError::other)?);
        // Ein Space ist kein Chat: Schreiben und Einladen nur fuer die Leitung.
        request.power_level_content_override = Some(
            Raw::new(&serde_json::json!({ "events_default": 100, "invite": 50 }))
                .map_err(CoreError::other)?
                .cast_unchecked(),
        );
        request.initial_state = state;
        self.client
            .create_room(request)
            .await
            .map_err(CoreError::other)
    }

    /// Was jeder Raum einer Community mitbekommt: Beitreten darf, wer in der
    /// Community ist, und der Raum weiss, wo er hingehoert.
    fn member_state(
        &self,
        community: &RoomId,
        parent: &RoomId,
    ) -> Result<Vec<Raw<matrix_sdk::ruma::events::AnyInitialStateEvent>>, CoreError> {
        let rule =
            JoinRule::Restricted(matrix_sdk::ruma::events::room::join_rules::Restricted::new(
                vec![AllowRule::room_membership(community.to_owned())],
            ));
        let mut belongs_to = SpaceParentEventContent::new(self.own_server()?);
        belongs_to.canonical = true;
        Ok(vec![
            InitialStateEvent::with_empty_state_key(RoomJoinRulesEventContent::new(rule))
                .to_raw_any(),
            InitialStateEvent::new(parent.to_owned(), belongs_to).to_raw_any(),
        ])
    }

    async fn add_child(&self, space: &Room, child: &RoomId) -> Result<(), CoreError> {
        let content = SpaceChildEventContent::new(self.own_server()?);
        space
            .send_state_event_for_key(&child.to_owned(), content)
            .await
            .map_err(CoreError::other)?;
        Ok(())
    }

    fn own_server(&self) -> Result<Vec<OwnedServerName>, CoreError> {
        let user = self.client.user_id().ok_or(CoreError::InvalidSession)?;
        Ok(vec![user.server_name().to_owned()])
    }
}

/// Ob der Raum als Forum angelegt wurde.
pub(super) fn is_forum(room: &matrix_sdk_base::Room) -> bool {
    has_type(room.room_type().as_ref(), forum::ROOM_TYPE)
}

/// Ob der Raum ein Sprachkanal ist.
pub(super) fn is_voice(room: &matrix_sdk_base::Room) -> bool {
    has_type(room.room_type().as_ref(), VOICE_ROOM_TYPE)
}

fn has_type(room_type: Option<&RoomType>, wanted: &str) -> bool {
    room_type.is_some_and(|t| t.as_str() == wanted)
}

/// Wer gerade in einem Sprachkanal ist, jeder einmal.
async fn callers(room: &Room) -> Vec<Caller> {
    if !is_voice(room) {
        return Vec::new();
    }
    let mut found: Vec<Caller> = Vec::new();
    for user in room.active_room_call_participants() {
        if found.iter().any(|c| c.user_id == user.as_str()) {
            continue;
        }
        let name = match room.get_member_no_sync(&user).await {
            Ok(Some(member)) => member.name().to_owned(),
            _ => user.localpart().to_owned(),
        };
        found.push(Caller {
            user_id: user.to_string(),
            name,
        });
    }
    found
}

async fn display_name(room: &Room) -> String {
    super::people::room_name(room).await
}

async fn local_children(space: &Room) -> Vec<Child> {
    let events = space
        .get_state_events_static::<SpaceChildEventContent>()
        .await
        .unwrap_or_default();
    events
        .into_iter()
        .filter_map(|raw| match raw.deserialize().ok()? {
            // Ohne `via` ist der Verweis aufgehoben.
            SyncOrStrippedState::Sync(SyncStateEvent::Original(e)) if !e.content.via.is_empty() => {
                Some(Child {
                    id: e.state_key,
                    order: e.content.order,
                    since: e.origin_server_ts,
                    via: e.content.via,
                })
            }
            _ => None,
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn id(name: &str) -> OwnedRoomId {
        RoomId::parse(format!("!{name}:matrix.test")).unwrap()
    }

    fn child(name: &str, order: Option<&str>, since: u32) -> Child {
        Child {
            id: id(name),
            order: order.map(|o| o.parse().unwrap()),
            since: MilliSecondsSinceUnixEpoch(since.into()),
            via: Vec::new(),
        }
    }

    fn tree(spaces: &[(&str, &[&str])]) -> Tree {
        let mut tree = Tree::default();
        for (space, children) in spaces {
            let children = children.iter().zip(1..).map(|(c, i)| child(c, None, i));
            tree.insert(id(space), children.collect());
        }
        tree
    }

    fn ids(names: &[&str]) -> Vec<OwnedRoomId> {
        names.iter().map(|n| id(n)).collect()
    }

    #[test]
    fn erst_zaehlt_die_vorgegebene_reihenfolge_dann_das_alter() {
        let mut tree = Tree::default();
        tree.insert(
            id("verein"),
            vec![
                child("neu", None, 9),
                child("alt", None, 1),
                child("zweiter", Some("b"), 5),
                child("erster", Some("a"), 7),
            ],
        );
        assert_eq!(
            tree.channels(&id("verein")),
            ids(&["erster", "zweiter", "alt", "neu"])
        );
    }

    #[test]
    fn unterspaces_stehen_nicht_oben() {
        let tree = tree(&[
            ("verein", &["allgemein", "jugend"]),
            ("jugend", &["training"]),
            ("familie", &["fotos"]),
        ]);
        let joined = ids(&["familie", "jugend", "verein"]);
        assert_eq!(tree.top_level(&joined), ids(&["familie", "verein"]));
        assert_eq!(tree.spaces(&id("verein")), ids(&["verein", "jugend"]));
        assert_eq!(
            tree.channels(&id("verein")),
            ids(&["allgemein", "training"])
        );
    }

    #[test]
    fn ein_kreis_haengt_nicht_und_verschwindet_nicht() {
        let tree = tree(&[("a", &["b", "x"]), ("b", &["a", "y"]), ("c", &["c"])]);
        let joined = ids(&["a", "b", "c"]);
        assert_eq!(tree.top_level(&joined), ids(&["c", "a"]));
        assert_eq!(tree.channels(&id("a")), ids(&["x", "y"]));
    }
}
