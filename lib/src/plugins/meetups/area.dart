import 'package:material_ui/material_ui.dart';

import '../../plugin/kit/kit.dart';
import '../../plugin/kit/rounds/rounds.dart';
import 'edit_page.dart';

/// Was ein Treffen über Zeit, Ort und Plätze hinaus sagt.
class MeetupInfo {
  const MeetupInfo({
    this.from,
    this.to,
    this.cost = Cost.own,
    this.private = false,
    this.stepFree = false,
  });

  /// Gewünschtes Alter. Es ist eine Bitte, geprüft wird es nicht.
  final int? from;
  final int? to;
  final Cost cost;

  /// Bei jemandem zu Hause statt an einem öffentlichen Ort.
  final bool private;
  final bool stepFree;

  static MeetupInfo of(Round round) => MeetupInfo(
    from: round.more.whole('from', min: 18, max: 99),
    to: round.more.whole('to', min: 18, max: 99),
    cost: round.more.pick('cost', Cost.values) ?? Cost.own,
    private: round.more.flag('private'),
    stepFree: round.more.flag('stepFree'),
  );

  Map<String, dynamic> toData() => {
    if (from != null) 'from': from,
    if (to != null) 'to': to,
    'cost': cost.name,
    if (private) 'private': true,
    if (stepFree) 'stepFree': true,
  };

  String? get age => switch ((from, to)) {
    (null, null) => null,
    (final from?, null) => 'ab $from',
    (null, final to?) => 'bis $to',
    (final from?, final to?) => '$from bis $to',
  };
}

enum Cost {
  free('Kostenlos', 'kostenlos'),
  own('Jeder zahlt für sich', 'jeder zahlt für sich'),
  shared('Wir teilen die Kosten', 'ihr teilt die Kosten');

  const Cost(this.label, this.sentence);

  final String label;

  /// Mitten im Satz.
  final String sentence;
}

class MeetupArea extends RoundArea {
  const MeetupArea();

  static final _slot = StoreSlot<RoundStore>(
    (host) => RoundStore(
      host,
      fits: (round, wish) => wish.topics.contains(round.topic),
      groupName: (_) => 'Treffen',
    ),
  );

  @override
  StoreSlot<RoundStore> get slot => _slot;

  @override
  BoardWords get boards => const BoardWords(
    one: 'Tafel',
    many: 'Tafeln',
    newOne: 'Tafel eröffnen',
    icon: Icons.groups_outlined,
    headline: 'Treffen in deiner Gegend',
    intro:
        'Ein Anlass, ein Ort, vier bis sechs Leute. Tritt der Tafel deiner '
        'Stadt bei oder eröffne eine und lade ein, wen du kennst.',
    searchLabel: 'Stadt oder Gegend',
    nameHint: 'Hameln und Umgebung',
    options: [sealedBoard, closedBoard],
  );

  @override
  String get one => 'Treffen';
  @override
  String get offerLabel => 'Treffen anbieten';
  @override
  String get askLabel => 'Mitkommen';
  @override
  String get askHint => 'Wer du bist und worauf du dich freust';
  @override
  String get wishes => 'Andere suchen';
  @override
  String get wishLabel => 'Gesuch aufgeben';
  @override
  String get empty => 'Hier stehen die nächsten Treffen';
  @override
  String get emptyWishes =>
      'Hier steht, wer worauf Lust hat. Gib ein Gesuch auf, dann kann man '
      'dich einladen.';
  @override
  IconData get icon => Icons.groups_outlined;

  @override
  Map<String, (String, IconData)> get topics => const {
    'food': ('Kochen und Essen', Icons.restaurant_outlined),
    'talk': ('Café und Gespräch', Icons.local_cafe_outlined),
    'walk': ('Spazieren und Wandern', Icons.hiking_outlined),
    'culture': ('Kultur', Icons.theater_comedy_outlined),
    'make': ('Handwerk und Kreatives', Icons.handyman_outlined),
    'kids': ('Mit Kindern', Icons.child_care_outlined),
    'learn': ('Lernen und Lesen', Icons.menu_book_outlined),
    'other': ('Anderes', Icons.interests_outlined),
  };

  @override
  List<String?> facts(Round round) {
    final info = MeetupInfo.of(round);
    return [
      if (info.private) 'privat',
      if (info.cost == Cost.free) 'kostenlos',
      if (info.age case final age?) 'Alter $age',
      if (info.stepFree) 'stufenlos',
    ];
  }

  @override
  List<(String, String?)> details(Round round) {
    final info = MeetupInfo.of(round);
    return [
      ('Art des Ortes', info.private ? 'Bei jemandem zu Hause' : 'Öffentlich'),
      ('Kosten', info.cost.label),
      ('Alter', info.age),
      ('Zugang', info.stepFree ? 'Ohne Stufen' : null),
    ];
  }

  @override
  List<Widget> advice(BuildContext context, RoundStore store, Round round) => [
    if (MeetupInfo.of(round).private)
      const Notice(
        key: Key('advice-private'),
        icon: Icons.shield_outlined,
        strong: true,
        text:
            'Dieses Treffen ist in einer Wohnung. Kennst du dort niemanden, '
            'schlag ein erstes Treffen an einem öffentlichen Ort vor und sag '
            'jemandem, wo du bist.',
      ),
  ];

  @override
  Widget editRound(RoundStore store, {Entry<Round>? entry, Round? template}) =>
      EditMeetup(area: this, store: store, entry: entry, template: template);

  @override
  Widget editWish(RoundStore store, {Entry<Wish>? entry}) => EditWishPage(
    area: this,
    store: store,
    entry: entry,
    textHint: 'Neu in der Stadt, koche gern und suche Leute zum Wandern',
  );
}
