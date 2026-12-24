import 'dart:async';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'note.dart';

class NeighborStore extends AreaStore {
  NeighborStore(super.host);

  static final slot = StoreSlot(NeighborStore.new);
  static NeighborStore of(PluginHost host) => slot.of(host);

  /// Erinnert am Abend vorher an Termine unter „Gut zu wissen“.
  bool reminds = false;

  /// Meldet neue Zettel dieser Arten.
  Set<NoteType> wanted = const {NoteType.notice, NoteType.parcel};

  int _seen = 0;
  final _reminded = <String>{};
  Timer? _tick;

  @override
  Duration get life => const Duration(days: 365);

  @override
  Future<void> restore() async {
    reminds = await host.read('reminds') == true;
    if (await host.read('wanted') case final List<dynamic> names) {
      wanted = {for (final n in names) ?NoteType.values.asNameMap()[n]};
    }
    _seen = switch (await host.read('seen')) {
      final int seen => seen,
      // Beim ersten Mal ist nichts neu.
      _ => now.millisecondsSinceEpoch,
    };
    if (await host.read('reminded') case final List<dynamic> all) {
      _reminded.addAll(all.whereType<String>());
    }
    if (!isClosed) {
      _tick = Timer.periodic(const Duration(minutes: 15), (_) {
        notifyListeners();
      });
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  bool keepsAlive(PluginCard card) => switch (card.kind) {
    noteKind => Note.of(card)?.isOpen(now) ?? false,
    shelfKind || factKind => true,
    _ => false,
  };

  List<Entry<Note>> get _notes => entries(noteKind, Note.of);

  List<Entry<Note>> get open => [
    for (final note in _notes)
      if (note.value.isOpen(now)) note,
  ];

  Entry<Note>? note(String? id) => _notes.where((n) => n.id == id).firstOrNull;

  /// Wer sich einem Zettel angeschlossen hat, jeder einmal.
  List<Entry<String>> echoes(Entry<Note> note) {
    final seen = <String>{};
    return [
      for (final echo in entries<String>(echoKind, _echoed))
        if (echo.value == note.id && seen.add(echo.sender.id)) echo,
    ];
  }

  static String? _echoed(PluginCard card) {
    final key = card.data.text('note', 40);
    final owner = card.data.text('owner', 255);
    return key.isEmpty || owner.isEmpty ? null : entryId(owner, key);
  }

  List<Entry<Fact>> get facts => entries(factKind, Fact.of);

  /// Die nächsten Termine, der früheste zuerst.
  List<(DateTime, Entry<Fact>)> get dates => [
    for (final fact in facts)
      if (fact.value.next(now) case final day?) (day, fact),
  ]..sort((a, b) => a.$1.compareTo(b.$1));

  /// Ein Regal je Nachbar, die jüngste Fassung.
  List<Entry<List<String>>> get shelves {
    final seen = <(String, String)>{};
    return [
      for (final shelf in entries(shelfKind, shelfOf))
        if (seen.add((shelf.sender.id, shelf.boardId))) shelf,
    ];
  }

  Entry<List<String>>? myShelf(String boardId) =>
      shelves.where((s) => s.isOwn && s.boardId == boardId).firstOrNull;

  Future<void> hang(String boardId, Note note, List<CardImage> images) =>
      publish(
        boardId,
        noteKind,
        note.toData(),
        text: note.asText,
        images: images,
      );

  Future<void> finish(Entry<Note> entry) {
    final note = entry.value.finished();
    return revise(entry, note.toData(), text: note.asText);
  }

  /// Schließt sich an oder nimmt es zurück.
  Future<void> echo(Entry<Note> note) async {
    final mine = echoes(note).where((e) => e.isOwn).firstOrNull;
    if (mine != null) return removeEntry(mine);
    await publish(note.boardId, echoKind, {
      'note': note.key,
      'owner': note.sender.id,
    }, text: '${note.value.type.echo}: ${note.value.title}');
  }

  Future<String> answer(Entry<Note> note) => host.startChat(
    note.sender.id,
    about: aboutEntry(note),
    first: CardDraft(
      kind: introKind,
      data: {'v': 1, 'type': note.value.type.name, 'title': note.value.title},
      text: '${note.value.type.answer}: ${note.value.title}',
    ),
  );

  /// Fragt nach etwas aus einem Regal.
  Future<String> borrow(Entry<List<String>> shelf, String thing) =>
      host.startChat(
        shelf.sender.id,
        about: aboutEntry(shelf),
        first: CardDraft(
          kind: introKind,
          data: {'v': 1, 'type': NoteType.borrow.name, 'title': thing},
          text: 'Kann ich das ausleihen? $thing',
        ),
      );

  Future<void> setShelf(String boardId, List<String> things) async {
    final mine = myShelf(boardId);
    if (things.isEmpty) {
      if (mine != null) await removeEntry(mine);
      return;
    }
    final data = {'things': things};
    final text = 'Zu verleihen: ${things.join(', ')}';
    if (mine == null) {
      await publish(boardId, shelfKind, data, text: text);
    } else {
      await revise(mine, data, text: text);
    }
  }

  Future<void> addFact(String boardId, Fact fact) =>
      publish(boardId, factKind, fact.toData(), text: fact.title);

  Future<void> setReminds(bool value) {
    reminds = value;
    notifyListeners();
    return host.write('reminds', value);
  }

  Future<void> setWanted(Set<NoteType> value) {
    wanted = value;
    notifyListeners();
    return host.write('wanted', [for (final type in value) type.name]);
  }

  @override
  void changed() {
    if (!restored || !ready) return;
    final fresh = [
      for (final note in open)
        if (!note.isOwn &&
            note.since.millisecondsSinceEpoch > _seen &&
            wanted.contains(note.value.type))
          note,
    ];
    if (fresh.isNotEmpty) {
      _seen = fresh.first.since.millisecondsSinceEpoch;
      _keep('seen', _seen);
      host.notify(
        fresh.length == 1
            ? fresh.single.value.asText
            : '${fresh.length} neue Zettel in der Nachbarschaft',
      );
    }
    if (reminds && now.hour >= 17) _remind();
  }

  void _remind() {
    for (final (day, fact) in dates) {
      if (!isTomorrow(day, now)) continue;
      if (!_reminded.add('${fact.id} ${day.millisecondsSinceEpoch}')) continue;
      _keep('reminded', _reminded.toList().reversed.take(100).toList());
      host.notify('Morgen: ${fact.value.title}');
    }
  }

  void _keep(String key, Object value) =>
      unawaited(host.write(key, value).catchError((Object _) {}));
}
