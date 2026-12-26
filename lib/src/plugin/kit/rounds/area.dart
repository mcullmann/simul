import 'package:material_ui/material_ui.dart';

import '../../api.dart';
import '../kit.dart';
import 'round.dart';
import 'store.dart';

/// Was einen Bereich mit Runden ausmacht: Wörter, Themen, eigene Angaben und die
/// Seiten zum Ausfüllen. Ablauf und Aussehen sind überall gleich.
abstract class RoundArea {
  const RoundArea();

  BoardWords get boards;

  /// „Treffen“, „Fahrt“.
  String get one;

  /// Beschriftung zum Anbieten, etwa „Treffen anbieten“.
  String get offerLabel;

  /// Beschriftung zum Anfragen, etwa „Mitkommen“.
  String get askLabel;

  /// Was in einer Anfrage stehen sollte.
  String get askHint;

  /// Wie Gesuche heißen und wie man eins aufgibt.
  String get wishes;
  String get wishLabel;

  /// Steht, wo noch keine Runde ist.
  String get empty;
  String get emptyWishes;

  /// Bezeichnung des genauen Treffpunkts.
  String get spotLabel => 'Treffpunkt';

  /// Dasselbe für eine bestimmte Runde, etwa „Tisch“ bei einem Brettspiel.
  String spotLabelFor(Round round) => spotLabel;

  /// Bezeichnung des Hinweises, den nur die Zugesagten lesen.
  String get noteLabel => 'Hinweis';

  /// Bezeichnung des Gebiets auf der Tafel. `null`: Die Seite einer Runde zeigt
  /// es an anderer Stelle.
  String? get placeLabel => 'Wo';

  /// Wie viele Plätze frei sind.
  String seatsLabel(Round round) => showSeats(round);

  /// Ob man für mehrere Personen anfragen kann.
  bool get severalSeats => false;

  /// Kennung, Name und Symbol der Themen.
  Map<String, (String, IconData)> get topics;

  IconData get icon;

  String topicName(String topic) => topics[topic]?.$1 ?? '';
  IconData topicIcon(String topic) => topics[topic]?.$2 ?? icon;

  /// Kurze Angaben in Listen, zusätzlich zu Zeit, Ort und Plätzen.
  List<String?> facts(Round round) => const [];

  /// Angaben auf der Seite einer Runde, zusätzlich zu Zeit, Ort und Plätzen.
  List<(String, String?)> details(Round round) => const [];

  /// Eigene Darstellung in Listen. `null`: die gemeinsame.
  Widget? tileBody(
    BuildContext context,
    RoundStore store,
    Entry<Round> round,
  ) => null;

  /// Steht auf der Seite einer Runde über den Angaben.
  Widget? head(BuildContext context, RoundStore store, Entry<Round> round) =>
      null;

  /// Weitere Abschnitte auf der Seite einer Runde, unter den Angaben.
  List<Widget> extras(
    BuildContext context,
    RoundStore store,
    Entry<Round> round,
  ) => const [];

  /// Weitere Punkte im Menü einer eigenen Runde.
  List<(IconData, String, VoidCallback)> ownMenu(
    BuildContext context,
    RoundStore store,
    Entry<Round> round,
  ) => const [];

  /// Eigene Angaben in einer Anfrage: womit sie beginnt, die Felder dazu, was
  /// noch fehlt und wie sie beim Anbietenden stehen. Sie gehen verschlüsselt
  /// nur an ihn und kommen von Fremden: beim Anzeigen prüfen.
  Map<String, dynamic> askStart(RoundStore store, Entry<Round> round) =>
      const {};
  List<Widget> askFields(
    BuildContext context,
    RoundStore store,
    Entry<Round> round,
    Map<String, dynamic> more,
    VoidCallback changed,
  ) => const [];
  String? askMissing(Entry<Round> round, Map<String, dynamic> more) => null;
  List<String> askFacts(Round round, Map<dynamic, dynamic> more) => const [];

  /// Überschrift eines Gesuchs, ohne Eigenes seine Themen.
  String wishTitle(Wish wish) => [
    for (final topic in wish.topics)
      if (topicName(topic) case final name when name.isNotEmpty) name,
  ].join(', ');
  List<String?> wishFacts(Wish wish) => const [];

  /// Hinweise über dem Knopf zum Anfragen.
  List<Widget> advice(BuildContext context, RoundStore store, Round round) =>
      const [];

  /// Weitere Angaben zum Eingrenzen, etwa das Können: Überschrift und je
  /// Kennung eine Bezeichnung. Innerhalb einer Gruppe genügt eine, zwischen den
  /// Gruppen muss alles passen.
  List<(String, Map<String, String>)> get filters => const [];
  bool passes(Round round, String filter) => true;

  /// Ob die Suche nach [text], schon in Kleinbuchstaben, die Runde findet.
  bool matchesText(Round round, String text) => [
    round.title,
    round.text,
    topicName(round.topic),
    if (round.place case final place?) showPlace(place),
    ...facts(round).nonNulls,
  ].any((part) => part.toLowerCase().contains(text));

  /// Was jemand in `Wish.more` frei geschrieben hat. Vor dem Veröffentlichen
  /// wird es auf Telefonnummern und Ähnliches geprüft.
  List<String> openTexts(Map<dynamic, dynamic> more) => const [];

  /// Hält den Bestand je Host, von Einschalten bis Ausschalten.
  StoreSlot<RoundStore> get slot;
  RoundStore storeOf(PluginHost host) => slot.of(host);

  /// Seiten zum Ausfüllen. Mit [entry] wird geändert, mit [template] ein
  /// früheres Angebot wiederholt.
  Widget editRound(RoundStore store, {Entry<Round>? entry, Round? template});
  Widget editWish(RoundStore store, {Entry<Wish>? entry});

  /// Dieselben Angaben als Text für Clients ohne dieses Plugin.
  String asText(Round round, DateTime now) => [
    round.cancelled ? 'Abgesagt: ${round.title}' : round.title,
    round.plainWhen(now),
    ?round.skips(now),
    if (round.place != null) showPlace(round.place!),
    if (facts(round).nonNulls.join(' · ') case final more when more.isNotEmpty)
      more,
    if (round.text.isNotEmpty) round.text,
  ].join('\n');

  String wishAsText(Wish wish) => [
    'Gesucht: ${wishTitle(wish)}',
    if (wish.place != null) showPlace(wish.place!),
    if (wish.text.isNotEmpty) wish.text,
  ].join('\n');
}
