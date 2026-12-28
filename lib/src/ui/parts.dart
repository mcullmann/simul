import 'package:material_ui/material_ui.dart';

import '../chat/text_format.dart';
import '../skin/layout.dart';

/// Schnittstellen der Bausteine.
///
/// Ein Baustein bekommt nur Daten und Rückrufe. Er greift nie selbst auf den
/// Kern zu und kennt weder Sitzung noch Netz. So lässt sich jede Variante
/// austauschen und einzeln prüfen (`test/modules_test.dart`).
///
/// Die genannten Schlüssel (`Key`) gehören zur Schnittstelle: Tests und
/// Bedienhilfen finden die Teile darüber, jede Variante muss sie setzen.

/// Rahmen der Startseite: ordnet Chatliste und Chat an.
///
/// Pflicht-Schlüssel: `shell-list` um die Chatliste, wenn beide Seiten
/// nebeneinander stehen.
class ShellData {
  const ShellData({
    required this.wide,
    required this.roomId,
    required this.list,
    required this.chat,
    required this.onBack,
    this.barWidth = 0,
  });

  /// Das Fenster ist breit genug für zwei Spalten.
  final bool wide;

  /// Der offene Chat, sonst `null`.
  final String? roomId;

  /// Baut die Chatliste. [markSelected] hebt den offenen Chat hervor.
  final Widget Function({required bool markSelected}) list;

  /// Baut den offenen Chat. Nur aufrufen, wenn [roomId] gesetzt ist.
  final Widget Function({required bool showBackButton}) chat;

  /// Zurück zur Chatliste.
  final VoidCallback onBack;

  /// Platz, den die Community-Leiste neben der Chatliste zusätzlich braucht.
  final double barWidth;
}

/// Ein Ziel in der Community-Leiste.
class CommunityBarItem {
  const CommunityBarItem({
    required this.id,
    required this.name,
    required this.unread,
    required this.hasCall,
    required this.isInvite,
    required this.selected,
    required this.onTap,
  });

  /// Die Community, oder `null` für die Chatliste.
  final String? id;
  final String name;
  final int unread;

  /// In einem der Räume läuft ein Anruf.
  final bool hasCall;

  /// Dort wartet eine Einladung.
  final bool isInvite;
  final bool selected;
  final VoidCallback onTap;
}

/// Leiste zum Wechseln zwischen Chats und Communities. Sie erscheint erst,
/// wenn es eine Community oder eine Einladung in eine gibt.
///
/// Pflicht-Schlüssel: `community-home` und `community-<id>` auf den Zielen,
/// `community-add` auf dem Knopf für eine neue Community.
class CommunityBarData {
  const CommunityBarData({
    required this.home,
    required this.communities,
    required this.side,
    required this.onAdd,
    required this.child,
  });

  /// Die Chatliste.
  final CommunityBarItem home;
  final List<CommunityBarItem> communities;

  /// Außenseite des Fensters, an der die Leiste stehen soll.
  final ListSide side;
  final VoidCallback onAdd;

  /// Die Chatliste oder die Kanäle der offenen Community. Der Baustein ordnet
  /// sie neben oder unter der Leiste an.
  final Widget child;
}

/// Ein Kanal in der Liste einer Community.
///
/// Pflicht-Schlüssel: `channel-<id>` auf der antippbaren Fläche,
/// `channel-join-<id>` am Hinweis, dass man erst beitritt, `channel-call-<id>`
/// auf dem Anruf-Zeichen, `channel-muted-<id>` am Zeichen für stumm. Rechtsklick
/// und langer Druck rufen [onMenu].
class ChannelTileData {
  const ChannelTileData({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.joined,
    required this.busy,
    required this.unread,
    required this.selected,
    required this.hasCall,
    required this.onTap,
    this.muted = false,
    this.isForum = false,
    this.isVoice = false,
    this.onMenu,
  });

  final String id;
  final String name;

  /// Die letzte Nachricht, sonst das Thema oder die Zahl der Mitglieder.
  final String subtitle;

  /// Schon beigetreten. Sonst tritt [onTap] erst bei und öffnet dann.
  final bool joined;

  /// Der Beitritt läuft gerade.
  final bool busy;
  final int unread;
  final bool selected;
  final bool hasCall;
  final VoidCallback onTap;
  final bool muted;

  /// Ein Forum mit Beiträgen statt eines Chats.
  final bool isForum;

  /// Ein Sprachkanal: Antippen setzt einen hinein. Wer darin ist, steht in
  /// eigenen Zeilen darunter, die nicht zum Baustein gehören.
  final bool isVoice;
  final void Function(Offset position)? onMenu;

  /// Das Zeichen vor dem Namen.
  IconData get icon => isVoice
      ? Icons.volume_up_outlined
      : isForum
      ? Icons.forum_outlined
      : Icons.tag;
}

/// Ob die letzte eigene Nachricht eines Chats noch unterwegs ist.
enum TileState { none, sending, failed }

/// Ein Eintrag der Chatliste.
///
/// Pflicht-Schlüssel: `room-<id>` auf der antippbaren Fläche, `room-call-<id>`
/// auf dem Anruf-Zeichen, `room-failed-<id>` auf dem Zeichen für eine nicht
/// gesendete Nachricht, `room-muted-<id>`, `room-favourite-<id>` und
/// `room-unread-<id>` auf den Zeichen für stumm, Favorit und selbst als
/// ungelesen vorgemerkt, `room-status-<id>` am Status. Rechtsklick und langer Druck rufen [onMenu].
class ChatTileData {
  const ChatTileData({
    required this.id,
    required this.name,
    required this.subtitle,
    this.state = TileState.none,
    this.picture,
    required this.isDirect,
    required this.unread,
    required this.selected,
    required this.hasCall,
    required this.when,
    required this.onTap,
    this.muted = false,
    this.favourite = false,
    this.markedUnread = false,
    this.status,
    this.onMenu,
  });

  final String id;
  final String name;

  /// Die letzte Nachricht in einer Zeile, sonst die Art des Chats.
  final String subtitle;
  final TileState state;

  /// Matrix-Adresse des Bildes, für `NameAvatar`.
  final String? picture;
  final bool isDirect;
  final int unread;
  final bool selected;

  /// In diesem Chat läuft ein Anruf.
  final bool hasCall;

  /// Zeitpunkt der letzten Aktivität, fertig als Text.
  final String? when;
  final VoidCallback onTap;
  final bool muted;
  final bool favourite;

  /// Vom Nutzer als ungelesen vorgemerkt, unabhängig von [unread].
  final bool markedUnread;

  /// Der Status des anderen in einem Chat zu zweit: Emoji und Worte.
  final ({String emoji, String text})? status;
  final void Function(Offset position)? onMenu;
}

/// Die äußere Form einer Nachricht: Ausrichtung, Hintergrund, Absender.
/// Der Inhalt (Text, Bild, Datei, Zitat) kommt fertig über [content].
///
/// Pflicht-Schlüssel: `bubble-<id>` auf der Fläche, die das Menü öffnet.
class MessageFrameData {
  const MessageFrameData({
    required this.id,
    required this.own,
    required this.senderName,
    this.senderPicture,
    required this.showSender,
    required this.showAvatar,
    required this.joinsPrevious,
    required this.joinsNext,
    required this.content,
    required this.actions,
    required this.reactions,
    required this.onMenu,
    this.bare = false,
  });

  final String id;
  final bool own;
  final String senderName;

  /// Matrix-Adresse des Profilbilds, für `NameAvatar`.
  final String? senderPicture;

  /// Die Seite wünscht den Namen über der Nachricht (Gruppe, Blockanfang).
  final bool showSender;

  /// Die Seite wünscht Platz für ein Profilbild (Gruppe, fremde Nachricht).
  final bool showAvatar;

  /// Gehört zum selben Block wie die Nachricht davor bzw. danach.
  final bool joinsPrevious;
  final bool joinsNext;

  /// Baut den Inhalt in der Schriftfarbe [foreground]. [header] erscheint
  /// über dem Text, [padding] um Text, Zitat und Datei (Bilder reichen bis
  /// an den Rand).
  final Widget Function({
    required Color foreground,
    required EdgeInsets padding,
    Widget? header,
  })
  content;

  /// Schaltflächen, die beim Überfahren erscheinen.
  final Widget actions;

  /// Reaktionen unter der Nachricht, kann leer sein.
  final List<Widget> reactions;

  /// Öffnet das Menü der Nachricht an der Bildschirmposition.
  final void Function(Offset position) onMenu;

  /// Ohne Sprechblase, nur der Inhalt (Sticker).
  final bool bare;
}

/// Vorschau der Nachricht, auf die geantwortet wird.
class ReplyPreview {
  const ReplyPreview({required this.title, required this.text});

  final String title;
  final String text;
}

/// Eine laufende Sprachaufnahme.
class RecordingView {
  const RecordingView({
    required this.elapsed,
    required this.levels,
    required this.sending,
    required this.onCancel,
  });

  /// Dauer, fertig als Text.
  final String elapsed;

  /// Lautstärke von 0 bis 1, das Neueste am Ende.
  final List<double> levels;

  /// Die Aufnahme ist fertig und wird gerade übergeben.
  final bool sending;
  final VoidCallback onCancel;
}

/// Das Eingabefeld unter dem Verlauf.
///
/// Pflicht-Schlüssel: `message-input`, `send-button`, `attach-button`,
/// `emoji-button`, `format-button`, bei einer Antwort `reply-bar` und
/// `reply-cancel`. Die Eingabetaste ruft [onEnter]. Ist [formatting] gesetzt,
/// steht für jede [TextFormat] ein Knopf `format-<name>` bereit.
/// Ist [onRecord] gesetzt und das Feld leer, steht `record-button` an der
/// Stelle von `send-button`. Während einer Aufnahme ersetzen `recording-time`,
/// `recording-cancel` und `send-button` das Feld. `attach-button` öffnet ein
/// Menü mit `attach-file`, `attach-poll`, `attach-meeting`,
/// `attach-together` und `attach-later`.
class ComposerData {
  const ComposerData({
    required this.controller,
    required this.focusNode,
    required this.reply,
    required this.onCancelReply,
    required this.onAttach,
    this.onPasteFiles,
    this.onGallery,
    this.onCamera,
    this.onGif,
    this.onPoll,
    this.onLocation,
    this.onMeeting,
    this.onHelpers,
    this.onTogether,
    this.onSendLater,
    required this.onEmoji,
    required this.onSend,
    required this.onEnter,
    required this.formatting,
    required this.onToggleFormatting,
    required this.onFormat,
    this.onRecord,
    this.recording,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ReplyPreview? reply;
  final VoidCallback onCancelReply;
  final VoidCallback onAttach;

  /// Sendet Dateien oder ein Bild aus der Zwischenablage. `false`, wenn dort
  /// nur Text liegt.
  final Future<bool> Function()? onPasteFiles;

  /// Fotos und Videos aus der Galerie und von der Kamera. Fehlt am Rechner.
  final VoidCallback? onGallery;
  final VoidCallback? onCamera;

  /// Öffnet die Suche nach GIFs und Stickern. Fehlt, wenn sie aus ist.
  final VoidCallback? onGif;

  /// Öffnet den Dialog für eine neue Umfrage. Fehlt unter Beiträgen im Forum.
  final VoidCallback? onPoll;

  /// Öffnet den Dialog für eine neue Besprechung. Fehlt in Unterhaltungen.
  final VoidCallback? onMeeting;

  /// Einen Standort senden.
  final VoidCallback? onLocation;

  /// Stellt eine Helferliste in den Chat. Fehlt in Unterhaltungen.
  final VoidCallback? onHelpers;

  /// Zeigt, was man im Chat zusammen tun kann: Spiele, Listen, Briefe. Fehlt in
  /// Unterhaltungen.
  final VoidCallback? onTogether;

  /// Merkt den Text für später vor. Fehlt beim Bearbeiten.
  final VoidCallback? onSendLater;

  /// Öffnet die Auswahl der Emojis.
  final VoidCallback onEmoji;

  /// Sendet den Text oder die laufende Aufnahme.
  final VoidCallback onSend;

  /// Die Eingabetaste: sendet oder übernimmt einen Vorschlag.
  final VoidCallback onEnter;

  /// Die Knöpfe zum Formatieren sind ausgeklappt.
  final bool formatting;
  final VoidCallback onToggleFormatting;
  final void Function(TextFormat format) onFormat;

  /// Beginnt eine Sprachaufnahme. `null`, wenn gerade keine möglich ist.
  final VoidCallback? onRecord;
  final RecordingView? recording;
}
