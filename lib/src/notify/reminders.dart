import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/session_controller.dart';
import '../core/messenger_core.dart';
import '../plugin/api.dart';
import '../plugin/area_accounts.dart';
import '../plugin/areas.dart';
import '../plugin/host.dart' show readMap;
import '../settings/settings.dart';
import 'notifier.dart';

/// Eine Erinnerung, wie sie das System zeigen soll.
class PlannedNote {
  const PlannedNote({
    required this.id,
    required this.area,
    required this.at,
    required this.title,
    required this.body,
  });

  final int id;
  final String area;
  final DateTime at;
  final String title;
  final String body;
}

typedef _Reminder = ({DateTime at, String text});

/// So viele Erinnerungen kann ein Bereich höchstens planen.
const _maxPerArea = 200;

/// iOS behält höchstens 64. Der Rest rückt nach, sobald Simul läuft.
const _maxPlanned = 60;

/// Was länger her ist, wird nicht nachgeholt.
const _late = Duration(days: 1);
const _maxText = 200;
const _key = 'simul.reminders';

/// Erinnerungen der Bereiche zu fester Uhrzeit.
///
/// Der Bestand liegt verschlüsselt in der Ablage des Bereichs. Auf Telefonen
/// und dem Mac übernimmt das System die Zustellung, auch wenn Simul zu ist. Unter
/// Linux und Windows wartet Simul selbst und holt Verpasstes nach.
class Reminders {
  Reminders(this._ref) {
    _ref.onDispose(() => _timer?.cancel());
  }

  final Ref _ref;
  Timer? _timer;

  /// Eines nach dem anderen, sonst überschreibt sich der Bestand.
  Future<void> _last = Future.value();

  MessengerCore get _core => _ref.read(coreProvider);

  Future<T> _inTurn<T>(Future<T> Function() action) {
    final done = _last.then((_) => action());
    _last = done.then<void>((_) {}, onError: (_) {});
    return done;
  }

  /// Plant eine Erinnerung oder ersetzt die mit derselben Kennung.
  Future<void> set(String area, String id, DateTime at, String text) =>
      _inTurn(() async {
        if (!at.isAfter(DateTime.now())) return _remove(area, id);
        final all = await _read(area);
        final short = text.trim();
        all[id] = (
          at: at.toUtc(),
          text: short.length > _maxText ? short.substring(0, _maxText) : short,
        );
        if (all.length > _maxPerArea) {
          throw const PluginException('Mehr Erinnerungen gehen hier nicht.');
        }
        await _write(area, all);
        await _plan();
      });

  Future<void> cancel(String area, String id) =>
      _inTurn(() => _remove(area, id));

  Future<void> _remove(String area, String id) async {
    final all = await _read(area);
    if (all.remove(id) == null) return;
    await _write(area, all);
    await _plan();
  }

  /// Gleicht das System mit dem Bestand und den Einstellungen ab.
  Future<void> sync() => _inTurn(_plan);

  Future<Map<String, _Reminder>> _read(String area) async {
    final all = <String, _Reminder>{};
    for (final entry in readMap(await _core.areaValue(area, _key)).entries) {
      if (entry.value case [final int at, final String text]) {
        all[entry.key] = (
          at: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
          text: text,
        );
      }
    }
    return all;
  }

  Future<void> _write(String area, Map<String, _Reminder> all) =>
      _core.setAreaValue(
        area,
        _key,
        all.isEmpty
            ? null
            : jsonEncode({
                for (final MapEntry(:key, :value) in all.entries)
                  key: [value.at.millisecondsSinceEpoch, value.text],
              }),
      );

  Future<void> _plan() async {
    _timer?.cancel();
    final notifier = _ref.read(systemNotifierProvider);
    final session = _ref.read(sessionProvider);
    if (session.isLoading) return;
    if (session.value == null) return notifier.plan(const []);

    // Vorher gälten alle Bereiche als aus, und das Geplante ginge verloren.
    await _ref.read(settingsProvider.notifier).loaded;
    final settings = _ref.read(settingsProvider);
    final now = DateTime.now().toUtc();
    final notes = <PlannedNote>[];
    // Bereiche, deren Bestand gerade nicht zu lesen ist.
    final unknown = <String>{};
    DateTime? next;
    for (final plugin in _ref.read(enabledPluginsProvider)) {
      final area = plugin.id;
      final Map<String, _Reminder> all;
      try {
        if (_ref.read(areaSessionProvider(area)).value == null) {
          throw const FormatException();
        }
        all = await _read(area);
      } catch (_) {
        unknown.add(area);
        continue;
      }
      final due = [
        for (final MapEntry(:key, :value) in all.entries)
          if (!value.at.isAfter(now)) (key, value),
      ];
      if (due.isNotEmpty) {
        // Erst streichen, dann zeigen: lieber einmal zu wenig als immer wieder.
        for (final (id, _) in due) {
          all.remove(id);
        }
        await _write(area, all);
        for (final (_, reminder) in due) {
          if (notifier.plans || now.difference(reminder.at) > _late) continue;
          await _ref
              .read(areaNotesProvider)
              .show(
                area,
                payload: '$areaPayload$area',
                title: plugin.name,
                text: reminder.text,
              );
        }
      }
      final notify = areaNotify(settings, plugin);
      // Bei der Planung ist offen, ob Simul dann gesperrt ist.
      final discreet =
          notify == AreaNotify.discreet || settings.lockAfter != null;
      for (final MapEntry(:key, :value) in all.entries) {
        if (next == null || value.at.isBefore(next)) next = value.at;
        if (!settings.notifications || notify == AreaNotify.off) continue;
        notes.add(
          PlannedNote(
            id: _number(area, key),
            area: area,
            at: value.at,
            title: discreet ? 'Simul' : plugin.name,
            body: discreet ? 'Erinnerung' : value.text,
          ),
        );
      }
    }
    if (notifier.plans) {
      notes.sort((a, b) => a.at.compareTo(b.at));
      if (notes.isNotEmpty) {
        await notifier.init(_ref.read(openNotificationProvider));
      }
      await notifier.plan(notes.take(_maxPlanned).toList(), keep: unknown);
    } else if (next != null) {
      // Im Ruhezustand des Rechners steht die Uhr eines Timers still.
      final wait = next.difference(now);
      const minute = Duration(minutes: 1);
      _timer = Timer(wait < minute ? wait : minute, () => unawaited(sync()));
    }
  }

  static int _number(String area, String id) => sha256
      .convert(utf8.encode('$area\n$id'))
      .bytes
      .take(4)
      .fold(0, (sum, byte) => (sum << 8 | byte) & 0x7fffffff);
}

final remindersProvider = Provider<Reminders>(Reminders.new);

/// Hält die Planung aktuell, wenn sich Anmeldung, Bereiche oder Einstellungen
/// ändern.
final reminderBridgeProvider = Provider<void>((ref) {
  ref.watch(sessionProvider.select((s) => (s.isLoading, s.value?.userId)));
  ref.watch(settingsProvider.select((s) => (s.notifications, s.lockAfter)));
  for (final plugin in ref.watch(enabledPluginsProvider)) {
    ref.watch(areaSessionProvider(plugin.id).select((s) => s.value?.userId));
    ref.watch(settingsProvider.select((s) => areaNotify(s, plugin)));
  }
  unawaited(ref.watch(remindersProvider).sync().catchError((Object _) {}));
});
