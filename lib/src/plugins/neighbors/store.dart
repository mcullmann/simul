import 'dart:async';
import 'dart:math';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'loan.dart';
import 'note.dart';

class NeighborStore extends AreaStore {
  NeighborStore(super.host);

  static final slot = StoreSlot(NeighborStore.new);
  static NeighborStore of(PluginHost host) => slot.of(host);

  /// Erinnert am Abend vorher an Termine unter „Gut zu wissen“.
  bool reminds = false;

  /// Meldet neue Zettel dieser Arten.
  Set<NoteType> wanted = const {NoteType.notice, NoteType.parcel};

  /// Verliehenes und Geliehenes aus den Gesprächen, solange es nicht zurück ist.
  late final loans = LoanBook(host, notifyListeners);

  /// Meldet Eiliges immer, auch wenn die Art sonst still ist.
  bool alarms = true;

  int _seen = 0;
  int _seenReply = 0;
  final _reminded = <String>{};
  Timer? _tick;

  @override
  Duration get life => const Duration(days: 365);

  @override
  Future<void> restore() async {
    reminds = await host.read('reminds') == true;
    alarms = await host.read('alarms') != false;
    if (await host.read('wanted') case final List<dynamic> names) {
      wanted = {for (final n in names) ?NoteType.values.asNameMap()[n]};
    }
    _seen = switch (await host.read('seen')) {
      final int seen => seen,
      // Beim ersten Mal ist nichts neu.
      _ => now.millisecondsSinceEpoch,
    };
    _seenReply = switch (await host.read('seen.reply')) {
      final int seen => seen,
      _ => now.millisecondsSinceEpoch,
    };
    await loans.restore();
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
    loans.close();
    super.dispose();
  }

  @override
  bool keepsAlive(PluginCard card) => switch (card.kind) {
    noteKind => Note.of(card)?.isOpen(now) ?? false,
    shelfKind || factKind => true,
    echoKind || replyKind => _stands(targetOf(card)),
    _ => false,
  };

  /// Ob es einen Eintrag noch gibt, zu dem Antworten und Zustimmung gehören.
  bool _stands(String? id) =>
      open.any((n) => n.id == id) || facts.any((f) => f.id == id);

  List<Entry<Note>> get _notes => entries(noteKind, Note.of);

  /// Was gerade hängt, Eiliges zuerst.
  List<Entry<Note>> get open {
    final all = [
      for (final note in _notes)
        if (note.value.isOpen(now)) note,
    ];
    return [
      for (final note in all)
        if (isUrgent(note)) note,
      for (final note in all)
        if (!isUrgent(note)) note,
    ];
  }

  bool isUrgent(Entry<Note> note) =>
      note.value.urgent && now.difference(note.since) < Note.urgentFor;

  /// Eigene Zettel, die nicht mehr hängen.
  List<Entry<Note>> get past => [
    for (final note in _notes)
      if (note.isOwn && !note.value.isOpen(now)) note,
  ];

  Entry<Note>? note(String? id) => _notes.where((n) => n.id == id).firstOrNull;

  /// Wer sich einem Eintrag angeschlossen hat, jeder einmal.
  List<Entry<String>> echoes(Entry<Object> note) {
    final seen = <String>{};
    return [
      for (final echo in entries<String>(echoKind, targetOf))
        if (echo.value == note.id &&
            echo.boardId == note.boardId &&
            seen.add(echo.sender.id))
          echo,
    ];
  }

  /// Antworten unter einem Zettel, die älteste zuerst.
  List<Entry<Reply>> replies(Entry<Note> note) => [
    for (final reply in entries(replyKind, Reply.of).reversed)
      if (reply.value.to == note.id && reply.boardId == note.boardId) reply,
  ];

  List<Entry<Fact>> get facts => entries(factKind, Fact.of);

  /// Die nächsten Termine, der früheste zuerst.
  List<Upcoming> get dates => [
    for (final fact in facts)
      if (fact.value.next(now) case final day?)
        Upcoming(day, fact.value.title, fact, weeks: fact.value.weeks),
    for (final note in open)
      if (note.value.at case final at? when !at.isBefore(dayOf(now)))
        Upcoming(at, note.value.title, note, timed: true),
  ]..sort((a, b) => a.when.compareTo(b.when));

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

  Future<void> change(Entry<Note> entry, Note note, List<CardImage> images) =>
      revise(entry, note.toData(), text: note.asText, images: images);

  /// Lässt einen Zettel von jetzt an wieder so lange hängen wie vorgesehen.
  Future<void> extend(Entry<Note> entry) {
    final until = now.add(Duration(days: entry.value.type.days));
    final note = entry.value.hangingUntil(until);
    // Nach der Höchstdauer hilft nur eine neue Karte. Die Kennung bleibt und
    // mit ihr die Antworten.
    final latest = entry.card.at.add(const Duration(days: Note.maxDays));
    return entry.value.isOpen(now) && until.isBefore(latest)
        ? revise(entry, note.toData(), text: note.asText)
        : repost(entry, note.toData(), text: note.asText);
  }

  Future<void> reply(Entry<Note> note, String text) => publish(
    note.boardId,
    replyKind,
    {'note': note.key, 'owner': note.sender.id, 'text': text},
    text: 'Zu „${note.value.title}“: $text',
  );

  /// Das Gruppengespräch zu einem eigenen Zettel.
  PluginChat? groupOf(Entry<Note> note) => chats
      .where(
        (c) => c.isGroup && !c.isRequest && entryOf(c, host.me.id) == note.id,
      )
      .firstOrNull;

  /// Lädt alle in die Gruppe ein, die sich angeschlossen haben und noch fehlen.
  /// Ohne Gruppe entsteht sie mit [name].
  Future<String> gather(Entry<Note> note, {String? name}) async {
    final wanted = {
      for (final echo in echoes(note))
        if (!echo.isOwn) echo.sender.id,
    };
    final group = groupOf(note);
    if (group == null) {
      return host.createGroup(
        name!,
        about: aboutEntry(note),
        invite: wanted.toList(),
      );
    }
    final there = {
      for (final member in await host.members(group.id).first) member.user.id,
    };
    for (final id in wanted.difference(there)) {
      await host.inviteToGroup(group.id, id);
    }
    return group.id;
  }

  /// Schließt sich an oder nimmt es zurück. [text] steht für Clients ohne
  /// diesen Bereich darin.
  Future<void> echo(Entry<Object> note, String text) async {
    final mine = echoes(note).where((e) => e.isOwn).firstOrNull;
    if (mine != null) return removeEntry(mine);
    await publish(note.boardId, echoKind, {
      'note': note.key,
      'owner': note.sender.id,
    }, text: text);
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

  Future<void> addFact(
    String boardId,
    Fact fact, [
    List<CardImage> images = const [],
  ]) => publish(
    boardId,
    factKind,
    fact.toData(),
    text: fact.title,
    images: images,
  );

  Future<void> changeFact(
    Entry<Fact> entry,
    Fact fact,
    List<CardImage> images,
  ) => revise(entry, fact.toData(), text: fact.title, images: images);

  Future<void> setReminds(bool value) {
    reminds = value;
    notifyListeners();
    return host.write('reminds', value);
  }

  Future<void> setAlarms(bool value) {
    alarms = value;
    notifyListeners();
    return host.write('alarms', value);
  }

  Future<void> setWanted(Set<NoteType> value) {
    wanted = value;
    notifyListeners();
    return host.write('wanted', [for (final type in value) type.name]);
  }

  @override
  void changed() {
    if (!restored || !ready) return;
    loans.follow(chats);
    _tellNotes();
    _tellReplies();
    if (now.hour < 17) return;
    if (reminds) {
      for (final date in dates) {
        // Von Zetteln nur, wo man dabei ist.
        final concerns =
            date.entry.value is Fact ||
            date.entry.isOwn ||
            echoes(date.entry).any((e) => e.isOwn);
        if (concerns && isTomorrow(date.when, now)) {
          _remind(
            '${date.entry.id} ${date.when.millisecondsSinceEpoch}',
            'Morgen: ${date.title}',
          );
        }
      }
    }
    for (final loan in loans.open) {
      if (!loan.isMine && isTomorrow(loan.back, now)) {
        _remind('${loan.id} morgen', 'Morgen zurückgeben: ${loan.thing}');
      } else if (loan.isMine && dayOf(loan.back).isBefore(dayOf(now))) {
        _remind('${loan.id} fehlt', 'Noch nicht zurück: ${loan.thing}');
      }
    }
  }

  void _tellNotes() {
    final fresh = [
      for (final note in open)
        if (!note.isOwn &&
            note.since.millisecondsSinceEpoch > _seen &&
            (wanted.contains(note.value.type) ||
                alarms && isUrgent(note) ||
                note.value.recipient == host.me.id))
          note,
    ];
    if (fresh.isEmpty) return;
    _seen = [for (final note in fresh) note.since.millisecondsSinceEpoch]
        .reduce(max);
    _keep('seen', _seen);
    for (final note in fresh) {
      if (note.value.recipient == host.me.id) {
        host.notify('Paket für dich bei ${shortName(note.sender)}');
      }
    }
    final rest = [
      for (final note in fresh)
        if (note.value.recipient != host.me.id) note,
    ];
    if (rest.isEmpty) return;
    host.notify(
      rest.length == 1
          ? rest.single.value.asText
          : isUrgent(rest.first)
          ? '${rest.first.value.asText}, dazu ${rest.length - 1} weitere Zettel'
          : '${rest.length} neue Zettel in der Nachbarschaft',
    );
  }

  /// Antworten auf eigene Zettel.
  void _tellReplies() {
    final mine = {
      for (final note in open)
        if (note.isOwn) note.id: note,
    };
    final fresh = [
      for (final reply in entries(replyKind, Reply.of))
        if (!reply.isOwn &&
            reply.since.millisecondsSinceEpoch > _seenReply &&
            mine[reply.value.to]?.boardId == reply.boardId)
          reply,
    ];
    if (fresh.isEmpty) return;
    _seenReply = fresh.first.since.millisecondsSinceEpoch;
    _keep('seen.reply', _seenReply);
    host.notify(
      fresh.length == 1
          ? '${shortName(fresh.single.sender)} antwortet: '
                '${fresh.single.value.text}'
          : '${fresh.length} neue Antworten auf deine Zettel',
    );
  }

  void _remind(String key, String text) {
    if (!_reminded.add(key)) return;
    // Die ältesten zuerst vergessen.
    _keep('reminded', [..._reminded.skip(max(0, _reminded.length - 100))]);
    host.notify(text);
  }

  void _keep(String key, Object value) =>
      unawaited(host.write(key, value).catchError((Object _) {}));
}

/// Ein kommender Termin aus „Gut zu wissen“ oder von einem Zettel.
class Upcoming {
  const Upcoming(
    this.when,
    this.title,
    this.entry, {
    this.weeks = 0,
    this.timed = false,
  });

  final DateTime when;
  final String title;
  final Entry<Object> entry;
  final int weeks;

  /// Ob [when] auch eine Uhrzeit nennt.
  final bool timed;
}
