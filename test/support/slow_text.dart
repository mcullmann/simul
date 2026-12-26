import 'package:flutter_test/flutter_test.dart';

/// Woraus lange Nachrichten bestehen können, die Muster aufhalten.
const _parts = [
  'a', '1', '-', '.', '_', ' ', '\n', '@', '<', '&', '„', 'ä', '😀\u200d', //
  'a-', 'a.', 'a ', 'a@', '@a', 'a@a-', '1.', '1 ', '01 ', '+1', '01(', '/1',
  '1,', 'AB12 ', 'AB12AAAA', 'www', '://', '<a', '<b>', '</b>', '<a href="',
  '<!--', '&#', '&q=1', '🏴\u{E0061}', '👍🏽', '1\u20e3',
];

/// Prüft, dass [read] auch bei langen Texten von Fremden schnell bleibt. [words]
/// sind Wörter, auf die es achtet, denn erst sie setzen manche Muster in Gang.
void expectFast(
  void Function(String text) read, {
  List<String> words = const [],
}) {
  const length = 20000;
  for (final part in [
    ..._parts,
    for (final word in words) ...['$word ', word],
  ]) {
    for (final (start, end) in [('', ''), ('', '!'), ('1', 'x'), ('', '\n0')]) {
      final text = '$start${part * (length ~/ part.length)}$end';
      final watch = Stopwatch()..start();
      read(text);
      expect(
        watch.elapsedMilliseconds,
        lessThan(1000),
        reason: '$length Zeichen aus „$part“, davor „$start“, danach „$end“',
      );
    }
  }
}
