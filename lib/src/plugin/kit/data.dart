import 'dart:math';

import '../api.dart';

/// Angaben aus fremden Karten lesen. Was nicht passt, gilt als nicht angegeben.
extension Readable on Map<dynamic, dynamic> {
  /// Text ohne Ränder, höchstens [max] Zeichen.
  String text(String key, [int max = 200]) => switch (this[key]) {
    final String s => String.fromCharCodes(s.trim().runes.take(max)),
    _ => '',
  };

  int? whole(String key, {int min = 0, int max = 1 << 50}) =>
      switch (this[key]) {
        final int n when n >= min && n <= max => n,
        _ => null,
      };

  bool flag(String key) => this[key] == true;

  /// Höchstens [max] verschiedene Texte.
  List<String> texts(String key, {int max = 30, int length = 60}) =>
      switch (this[key]) {
        final List<dynamic> list => {
          for (final s in list.whereType<String>())
            if (s.trim().isNotEmpty)
              String.fromCharCodes(s.trim().runes.take(length)),
        }.take(max).toList(),
        _ => const [],
      };

  List<Map<dynamic, dynamic>> maps(String key, {int max = 30}) =>
      switch (this[key]) {
        final List<dynamic> list =>
          list.whereType<Map<dynamic, dynamic>>().take(max).toList(),
        _ => const [],
      };

  Map<dynamic, dynamic> child(String key) => switch (this[key]) {
    final Map<dynamic, dynamic> m => m,
    _ => const {},
  };

  T? pick<T extends Enum>(String key, List<T> values) => switch (this[key]) {
    final String name => values.asNameMap()[name],
    _ => null,
  };

  Set<T> picks<T extends Enum>(String key, List<T> values) {
    final names = values.asNameMap();
    return {for (final name in texts(key, max: 60)) ?names[name]};
  }

  /// Ein Zeitpunkt in Millisekunden zwischen 2000 und 2100.
  DateTime? time(String key) =>
      switch (whole(key, min: 946684800000, max: 4102444800000)) {
        final int ms => DateTime.fromMillisecondsSinceEpoch(ms),
        _ => null,
      };
}

/// So lang darf die Kennung eines Eintrags sein.
const keyLength = 80;

final _random = Random.secure();

/// Eine neue Kennung. Sie gilt nur zusammen mit dem Absender.
String newKey() =>
    [for (var i = 0; i < 16; i++) _random.nextInt(36).toRadixString(36)].join();

/// Mit großem Anfang, wie am Beginn eines Satzes.
String sentence(String text) =>
    text.isEmpty ? text : '${text[0].toUpperCase()}${text.substring(1)}';

DateTime dayOf(DateTime time) => DateTime(time.year, time.month, time.day);

const _weekdays = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];

/// „Mo“ für 1 bis „So“ für 7.
String weekdayShort(int weekday) => _weekdays[weekday - 1];

/// „Do 24.12.“, in anderen Jahren mit Jahreszahl.
String showDay(DateTime day, {DateTime? now}) {
  final year = day.year == (now ?? DateTime.now()).year ? '' : '${day.year}';
  return '${_weekdays[day.weekday - 1]} ${day.day}.${day.month}.$year';
}

String showTime(DateTime time) =>
    '${time.hour}:${'${time.minute}'.padLeft(2, '0')}';

/// „gerade eben“, „vor 3 Std.“, „gestern“, sonst der Tag.
String showAgo(DateTime time, {DateTime? now}) {
  final today = now ?? DateTime.now();
  final passed = today.difference(time);
  if (passed.inMinutes < 2) return 'gerade eben';
  if (passed.inMinutes < 60) return 'vor ${passed.inMinutes} Min.';
  if (dayOf(time) == dayOf(today)) return 'vor ${passed.inHours} Std.';
  final days = DateTime.utc(
    today.year,
    today.month,
    today.day,
  ).difference(DateTime.utc(time.year, time.month, time.day)).inDays;
  if (days == 1) return 'gestern';
  if (days < 7) return 'vor $days Tagen';
  return showDay(time, now: today);
}

/// Der Name ohne den Rest der Matrix-ID.
String shortName(PluginUser user) => user.name.isNotEmpty
    ? user.name
    : user.id.replaceFirst('@', '').split(':').first;

/// Steuerzeichen und unsichtbare Zeichen. Damit ließe sich Text umdrehen oder an
/// Suche und Hinweisen vorbeischmuggeln. Verbinder in Emojis bleiben.
final _invisible = RegExp(
  r'[\u0000-\u0008\u000B-\u001F\u007F-\u009F\u00AD\u061C\u180E\u200B\u200E'
  r'\u200F\u2028-\u202E\u2060-\u206F\uFEFF]',
);

String visibleText(String text) => text.replaceAll(_invisible, '');
