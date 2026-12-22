import 'package:material_ui/material_ui.dart';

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
}

/// Ob die letzte eigene Nachricht eines Chats noch unterwegs ist.
enum TileState { none, sending, failed }

/// Ein Eintrag der Chatliste.
///
/// Pflicht-Schlüssel: `room-<id>` auf der antippbaren Fläche, `room-call-<id>`
/// auf dem Anruf-Zeichen, `room-failed-<id>` auf dem Zeichen für eine nicht
/// gesendete Nachricht.
class ChatTileData {
  const ChatTileData({
    required this.id,
    required this.name,
    required this.subtitle,
    this.state = TileState.none,
    required this.isDirect,
    required this.unread,
    required this.selected,
    required this.hasCall,
    required this.when,
    required this.onTap,
  });

  final String id;
  final String name;

  /// Die letzte Nachricht in einer Zeile, sonst die Art des Chats.
  final String subtitle;
  final TileState state;
  final bool isDirect;
  final int unread;
  final bool selected;

  /// In diesem Chat läuft ein Anruf.
  final bool hasCall;

  /// Zeitpunkt der letzten Aktivität, fertig als Text.
  final String? when;
  final VoidCallback onTap;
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
    required this.showSender,
    required this.showAvatar,
    required this.joinsPrevious,
    required this.joinsNext,
    required this.content,
    required this.actions,
    required this.reactions,
    required this.onMenu,
  });

  final String id;
  final bool own;
  final String senderName;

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
}

/// Vorschau der Nachricht, auf die geantwortet wird.
class ReplyPreview {
  const ReplyPreview({required this.title, required this.text});

  final String title;
  final String text;
}

/// Das Eingabefeld unter dem Verlauf.
///
/// Pflicht-Schlüssel: `message-input`, `send-button`, `attach-button`, bei
/// einer Antwort `reply-bar` und `reply-cancel`. Die Eingabetaste sendet.
class ComposerData {
  const ComposerData({
    required this.controller,
    required this.focusNode,
    required this.reply,
    required this.onCancelReply,
    required this.onAttach,
    required this.onSend,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ReplyPreview? reply;
  final VoidCallback onCancelReply;
  final VoidCallback onAttach;
  final VoidCallback onSend;
}
