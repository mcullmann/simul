/// Eine angemeldete Sitzung. Enthaelt bewusst kein Zugriffstoken.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Session {
    pub user_id: String,
    pub device_id: String,
    pub homeserver: String,
}

/// Ein Eintrag der Chatliste.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RoomSummary {
    pub id: String,
    pub name: String,
    pub is_direct: bool,
    /// Matrix-ID des anderen, wenn es ein Chat zu zweit ist.
    pub peer: Option<String>,
    /// Adresse des Bildes, siehe `Account::picture`.
    pub picture: Option<String>,
    pub is_encrypted: bool,
    /// Ein Forum statt eines gewoehnlichen Chats.
    pub is_forum: bool,
    /// Ein Sprachkanal: Man kommt dazu, ohne dass es klingelt.
    pub is_voice: bool,
    /// Offene Einladung, der Raum ist noch nicht betreten.
    pub is_invite: bool,
    pub unread: u64,
    /// Selbst als ungelesen vorgemerkt.
    pub marked_unread: bool,
    pub favourite: bool,
    pub notify: super::Notify,
    /// Zeitpunkt der letzten Aktivitaet in Millisekunden seit 1970, falls bekannt.
    pub last_activity_ms: Option<u64>,
    /// In diesem Raum laeuft gerade ein Anruf.
    pub has_call: bool,
    /// Die letzte Nachricht in Kurzform, falls bekannt.
    pub preview: Option<RoomPreview>,
    /// Nach so vielen Millisekunden verschwinden Nachrichten.
    pub vanish_ms: Option<u64>,
    /// Kennungen der angehefteten Nachrichten.
    pub pinned: Vec<String>,
    /// Gehoert der Raum einem Plugin, stehen hier seine Angaben.
    pub area: Option<super::AreaRoom>,
    /// Herkunft des Raums. Heute immer "matrix"; vorbereitet fuer Bridges (SPEC 6).
    pub origin: String,
}

/// Eine Community: ein Matrix-Space der obersten Ebene.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Community {
    pub id: String,
    pub name: String,
    pub topic: Option<String>,
    pub member_count: u64,
    /// Offene Einladung, noch nicht betreten.
    pub is_invite: bool,
    /// Darf Kanaele und Kategorien anlegen.
    pub can_manage: bool,
    pub can_invite: bool,
    /// Raeume, die dazugehoeren, soweit bekannt. Kategorien zaehlen nicht mit.
    pub rooms: Vec<String>,
}

/// Kanaele einer Community, die zusammenstehen.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ChannelGroup {
    /// Der Space, in dem die Kanaele liegen: die Community oder eine Kategorie.
    pub id: String,
    /// Name der Kategorie. Fehlt bei den Kanaelen der Community selbst.
    pub name: Option<String>,
    /// Darf hier Kanaele anlegen.
    pub can_manage: bool,
    pub channels: Vec<Channel>,
}

/// Ein Kanal, betreten oder zum Beitreten.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Channel {
    pub id: String,
    pub name: String,
    pub topic: Option<String>,
    pub member_count: u64,
    pub is_joined: bool,
    pub is_forum: bool,
    /// Ein Sprachkanal: Man kommt dazu, ohne dass es klingelt.
    pub is_voice: bool,
    /// Wer gerade darin spricht, aelteste Teilnahme zuerst. Nur bei
    /// betretenen Sprachkanaelen.
    pub callers: Vec<Caller>,
}

/// Jemand in einem Sprachkanal.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Caller {
    pub user_id: String,
    pub name: String,
}

/// Eine gefundene Nachricht.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SearchHit {
    pub room_id: String,
    pub event_id: String,
    pub sender: String,
    pub sender_name: Option<String>,
    pub is_own: bool,
    pub body: String,
    pub timestamp_ms: u64,
}

/// Kurzform der letzten Nachricht fuer die Chatliste.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RoomPreview {
    pub kind: MessageKind,
    /// Der Text oder eine Beschreibung wie "Bild". Nie leer.
    pub text: String,
    pub sender_name: Option<String>,
    pub is_own: bool,
    pub send_state: SendState,
}

/// Wie es um die Verbindung zum Server steht.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub enum Connection {
    /// Noch keine Antwort seit dem Start.
    #[default]
    Connecting,
    Online,
    Offline,
    /// Der Server nimmt die Anmeldung nicht mehr an.
    SignedOut,
}

/// Wie das Konto mit dem Server abgeglichen wird.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SyncMode {
    /// Sliding Sync (MSC4186): Der Server schickt zuerst das Neueste.
    Sliding,
    /// Der urspruengliche Abgleich, fuer Server ohne Sliding Sync.
    Classic,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MessageKind {
    /// Textnachricht.
    Text,
    /// Bild. `attachment` beschreibt es, `body` ist die Bildunterschrift.
    Image,
    /// Sticker. `attachment` beschreibt ihn, `body` bleibt leer.
    Sticker,
    /// Video. `attachment` beschreibt es, `body` ist die Bildunterschrift.
    Video,
    /// Datei oder Audio zum Herunterladen. `attachment` beschreibt sie.
    File,
    /// Sprachnachricht. `attachment` enthaelt Dauer und Lautstaerkeverlauf.
    Voice,
    /// Zahlungsanfrage, Bestaetigung oder Eintrag der Gruppenkasse.
    /// `payment` beschreibt sie, `body` ist ein Kurztext.
    Payment,
    /// Geplante Besprechung. `meeting` beschreibt sie, `body` ist ein Kurztext.
    Meeting,
    /// Standort. `place` beschreibt ihn, `body` ist ein Kurztext.
    Location,
    /// Helferliste. `helpers` beschreibt sie, `body` ist ein Kurztext.
    Helpers,
    /// Gemeinsames: ein kleines Programm, ein Brief, eine Zeitkapsel. `together`
    /// beschreibt es, `body` ist der Titel.
    Together,
    /// Beitrag eines Forums. `post` beschreibt ihn, `body` ist der Titel,
    /// `formatted` sein Text und `attachment` ein Bild oder Video dazu.
    Post,
    /// Karte eines Plugins. `card` beschreibt sie, `body` ist ihr Text.
    Card,
    /// Umfrage. `poll` beschreibt sie, `body` ist die Frage.
    Poll,
    /// Inhalt, den der Client noch nicht darstellt.
    /// `body` enthaelt eine kurze Beschreibung.
    Unsupported,
    /// Verschluesselte Nachricht, fuer die der Schluessel fehlt.
    Undecryptable,
    /// Geloeschte Nachricht.
    Redacted,
    /// Hinweis wie Beitritt oder Namensaenderung.
    Notice,
    /// Trenner zwischen zwei Tagen. `timestamp_ms` ist der Tag.
    DayDivider,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SendState {
    Sending,
    Sent,
    Failed,
}

/// Ein Eintrag im Verlauf eines Chats.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Message {
    /// Stabil innerhalb einer geoeffneten Ansicht.
    pub id: String,
    /// Kennung auf dem Server. Fehlt, solange die Nachricht noch nicht gesendet ist.
    /// Antworten, Reaktionen und Anhaenge beziehen sich darauf.
    pub event_id: Option<String>,
    pub kind: MessageKind,
    pub sender: String,
    pub sender_name: Option<String>,
    pub sender_picture: Option<String>,
    pub body: String,
    /// Der Text als HTML, wie ihn der Absender schickt. Nicht vertrauenswuerdig:
    /// Die Oberflaeche zeigt daraus nur, was sie kennt.
    pub formatted: Option<String>,
    /// Jemand anderes erwaehnt hier das eigene Konto oder alle.
    pub mentions_me: bool,
    /// Matrix-IDs derer, die bis genau hierher gelesen haben.
    pub read_by: Vec<String>,
    pub timestamp_ms: u64,
    pub is_own: bool,
    pub edited: bool,
    pub send_state: SendState,
    /// Die Nachricht, auf die geantwortet wird.
    pub reply_to: Option<ReplyPreview>,
    /// Reaktionen in der Reihenfolge, in der sie zuerst vergeben wurden.
    pub reactions: Vec<Reaction>,
    pub attachment: Option<Attachment>,
    pub payment: Option<Payment>,
    pub poll: Option<super::Poll>,
    pub meeting: Option<super::Meeting>,
    pub helpers: Option<super::HelperList>,
    pub together: Option<super::Together>,
    pub post: Option<super::Post>,
    pub place: Option<super::Location>,
    pub card: Option<super::Card>,
    /// Die erste Nachricht der Unterhaltung, zu der diese gehoert.
    pub thread_root: Option<String>,
    /// So viele Antworten hat die Unterhaltung, die hier beginnt.
    pub thread_replies: u32,
    /// Gesetzt, wenn die Nachricht auch ohne Server unterwegs war oder dringend
    /// ist.
    pub emergency: Option<super::emergency::EmergencyMark>,
}

impl Message {
    pub(super) fn empty() -> Self {
        Self {
            id: String::new(),
            event_id: None,
            kind: MessageKind::Notice,
            sender: String::new(),
            sender_name: None,
            sender_picture: None,
            body: String::new(),
            formatted: None,
            mentions_me: false,
            read_by: Vec::new(),
            timestamp_ms: 0,
            is_own: false,
            edited: false,
            send_state: SendState::Sent,
            reply_to: None,
            reactions: Vec::new(),
            attachment: None,
            payment: None,
            poll: None,
            meeting: None,
            helpers: None,
            together: None,
            post: None,
            place: None,
            card: None,
            thread_root: None,
            thread_replies: 0,
            emergency: None,
        }
    }
}

/// Kurzfassung einer zitierten Nachricht.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ReplyPreview {
    pub event_id: String,
    pub sender: String,
    pub sender_name: Option<String>,
    /// Leer, wenn die zitierte Nachricht (noch) nicht geladen ist.
    pub body: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Reaction {
    /// In der Regel ein Emoji.
    pub key: String,
    pub count: u64,
    /// Ob der eigene Benutzer so reagiert hat.
    pub mine: bool,
    /// Matrix-IDs derer, die so reagiert haben.
    pub senders: Vec<String>,
}

/// Was der Absender ueber ein Bild oder Video weiss, bevor er es sendet.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct MediaDetails {
    /// Breite und Hoehe in Pixeln.
    pub size: Option<(u32, u32)>,
    pub duration_ms: Option<u64>,
    /// Vorschaubild eines Videos. Es wird wie das Video verschluesselt.
    pub preview: Option<PreviewPicture>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PreviewPicture {
    pub jpeg: Vec<u8>,
    pub width: u32,
    pub height: u32,
}

/// Beschreibung eines Anhangs. Die Daten selbst laedt `Account::attachment_bytes`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Attachment {
    pub name: String,
    pub mime: Option<String>,
    pub size: Option<u64>,
    pub width: Option<u32>,
    pub height: Option<u32>,
    pub duration_ms: Option<u64>,
    /// Lautstaerkeverlauf einer Sprachnachricht, Werte von 0 bis 100.
    pub waveform: Vec<u8>,
}

/// Zustand der Schluessel-Wiederherstellung fuer dieses Geraet.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RecoveryStatus {
    /// Noch nicht bekannt (vor dem ersten Sync).
    Unknown,
    /// Dieses Geraet hat alle Schluessel.
    Complete,
    /// Auf dem Konto ist eine Sicherung eingerichtet, dieses Geraet braucht
    /// den Sicherheitsschluessel, um alte Nachrichten zu lesen.
    NeedsKey,
    /// Auf dem Konto ist keine Sicherung eingerichtet.
    NotSetUp,
}

/// Hinweis auf eine neue Nachricht, fuer eine Benachrichtigung des Systems.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Hint {
    pub room_id: String,
    pub room_name: String,
    pub sender_name: String,
    /// Fehlt, wenn der Inhalt nicht lesbar ist oder keine Nachricht ist.
    pub body: Option<String>,
    pub is_invite: bool,
    /// Der Bereich, falls der Raum einem Plugin gehoert.
    pub area: Option<String>,
}

/// Zugang zum LiveKit-Server fuer einen Anruf.
#[derive(Clone, PartialEq, Eq)]
pub struct CallAccess {
    /// Adresse des LiveKit-Servers (WebSocket).
    pub sfu_url: String,
    /// Kurzlebiges Zugangstoken. Gehoert nie in ein Log.
    pub token: String,
    /// Unter diesem Namen erscheint dieses Geraet im Anruf.
    pub identity: String,
    /// Eigener Medienschluessel: Damit verschluesselt dieses Geraet Ton und
    /// Bild. Gehoert nie in ein Log.
    pub key: Vec<u8>,
    pub key_index: u8,
}

/// Medienschluessel eines anderen Teilnehmers, Ende-zu-Ende verschluesselt
/// empfangen. Gehoert nie in ein Log.
#[derive(Clone, PartialEq, Eq)]
pub struct CallKey {
    /// Name des Geraets im Anruf, wie in [`CallAccess::identity`].
    pub identity: String,
    pub index: u8,
    pub key: Vec<u8>,
}

/// Text aus der Zwischenablage eines anderen eigenen Geraets.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ClipboardItem {
    pub device_name: String,
    pub text: String,
}

/// Jemand ruft an: Es soll klingeln.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct IncomingCall {
    pub room_id: String,
    pub room_name: String,
    pub caller_id: String,
    pub caller_name: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PaymentKind {
    /// Der Absender bittet um Geld.
    Request,
    /// Der Absender hat eine Anfrage bezahlt.
    Paid,
    /// Der Absender hat Geld erhalten.
    Received,
    /// Der Absender hat fuer die Gruppe ausgelegt.
    Expense,
}

/// Stand einer Zahlungsanfrage.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PaymentState {
    Open,
    /// Der Zahler sagt, er habe bezahlt.
    Paid,
    /// Der Empfaenger hat das Geld bestaetigt.
    Received,
}

/// Eine Zahlung im Verlauf. Betraege immer in Cent.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Payment {
    pub kind: PaymentKind,
    pub cents: u32,
    pub purpose: String,
    /// Wer zahlen soll oder bezahlt hat.
    pub peer: Option<String>,
    /// Die Anfrage, auf die sich eine Bestaetigung bezieht.
    pub request: Option<String>,
    /// Nur bei Anfragen von Bedeutung.
    pub state: PaymentState,
    pub transfer: Option<PaymentTransfer>,
    pub links: Vec<PaymentLink>,
    /// Aufteilung einer Ausgabe.
    pub shares: Vec<PaymentShare>,
    /// Gehoert zur Gruppenkasse.
    pub in_ledger: bool,
}

/// Bankverbindung fuer eine Ueberweisung.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PaymentTransfer {
    pub name: String,
    /// In Vierergruppen.
    pub iban: String,
    /// Inhalt des QR-Codes fuer Banking-Apps, falls moeglich.
    pub code: Option<String>,
}

/// Zahlungslink eines bekannten Anbieters, mit eingesetztem Betrag.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PaymentLink {
    pub provider: String,
    pub url: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PaymentShare {
    pub user_id: String,
    pub cents: u32,
}

/// Eigene Angaben, um Geld zu empfangen.
#[derive(Debug, Clone, Default, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct PaymentProfile {
    pub name: String,
    pub iban: String,
    pub links: Vec<String>,
}

/// Ob die Bankverbindung einer Anfrage schon bekannt ist.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PayeeTrust {
    /// An diese Person ging noch keine Zahlung.
    New,
    Known,
    /// Frueher ging das Geld woandershin. Moeglicher Betrug.
    Changed,
}

/// Jemand im Raum.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Member {
    pub user_id: String,
    pub name: String,
    pub is_own: bool,
}

/// Stand der Gruppenkasse eines Raums.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Ledger {
    /// Neueste zuerst.
    pub entries: Vec<LedgerEntry>,
    /// Alle Beteiligten, wer am meisten bekommt zuerst.
    pub people: Vec<LedgerPerson>,
    /// Zahlungen, mit denen alles ausgeglichen waere.
    pub transfers: Vec<LedgerTransfer>,
    /// Nachrichten, die dieses Geraet nicht lesen kann. Ist das nicht 0, kann
    /// der Stand unvollstaendig sein.
    pub unreadable: u32,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LedgerEntry {
    pub event_id: String,
    /// `Expense` oder `Received`.
    pub kind: PaymentKind,
    pub sender: String,
    pub timestamp_ms: u64,
    pub cents: u32,
    pub purpose: String,
    pub peer: Option<String>,
    pub shares: Vec<PaymentShare>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LedgerPerson {
    pub user_id: String,
    pub name: String,
    /// Positiv: bekommt noch Geld. Negativ: schuldet noch.
    pub cents: i64,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LedgerTransfer {
    pub from: String,
    pub to: String,
    pub cents: u32,
}
