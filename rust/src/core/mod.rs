//! Fachlogik des Kerns. Kennt weder Flutter noch flutter_rust_bridge.

mod account;
mod call;
mod community;
mod devices;
mod error;
mod model;
mod search;
mod sync;

pub use account::Account;
pub use error::CoreError;
pub use model::{
    Attachment, CallAccess, CallKey, Channel, ChannelGroup, ClipboardItem, Community, Hint,
    IncomingCall, Message, MessageKind, Reaction, RecoveryStatus, ReplyPreview, RoomPreview,
    RoomSummary, SearchHit, SendState, Session, SyncMode,
};
