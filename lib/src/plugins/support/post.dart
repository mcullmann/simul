import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';

/// Arten der Karten und Zeichen. Sie stehen auf dem Server und ändern sich nie.
const postKind = 'post';
const replyKind = 'reply';
const helloKind = 'hello';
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
    );
  }

  final String alias;
  final String text;
  final Want want;
  final Set<Topic> topics;

  /// Ob andere persönlich schreiben dürfen.
  final bool chat;

  Map<String, dynamic> toData() => {
    'alias': alias,
    'text': text,
    'want': want.name,
    if (topics.isNotEmpty) 'topics': [for (final topic in topics) topic.name],
    if (chat) 'chat': true,
  };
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
    r'(nicht|nicht mehr|nimmer) (mehr )?leben( will| möchte| kann|\b)',
    r'(will|möchte|werde|wollte) (ich )?(nur noch |einfach |am liebsten )?(sterben|tot sein)',
    r'(mich|mir) (\S+ ){0,3}(umbringen|umzubringen|erhängen|vergiften)',
    r'(mir|sich) (\S+ ){0,2}das leben (zu )?nehmen',
    r'(bringe|bring) mich (\S+ ){0,2}um',
    r'suizid|selbstmord|selbsttötung|lebensmüde',
    r'(ritze|schneide|verletze) mich (\S+ )?selbst|mich (selbst )?(zu )?(ritzen|verletzen)',
    r'kill myself|want to die|suicid|end my life',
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

enum HelpCountry {
  de('Deutschland'),
  at('Österreich'),
  ch('Schweiz');

  const HelpCountry(this.label);

  final String label;
}

/// Name, Nummer, Hinweis. Geprüft am 24.12.2026, Quellen in
/// `docs/menschen.md`.
const helpNumbers = <HelpCountry, List<(String, String, String)>>{
  HelpCountry.de: [
    ('Notruf', '112', 'Bei Gefahr für das Leben'),
    ('TelefonSeelsorge', '0800 1110111', 'Kostenlos, rund um die Uhr'),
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
  ],
  HelpCountry.ch: [
    ('Sanitätsnotruf', '144', 'Bei Gefahr für das Leben'),
    ('Die Dargebotene Hand', '143', 'Rund um die Uhr'),
    ('Pro Juventute, für Kinder und Jugendliche', '147', 'Rund um die Uhr'),
  ],
};
