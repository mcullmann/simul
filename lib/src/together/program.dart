/// Die Schnittstelle für kleine Programme im Chat.
///
/// Ein Programm sieht genau eine Karte: ihre Angaben, die Züge dazu und die
/// Namen derer, die im Chat sind. Den Chat selbst, andere Karten, Kontakte und
/// das Netz sieht es nicht. Anleitung und Beispiel stehen in
/// `docs/miteinander.md`.
library;

import 'package:material_ui/material_ui.dart';

export '../plugin/kit/kit.dart';
export '../emoji/emoji_text.dart' show EmojiText, EmojiTextController;
export '../skin/skin.dart' show SkinTokens, SkinContext;

/// Angaben einer Karte oder eines Zugs.
typedef Json = Map<String, Object?>;

/// Ein Programm. Es hält selbst keinen Zustand: Aus Angaben und Zügen rechnet
/// jedes Gerät denselben Stand aus.
abstract class ChatProgram {
  const ChatProgram();

  /// Fester Name aus Kleinbuchstaben, Ziffern und Bindestrichen. Er steht in den
  /// Karten und darf sich nie ändern.
  String get id;
  String get name;

  /// Ein Satz für die Auswahl.
  String get tagline;
  IconData get icon;

  /// Fragt, was es zum Anfangen braucht. `null`: abgebrochen.
  Future<NewCard?> setUp(BuildContext context);

  /// Die Karte im Verlauf, ohne Rahmen und Überschrift.
  Widget buildCard(BuildContext context, ProgramTable table);

  /// Die große Ansicht. `null`: Die Karte genügt.
  Widget? buildPage(BuildContext context, ProgramTable table) => null;
}

/// Womit eine neue Karte anfängt.
class NewCard {
  const NewCard({required this.title, this.data = const {}, this.text});

  /// Steht über der Karte und in der Chatliste.
  final String title;
  final Json data;

  /// Lesen Clients, die das Programm nicht kennen.
  final String? text;
}

/// Ein Zug. Den Inhalt schickt ein fremdes Gerät: Er kann alles enthalten und
/// muss geprüft werden.
class ProgramMove {
  const ProgramMove({
    required this.id,
    required this.by,
    required this.at,
    required this.data,
    this.sent = true,
  });

  final String id;

  /// Matrix-ID.
  final String by;

  /// Zeit des Servers.
  final DateTime at;
  final Json data;

  /// Beim Server angekommen. Vorher kann noch ein anderer Zug davor kommen.
  final bool sent;
}

/// Was ein Programm von seiner Karte sieht und mit ihr tun kann.
abstract class ProgramTable {
  /// Die eigene Matrix-ID.
  String get me;

  /// Wer die Karte in den Chat gestellt hat.
  String get starter;
  String get title;
  Json get data;

  /// In der Reihenfolge, die für alle gilt.
  List<ProgramMove> get moves;

  /// Alle Züge sind da. Vorher kann der Stand noch springen.
  bool get complete;

  /// Matrix-IDs aller im Chat, auch die eigene.
  List<String> get people;

  /// Ein flüchtiger Merkzettel dieser Karte, etwa für halb Getipptes. Andere
  /// sehen ihn nicht, nach dem Beenden ist er weg.
  Json get notes;

  String nameOf(String userId);

  /// Die Zeit des Servers, soweit dieses Gerät sie kennt.
  DateTime now();

  /// Sendet einen Zug. Mit [note] bekommen [notify] eine Meldung, etwa weil sie
  /// dran sind. Nur dafür, nie als Einladung zurückzukommen.
  Future<bool> play(
    BuildContext context,
    Json data, {
    Iterable<String> notify = const [],
    String note = '',
  });

  /// Stellt eine neue Karte desselben Programms in den Chat.
  Future<bool> startAnother(BuildContext context, NewCard card);

  /// Öffnet die große Ansicht.
  void open(BuildContext context);
}

/// Eine Ganzzahl in erlaubten Grenzen, sonst `null`.
int? intIn(Object? value, int min, int max) =>
    value is int && value >= min && value <= max ? value : null;

/// Ein nicht leerer Text in einer Zeile, höchstens [max] Zeichen, sonst `null`.
String? textIn(Object? value, int max) {
  if (value is! String) return null;
  final line = value.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (line.isEmpty) return null;
  return String.fromCharCodes(line.runes.take(max));
}
