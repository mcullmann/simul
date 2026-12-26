import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'loan.dart';
import 'note.dart';

class NeighborStore extends AreaStore {
  NeighborStore(super.host);

  static final slot = StoreSlot(NeighborStore.new);
  static NeighborStore of(PluginHost host) => slot.of(host);

  /// Tests stellen die Uhr des Geräts hier vor.
  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  /// Meldungen dürfen so spät eintreffen, etwa von einem anderen Server.
  static const _lateness = Duration(hours: 48);

  /// Danach stellt dieses Gerät eigene bleibende Einträge neu ein. Sonst lägen
  /// sie irgendwann so weit zurück, dass Neue sie nicht mehr laden.
  static const refreshAfter = Duration(days: 90);

  /// So lange bleibt ein beendeter eigener Zettel noch stehen.
  static const grace = Duration(days: 1);

  /// Erinnert am Abend vorher an Termine.
  bool reminds = false;

  /// Meldet neue Zettel dieser Arten.
  Set<NoteType> wanted = const {NoteType.notice, NoteType.parcel};

  /// Meldet Eiliges immer, auch wenn die Art sonst still ist.
  bool alarms = true;

  /// Verliehenes und Geliehenes aus den Gesprächen, solange es nicht zurück ist.
  late final loans = LoanBook(host, notifyListeners, () => now);

  /// Seit wann dieses Gerät mitliest. Älteres ist nicht neu.
  DateTime _start = clock();

  /// Was schon gemeldet oder als bekannt vermerkt ist, das Älteste zuerst.
  final _told = <String>{};

  /// Wann je Person zuletzt etwas Eiliges gemeldet wurde.
  final _alarmed = <String, DateTime>{};

  /// Erinnerungen, die Simul übergeben sind.
  final _planned = <String, DateTime>{};

  /// Eigenes Verliehenes, das dieses Gerät am Regal schon vermerkt hat.
  final _marked = <String, String>{};
  bool _isMarking = false;
  bool _tidying = false;
  Timer? _tick;
  Timer? _soon;

  /// Bleibendes soll bleiben. Was abläuft, begrenzt sich selbst.
  @override
  Duration get life => const Duration(days: 3650);

  /// Bleibendes liegt auf einer lebhaften Tafel weit zurück.
  @override
  int get maxLoads => 60;

  @override
  DateTime get now => clock();

  @override
  Future<void> restore() async {
    reminds = await host.read('reminds') == true;
    alarms = await host.read('alarms') != false;
    if (await host.read('wanted') case final List<dynamic> names) {
      wanted = {for (final n in names) ?NoteType.values.asNameMap()[n]};
    }
    if (await host.read('seen') case final int seen) {
      _start = DateTime.fromMillisecondsSinceEpoch(seen);
    } else {
      // Beim ersten Mal ist nichts neu.
      await host.write('seen', _start.millisecondsSinceEpoch);
    }
    if (await host.read('told') case final List<dynamic> all) {
      _told.addAll(all.whereType<String>());
    }
    _alarmed.addAll(await _times('alarmed'));
    _planned.addAll(await _times('planned'));
    if (await host.read('marked') case final Map<dynamic, dynamic> all) {
      for (final id in all.keys.whereType<String>()) {
        _marked[id] = all.text(id, Loan.maxThing);
      }
    }
    await loans.restore();
    if (isClosed) return;
    _tick ??= Timer.periodic(const Duration(minutes: 15), (_) {
      notifyListeners();
      unawaited(tidy());
    });
    // Nicht gleich: Ein anderes eigenes Gerät kann verlängert haben, was hier
    // noch abgelaufen aussieht.
    _soon ??= Timer(const Duration(minutes: 2), () => unawaited(tidy()));
  }

  Future<Map<String, DateTime>> _times(String key) async =>
      switch (await host.read(key)) {
        final Map<dynamic, dynamic> all => {
          for (final id in all.keys.whereType<String>()) id: ?all.time(id),
        },
        _ => const {},
      };

  @override
  void dispose() {
    _tick?.cancel();
    _soon?.cancel();
    loans.close();
    super.dispose();
  }

  @override
  bool keepsAlive(PluginCard card) => switch (card.kind) {
    noteKind => Note.of(card)?.isOpen(now) ?? false,
    shelfKind || factKind || residentKind => true,
    echoKind || replyKind || acceptKind => _stands(targetOf(card)),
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

  /// Eilig ist je Person nur ein Zettel am Tag, der früheste.
  bool isUrgent(Entry<Note> note) =>
      _isFreshAlarm(note) &&
      !_notes.any(
        (other) =>
            other.sender.id == note.sender.id &&
            other.id != note.id &&
            _isFreshAlarm(other) &&
            other.since.isBefore(note.since),
      );

  bool _isFreshAlarm(Entry<Note> note) =>
      note.value.urgent && now.difference(note.since) < Note.urgentFor;

  /// Eigene Zettel, die nicht mehr hängen und bald entfernt werden.
  List<Entry<Note>> get past => [
    for (final note in _notes)
      if (note.isOwn && !note.value.isOpen(now)) note,
  ];

  Entry<Note>? note(String? id) => _notes.where((n) => n.id == id).firstOrNull;

  Iterable<Entry<Echo>> _echoes(Entry<Object> entry) => entries(
    echoKind,
    Echo.of,
  ).where((e) => e.value.to == entry.id && e.boardId == entry.boardId);

  static String _mark(Entry<Object> entry) => switch (entry.value) {
    final Note note => _withImages(note.mark, entry.card),
    final Fact fact => _withImages(fact.mark, entry.card),
    _ => '',
  };

  /// Auch Bilder gehören zu dem, wozu jemand ja sagt.
  static String _withImages(String mark, PluginCard card) => card.images.isEmpty
      ? mark
      : contentMark([mark, for (final image in card.images) image.source]);

  /// Wer sich einem Eintrag angeschlossen hat, jeder einmal. Es zählt nur, wer
  /// den Inhalt meint, der jetzt dasteht.
  List<Entry<Echo>> echoes(Entry<Object> entry) {
    final (seen, mark) = (<String>{}, _mark(entry));
    return [
      for (final echo in _echoes(entry))
        if (echo.value.mark == mark && seen.add(echo.sender.id)) echo,
    ];
  }

  /// Ob man sich angeschlossen hatte, bevor sich der Eintrag änderte.
  bool changedSince(Entry<Object> entry) =>
      _echoes(entry).any((e) => e.isOwn) && !echoes(entry).any((e) => e.isOwn);

  /// Wessen Hilfe angenommen ist, solange die Person dabei bleibt.
  PluginUser? helperOf(Entry<Note> note) {
    final helpers = {for (final e in echoes(note)) e.sender.id: e.sender};
    for (final accepted in entries(acceptKind, Accepted.of)) {
      if (accepted.value.to == note.id &&
          accepted.boardId == note.boardId &&
          helpers.containsKey(accepted.value.helper)) {
        return helpers[accepted.value.helper];
      }
    }
    return null;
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
        Upcoming(day, fact.value.title, fact),
    for (final note in open)
      if (note.value.at case final at? when !at.isBefore(dayOf(now)))
        Upcoming(at, note.value.title, note, timed: true),
  ]..sort((a, b) => a.when.compareTo(b.when));

  /// Ein Regal je Nachbar, die jüngste Fassung.
  List<Entry<Shelf>> get shelves => _onePerPerson(entries(shelfKind, Shelf.of));

  Entry<Shelf>? myShelf(String boardId) =>
      shelves.where((s) => s.isOwn && s.boardId == boardId).firstOrNull;

  /// Was die Leute einer Nachbarschaft über sich sagen.
  List<Entry<Resident>> residents(String boardId) => [
    for (final resident in _onePerPerson(entries(residentKind, Resident.of)))
      if (resident.boardId == boardId) resident,
  ];

  static List<Entry<T>> _onePerPerson<T>(List<Entry<T>> all) {
    final seen = <(String, String)>{};
    return [
      for (final entry in all)
        if (seen.add((entry.sender.id, entry.boardId))) entry,
    ];
  }

  // Schreiben.

  Future<void> hang(String boardId, Note note, List<CardImage> images) =>
      publish(
        boardId,
        noteKind,
        note.toData(),
        text: note.asText,
        images: images,
      );

  Future<void> change(Entry<Note> entry, Note note, List<CardImage> images) =>
      revise(entry, note.toData(), text: note.asText, images: images);

  Future<void> finish(Entry<Note> entry) {
    final note = entry.value.finished(now);
    return revise(entry, note.toData(), text: note.asText);
  }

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
    {..._target(note), 'text': text},
    text: 'Zu „${note.value.title}“: $text',
  );

  static Map<String, dynamic> _target(Entry<Object> entry) => {
    'note': entry.key,
    'owner': entry.sender.id,
  };

  /// Schließt sich an oder nimmt es zurück. [text] steht für Clients ohne
  /// diesen Bereich darin.
  Future<void> echo(Entry<Object> entry, String text) async {
    final joined = echoes(entry).any((e) => e.isOwn);
    // Auch eine Zustimmung zu einer früheren Fassung.
    for (final mine in _echoes(entry).where((e) => e.isOwn).toList()) {
      await removeEntry(mine);
    }
    if (joined) return;
    await publish(entry.boardId, echoKind, {
      ..._target(entry),
      'of': _mark(entry),
    }, text: text);
  }

  /// Das Gruppengespräch zu einem eigenen Zettel. Was in einer Gruppe über den
  /// Anlass steht, bestimmt ihr Gründer, deshalb zählen nur eigene.
  PluginChat? groupOf(Entry<Note> note) => chats
      .where(
        (c) =>
            c.isGroup &&
            !c.isRequest &&
            c.founder == host.me.id &&
            entryOf(c, host.me.id) == note.id,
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

  Future<String> answer(Entry<Note> note) => host.startChat(
    note.sender.id,
    about: aboutEntry(note),
    first: _intro(note.value.type, note.value.title),
  );

  static CardDraft _intro(NoteType type, String title) => CardDraft(
    kind: introKind,
    data: {'v': 1, 'type': type.name, 'title': title},
    text: '${type.label}: $title',
  );

  /// Nimmt die Hilfe von jemandem an, der sich gemeldet hat.
  Future<String> accept(Entry<Note> note, PluginUser helper) async {
    for (final old in entries(acceptKind, Accepted.of)) {
      if (old.isOwn && old.value.to == note.id) await removeEntry(old);
    }
    await publish(note.boardId, acceptKind, {
      ..._target(note),
      'helper': helper.id,
    }, text: '${shortName(helper)} hilft bei: ${note.value.title}');
    return host.startChat(
      helper.id,
      about: aboutEntry(note),
      first: _intro(note.value.type, note.value.title),
    );
  }

  /// Sagt nur dieser Person, dass ihr Paket hier liegt. Auf der Tafel wüssten
  /// sonst alle, dass bei ihr niemand öffnet.
  Future<String> tellParcel(String userId, String text) async {
    final draft = _intro(
      NoteType.parcel,
      text.isEmpty ? 'Ich habe ein Paket für dich.' : text,
    );
    final known = chats
        .where((c) => !c.isGroup && !c.isRequest && c.peer == userId)
        .where((c) => c.about.isEmpty)
        .firstOrNull;
    // Die erste Karte geht nur in ein neues Gespräch mit.
    if (known == null) return host.startChat(userId, first: draft);
    await host.post(known.id, draft);
    return known.id;
  }

  /// Fragt nach etwas aus einem Regal.
  Future<String> borrow(Entry<Shelf> shelf, String thing) => host.startChat(
    shelf.sender.id,
    about: aboutEntry(shelf),
    first: _intro(NoteType.borrow, thing),
  );

  Future<void> setShelf(String boardId, List<String> things) {
    final old = myShelf(boardId);
    final out = {
      ...?old?.value.out,
      for (final loan in loans.open)
        if (loan.isMine) loan.thing.toLowerCase(),
    };
    final shelf = Shelf(things, {
      for (final thing in things)
        if (out.contains(thing) || out.contains(thing.toLowerCase())) thing,
    });
    return _put(
      old,
      boardId,
      shelfKind,
      things.isEmpty ? null : shelf.toData(),
      'Zu verleihen: ${things.join(', ')}',
    );
  }

  Future<void> setResident(String boardId, Resident value) => _put(
    residents(boardId).where((r) => r.isOwn).firstOrNull,
    boardId,
    residentKind,
    value.isEmpty ? null : value.toData(),
    [value.where, value.helps].where((s) => s.isNotEmpty).join(', '),
  );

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

  /// Übernimmt Abfuhrtermine. Was es unter demselben Namen schon von einem
  /// selbst gibt, wird ersetzt.
  Future<void> setBins(String boardId, Map<String, List<DateTime>> bins) async {
    for (final MapEntry(key: title, value: days) in bins.entries) {
      final mine = facts.where(
        (f) =>
            f.isOwn &&
            f.boardId == boardId &&
            f.value.days.isNotEmpty &&
            f.value.title == title,
      );
      final fact = Fact(type: FactType.bins, title: title, days: days);
      await _put(mine.firstOrNull, boardId, factKind, fact.toData(), title);
    }
  }

  /// Legt an, ändert [mine] oder entfernt es ohne [data].
  Future<void> _put(
    Entry<Object>? mine,
    String boardId,
    String kind,
    Map<String, dynamic>? data,
    String text,
  ) async {
    if (data == null) {
      if (mine != null) await removeEntry(mine);
    } else if (mine == null) {
      await publish(boardId, kind, data, text: text);
    } else {
      await revise(mine, data, text: text);
    }
  }

  // Einstellungen.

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

  // Melden und Aufräumen.

  @override
  void changed() {
    if (!restored || !ready) return;
    loans.follow(chats);
    _tell();
    _plan();
    _markLent();
  }

  /// Meldet jeden Eintrag höchstens einmal, immer mit dem Namen dessen, der ihn
  /// schrieb. Ein einzelner Zeitpunkt als Grenze genügt nicht: Was später
  /// eintrifft, aber früher geschrieben ist, ginge verloren.
  void _tell() {
    final late = now.subtract(_lateness);
    final since = _start.isAfter(late) ? _start : late;
    bool isNew(Entry<Object> entry) =>
        !entry.isOwn && entry.since.isAfter(since) && _told.add(entry.id);
    final hanging = open;
    final fresh = hanging.where(isNew).toList();
    final mine = {
      for (final note in hanging)
        if (note.isOwn) note.id: note,
    };
    final answers = [
      for (final reply in entries(replyKind, Reply.of))
        if (mine[reply.value.to]?.boardId == reply.boardId && isNew(reply))
          reply,
    ];
    final offers = [
      for (final note in mine.values)
        if (note.value.type == NoteType.need)
          for (final echo in echoes(note))
            if (isNew(echo)) (note, echo),
    ];
    if (fresh.isEmpty && answers.isEmpty && offers.isEmpty) return;
    _keep('told', [..._told.skip(max(0, _told.length - 500))]);

    final rest = <Entry<Note>>[];
    for (final note in fresh) {
      final last = _alarmed[note.sender.id];
      if (alarms &&
          isUrgent(note) &&
          (last == null || now.difference(last) >= Note.urgentFor)) {
        _alarmed[note.sender.id] = now;
        _keepTimes('alarmed', _alarmed);
        host.notify('Eilig von ${shortName(note.sender)}: ${note.value.title}');
      } else if (wanted.contains(note.value.type)) {
        rest.add(note);
      }
    }
    if (rest.length == 1) {
      final Entry(:sender, :value) = rest.single;
      host.notify('${shortName(sender)}, ${value.type.label}: ${value.title}');
    } else if (rest.isNotEmpty) {
      host.notify('${rest.length} neue Zettel in der Nachbarschaft');
    }
    if (offers.length == 1) {
      final (note, echo) = offers.single;
      host.notify('${shortName(echo.sender)} will helfen: ${note.value.title}');
    } else if (offers.isNotEmpty) {
      host.notify('${offers.length} Nachbarn wollen dir helfen');
    }
    if (answers.length == 1) {
      final Entry(:sender, :value) = answers.single;
      host.notify('${shortName(sender)} antwortet: ${value.text}');
    } else if (answers.isNotEmpty) {
      host.notify('${answers.length} neue Antworten auf deine Zettel');
    }
  }

  /// Übergibt Simul, woran zu erinnern ist.
  void _plan() {
    final wanted = <String, (DateTime, DateTime, String)>{};
    void add(String id, DateTime day, int shift, int hour, String text) {
      final at = DateTime(day.year, day.month, day.day + shift, hour);
      if (at.isBefore(now.add(const Duration(days: 30)))) {
        final end = DateTime(day.year, day.month, day.day + shift + 1);
        wanted[id] = (at, end, text);
      }
    }

    if (reminds) {
      for (final Upcoming(when: day, :title, :entry) in dates.take(30)) {
        // Von Zetteln nur, wo man dabei ist.
        final mine = entry.isOwn || echoes(entry).any((e) => e.isOwn);
        if (entry.value is! Fact && !mine) continue;
        final by = entry.isOwn ? '' : ' (${shortName(entry.sender)})';
        add(entry.id, day, -1, 18, 'Morgen: $title$by');
      }
    }
    for (final loan in loans.open.take(30)) {
      loan.isMine
          ? add(loan.id, loan.back, 1, 10, 'Noch nicht zurück: ${loan.thing}')
          : add(
              loan.id,
              loan.back,
              -1,
              18,
              'Morgen zurückgeben: ${loan.thing}',
            );
    }
    var changed = false;
    for (final MapEntry(key: id, value: (at, end, text)) in wanted.entries) {
      if (_planned[id] == at || !now.isBefore(end)) continue;
      _planned[id] = at;
      changed = true;
      if (at.isAfter(now)) {
        unawaited(
          host.remind(id, at, text).catchError((Object _) {
            _planned.remove(id);
          }),
        );
      } else {
        // Erst am selben Abend erfahren.
        host.notify(text);
      }
    }
    // Solange noch geladen wird, fehlt vielleicht nur etwas.
    if (!isLoading) {
      for (final id in _planned.keys.toList()) {
        if (wanted.containsKey(id)) continue;
        changed = true;
        if (_planned.remove(id)!.isAfter(now)) {
          unawaited(host.cancelReminder(id).catchError((Object _) {}));
        }
      }
    }
    if (changed) _keepTimes('planned', _planned);
  }

  /// Entfernt eigene beendete Zettel samt eigenen Antworten und stellt eigenes
  /// Bleibendes neu ein. Jeder Schritt prüft den Stand von diesem Augenblick.
  Future<void> tidy() async {
    if (_tidying || !restored || !ready || isLoading) return;
    _tidying = true;
    try {
      // Jeden Eintrag höchstens einmal: Bis der Server Entferntes oder Neues
      // meldet, sieht es hier noch aus wie vorher.
      for (final id in _byCard(_ended).keys) {
        final ended = _byCard(_ended)[id];
        if (isClosed) return;
        if (ended != null) await removeEntry(ended);
      }
      for (final id in _byCard(_aged).keys) {
        final old = _byCard(_aged)[id];
        if (isClosed) return;
        if (old == null) continue;
        await repost(
          old,
          {...old.card.data}..remove('since'),
          text: old.card.text,
        );
      }
    } on PluginException {
      // Der nächste Durchgang versucht es wieder.
    } finally {
      _tidying = false;
    }
  }

  static Map<(String, String), Entry<Object>> _byCard(
    Iterable<Entry<Object>> all,
  ) => {for (final entry in all) (entry.card.kind, entry.id): entry};

  /// Geht die Uhr dieses Geräts vor, bremst die Zeit des Servers: Es zählt
  /// höchstens der Eingang der jüngsten Karte oder Nachricht. In einer stillen
  /// Nachbarschaft bleibt Altes deshalb länger liegen, dafür trifft es nie
  /// etwas, das noch läuft.
  DateTime get _surely {
    var latest = DateTime.fromMillisecondsSinceEpoch(0);
    for (final at in [
      for (final card in cards)
        if (!card.pending) card.at,
      for (final chat in chats) ?chat.lastAt,
    ]) {
      if (at.isAfter(latest)) latest = at;
    }
    return latest.isBefore(now) ? latest : now;
  }

  Iterable<Entry<Object>> get _ended sync* {
    final before = _surely.subtract(grace);
    final notes = {for (final note in _notes) note.id: note};
    bool isOver(Entry<Note> note) =>
        note.value.until.isBefore(before) && note.card.at.isBefore(before);
    for (final entry in <Entry<Object>>[
      ...entries(echoKind, Echo.of),
      ...entries(replyKind, Reply.of),
      ...entries(acceptKind, Accepted.of),
    ]) {
      if (!entry.isOwn || entry.card.pending) continue;
      final target = targetOf(entry.card);
      final note = notes[target];
      if (note != null) {
        if (isOver(note)) yield entry;
        continue;
      }
      // Ist der Zettel nicht zu sehen, muss auch seine Höchstdauer um sein:
      // Vielleicht kann ihn nur dieses Gerät nicht lesen.
      if (!hasOlder &&
          before.difference(entry.card.at).inDays > Note.maxDays &&
          !facts.any((f) => f.id == target)) {
        yield entry;
      }
    }
    // Zuletzt, denn an ihnen hängt, was darüber steht.
    for (final note in notes.values) {
      if (note.isOwn && !note.card.pending && isOver(note)) yield note;
    }
  }

  Iterable<Entry<Object>> get _aged sync* {
    final before = _surely.subtract(refreshAfter);
    for (final entry in <Entry<Object>>[
      ...facts,
      ...shelves,
      ..._onePerPerson(entries(residentKind, Resident.of)),
    ]) {
      if (entry.isOwn &&
          !entry.card.pending &&
          entry.card.at.isBefore(before)) {
        yield entry;
      }
    }
  }

  /// Vermerkt am eigenen Regal, wenn etwas verliehen wurde oder zurück ist.
  ///
  /// Es zählt nur, was dieses Gerät selbst hat beginnen oder enden sehen. Ein
  /// anderes eigenes Gerät kennt vielleicht Gespräche, die hier fehlen, und
  /// beide änderten das Regal sonst abwechselnd ohne Ende.
  void _markLent() {
    if (_isMarking || isLoading) return;
    final lent = {
      for (final loan in loans.open)
        if (loan.isMine) loan.id: loan.thing.toLowerCase(),
    };
    final begun = {
      for (final MapEntry(:key, :value) in lent.entries)
        if (!_marked.containsKey(key)) key: value,
    };
    final over = {
      for (final MapEntry(:key, :value) in _marked.entries)
        if (!lent.containsKey(key)) key: value,
    };
    if (begun.isEmpty && over.isEmpty) return;
    final mine = shelves.where((s) => s.isOwn).toList();
    if (mine.any((s) => s.card.pending)) return;
    _isMarking = true;
    bool isOut(Shelf shelf, String thing) {
      final name = thing.toLowerCase();
      if (begun.containsValue(name)) return true;
      final isBack = over.containsValue(name) && !lent.containsValue(name);
      return shelf.out.contains(thing) && !isBack;
    }

    unawaited(
      // Nicht mitten in der Meldung an die Oberfläche.
      Future(() async {
            for (final shelf in mine) {
              if (isClosed) return;
              final things = shelf.value.things;
              final out = {
                for (final thing in things)
                  if (isOut(shelf.value, thing)) thing,
              };
              if (setEquals(out, shelf.value.out)) continue;
              await revise(
                shelf,
                Shelf(things, out).toData(),
                text: shelf.card.text,
              );
            }
            _marked.addAll(begun);
            over.keys.forEach(_marked.remove);
            _keep('marked', _marked);
          })
          // Der nächste Durchgang versucht es wieder.
          .catchError((Object _) {})
          .whenComplete(() => _isMarking = false),
    );
  }

  void _keep(String key, Object value) =>
      unawaited(host.write(key, value).catchError((Object _) {}));

  void _keepTimes(String key, Map<String, DateTime> times) => _keep(key, {
    for (final MapEntry(:key, :value) in times.entries)
      key: value.millisecondsSinceEpoch,
  });
}

/// Ein kommender Termin aus „Gut zu wissen“ oder von einem Zettel.
class Upcoming {
  const Upcoming(this.when, this.title, this.entry, {this.timed = false});

  final DateTime when;
  final String title;
  final Entry<Object> entry;

  /// Ob [when] auch eine Uhrzeit nennt.
  final bool timed;
}
