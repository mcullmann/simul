import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';

/// Arten der Karten und Zeichen. Sie stehen auf dem Server und ändern sich nie.
const postKind = 'post';
const replyKind = 'reply';
const helloKind = 'hello';
const meetKind = 'meet';
const comingKind = 'coming';
const infoKind = 'info';
const nearSignal = 'near';
const reportSignal = 'report';

/// Was jemand sich wünscht, damit niemand ungefragt Rat bekommt.
enum Want {
  listen('Nur gelesen werden', 'Bitte keine Ratschläge'),
  shared('Erfahrungen hören', 'Wie war das bei euch?'),
  advice('Rat', 'Was würdet ihr tun?');

  const Want(this.label, this.hint);

  final String label;
  final String hint;
}

/// Worum es in einem Beitrag geht, das andere belasten kann.
enum Topic {
  selfharm('Suizid oder Selbstverletzung'),
  violence('Gewalt'),
  abuse('Sexualisierte Gewalt'),
  death('Tod und Trauer'),
  eating('Essen und Gewicht'),
  addiction('Sucht');

  const Topic(this.label);

  final String label;
}

class Post {
  const Post({
    required this.alias,
    required this.text,
    this.want = Want.shared,
    this.topics = const {},
    this.chat = false,
    this.changed,
  });

  static const maxText = 4000;
  static const maxAlias = 30;

  static Post? of(PluginCard card) {
    final data = card.data;
    final (alias, text) = (
      data.text('alias', maxAlias),
      data.text('text', maxText),
    );
    if (alias.isEmpty || text.isEmpty) return null;
    return Post(
      alias: alias,
      text: text,
      want: data.pick('want', Want.values) ?? Want.shared,
      topics: data.picks('topics', Topic.values),
      chat: data.flag('chat'),
      changed: data.time('changed'),
    );
  }

  final String alias;
  final String text;
  final Want want;
  final Set<Topic> topics;

  /// Ob andere persönlich schreiben dürfen.
  final bool chat;

  /// Wann er zuletzt bearbeitet wurde.
  final DateTime? changed;

  Map<String, dynamic> toData() => {
    'alias': alias,
    'text': text,
    'want': want.name,
    if (topics.isNotEmpty) 'topics': [for (final topic in topics) topic.name],
    if (chat) 'chat': true,
    if (changed != null) 'changed': changed!.millisecondsSinceEpoch,
  };
}

/// Ob ein Text in eine Karte passt. Das Eingabefeld zählt sichtbare Zeichen,
/// ein zusammengesetztes Emoji besteht aber aus mehreren.
bool fits(String text, int max) => text.trim().runes.length <= max;

/// Etwas Bleibendes zum Nachschlagen, etwa Adressen.
class Info {
  const Info({required this.title, required this.text});

  static const maxText = 3000;

  static Info? of(PluginCard card) {
    final title = card.data.text('title', 80);
    final text = card.data.text('text', maxText);
    return title.isEmpty ? null : Info(title: title, text: text);
  }

  final String title;
  final String text;

  Map<String, dynamic> toData() => {'title': title, 'text': text};
}

/// Ob jemand an einem Tag zu einem Treffen kommt.
class Coming {
  const Coming({
    required this.alias,
    required this.meet,
    required this.day,
    required this.yes,
    required this.minutes,
  });

  static Coming? of(PluginCard card) {
    final data = card.data;
    final (key, owner) = (data.text('to', 40), data.text('owner', 255));
    final (alias, day) = (
      data.text('alias', Post.maxAlias),
      data.text('day', 8),
    );
    return key.isEmpty || owner.isEmpty || alias.isEmpty || day.length != 8
        ? null
        : Coming(
            alias: alias,
            meet: entryId(owner, key),
            day: day,
            yes: data.flag('yes'),
            minutes: data.whole('minutes', max: 24 * 60),
          );
  }

  final String alias;

  /// Kennung des Treffens.
  final String meet;

  /// Tag als „20261224“.
  final String day;
  final bool yes;

  /// Die Uhrzeit, zu der zugesagt wurde. Wird verlegt, gilt die Antwort nicht
  /// mehr.
  final int? minutes;
}

class Reply {
  const Reply({required this.alias, required this.text, required this.post});

  static Reply? of(PluginCard card) {
    final data = card.data;
    final (alias, text) = (
      data.text('alias', Post.maxAlias),
      data.text('text', 2000),
    );
    final (key, owner) = (data.text('post', 40), data.text('owner', 255));
    return alias.isEmpty || text.isEmpty || key.isEmpty || owner.isEmpty
        ? null
        : Reply(alias: alias, text: text, post: entryId(owner, key));
  }

  final String alias;
  final String text;

  /// Kennung des Beitrags.
  final String post;
}

/// Wer hinter einer Gruppe steht. Ohne das ist sie ein privater Kreis.
class Carer {
  const Carer({
    required this.org,
    required this.contact,
    this.people = const [],
  });

  /// Ob die Angaben der Gruppe schon da sind. Nach dem Start holt Simul sie erst
  /// vom Server, bis dahin ist offen, ob es einen Träger gibt.
  static bool isKnown(PluginBoard board) => board.data.isNotEmpty;

  /// `null`: Die Gruppe hat keinen Träger, sofern [isKnown].
  static Carer? of(PluginBoard board) {
    final data = board.data.child('carer');
    final (org, contact) = (data.text('org', 120), data.text('contact', 200));
    return org.isEmpty || contact.isEmpty
        ? null
        : Carer(
            org: org,
            contact: contact,
            people: data.texts('people', max: 10, length: 255),
          );
  }

  final String org;
  final String contact;

  /// Matrix-IDs derer, die Meldungen bekommen.
  final List<String> people;

  Map<String, dynamic> toData() => {
    'org': org,
    'contact': contact,
    'people': people,
  };
}

const groupRules = [
  'Was hier steht, bleibt hier. Keine Bildschirmfotos, keine Namen.',
  'Sprich von dir. Rat gibt es nur, wo jemand darum bittet.',
  'Keine Diagnosen, keine Dosierungen, keine Beschreibung von Methoden.',
  'Niemand verkauft etwas, und niemand wirbt.',
  'In Not hilft die Gruppe nicht schnell genug. Dafür gibt es „Hilfe jetzt“.',
];

final _crisis = RegExp(
  [
    r'nimmer leben|(nicht|nichts) (mehr |länger )?leben (will|möchte|wollen)',
    r'(will|möchte|kann|mag) (\S+ ){0,3}(nicht|nimmer) (mehr |länger )?(weiter)?leben',
    r'(will|möchte|werde|wollte|würde) (\S+ ){0,4}(sterben|tot sein|nicht mehr da sein)',
    r'(will|möchte) (\S+ ){0,2}nicht (mehr|wieder) aufwachen',
    r'(wünschte?|wäre|wär) (\S+ ){0,4}(tot|nie geboren|nicht mehr da)\b',
    r'(mich|mir) (\S+ ){0,3}(umbringen|umzubringen|erhängen|vergiften)',
    r'(mir|sich) (\S+ ){0,3}das leben (zu )?(nehmen|genommen)',
    r'nehme? mir (\S+ ){0,3}das leben',
    r'(bringe?|brächte) mich (\S+ ){0,2}um\b',
    r'(meinem|dem) leben (\S+ ){0,2}ende|leben beenden|alles beenden|schluss machen mit (dem|meinem) leben',
    r'(ohne mich|wenn ich (weg|tot|nicht mehr da) (bin|wäre)) (\S+ ){0,3}besser',
    r'mir (\S+ ){0,2}(was|etwas) an(zu)?(tun|getan)',
    r'suizid|selbstmord|selbsttötung|lebensmüde',
    r'ritzt?e (ich )?mich\b',
    r'(schneide|verletze) (ich )?mich (\S+ )?(selbst|wieder|oft|manchmal|jeden)',
    r'mich (\S+ ){0,2}(zu )?(ritzen|geritzt|selbst (zu )?verletz(en|t))',
    // Als ganzer Satz. „Ich kann nicht mehr gut laufen“ ist etwas anderes.
    r'ich kann (einfach |echt |wirklich )?nicht mehr\s*([.!…,]|$)',
    r'kill myself|want to die|suicid|end my life|self.?harm',
  ].join('|'),
);

/// Ob [text] nach einer Krise klingt. Geprüft wird nur auf diesem Gerät. Es
/// hält nie etwas auf, es zeigt nur Hilfe.
bool soundsLikeCrisis(String text) =>
    _crisis.hasMatch(text.toLowerCase().replaceAll(RegExp(r'\s+'), ' '));

/// Unterscheidet Leute, die sich gleich nennen. Aus der Matrix-ID berechnet,
/// damit niemand es sich aussuchen kann.
String markOf(String userId) {
  var hash = 0x811c9dc5;
  for (final unit in userId.codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
  }
  return (hash >> 12 & 0xfff).toRadixString(16).padLeft(3, '0').toUpperCase();
}

final _office = RegExp(
  r'begleit|\bbegl\b|simul\b|moderat|\badmin|träger|\bsupport|leitung\b|offiziell'
  r'|betreib|therapeut|\bdr\.',
  caseSensitive: false,
);

/// Ob ein gewählter Name nach einem Amt klingt oder den Träger nennt. So darf
/// nur heißen, wer die Gruppe begleitet.
bool soundsOfficial(String name, [Carer? carer]) {
  String plain(String text) =>
      text.toLowerCase().replaceAll(RegExp(r'[^a-zäöüß0-9]'), '');
  final org = plain(carer?.org ?? '');
  final own = plain(name);
  return _office.hasMatch(name) ||
      _office.hasMatch(own) ||
      org.length > 3 && own.length > 3 && (own.contains(org) || org == own);
}

final _elsewhere = RegExp(
  r'whats.?app|telegram|signal.?(gruppe|nummer|messenger)|instagram|insta\b'
  r'|snapchat|facebook|discord|threema|(deine|meine) (handy)?nummer',
  caseSensitive: false,
);

/// Ob jemand das Gespräch woandershin ziehen möchte. So beginnen viele
/// Betrugsversuche an Menschen in Not.
bool leadsElsewhere(String text) => _elsewhere.hasMatch(text);

enum HelpCountry {
  de('Deutschland'),
  at('Österreich'),
  ch('Schweiz');

  const HelpCountry(this.label);

  final String label;

  /// Nach der Region des Geräts. Dieselbe Nummer ist je Land eine andere
  /// Stelle, 142 etwa.
  static HelpCountry ofRegion(String? region) =>
      values.asNameMap()[region?.toLowerCase()] ?? de;
}

/// Name, Nummer, Hinweis. Geprüft am 26.12.2026, Quellen in
/// `docs/menschen.md`.
const helpNumbers = <HelpCountry, List<(String, String, String)>>{
  HelpCountry.de: [
    ('Notruf', '112', 'Bei Gefahr für das Leben'),
    ('TelefonSeelsorge', '0800 1110111', 'Kostenlos, rund um die Uhr'),
    ('TelefonSeelsorge', '0800 1110222', 'Kostenlos, rund um die Uhr'),
    ('TelefonSeelsorge', '116 123', 'Kostenlos, rund um die Uhr'),
    (
      'Kinder- und Jugendtelefon',
      '116 111',
      'Kostenlos, Montag bis Samstag 14 bis 20 Uhr',
    ),
    (
      'Hilfetelefon Gewalt gegen Frauen',
      '116 016',
      'Kostenlos, rund um die Uhr, in vielen Sprachen',
    ),
    ('Hilfetelefon Gewalt an Männern', '0800 1239900', 'Kostenlos'),
    ('Hilfe-Telefon Sexueller Missbrauch', '0800 2255530', 'Kostenlos'),
    ('Opfer-Telefon des Weißen Rings', '116 006', 'Kostenlos, 7 bis 22 Uhr'),
    (
      'Elterntelefon',
      '0800 1110550',
      'Kostenlos, werktags ab 9 Uhr, bis 17 oder 19 Uhr',
    ),
    (
      'Sucht- und Drogen-Hotline',
      '01806 313031',
      '8 bis 24 Uhr, 20 Cent je Anruf',
    ),
  ],
  HelpCountry.at: [
    ('Notruf', '112', 'Bei Gefahr für das Leben'),
    ('Telefonseelsorge', '142', 'Rund um die Uhr'),
    ('Rat auf Draht, für Kinder und Jugendliche', '147', 'Rund um die Uhr'),
    ('Frauenhelpline gegen Gewalt', '0800 222 555', 'Rund um die Uhr'),
    ('Männernotruf', '05 76 77', 'Für Männer in Krisen'),
  ],
  HelpCountry.ch: [
    ('Sanitätsnotruf', '144', 'Bei Gefahr für das Leben'),
    ('Die Dargebotene Hand', '143', 'Rund um die Uhr'),
    ('Pro Juventute, für Kinder und Jugendliche', '147', 'Rund um die Uhr'),
    (
      'Opferhilfe',
      '142',
      'Kostenlos, rund um die Uhr. Steht nicht auf der Rechnung, aber in der '
          'Anrufliste.',
    ),
  ],
};
