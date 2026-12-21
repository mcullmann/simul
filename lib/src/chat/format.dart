String _two(int n) => n.toString().padLeft(2, '0');

String clock(BigInt ms) {
  final t = DateTime.fromMillisecondsSinceEpoch(ms.toInt());
  return '${_two(t.hour)}:${_two(t.minute)}';
}

int _daysAgo(DateTime t) {
  final now = DateTime.now();
  return DateTime(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime(t.year, t.month, t.day)).inDays;
}

/// Tag für die Trennzeile im Verlauf.
String dayLabel(BigInt ms) {
  final t = DateTime.fromMillisecondsSinceEpoch(ms.toInt());
  return switch (_daysAgo(t)) {
    0 => 'Heute',
    1 => 'Gestern',
    _ => '${_two(t.day)}.${_two(t.month)}.${t.year}',
  };
}

/// Kurze Zeitangabe für die Chatliste.
String shortWhen(BigInt ms) {
  final t = DateTime.fromMillisecondsSinceEpoch(ms.toInt());
  return switch (_daysAgo(t)) {
    0 => clock(ms),
    1 => 'Gestern',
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
