//! Leute: das eigene Profil, wer in einem Raum ist und was man dort mit wem
//! machen darf, und wen man blockiert hat. Namen und Bilder verschluesselt
//! Matrix nicht: Der Server und alle im Raum sehen sie.

use std::{path::Path, time::Duration};

use matrix_sdk::{
    media::{MediaFormat, MediaRequestParameters, MediaThumbnailSettings},
    room::{RoomMember, RoomMemberRole},
    ruma::{
        api::client::room::create_room::v3::{Request as CreateRoomRequest, RoomPreset},
        events::{
            room::{
                encryption::RoomEncryptionEventContent, member::MembershipState,
                power_levels::UserPowerLevel, MediaSource,
            },
            InitialStateEvent, StateEventType,
        },
        profile::ProfileFieldName,
        serde::Raw,
        Int, OwnedMxcUri, OwnedUserId, UInt, UserId,
    },
    Room, RoomDisplayName, RoomMemberships, RoomState,
};
use tokio::sync::broadcast::error::RecvError;

use super::{community::channel_power_levels, vanish, Account, CoreError};

/// So lange wartet der Kern hoechstens auf die Angaben eines neuen Raums.
const NEW_ROOM_WAIT: Duration = Duration::from_secs(10);

/// Wie ein Raum in Simul heisst. Das SDK beschriftet Raeume ohne Namen und ohne
/// andere Leute auf Englisch, und manche Server nennen in einer Einladung
/// niemanden. Dann steht dort, wer eingeladen hat.
pub(super) async fn room_name(room: &Room) -> String {
    match room.display_name().await {
        Ok(RoomDisplayName::EmptyWas(name)) => format!("Leerer Chat (vorher {name})"),
        Ok(RoomDisplayName::Empty) => match room.invite_details().await {
            Ok(invite) => invite.inviter.as_ref().map_or_else(
                || invite.inviter_id.localpart().to_owned(),
                |inviter| inviter.name().to_owned(),
            ),
            Err(_) => "Leerer Chat".to_owned(),
        },
        Ok(name) => name.to_string(),
        Err(_) => room.room_id().to_string(),
    }
}

/// Groesser ist kein Profilbild. Die Oberflaeche verkleinert vorher.
const MAX_PICTURE: u64 = 5 * 1024 * 1024;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Role {
    /// Hat den Raum angelegt und bleibt immer an der Spitze (neue Raeume).
    Creator,
    Admin,
    Moderator,
    Member,
}

impl Role {
    /// Die Stufe, die Matrix dafuer kennt. Gruender wird man nicht.
    fn level(self) -> Option<Int> {
        match self {
            Role::Creator => None,
            Role::Admin => Some(Int::from(100)),
            Role::Moderator => Some(Int::from(50)),
            Role::Member => Some(Int::from(0)),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Presence {
    Joined,
    Invited,
    Banned,
}

/// Jemand im Raum und was das eigene Konto mit ihm machen darf.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Person {
    pub user_id: String,
    pub name: String,
    /// Adresse des Profilbilds, siehe [`Account::picture`].
    pub picture: Option<String>,
    pub is_own: bool,
    pub role: Role,
    pub presence: Presence,
    pub is_blocked: bool,
    pub can_remove: bool,
    pub can_ban: bool,
    pub can_unban: bool,
    /// Die Rollen, die man ihm geben darf. Leer: keine.
    pub roles: Vec<Role>,
}

/// Wer im Raum ist, und was das eigene Konto dort darf.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct People {
    pub people: Vec<Person>,
    pub can_invite: bool,
    pub can_rename: bool,
    pub can_set_picture: bool,
    pub can_set_vanishing: bool,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Profile {
    pub user_id: String,
    pub name: Option<String>,
    pub picture: Option<String>,
}

fn parse_user(user_id: &str) -> Result<OwnedUserId, CoreError> {
    UserId::parse(user_id.trim()).map_err(|_| CoreError::InvalidUserId)
}

async fn read_picture(path: &Path) -> Result<(mime_guess::Mime, Vec<u8>), CoreError> {
    let mime = mime_guess::from_path(path).first_or_octet_stream();
    let size = tokio::fs::metadata(path)
        .await
        .map_err(|_| CoreError::FileNotReadable)?
        .len();
    if mime.type_() != mime_guess::mime::IMAGE || size > MAX_PICTURE {
        return Err(CoreError::FileNotReadable);
    }
    let bytes = tokio::fs::read(path)
        .await
        .map_err(|_| CoreError::FileNotReadable)?;
    Ok((mime, bytes))
}

/// Das Bild eines Raums. In einem Chat zu zweit ist es das des anderen.
pub(super) async fn room_picture(room: &Room, peer: Option<&UserId>) -> Option<String> {
    if let Some(url) = room.avatar_url() {
        return Some(url.to_string());
    }
    let member = room.get_member_no_sync(peer?).await.ok()??;
    member.avatar_url().map(ToString::to_string)
}

/// Die Einladung kommt von jemandem, den man blockiert hat.
pub(super) async fn blocked_invite(room: &Room) -> bool {
    match room.invite_details().await {
        Ok(invite) => room.client().is_user_ignored(&invite.inviter_id).await,
        Err(_) => false,
    }
}

impl Account {
    /// Das eigene Profil, frisch vom Server.
    pub async fn profile(&self) -> Result<Profile, CoreError> {
        let user_id = self.client.user_id().ok_or(CoreError::InvalidSession)?;
        let account = self.client.account();
        let profile = account
            .fetch_user_profile()
            .await
            .map_err(CoreError::other)?;
        let field = |name: ProfileFieldName| {
            let value = profile.data.get(name.as_str())?.as_str()?;
            (!value.is_empty()).then(|| value.to_owned())
        };
        Ok(Profile {
            user_id: user_id.to_string(),
            name: field(ProfileFieldName::DisplayName),
            picture: field(ProfileFieldName::AvatarUrl),
        })
    }

    pub async fn set_display_name(&self, name: &str) -> Result<(), CoreError> {
        let name = name.split_whitespace().collect::<Vec<_>>().join(" ");
        if name.is_empty() {
            return Err(CoreError::NameMissing);
        }
        self.client
            .account()
            .set_display_name(Some(&name))
            .await
            .map_err(CoreError::other)
    }

    /// Setzt das eigene Profilbild, `None` entfernt es.
    pub async fn set_own_picture(&self, path: Option<&Path>) -> Result<(), CoreError> {
        let account = self.client.account();
        match path {
            Some(path) => {
                let (mime, bytes) = read_picture(path).await?;
                account
                    .upload_avatar(&mime, bytes)
                    .await
                    .map_err(CoreError::other)?;
            }
            None => account
                .set_avatar_url(None)
                .await
                .map_err(CoreError::other)?,
        }
        Ok(())
    }

    /// Ein Profil- oder Raumbild in klein. Einmal geladen, liegt es auf dem
    /// Geraet.
    pub async fn picture(&self, url: &str) -> Result<Vec<u8>, CoreError> {
        let url = OwnedMxcUri::from(url);
        if !url.is_valid() {
            return Err(CoreError::FileNotReadable);
        }
        let side = UInt::from(160u32);
        let small = MediaRequestParameters {
            source: MediaSource::Plain(url.clone()),
            format: MediaFormat::Thumbnail(MediaThumbnailSettings::new(side, side)),
        };
        let media = self.client.media();
        if let Ok(bytes) = media.get_media_content(&small, true).await {
            return Ok(bytes);
        }
        // Manche Server verkleinern nicht jedes Format.
        let whole = MediaRequestParameters {
            source: MediaSource::Plain(url),
            format: MediaFormat::File,
        };
        media
            .get_media_content(&whole, true)
            .await
            .map_err(CoreError::other)
    }

    /// Legt eine verschluesselte Gruppe an und laedt ein.
    pub async fn create_group(&self, name: &str, invite: &[String]) -> Result<String, CoreError> {
        let name = name.split_whitespace().collect::<Vec<_>>().join(" ");
        if name.is_empty() {
            return Err(CoreError::NameMissing);
        }
        let mut request = CreateRoomRequest::new();
        request.name = Some(name);
        request.invite = invite
            .iter()
            .map(|user_id| parse_user(user_id))
            .collect::<Result<_, _>>()?;
        request.preset = Some(RoomPreset::PrivateChat);
        request.power_level_content_override = Some(
            Raw::new(&channel_power_levels())
                .map_err(CoreError::other)?
                .cast_unchecked(),
        );
        request.initial_state = vec![InitialStateEvent::with_empty_state_key(
            RoomEncryptionEventContent::with_recommended_defaults(),
        )
        .to_raw_any()];
        let room = self
            .client
            .create_room(request)
            .await
            .map_err(CoreError::other)?;
        Ok(room.room_id().to_string())
    }

    pub async fn rename_room(&self, room_id: &str, name: &str) -> Result<(), CoreError> {
        let name = name.split_whitespace().collect::<Vec<_>>().join(" ");
        if name.is_empty() {
            return Err(CoreError::NameMissing);
        }
        self.room(room_id)?
            .set_name(name)
            .await
            .map(|_| ())
            .map_err(CoreError::other)
    }

    /// Setzt das Bild eines Raums, `None` entfernt es.
    pub async fn set_room_picture(
        &self,
        room_id: &str,
        path: Option<&Path>,
    ) -> Result<(), CoreError> {
        let room = self.room(room_id)?;
        let done = match path {
            Some(path) => {
                let (mime, bytes) = read_picture(path).await?;
                room.upload_avatar(&mime, bytes, None).await
            }
            None => room.remove_avatar().await,
        };
        done.map(|_| ()).map_err(CoreError::other)
    }

    /// Wer im Raum ist: erst man selbst, dann nach Rolle und Name, Gesperrte
    /// zum Schluss.
    pub async fn people(&self, room_id: &str) -> Result<People, CoreError> {
        let room = self.room(room_id)?;
        let own = self.client.user_id().ok_or(CoreError::InvalidSession)?;
        // Gleich nach dem Anlegen oder Beitreten fehlen die Rechte noch. Der
        // Abgleich liefert den Raum mitunter in Teilen, sie kommen dann spaeter.
        if room.state() == RoomState::Joined {
            let mut updates = self.client.subscribe_to_all_room_updates();
            let known = async {
                while room.power_levels().await.is_err() {
                    if let Err(RecvError::Closed) = updates.recv().await {
                        break;
                    }
                }
            };
            let _ = tokio::time::timeout(NEW_ROOM_WAIT, known).await;
        }
        let levels = room.power_levels().await.map_err(CoreError::other)?;
        let members = room
            .members(RoomMemberships::ACTIVE | RoomMemberships::BAN)
            .await
            .map_err(CoreError::other)?;
        let own_level = levels.for_user(own);
        let mut people = Vec::new();
        for member in &members {
            let user_id = member.user_id();
            let is_own = user_id == own;
            let presence = match member.membership() {
                MembershipState::Ban => Presence::Banned,
                MembershipState::Invite => Presence::Invited,
                _ => Presence::Joined,
            };
            let banned = presence == Presence::Banned;
            let may_change = !is_own
                && presence == Presence::Joined
                && levels.user_can_change_user_power_level(own, user_id);
            let roles = [Role::Admin, Role::Moderator, Role::Member]
                .into_iter()
                .filter(|role| {
                    let level = role.level().map(UserPowerLevel::Int);
                    may_change && level.is_some_and(|level| level <= own_level)
                })
                .collect();
            people.push(Person {
                user_id: user_id.to_string(),
                name: member.name().to_owned(),
                picture: member.avatar_url().map(ToString::to_string),
                is_own,
                role: role(member),
                presence,
                is_blocked: self.client.is_user_ignored(user_id).await,
                can_remove: !is_own && !banned && levels.user_can_kick_user(own, user_id),
                can_ban: !is_own && !banned && levels.user_can_ban_user(own, user_id),
                can_unban: banned && levels.user_can_unban_user(own, user_id),
                roles,
            });
        }
        people.sort_by_key(|p| {
            (
                p.presence as u8,
                !p.is_own,
                p.role as u8,
                p.name.to_lowercase(),
            )
        });
        Ok(People {
            people,
            can_invite: levels.user_can_invite(own),
            can_rename: levels.user_can_send_state(own, StateEventType::RoomName),
            can_set_picture: levels.user_can_send_state(own, StateEventType::RoomAvatar),
            can_set_vanishing: levels.user_can_send_state(own, vanish::STATE),
        })
    }

    pub async fn set_role(
        &self,
        room_id: &str,
        user_id: &str,
        role: Role,
    ) -> Result<(), CoreError> {
        let user_id = parse_user(user_id)?;
        let level = role.level().ok_or(CoreError::InvalidUserId)?;
        self.room(room_id)?
            .update_power_levels(vec![(&user_id, level)])
            .await
            .map(|_| ())
            .map_err(CoreError::other)
    }

    /// Entfernt jemanden. Er kann wieder eingeladen werden.
    pub async fn remove_member(&self, room_id: &str, user_id: &str) -> Result<(), CoreError> {
        let user_id = parse_user(user_id)?;
        self.room(room_id)?
            .kick_user(&user_id, None)
            .await
            .map_err(CoreError::other)
    }

    /// Entfernt jemanden und laesst ihn nicht wieder herein.
    pub async fn ban_member(&self, room_id: &str, user_id: &str) -> Result<(), CoreError> {
        let user_id = parse_user(user_id)?;
        self.room(room_id)?
            .ban_user(&user_id, None)
            .await
            .map_err(CoreError::other)
    }

    pub async fn unban_member(&self, room_id: &str, user_id: &str) -> Result<(), CoreError> {
        let user_id = parse_user(user_id)?;
        self.room(room_id)?
            .unban_user(&user_id, None)
            .await
            .map_err(CoreError::other)
    }

    /// Blockiert jemanden im ganzen Konto oder hebt das auf. Seine
    /// Nachrichten, Einladungen und Anrufe erscheinen dann nicht mehr. Er erfaehrt
    /// davon nichts.
    pub async fn set_blocked(&self, user_id: &str, blocked: bool) -> Result<(), CoreError> {
        let user_id = parse_user(user_id)?;
        let account = self.client.account();
        let done = match blocked {
            true => account.ignore_user(&user_id).await,
            false => account.unignore_user(&user_id).await,
        };
        done.map_err(CoreError::other)
    }

    pub async fn blocked_users(&self) -> Vec<String> {
        let mut users: Vec<_> = self
            .client
            .subscribe_to_ignore_user_list_changes()
            .get()
            .iter()
            .map(ToString::to_string)
            .collect();
        users.sort();
        users
    }
}

fn role(member: &RoomMember) -> Role {
    match member.suggested_role_for_power_level() {
        RoomMemberRole::Creator => Role::Creator,
        RoomMemberRole::Administrator => Role::Admin,
        RoomMemberRole::Moderator => Role::Moderator,
        RoomMemberRole::User => Role::Member,
    }
}
