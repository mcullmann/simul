import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/session_controller.dart';
import '../core/messenger_core.dart';
import '../settings/settings.dart';
import 'clipboard.dart';
import 'system_clipboard.dart';

/// So oft wird nachgesehen, ob etwas kopiert wurde.
const _interval = Duration(seconds: 1);

/// Manche Programme füllen die Zwischenablage in mehreren Schritten und setzen
/// die Kennzeichnung als vertraulich zuletzt. Vorher wird nichts gelesen.
const _settle = Duration(milliseconds: 300);

/// Gleichen auch Apple oder Microsoft die Zwischenablage ab, kommt der eigene
/// Text auf Umwegen wieder. So lange gilt derselbe Text nicht als neu.
const _echo = Duration(seconds: 10);

/// Meldung des dauerhaften Abgleichs, die der Nutzer noch nicht gesehen hat.
class ClipboardNews extends Notifier<String?> {
  @override
  String? build() => null;

  void tell(String text) => state = text;

  /// Liefert die Meldung nur einmal.
  String? take() {
    final text = state;
    state = null;
    return text;
  }
}

final clipboardNewsProvider = NotifierProvider<ClipboardNews, String?>(
  ClipboardNews.new,
);

/// Übernimmt Text von anderen eigenen Geräten und schickt auf Wunsch von selbst
/// jeden hier kopierten.
final clipboardSyncProvider = Provider<ClipboardSync>((ref) {
  final sync = ClipboardSync(ref);
  ref.onDispose(sync.stop);
  ref.listen(clipboardItemsProvider, (_, next) {
    if (next.isLoading || !next.hasValue) return;
    sync.receive(next.requireValue.$2.text);
  });
  ref.listen(
    sessionProvider.select((s) => s.value != null),
    (_, signedIn) => sync.update(),
  );
  ref.listen(
    settingsProvider.select((s) => s.shareClipboard && s.autoClipboard),
    (_, _) => sync.update(),
    fireImmediately: true,
  );
  return sync;
});

/// Schaltet das Senden von selbst ein. Was jetzt schon in der Zwischenablage
/// liegt, bleibt auf diesem Gerät.
Future<void> enableAutoClipboard(WidgetRef ref) async {
  final controller = ref.read(settingsProvider.notifier);
  final current = await ref.read(systemClipboardProvider).change();
  await controller.change(
    controller.current.copyWith(
      autoClipboard: true,
      clipboardSeen: current ?? -1,
    ),
  );
}

/// Der Sicherheitsschlüssel öffnet den ganzen Verlauf. Er geht nie von selbst
/// auf die Reise. Er beginnt nach Matrix-Vorgabe mit „Es“ und besteht aus
/// 48 Zeichen in Base58, meist in Vierergruppen.
bool isRecoveryKey(String text) =>
    RegExp(r'^Es[1-9A-HJ-NP-Za-km-z]{46}$')
        .hasMatch(text.replaceAll(RegExp(r'\s'), ''));

/// Der laufende Abgleich, siehe [clipboardSyncProvider].
class ClipboardSync {
  ClipboardSync(this.ref);

  final Ref ref;
  Timer? _timer;
  AppLifecycleListener? _lifecycle;
  bool _active = false;
  bool _checkWaiting = false;

  /// Kennung des Inhalts, der schon behandelt ist.
  int? _seen;

  /// Zuletzt von einem anderen Gerät übernommen. Käme derselbe Text als neu
  /// kopiert zurück, schickten sich zwei Geräte endlos im Kreis.
  String? _received;
  String? _lastTrouble;

  /// Zuletzt von hier gesendet und wann.
  (String, DateTime)? _sent;

  /// Alles nacheinander: Lesen, Senden und Übernehmen dürfen sich nicht
  /// überholen.
  Future<void> _work = Future.value();

  SystemClipboard get _clipboard => ref.read(systemClipboardProvider);

  void _then(Future<void> Function() step) {
    _work = _work.then((_) async {
      try {
        if (ref.mounted) await step();
      } catch (error, stack) {
        // Ein Fehler darf den Abgleich nicht für immer anhalten.
        FlutterError.reportError(
          FlutterErrorDetails(exception: error, stack: stack),
        );
      }
    });
  }

  void update() {
    final settings = ref.read(settingsProvider);
    final on =
        settings.shareClipboard &&
        settings.autoClipboard &&
        ref.read(sessionProvider).value != null;
    if (on == _active) return;
    stop();
    if (!on) return;
    _active = true;
    _then(() async {
      // Am Handy ist gerade das neu, was vor dem Öffnen von Simul kopiert
      // wurde. Am Rechner zählt nur, was ab jetzt kommt.
      final last = _clipboard.onPhone
          ? ref.read(settingsProvider).clipboardSeen
          : null;
      _seen = last ?? await _clipboard.change();
    });
    if (_clipboard.onPhone) {
      _lifecycle = AppLifecycleListener(
        onResume: _startLooking,
        onPause: _stopLooking,
      );
      final state = WidgetsBinding.instance.lifecycleState;
      if (state == AppLifecycleState.paused ||
          state == AppLifecycleState.detached) {
        return;
      }
    }
    _startLooking();
  }

  void stop() {
    _active = false;
    _stopLooking();
    _lifecycle?.dispose();
    _lifecycle = null;
  }

  void _startLooking() {
    _timer?.cancel();
    _timer = Timer.periodic(_interval, (_) => _look());
    _look();
  }

  void _stopLooking() {
    _timer?.cancel();
    _timer = null;
  }

  void _look() {
    // Solange das System den Nutzer fragt, soll sich nichts aufstauen.
    if (_checkWaiting) return;
    _checkWaiting = true;
    _then(() async {
      try {
        await _check();
      } finally {
        _checkWaiting = false;
      }
    });
  }

  /// Schickt weiter, was hier neu kopiert wurde.
  Future<void> _check() async {
    if (!_active) return;
    final change = await _clipboard.change();
    if (change == null || change == _seen) return;
    if (!_clipboard.onPhone) {
      await Future<void>.delayed(_settle);
      if (await _clipboard.change() != change) return;
    }
    final content = await _clipboard.read();
    // Belegt oder inzwischen anders: beim nächsten Mal.
    if (content == null || await _clipboard.change() != change) return;
    if (!ref.mounted) return;
    _markSeen(change);
    final text = content.text;
    if (!_active ||
        content.secret ||
        text == null ||
        text.isEmpty ||
        text == _received ||
        isRecoveryKey(text)) {
      return;
    }
    final now = DateTime.now();
    if (_sent case (final last, final at)
        when last == text && now.difference(at) < _echo) {
      return;
    }
    _sent = (text, now);
    unawaited(_send(text));
  }

  void _markSeen(int change) {
    _seen = change;
    if (!_clipboard.onPhone) return;
    // Das Handy beendet Simul oft. Ohne diese Notiz ginge beim nächsten Öffnen
    // Altes noch einmal hinaus und ersetzte Neueres auf den anderen Geräten.
    final controller = ref.read(settingsProvider.notifier);
    unawaited(
      controller.change(controller.current.copyWith(clipboardSeen: change)),
    );
  }

  Future<void> _send(String text) async {
    final news = ref.read(clipboardNewsProvider.notifier);
    final onPhone = _clipboard.onPhone;
    try {
      final reached = await ref.read(coreProvider).shareClipboard(text);
      _lastTrouble = null;
      // Am Handy will man wissen, wann man Simul wieder verlassen kann. Am
      // Rechner störte eine Meldung bei jedem Kopieren.
      if (!onPhone || !ref.mounted) return;
      news.tell(
        reached.isEmpty
            ? 'Zwischenablage gesendet, aber kein Gerät hat geantwortet'
            : 'Zwischenablage übertragen an ${reached.join(', ')}',
      );
    } on CoreException catch (e) {
      // Denselben Grund nicht bei jedem Kopieren wiederholen.
      if (!ref.mounted || (!onPhone && e.message == _lastTrouble)) return;
      _lastTrouble = e.message;
      news.tell('Zwischenablage nicht gesendet: ${e.message}');
    }
  }

  void receive(String text) {
    _then(() async {
      // Was hier eben kopiert wurde, geht noch hinaus, bevor es ersetzt wird.
      await _check();
      if (!ref.mounted) return;
      _received = text;
      await _put(() => _clipboard.write(text));
    });
  }

  /// Legt Text in die Zwischenablage, der dieses Gerät nicht von selbst
  /// verlassen darf, etwa Angaben zur Gesundheit. Liefert, ob es geklappt hat.
  /// Wenn nicht, darf er auch nicht auf gewöhnlichem Weg dorthin.
  Future<bool> copyPrivate(String text) {
    final done = Completer<bool>();
    _then(() async {
      var worked = false;
      try {
        worked = await _put(() => _clipboard.writeSecret(text));
      } finally {
        done.complete(worked);
      }
    });
    return done.future;
  }

  /// Schreibt und merkt sich, dass der Inhalt schon behandelt ist.
  Future<bool> _put(Future<bool> Function() write) async {
    for (var tries = 0; !await write(); tries++) {
      if (tries == 3) return false;
      await Future<void>.delayed(_settle);
    }
    final change = _active ? await _clipboard.change() : null;
    if (change != null && ref.mounted) _markSeen(change);
    return true;
  }
}
