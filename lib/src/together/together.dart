import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../chat/chat_providers.dart';
import '../core/messenger_core.dart';
import '../meeting/meetings.dart';
import '../plugin/host.dart' show localName;
import 'program.dart';
import 'programs/connect_four.dart';
import 'programs/quiz.dart';
import 'programs/shopping_list.dart';
import 'programs/word_race.dart';

/// Die Programme, die Simul mitbringt.
const chatPrograms = <ChatProgram>[
  ShoppingList(),
  ConnectFour(),
  WordRaceProgram(),
  Quiz(),
];

ChatProgram? programFor(String kind) =>
    chatPrograms.where((p) => p.id == kind).firstOrNull;

/// Eine Karte im Chat.
typedef CardRef = ({String roomId, String eventId});

/// Die Züge einer Karte. Sie bleiben noch eine Weile, damit Blättern im Verlauf
/// nicht jedes Mal den Server fragt.
final movesProvider = StreamProvider.autoDispose.family<MovesInfo, CardRef>((
  ref,
  card,
) {
  ref.watch(sessionProvider);
  _linger(ref);
  return ref.watch(coreProvider).watchMoves(card.roomId, card.eventId);
});

void _linger(Ref ref) {
  final link = ref.keepAlive();
  Timer? timer;
  ref.onCancel(() => timer = Timer(const Duration(minutes: 2), link.close));
  ref.onResume(() => timer?.cancel());
  ref.onDispose(() => timer?.cancel());
}

/// Eine Karte, wie sie jetzt aussehen darf. Versiegelte lädt es zu ihrer Zeit
/// noch einmal.
final cardProvider = FutureProvider.autoDispose.family<TogetherInfo, CardRef>((
  ref,
  key,
) async {
  final now = ref.watch(clockProvider);
  final card = await ref.watch(coreProvider).together(key.roomId, key.eventId);
  if (!ref.mounted) return card;
  if (card.opensMs case final opens? when card.data == null) {
    final left = opens.toInt() - now().millisecondsSinceEpoch;
    // Lange Wartezeiten in Etappen: Der Rechner kann dazwischen schlafen.
    final timer = Timer(
      Duration(milliseconds: left.clamp(500, 60 * 60 * 1000)),
      ref.invalidateSelf,
    );
    ref.onDispose(timer.cancel);
  }
  return card;
});

/// Wie weit die Uhr des Servers der eigenen voraus ist. Geschätzt an eigenen
/// Zügen: Der kleinste Abstand enthält am wenigsten Laufzeit.
class ServerClock {
  ServerClock(this._now);

  final DateTime Function() _now;
  final _sent = <String, DateTime>{};
  Duration? _ahead;

  /// Ein Zug, der länger brauchte, sagt nichts über die Uhr.
  static const _quick = Duration(seconds: 4);

  DateTime now() => _now().add(_ahead ?? Duration.zero);

  void onSent(String moveId, DateTime at) => _sent[moveId] = at;

  void onMoves(MovesInfo moves) {
    if (_sent.isEmpty) return;
    for (final move in moves.moves) {
      if (!move.sent) continue;
      final sent = _sent.remove(move.id);
      if (sent == null || _now().difference(sent) > _quick) continue;
      final ahead = Duration(
        milliseconds: move.atMs.toInt() - sent.millisecondsSinceEpoch,
      );
      if (_ahead case final known? when known <= ahead) continue;
      _ahead = ahead;
    }
  }
}

final serverClockProvider = Provider(
  (ref) => ServerClock(ref.watch(clockProvider)),
);

/// Flüchtige Merkzettel der Karten.
final _notesProvider = Provider.family<Json, CardRef>((ref, _) {
  ref.watch(sessionProvider);
  return {};
});

Json? _object(String? data) {
  if (data == null) return null;
  try {
    return switch (jsonDecode(data)) {
      final Map<String, dynamic> map => map,
      _ => null,
    };
  } on FormatException {
    return null;
  }
}

/// Führt etwas am Kern aus und zeigt einen Fehler an.
Future<bool> tryCore(
  BuildContext context,
  Future<void> Function() action,
) async {
  try {
    await action();
    return true;
  } on CoreException catch (error) {
    if (context.mounted) showNote(context, error.message);
    return false;
  }
}

/// Sendet einen Zug und merkt sich, wann, für [serverClockProvider].
Future<void> sendMove(
  WidgetRef ref,
  CardRef card,
  Json data, {
  Iterable<String> notify = const [],
  String note = '',
}) async {
  final clock = ref.read(serverClockProvider);
  final sent = ref.read(clockProvider)();
  final id = await ref
      .read(coreProvider)
      .sendMove(
        card.roomId,
        card.eventId,
        jsonEncode(data),
        notify: notify.toList(),
        note: note,
      );
  clock.onSent(id, sent);
}

/// Die Züge so, wie Programme sie sehen. Unlesbares fehlt.
List<ProgramMove> programMoves(MovesInfo? moves) => [
  for (final move in moves?.moves ?? const <MoveInfo>[])
    if (_object(move.data) case final data?)
      ProgramMove(
        id: move.id,
        by: move.sender,
        at: DateTime.fromMillisecondsSinceEpoch(move.atMs.toInt()),
        data: data,
        sent: move.sent,
      ),
];

/// Stellt die Karte eines Programms in den Chat.
Future<void> postCard(
  ProviderContainer ref,
  String roomId,
  ChatProgram program,
  NewCard card,
) => ref
    .read(coreProvider)
    .startTogether(
      roomId,
      TogetherInfo(
        kind: program.id,
        title: card.title,
        data: jsonEncode(card.data),
      ),
      card.text ??
          '${program.name}: ${card.title}\n'
              '(Zum Mitmachen braucht es Simul.)',
    );

class _Table extends ProgramTable {
  _Table(
    this._ref, {
    required this.card,
    required this.program,
    required this.starter,
    required this.title,
    required this.data,
    required MovesInfo? info,
    required this.people,
    required this.names,
  }) : moves = programMoves(info),
       complete = info?.complete ?? false;

  final WidgetRef _ref;
  final CardRef card;
  final ChatProgram program;
  final Map<String, String> names;

  @override
  final String starter;
  @override
  final String title;
  @override
  final Json data;
  @override
  final List<ProgramMove> moves;
  @override
  final bool complete;
  @override
  final List<String> people;

  @override
  String get me => _ref.read(sessionProvider).value?.userId ?? '';

  @override
  Json get notes => _ref.read(_notesProvider(card));

  @override
  String nameOf(String userId) => names[userId] ?? localName(userId);

  @override
  DateTime now() => _ref.read(serverClockProvider).now();

  @override
  Future<bool> play(
    BuildContext context,
    Json data, {
    Iterable<String> notify = const [],
    String note = '',
  }) => tryCore(
    context,
    () => sendMove(
      _ref,
      card,
      data,
      notify: notify.where((user) => user != me),
      note: note,
    ),
  );

  @override
  Future<bool> startAnother(BuildContext context, NewCard next) => tryCore(
    context,
    () => postCard(_ref.container, card.roomId, program, next),
  );

  @override
  void open(BuildContext context) => openPage<void>(
    context,
    _ProgramPage(
      card: card,
      program: program,
      starter: starter,
      title: title,
      data: data,
    ),
  );
}

/// Baut die Ansicht eines Programms und hält sie auf dem neuesten Stand.
class _ProgramView extends ConsumerWidget {
  const _ProgramView({
    super.key,
    required this.card,
    required this.program,
    required this.starter,
    required this.title,
    required this.data,
    required this.builder,
  });

  final CardRef card;
  final ChatProgram program;
  final String starter;
  final String title;
  final Json data;
  final Widget Function(BuildContext context, ProgramTable table) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final moves = ref.watch(movesProvider(card)).value;
    if (moves != null) ref.watch(serverClockProvider).onMoves(moves);
    final members =
        ref.watch(membersProvider(card.roomId)).value ?? const <MemberInfo>[];
    return builder(
      context,
      _Table(
        ref,
        card: card,
        program: program,
        starter: starter,
        title: title,
        data: data,
        info: moves,
        people: [for (final m in members) m.userId],
        names: {for (final m in members) m.userId: m.name},
      ),
    );
  }
}

class _ProgramPage extends StatelessWidget {
  const _ProgramPage({
    required this.card,
    required this.program,
    required this.starter,
    required this.title,
    required this.data,
  });

  final CardRef card;
  final ChatProgram program;
  final String starter;
  final String title;
  final Json data;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: context.skin.background,
    appBar: AppBar(title: EmojiText(title)),
    body: SafeArea(
      top: false,
      child: _ProgramView(
        card: card,
        program: program,
        starter: starter,
        title: title,
        data: data,
        builder: (context, table) =>
            program.buildPage(context, table) ?? const SizedBox.shrink(),
      ),
    ),
  );
}

/// Die Karte eines Programms im Verlauf.
class ProgramPart extends StatelessWidget {
  const ProgramPart({
    super.key,
    required this.roomId,
    required this.message,
    required this.program,
  });

  final String roomId;
  final MessageInfo message;
  final ChatProgram program;

  @override
  Widget build(BuildContext context) {
    final info = message.together!;
    final data = _object(info.data);
    final eventId = message.eventId;
    return ChatPanel(
      icon: program.icon,
      title: info.title,
      children: [
        if (eventId == null)
          Text('Wird gesendet', style: TextStyle(color: context.skin.textMuted))
        else if (data != null)
          _ProgramView(
            key: ValueKey(eventId),
            card: (roomId: roomId, eventId: eventId),
            program: program,
            starter: message.sender,
            title: info.title,
            data: data,
            builder: program.buildCard,
          ),
      ],
    );
  }
}
