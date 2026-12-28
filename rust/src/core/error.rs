/// Fehler des Kerns. Die Texte sind fuer die Anzeige gedacht und
/// enthalten nie Passwoerter oder Tokens.
#[derive(Debug, thiserror::Error)]
pub enum CoreError {
    #[error("Ungültige Homeserver-Adresse")]
    InvalidHomeserver,
    #[error("Homeserver nicht erreichbar")]
    HomeserverUnreachable,
    #[error("Benutzername oder Passwort falsch")]
    InvalidCredentials,
    #[error("Dieser Server bietet keine Anmeldung mit Passwort an")]
    PasswordLoginUnsupported,
    #[error("Keine Verbindung zum Server. Versuch es später noch einmal.")]
    Offline,
    #[error("Zu viele Anfragen. Warte einen Moment und versuch es noch einmal.")]
    TooManyRequests,
    #[error("Dafür fehlt dir hier die Berechtigung")]
    Forbidden,
    #[error("Das ist beim Server nicht zu finden")]
    NotFound,
    #[error("Die Datei ist zu groß für den Server")]
    TooLarge,
    #[error("Der Server nimmt deine Anmeldung nicht mehr an. Bitte melde dich neu an.")]
    SignedOut,
    #[error("Der Server hat gerade eine Störung. Versuch es später noch einmal.")]
    ServerTrouble,
    #[error("Die gespeicherte Sitzung ist ungültig. Bitte neu anmelden.")]
    InvalidSession,
    #[error("Chat nicht gefunden")]
    RoomNotFound,
    #[error("Nachricht nicht gefunden")]
    MessageNotFound,
    #[error("Dieses Video hat kein Vorschaubild")]
    NoPreview,
    #[error("Die Datei kann nicht gelesen werden")]
    FileNotReadable,
    #[error("Die Datei kann nicht gespeichert werden")]
    FileNotWritable,
    #[error("Ungültige Matrix-ID")]
    InvalidUserId,
    #[error("Der Name fehlt")]
    NameMissing,
    #[error("Der Sicherheitsschlüssel ist falsch")]
    InvalidRecoveryKey,
    #[error("Dein Konto ist schon auf einem anderen Gerät oder in einer anderen App eingerichtet. Lege den Sicherheitsschlüssel dort an und gib ihn dann hier ein.")]
    SetUpElsewhere,
    #[error("Dieser Server unterstützt keine Anrufe")]
    CallsNotSupported,
    #[error("Der Anrufdienst ist nicht erreichbar")]
    CallServiceUnreachable,
    #[error("In diesem Raum dürfen nur Moderatoren anrufen")]
    CallNotAllowed,
    #[error("Eine Umfrage braucht eine Frage und zwei bis zwanzig Antworten")]
    InvalidPoll,
    #[error("Die Umfrage ist schon beendet")]
    PollEnded,
    #[error("Diese Nachricht lässt sich nicht weiterleiten")]
    NotForwardable,
    #[error("Eine Besprechung braucht einen Titel, einen Beginn und eine Dauer")]
    InvalidMeeting,
    #[error("Diese Koordinaten gibt es nicht")]
    InvalidPlace,
    #[error("Nachrichten verschwinden nach frühestens einer Sekunde und spätestens einem Jahr")]
    InvalidLifetime,
    #[error("Du darfst hier nicht festlegen, wann Nachrichten verschwinden")]
    VanishingForbidden,
    #[error("Eine Helferliste braucht einen Titel und 1 bis 20 Aufgaben")]
    InvalidHelperList,
    #[error("Der Titel fehlt")]
    PostTitleMissing,
    #[error("Das dürfen in diesem Forum nur Moderatoren")]
    ForumForbidden,
    #[error("Das ist kein gültiger Servername. Beispiel: matrix.org")]
    InvalidServer,
    #[error("Der Text ist zu lang. Möglich sind 10.000 Zeichen.")]
    PostTooLong,
    #[error("Ein Link beginnt mit https:// oder http:// und enthält keine Leerzeichen")]
    InvalidLink,
    #[error("Dein Server kann keinen Status speichern")]
    StatusUnsupported,
    #[error("Du bist in keinem Anruf")]
    NotInCall,
    #[error("In diesem Raum dürfen nur Moderatoren anheften")]
    PinForbidden,
    #[error("Die Zwischenablage enthält keinen Text")]
    ClipboardEmpty,
    #[error("Der Text ist zu lang für die Übertragung")]
    ClipboardTooLarge,
    #[error("Dieses Gerät ist noch nicht bestätigt. Gib zuerst den Sicherheitsschlüssel ein.")]
    DeviceNotVerified,
    #[error("Kein anderes bestätigtes Gerät gefunden")]
    NoOtherDevice,
    #[error("Die IBAN stimmt nicht. Bitte prüfe sie noch einmal.")]
    InvalidIban,
    #[error("Diesen Link kenne ich nicht. Möglich sind PayPal.Me und Wero.")]
    InvalidPaymentLink,
    #[error("Zur IBAN gehört der Name des Kontoinhabers")]
    PaymentNameMissing,
    #[error("Hinterlege zuerst deine IBAN oder einen Link")]
    PaymentProfileMissing,
    #[error("Zahlungen gehen nur in verschlüsselten Chats")]
    PaymentNotEncrypted,
    #[error("Der Betrag ist ungültig")]
    InvalidAmount,
    #[error("Dieser Bereich hat keinen gültigen Namen")]
    InvalidArea,
    #[error("Der Eintrag ist unvollständig oder zu groß")]
    InvalidCard,
    #[error("Das Bild ist zu groß. Möglich sind 20 MB.")]
    ImageTooLarge,
    #[error("Dieses Bildformat kenne ich nicht. Möglich sind JPEG, PNG und WebP.")]
    ImageNotReadable,
    #[error("Die Aufnahme ist zu lang")]
    SoundTooLarge,
    #[error("Diese Aufnahme lässt sich nicht abspielen")]
    SoundNotReadable,
    #[error("Aufnahmen gehen nur, wo alles verschlüsselt ist")]
    SoundNeedsEncryption,
    #[error("Dieses Video lässt sich nicht lesen")]
    VideoNotReadable,
    #[error("Diese Person ist gerade mit keinem Gerät erreichbar")]
    NotReachable,
    #[error("Der Text fehlt oder ist zu lang für das Notfall-Netz")]
    EmergencyText,
    #[error("Lokale Datenbank konnte nicht geöffnet werden")]
    Store,
    #[error("Unerwarteter Fehler: {0}")]
    Other(String),
}

impl CoreError {
    /// Uebersetzt Fehler aus dem SDK. Sie kommen aus vielen Typen und tief
    /// verschachtelt an, haben aber alle den Text des Servers bei sich.
    pub(crate) fn other(error: impl std::fmt::Display) -> Self {
        let text = error.to_string();
        let has = |parts: &[&str]| parts.iter().any(|part| text.contains(part));
        if has(&["M_LIMIT_EXCEEDED"]) {
            Self::TooManyRequests
        } else if has(&["M_UNKNOWN_TOKEN", "M_MISSING_TOKEN"]) {
            Self::SignedOut
        } else if has(&["M_FORBIDDEN"]) {
            Self::Forbidden
        } else if has(&["M_NOT_FOUND"]) {
            Self::NotFound
        } else if has(&["M_TOO_LARGE", "[413 "]) {
            Self::TooLarge
        } else if has(&["[500 ", "[502 ", "[503 ", "[504 "]) {
            Self::ServerTrouble
        } else if has(&["error sending request", "operation timed out"]) {
            Self::Offline
        } else {
            Self::Other(text)
        }
    }
}

#[cfg(test)]
mod tests {
    use super::CoreError;

    #[test]
    fn fehler_des_servers_werden_verstaendlich() {
        for (from, to) in [
            (
                "the server returned an error: [429 / M_LIMIT_EXCEEDED] Too Many Requests",
                CoreError::TooManyRequests,
            ),
            (
                "the server returned an error: [403 / M_FORBIDDEN] No",
                CoreError::Forbidden,
            ),
            (
                "[401 / M_UNKNOWN_TOKEN] Invalid access token",
                CoreError::SignedOut,
            ),
            ("[502 Bad Gateway] <html>", CoreError::ServerTrouble),
            (
                "error sending request for url (https://matrix.test/)",
                CoreError::Offline,
            ),
        ] {
            assert_eq!(CoreError::other(from).to_string(), to.to_string());
        }
        assert_eq!(
            CoreError::other("etwas anderes").to_string(),
            "Unerwarteter Fehler: etwas anderes"
        );
    }
}
