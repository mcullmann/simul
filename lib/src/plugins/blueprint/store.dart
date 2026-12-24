import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'blueprint.dart';
import 'values.dart';

const entryKind = 'entry';
const helloKind = 'hello';
const proposalKind = 'proposal';
const answerKind = 'answer';

/// Ein gelesener Eintrag: die Angaben und sein Stand.
class Record {
  const Record(this.values, this.status);

  final Values values;

  /// Stelle in [Blueprint.status].
  final int status;
}

/// Wonach die Liste eingegrenzt ist.
class Filter {
  const Filter({
    this.words = '',
    this.chosen = const {},
    this.limits = const {},
    this.radius = 25,
    this.near = const {},
    this.saved = false,
  });

  final String words;

  /// Je Feld die gewählten Möglichkeiten, bei Schaltern „Ja“.
  final Map<String, Set<String>> chosen;

  /// Je Zahlenfeld höchstens so viel.
  final Map<String, num> limits;

  /// Ortsfelder, nach denen eingegrenzt wird, im Umkreis von [radius].
  final Set<String> near;
  final int radius;
  final bool saved;

  int get count =>
      chosen.values.where((c) => c.isNotEmpty).length +
      limits.length +
      near.length +
      (saved ? 1 : 0);

  Filter copyWith({
    String? words,
    Map<String, Set<String>>? chosen,
    Map<String, num>? limits,
    Set<String>? near,
    int? radius,
    bool? saved,
  }) => Filter(
    words: words ?? this.words,
    chosen: chosen ?? this.chosen,
    limits: limits ?? this.limits,
    near: near ?? this.near,
    radius: radius ?? this.radius,
    saved: saved ?? this.saved,
  );
}

class BlueprintStore extends AreaStore {
  BlueprintStore(super.host, this.blueprint);

  final Blueprint blueprint;

  /// Von wo aus gemessen wird. Bleibt auf dem Gerät.
  PluginPlace? home;
  Set<String> saved = const {};

  @override
  Duration get life => Duration(days: blueprint.days);

  @override
  Future<void> restore() async {
    home = placeFrom(await host.read('home'));
    if (await host.read('saved') case final List<dynamic> all) {
      saved = all.whereType<String>().toSet();
    }
  }

  Record? _read(PluginCard card) {
    final data = card.data;
    final values = readValues(blueprint.fields, data.child('values'));
    if (missingIn(blueprint.fields, values) != null) return null;
    final last = blueprint.status.length - 1;
    return Record(values, last < 0 ? 0 : data.whole('status', max: last) ?? 0);
  }

  @override
  bool keepsAlive(PluginCard card) =>
      card.kind == entryKind && _read(card) != null;

  DateTime until(Entry<Record> entry) => entry.since.add(life);

  List<Entry<Record>> get all => [
    for (final entry in entries(entryKind, _read))
      if (until(entry).isAfter(now)) entry,
  ];

  List<Entry<Record>> get mine => [
    for (final entry in all)
      if (entry.isOwn) entry,
  ];

  Entry<Record>? find(String? id) => all.where((e) => e.id == id).firstOrNull;

  String titleOf(Record record) => '${record.values[blueprint.title]}';

  /// So weit ist ein Eintrag weg, gemessen am ersten Ortsfeld.
  double? distance(Record record) {
    final from = home;
    final place = record.values.values.whereType<PluginPlace>().firstOrNull;
    return from == null || place == null ? null : from.distanceTo(place);
  }

  List<Entry<Record>> search(Filter filter) {
    final words = filter.words
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty);
    bool fits(Entry<Record> entry) {
      final values = entry.value.values;
      if (filter.saved && !saved.contains(entry.id)) return false;
      for (final MapEntry(:key, value: wanted) in filter.chosen.entries) {
        if (wanted.isEmpty) continue;
        final found = switch (values[key]) {
          final List<String> all => all.any(wanted.contains),
          final String one => wanted.contains(one),
          true => true,
          _ => false,
        };
        if (!found) return false;
      }
      for (final MapEntry(:key, value: limit) in filter.limits.entries) {
        final value = values[key];
        if (value is! num || value > limit) return false;
      }
      for (final key in filter.near) {
        final place = values[key];
        if (place is! PluginPlace ||
            home == null ||
            home!.distanceTo(place) > filter.radius) {
          return false;
        }
      }
      final text = [
        for (final field in blueprint.fields)
          ?showFact(field, values[field.id]),
      ].join(' ').toLowerCase();
      return words.every(text.contains);
    }

    return [
      for (final entry in all)
        if (fits(entry)) entry,
    ];
  }

  Map<String, dynamic> _data(Values values, int status) => {
    'values': writeValues(blueprint.fields, values),
    if (status > 0) 'status': status,
  };

  /// Der Inhalt als Text, für andere Matrix-Clients.
  String _text(List<BlueprintField> fields, Values values) => [
    for (final field in fields)
      if (isShown(fields, field, values))
        if (showValue(field, values[field.id]) case final value?)
          '${field.label}: $value',
  ].join('\n');

  Future<void> save(
    String boardId,
    Values values, {
    List<CardImage> images = const [],
    Entry<Record>? old,
  }) async {
    final text = _text(blueprint.fields, values);
    if (old == null) {
      await publish(
        boardId,
        entryKind,
        _data(values, 0),
        text: text,
        images: images,
      );
    } else {
      await revise(
        old,
        _data(values, old.value.status),
        text: text,
        images: images,
      );
    }
  }

  Future<void> setStatus(Entry<Record> entry, int status) =>
      revise(entry, _data(entry.value.values, status), text: entry.card.text);

  /// Lässt einen Eintrag noch einmal so lange stehen.
  Future<void> extend(Entry<Record> entry) async {
    await publish(
      entry.boardId,
      entryKind,
      _data(entry.value.values, entry.value.status),
      text: entry.card.text,
      images: entry.card.images,
      key: entry.key,
    );
    await removeEntry(entry);
  }

  Future<String> write(Entry<Record> entry, String text) {
    final title = titleOf(entry.value);
    return host.startChat(
      entry.sender.id,
      about: aboutEntry(entry),
      first: CardDraft(
        kind: helloKind,
        data: {'v': 1, 'title': title, if (text.isNotEmpty) 'text': text},
        text: text.isEmpty ? title : '$title\n$text',
      ),
    );
  }

  Future<void> propose(
    String chatId,
    BlueprintProposal proposal,
    Values values,
  ) => host.post(
    chatId,
    CardDraft(
      kind: proposalKind,
      data: {
        'v': 1,
        'key': newKey(),
        'proposal': proposal.id,
        'values': writeValues(proposal.fields, values),
      },
      text: [
        proposal.label,
        _text(proposal.fields, values),
      ].where((t) => t.isNotEmpty).join('\n'),
    ),
  );

  Future<void> answer(
    PluginCard card,
    BlueprintProposal proposal, {
    required bool yes,
  }) {
    final word = yes ? proposal.accept : proposal.decline;
    return host.post(
      card.roomId,
      CardDraft(
        kind: answerKind,
        data: {
          'v': 1,
          'to': card.data.text('key', 40),
          'proposal': proposal.id,
          'yes': yes,
        },
        text: '${proposal.label}: $word',
      ),
    );
  }

  /// Die Antwort auf einen Vorschlag. Nur der andere kann antworten, und die
  /// erste Antwort gilt.
  static bool? answerTo(PluginCard proposal, List<PluginCard> cards) {
    final key = proposal.data.text('key', 40);
    for (final card in cards) {
      if (card.kind == answerKind &&
          card.sender.id != proposal.sender.id &&
          key.isNotEmpty &&
          card.data.text('to', 40) == key &&
          card.data['yes'] is bool) {
        return card.data['yes'] as bool;
      }
    }
    return null;
  }

  Future<void> setHome(PluginPlace? place) {
    home = place;
    notifyListeners();
    return host.write('home', place == null ? null : placeToData(place));
  }

  Future<void> toggleSaved(Entry<Record> entry) {
    saved = saved.contains(entry.id)
        ? ({...saved}..remove(entry.id))
        : {...saved, entry.id};
    notifyListeners();
    return host.write('saved', [...saved]);
  }
}
