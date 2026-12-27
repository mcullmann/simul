import '../core/messenger_core.dart';

String _two(int n) => n.toString().padLeft(2, '0');

const _weekdays = [
  'Montag', 'Dienstag', 'Mittwoch', 'Donnerstag', 'Freitag', //
  'Samstag', 'Sonntag',
];

const _months = [
  'Januar', 'Februar', 'März', 'April', 'Mai', 'Juni', 'Juli', //
  'August', 'September', 'Oktober', 'November', 'Dezember',
];

String clock(BigInt ms) {
  final t = DateTime.fromMillisecondsSinceEpoch(ms.toInt());
  return '${_two(t.hour)}:${_two(t.minute)}';
}

int _daysAgo(DateTime t) {
  final now = DateTime.now();
  // In UTC hat jeder Tag 24 Stunden, auch bei der Zeitumstellung.
  return DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime.utc(t.year, t.month, t.day)).inDays;
}

/// Tag für die Trennzeile im Verlauf.
String dayLabel(BigInt ms) {
  final t = DateTime.fromMillisecondsSinceEpoch(ms.toInt());
  return switch (_daysAgo(t)) {
    0 => 'Heute',
    1 => 'Gestern',
    > 1 && < 7 => _weekdays[t.weekday - 1],
    _ => '${t.day}. ${_months[t.month - 1]} ${t.year}',
  };
}

/// Kurze Zeitangabe für die Chatliste.
String shortWhen(BigInt ms) {
  final t = DateTime.fromMillisecondsSinceEpoch(ms.toInt());
  return switch (_daysAgo(t)) {
    0 => clock(ms),
    1 => 'Gestern',
    > 1 && < 7 => _weekdays[t.weekday - 1].substring(0, 2),
    _ when t.year != DateTime.now().year =>
      '${_two(t.day)}.${_two(t.month)}.${_two(t.year % 100)}',
    _ => '${_two(t.day)}.${_two(t.month)}.',
  };
}

/// Dateigröße in lesbarer Form.
String fileSize(BigInt? bytes) {
  if (bytes == null) return '';
  final value = bytes.toDouble();
  if (value < 1024) return '${bytes.toInt()} B';
  if (value < 1024 * 1024) return '${(value / 1024).toStringAsFixed(0)} KB';
  return '${(value / (1024 * 1024)).toStringAsFixed(1).replaceAll('.', ',')} MB';
}

/// [text] ohne Umbrüche.
String singleLine(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim();

/// Zweite Zeile in der Chatliste: die letzte Nachricht, in Gruppen und bei
/// eigenen Nachrichten mit Namen davor. In Bereichen schreiben Fremde: Dort
/// steht er immer, sonst sähe ihr Text aus wie eine Meldung von Simul.
String previewLine(RoomInfo room) {
  final preview = room.preview;
  if (preview == null) {
    if (room.isForum) return 'Forum';
    return room.isDirect ? 'Direktchat' : 'Gruppe';
  }
  // Zeilenumbrüche würden die einzeilige Vorschau abschneiden.
  final line = singleLine(preview.text);
  final text = preview.kind == MessageKind.poll ? 'Umfrage: $line' : line;
  if (preview.isOwn) return 'Du: $text';
  final sender = preview.senderName;
  if (room.area != null) return '${singleLine(sender ?? room.name)}: $text';
  return room.isDirect || sender == null ? text : '$sender: $text';
}

/// Länge einer Aufnahme als `0:07` oder `1:02:03`.
String length(Duration d) {
  final seconds = _two(d.inSeconds % 60);
  return d.inHours > 0
      ? '${d.inHours}:${_two(d.inMinutes % 60)}:$seconds'
      : '${d.inMinutes}:$seconds';
}
