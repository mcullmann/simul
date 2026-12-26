import 'dart:async';

import '../../plugin/api.dart';
import '../../plugin/kit/circle/circle.dart';
import '../../plugin/kit/kit.dart';
import 'store.dart';

const presentKind = 'present';
const dueKind = 'due';
const paidKind = 'paid';

/// Wer an einem Tag eines Termins da war. Personen stehen als
/// [CircleStore.askeeId].
class Attendance {
  const Attendance({
    required this.to,
    required this.day,
    required this.title,
    required this.here,
    required this.all,
    this.groups = const [],
  });

  final String to;
  final DateTime day;
  final String title;
  final List<String> groups;
  final Set<String> here;

  /// Mit wem zu rechnen war. Nur so sagt eine Auswertung etwas aus.
  final Set<String> all;

  static Attendance? of(PluginCard card) {
    final data = card.data;
    final day = dayFromCode(data.text('day', 8));
    final to = data.text('to', keyLength);
    if (day == null || to.isEmpty) return null;
    final all = data.texts('all', max: 1000, length: 300);
    final away = switch (data['away']) {
      final List<dynamic> list => list.whereType<int>().toSet(),
      _ => const <int>{},
    };
    return Attendance(
      to: to,
      day: day,
      title: data.text('title', Occasion.maxTitle),
      groups: data.texts('groups', max: 50),
      here: {
        for (final (i, id) in all.indexed)
          if (!away.contains(i)) id,
      },
      all: all.toSet(),
    );
  }

  Attendance _of(Iterable<String> here, Iterable<String> all) => Attendance(
    to: to,
    day: day,
    title: title,
    groups: groups,
    here: here.toSet(),
    all: all.toSet(),
  );

  Attendance operator +(Attendance other) =>
      _of(here.followedBy(other.here), all.followedBy(other.all));

  /// Eine Karte fasst 20 KB, ein großer Verein braucht mehrere.
  List<Attendance> split() {
    final parts = <List<String>>[[]];
    var size = 0;
    for (final id in {...all, ...here}.toList()..sort()) {
      size += id.length + 8;
      if (size > 14000) {
        parts.add([]);
        size = id.length + 8;
      }
      parts.last.add(id);
    }
    return [for (final part in parts) _of(part.where(here.contains), part)];
  }

  /// Wer fehlte, steht als Stelle in der Liste, das spart Platz.
  Map<String, dynamic> toData() {
    final people = all.toList();
    return {
      'to': to,
      'day': dayCode(day),
      'title': title,
      if (groups.isNotEmpty) 'groups': groups,
      'all': people,
      'away': [
        for (final (i, id) in people.indexed)
          if (!here.contains(id)) i,
      ],
    };
  }
}

/// Ein Beitrag, den alle oder einzelne Gruppen zahlen.
class Due {
  const Due({
    required this.title,
    required this.cents,
    this.until,
    this.groups = const [],
  });

  static const maxTitle = 60;
  static const maxCents = 10000000;

  final String title;
  final int cents;
  final DateTime? until;
  final List<String> groups;

  static Due? of(PluginCard card) {
    final title = card.data.text('title', maxTitle);
    final cents = card.data.whole('cents', min: 1, max: maxCents);
    return title.isEmpty || cents == null
        ? null
        : Due(
            title: title,
            cents: cents,
            until: dayFromCode(card.data.text('until', 8)),
            groups: card.data.texts('groups', max: 50),
          );
  }

  Map<String, dynamic> toData() => {
    'title': title,
    'cents': cents,
    if (until != null) 'until': dayCode(until!),
    if (groups.isNotEmpty) 'groups': groups,
  };
}

/// „12,50“ oder „12“ in Cent. `null`: kein Betrag.
int? readCents(String text) {
  final match = RegExp(r'^(\d{1,6})(?:[,.](\d{1,2}))?$')
      .firstMatch(text.replaceAll('€', '').trim());
  if (match == null) return null;
  final cents =
      int.parse(match[1]!) * 100 + int.parse((match[2] ?? '').padRight(2, '0'));
  return cents == 0 || cents > Due.maxCents ? null : cents;
}

String showCents(int cents) =>
    '${cents ~/ 100},${'${cents % 100}'.padLeft(2, '0')} €';

enum PaidState {
  open('Offen'),
  paid('Bezahlt'),
  free('Befreit');

  const PaidState(this.label);

  final String label;
}

class Paid {
  const Paid(this.due, this.who, this.state, this.day);

  final String due;
  final String who;
  final PaidState state;
  final DateTime? day;

  static Paid? of(PluginCard card) {
    final (due, who, state) = (
      card.data.text('due', keyLength),
      card.data.text('who', 300),
      card.data.pick('state', PaidState.values),
    );
    return due.isEmpty || who.isEmpty || state == null
        ? null
        : Paid(due, who, state, dayFromCode(card.data.text('day', 8)));
  }
}

/// Anwesenheit und Beiträge eines Vereins. Sie stehen auf einer eigenen Tafel,
/// auf der nur die Aufsicht ist, sonst läse sie jedes Mitglied mit. Welche Tafel
/// das ist, legt die Aufsicht auf der des Vereins fest: Eine untergeschobene
/// zählt nicht.
class DeskStore extends CircleStore {
  DeskStore(super.host) {
    club.addListener(notifyListeners);
  }

  static final slot = StoreSlot(DeskStore.new);
  static DeskStore of(PluginHost host) => slot.of(host);

  static const boardKind = 'desk';

  /// Älteres löscht Simul.
  static const keptDays = 400;

  late final club = ClubStore.of(host);

  @override
  bool takes(PluginBoard board) => board.kind == boardKind;

  @override
  String get shelf => 'desk.';

  @override
  Set<String> get sharedKinds => const {presentKind, dueKind, paidKind};

  @override
  bool trusts(String boardId, String userId, String kind) =>
      membersOf(boardId).any((m) => m.user.id == userId && m.moderates);

  @override
  PluginBoard? get circle => board(club.deskId);

  // Einen Kalender gibt es hier nicht.
  @override
  List<Shared<Occasion>> get occasions => const [];

  @override
  void dispose() {
    club.removeListener(notifyListeners);
    super.dispose();
  }

  @override
  void changed() {
    super.changed();
    _join();
  }

  /// Wer die Aufsicht hat, nimmt die Einladung auf die festgelegte Tafel an.
  void _join() {
    if (!club.leads) return;
    final id = club.deskId;
    final board = invitations.where((b) => b.id == id).firstOrNull;
    if (board == null || !_joining.add(board.id)) return;
    unawaited(
      host
          .joinBoard(board)
          .catchError((Object _) {})
          .whenComplete(() => _joining.remove(board.id)),
    );
  }

  final _joining = <String>{};

  /// Legt die Tafel an und holt die übrige Aufsicht dazu.
  Future<void> open() async {
    final id = await host.createBoard(
      'Aufsicht',
      data: const {'v': 1},
      access: BoardAccess.closed,
      kind: boardKind,
    );
    await club.setDesk(id);
    for (final member in club.members) {
      if (!member.isOwn && member.moderates && !member.invited) {
        await _admit(id, member.user.id);
      }
    }
  }

  Future<void> _admit(String boardId, String userId) async {
    await host.inviteToBoard(boardId, userId, pardon: true);
    await host.setModerator(boardId, userId, true);
  }

  /// Holt jemanden mit neuer Aufsicht dazu.
  Future<void> admit(String userId) async {
    if (circle case final board? when !_isIn(userId)) {
      await _admit(board.id, userId);
    }
  }

  /// Entfernt, wer die Aufsicht verliert. Was die Person hier eingetragen hat,
  /// bleibt.
  Future<void> dismiss(String userId) async {
    if (circle != null && _isIn(userId)) await exclude(userId);
  }

  bool _isIn(String userId) => members.any((m) => m.user.id == userId);

  /// Wer hier mitliest, ohne die Aufsicht im Verein zu haben, etwa weil jemand
  /// den Verein selbst verlassen hat.
  List<PluginMember> get strangers => [
    for (final member in members)
      if (!member.isOwn &&
          !club.members.any((m) => m.user.id == member.user.id && m.moderates))
        member,
  ];

  /// Wer die Aufsicht hat und hier noch fehlt.
  List<PluginMember> get absent => [
    for (final member in club.members)
      if (!member.isOwn &&
          member.moderates &&
          !member.invited &&
          !_isIn(member.user.id))
        member,
  ];

  // Anwesenheit.

  @override
  bool isStale(PluginCard card) => switch (card.kind) {
    presentKind => switch (Attendance.of(card)) {
      final one? => daysBetween(one.day, now) > keptDays,
      null => false,
    },
    // Mit dem Beitrag verschwindet auch, wer ihn bezahlt hat.
    paidKind =>
      !isLoading &&
          (winners(
                dueKind,
                card.roomId,
              )[card.data.text('due', keyLength)]?.data.flag('gone') ??
              false),
    _ => false,
  };

  List<Attendance> get attendances {
    final all = <String, Attendance>{};
    for (final Shared<Attendance>(value: one) in shared(
      presentKind,
      Attendance.of,
    )) {
      if (daysBetween(one.day, now) > keptDays) continue;
      final id = Answer.keyOf(one.to, one.day);
      all[id] = switch (all[id]) {
        final known? => known + one,
        null => one,
      };
    }
    return all.values.toList()..sort((a, b) => b.day.compareTo(a.day));
  }

  Attendance? attendance(String key, DateTime day) => attendances
      .where((a) => a.to == key && dayOf(a.day) == dayOf(day))
      .firstOrNull;

  Future<void> saveAttendance(Attendance one) async {
    final id = Answer.keyOf(one.to, one.day);
    final parts = one.split();
    String key(int i) => i == 0 ? id : '$id-$i';
    for (final (i, part) in parts.indexed) {
      await put(
        presentKind,
        part.toData(),
        text: 'Anwesenheit: ${one.title}, ${showDay(one.day)}',
        key: key(i),
      );
    }
    // Sind es weniger als vorher, dürfen die übrigen nicht mitzählen.
    final old = shared(presentKind, Attendance.of).toList();
    for (var i = parts.length; ; i++) {
      final rest = old.where((o) => o.key == key(i)).firstOrNull;
      if (rest == null) return;
      await drop(rest);
    }
  }

  /// Je Person: wie oft da, wie oft erwartet. [team] beschränkt auf Termine
  /// dieser Gruppe.
  Map<String, (int, int)> presence({required int days, String? team}) {
    final all = <String, (int, int)>{};
    for (final one in attendances) {
      if (daysBetween(one.day, now) > days) continue;
      if (team != null && !one.groups.contains(team)) continue;
      for (final id in {...one.all, ...one.here}) {
        final (here, total) = all[id] ?? (0, 0);
        all[id] = (here + (one.here.contains(id) ? 1 : 0), total + 1);
      }
    }
    return all;
  }

  // Beiträge.

  List<Shared<Due>> get dues => shared(dueKind, Due.of);

  Shared<Due>? due(String key) => dues.where((d) => d.key == key).firstOrNull;

  Future<String> saveDue(Due due, {String? key}) => put(
    dueKind,
    due.toData(),
    text: 'Beitrag: ${due.title}, ${showCents(due.cents)}',
    key: key,
  );

  /// Wer einen Beitrag zahlt.
  List<Askee> payers(Due due) =>
      club.expected(Occasion(title: due.title, day: now, groups: due.groups));

  /// Wie weit jemand mit einem Beitrag ist.
  PaidState stateOf(String due, String who) =>
      paid(due, who)?.state ?? PaidState.open;

  Paid? paid(String due, String who) => shared(
    paidKind,
    Paid.of,
  ).where((p) => p.value.due == due && p.value.who == who).firstOrNull?.value;

  /// Je Person und Beitrag eine Karte, damit zwei gleichzeitig eintragen können.
  Future<void> setPaid(Shared<Due> due, String who, PaidState state) => put(
    paidKind,
    {'due': due.key, 'who': who, 'state': state.name, 'day': dayCode(now)},
    text: '${due.value.title}: ${state.label}',
    key: shared(paidKind, Paid.of)
        .where((p) => p.value.due == due.key && p.value.who == who)
        .firstOrNull
        ?.key,
  );

  /// Alles über eine Person und ihre Kinder, um Auskunft zu geben.
  String record(PluginUser user) {
    bool isTheirs(String id) => id.split(' ').first == user.id;
    String name(String id) => nameOf(id);
    final lines = <String>[
      'Anwesenheit und Beiträge von ${shortName(user)} (${user.id})',
      'Verein: ${club.circle?.name ?? ''}, Stand ${showDay(now)}',
      '',
      for (final one in attendances)
        for (final id in {...one.all, ...one.here})
          if (isTheirs(id))
            '${showDay(one.day)}, ${one.title}, ${name(id)}: '
                '${one.here.contains(id) ? 'da' : 'nicht da'}',
      for (final due in dues)
        for (final paid in shared(paidKind, Paid.of))
          if (paid.value.due == due.key && isTheirs(paid.value.who))
            '${due.value.title}, ${showCents(due.value.cents)}, '
                '${name(paid.value.who)}: ${paid.value.state.label}',
    ];
    if (lines.length == 3) lines.add('Es ist nichts eingetragen.');
    return lines.join('\n');
  }

  /// Der Name zu einer [CircleStore.askeeId]. Wer nicht mehr dabei ist, steht
  /// mit seiner Matrix-ID da.
  String nameOf(String askeeId) {
    final parts = askeeId.split(' ');
    final user =
        club.member(parts.first)?.user ?? PluginUser(id: parts.first, name: '');
    return club.askeeName(user, parts.length > 1 ? parts[1] : '');
  }
}
