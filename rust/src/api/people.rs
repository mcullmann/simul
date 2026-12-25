//! Profil, Gruppen, Mitglieder und Blockieren.

use std::path::Path;

use crate::core;
use crate::slots::{account, for_room, load_picture, slot, slot_for_area, slot_for_room, Slot};

fn text(error: core::CoreError) -> String {
    error.to_string()
}

pub enum Role {
    Creator,
    Admin,
    Moderator,
    Member,
}

impl From<core::Role> for Role {
    fn from(role: core::Role) -> Self {
        match role {
            core::Role::Creator => Self::Creator,
            core::Role::Admin => Self::Admin,
            core::Role::Moderator => Self::Moderator,
            core::Role::Member => Self::Member,
        }
    }
}

impl From<Role> for core::Role {
    fn from(role: Role) -> Self {
        match role {
            Role::Creator => Self::Creator,
            Role::Admin => Self::Admin,
            Role::Moderator => Self::Moderator,
            Role::Member => Self::Member,
        }
    }
}

pub enum Presence {
    Joined,
    Invited,
    Banned,
}

/// Jemand im Raum und was das eigene Konto mit ihm machen darf.
pub struct PersonInfo {
    pub user_id: String,
    pub name: String,
    pub picture: Option<String>,
    pub is_own: bool,
    pub role: Role,
    pub presence: Presence,
    pub is_blocked: bool,
    pub can_remove: bool,
    pub can_ban: bool,
    pub can_unban: bool,
    /// Die Rollen, die man ihm geben darf.
    pub roles: Vec<Role>,
}

pub struct PeopleInfo {
    pub people: Vec<PersonInfo>,
    pub can_invite: bool,
    pub can_rename: bool,
    pub can_set_picture: bool,
    /// Darf festlegen, wann Nachrichten verschwinden.
    pub can_set_vanishing: bool,
}

pub struct ProfileInfo {
    pub user_id: String,
    pub name: Option<String>,
    pub picture: Option<String>,
}

pub async fn people(room_id: String) -> Result<PeopleInfo, String> {
    let slot = slot_for_room(&room_id).await?;
    let people = slot.account.people(&room_id).await.map_err(text)?;
    Ok(PeopleInfo {
        can_invite: people.can_invite,
        can_rename: people.can_rename,
        can_set_picture: people.can_set_picture,
        can_set_vanishing: people.can_set_vanishing,
        people: people
            .people
            .into_iter()
            .map(|p| PersonInfo {
                user_id: p.user_id,
                name: p.name,
                picture: slot.picture(p.picture),
                is_own: p.is_own,
                role: p.role.into(),
                presence: match p.presence {
                    core::Presence::Joined => Presence::Joined,
                    core::Presence::Invited => Presence::Invited,
                    core::Presence::Banned => Presence::Banned,
                },
                is_blocked: p.is_blocked,
                can_remove: p.can_remove,
                can_ban: p.can_ban,
                can_unban: p.can_unban,
                roles: p.roles.into_iter().map(Into::into).collect(),
            })
            .collect(),
    })
}

pub async fn set_role(room_id: String, user_id: String, role: Role) -> Result<(), String> {
    let account = for_room(&room_id).await?;
    account
        .set_role(&room_id, &user_id, role.into())
        .await
        .map_err(text)
}

pub async fn remove_member(room_id: String, user_id: String) -> Result<(), String> {
    let account = for_room(&room_id).await?;
    account
        .remove_member(&room_id, &user_id)
        .await
        .map_err(text)
}

pub async fn ban_member(room_id: String, user_id: String) -> Result<(), String> {
    let account = for_room(&room_id).await?;
    account.ban_member(&room_id, &user_id).await.map_err(text)
}

pub async fn unban_member(room_id: String, user_id: String) -> Result<(), String> {
    let account = for_room(&room_id).await?;
    account.unban_member(&room_id, &user_id).await.map_err(text)
}

/// Legt eine verschluesselte Gruppe an und liefert ihre Kennung.
pub async fn create_group(name: String, invite: Vec<String>) -> Result<String, String> {
    let account = account().await?;
    account.create_group(&name, &invite).await.map_err(text)
}

pub async fn rename_room(room_id: String, name: String) -> Result<(), String> {
    let account = for_room(&room_id).await?;
    account.rename_room(&room_id, &name).await.map_err(text)
}

pub async fn set_room_picture(room_id: String, path: Option<String>) -> Result<(), String> {
    let account = for_room(&room_id).await?;
    account
        .set_room_picture(&room_id, path.as_deref().map(Path::new))
        .await
        .map_err(text)
}

/// Das eigene Profil, mit `area` so, wie es in diesem Bereich erscheint.
pub async fn own_profile(area: Option<String>) -> Result<ProfileInfo, String> {
    let slot = own_slot(&area).await?;
    let profile = slot.account.profile().await.map_err(text)?;
    Ok(ProfileInfo {
        user_id: profile.user_id,
        name: profile.name,
        picture: slot.picture(profile.picture),
    })
}

pub async fn set_display_name(area: Option<String>, name: String) -> Result<(), String> {
    own_slot(&area)
        .await?
        .account
        .set_display_name(&name)
        .await
        .map_err(text)
}

pub async fn set_own_picture(area: Option<String>, path: Option<String>) -> Result<(), String> {
    let slot = own_slot(&area).await?;
    slot.account
        .set_own_picture(path.as_deref().map(Path::new))
        .await
        .map_err(text)
}

/// Ein Profil- oder Raumbild in klein.
pub async fn picture(url: String) -> Result<Vec<u8>, String> {
    load_picture(&url).await
}

pub async fn set_blocked(
    area: Option<String>,
    user_id: String,
    blocked: bool,
) -> Result<(), String> {
    let slot = own_slot(&area).await?;
    slot.account
        .set_blocked(&user_id, blocked)
        .await
        .map_err(text)
}

pub async fn blocked_users(area: Option<String>) -> Result<Vec<String>, String> {
    Ok(own_slot(&area).await?.account.blocked_users().await)
}

/// Das private Konto, mit `area` das, mit dem man in diesem Bereich ist.
async fn own_slot(area: &Option<String>) -> Result<Slot, String> {
    match area {
        Some(area) => slot_for_area(area).await,
        None => slot(None).await,
    }
}
