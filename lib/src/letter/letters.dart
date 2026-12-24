import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/session_controller.dart';
import '../chat/chat_providers.dart';
import '../core/messenger_core.dart';
import '../meeting/meeting_time.dart';
import '../meeting/meetings.dart';
import '../notify/notifier.dart';
import '../settings/settings.dart';
import '../together/together.dart';

/// Ein Brief kommt von einer Person und braucht seine Zeit.
const letterKind = 'brief';

/// In eine Zeitkapsel legen alle im Chat etwas hinein, bis sie aufgeht.
const capsuleKind = 'zeitkapsel';

bool isLetter(String kind) => kind == letterKind || kind == capsuleKind;

const maxLetterText = 8000;
const maxLetterPictures = 6;

/// Was jemand geschrieben hat.
class LetterText {
  const LetterText(this.text, [this.pictures = const []]);

  final String text;
  final List<CardImageInfo> pictures;

  bool get isEmpty => text.isEmpty && pictures.isEmpty;

  String toJson() => jsonEncode({
    'text': text,
    'pictures': [
      for (final p in pictures)
        {'source': p.source, 'width': ?p.width, 'height': ?p.height},
    ],
  });

  /// Der Inhalt kommt von einem fremden Gerät. Unlesbares fehlt.
  static LetterText parse(String? data) {
    final Object? json;
    try {
      json = data == null ? null : jsonDecode(data);
    } on FormatException {
      return const LetterText('');
    }
    if (json is! Map<String, Object?>) return const LetterText('');
    int? side(Object? value) => value is int && value > 0 ? value : null;
    return LetterText(
      switch (json['text']) {
        final String text => text.trim(),
        _ => '',
      },
      [
        if (json['pictures'] case final List<Object?> all)
          for (final p in all.take(maxLetterPictures))
            if (p case {'source': final String source})
              CardImageInfo(
                source: source,
                width: side(p['width']),
                height: side(p['height']),
              ),
      ],
    );
  }
}

DateTime timeFrom(BigInt ms) => DateTime.fromMillisecondsSinceEpoch(ms.toInt());

/// „in 9 Tagen“, auf den Kalendertag genau.
String daysUntil(DateTime time, DateTime now) {
  final days = DateTime.utc(
    time.year,
    time.month,
    time.day,
  ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  return switch (days) {
    <= 0 => 'heute',
    1 => 'morgen',
    < 60 => 'in $days Tagen',
    < 730 => 'in ${(days / 30.4).round()} Monaten',
    _ => 'in ${(days / 365.25).round()} Jahren',
  };
}

/// „Freitag, 1. Januar 2027, 8:00 Uhr“.
String longTime(DateTime time, DateTime now) =>
    '${longDay(time, now)}, ${timeOf(time)} Uhr';

/// Die Beiträge einer Zeitkapsel. Beim Öffnen beginnt der Strom neu, denn vorher
/// gibt der Kern keine Inhalte heraus.
final capsuleProvider = StreamProvider.autoDispose.family<MovesInfo, CardRef>((
  ref,
  card,
) {
  ref.watch(cardProvider(card).select((c) => c.value?.data != null));
  return ref.watch(coreProvider).watchMoves(card.roomId, card.eventId);
});

/// Alle Briefe und Zeitkapseln, die dieses Gerät kennt. Neu gelesen wird, wenn
/// ein Chat zuletzt eine Karte bekam und wenn das Nächste aufgeht.
final lettersProvider = FutureProvider.autoDispose<List<LetterInfo>>((
  ref,
) async {
  if (ref.watch(sessionProvider).value == null) return const [];
  ref.watch(
    roomsProvider.select(
      (rooms) => [
        for (final room in rooms.value ?? const <RoomInfo>[])
          if (room.preview?.kind == MessageKind.together)
            '${room.id} ${room.lastActivityMs}',
      ].join(' '),
    ),
  );
  final now = ref.watch(clockProvider);
  final letters = await ref.watch(coreProvider).letters();
  if (!ref.mounted) return letters;
  final sealed = letters.where((l) => l.card.data == null).firstOrNull;
  if (sealed != null) {
    final left = sealed.card.opensMs!.toInt() - now().millisecondsSinceEpoch;
    final timer = Timer(
      Duration(milliseconds: left.clamp(500, 60 * 60 * 1000)),
      ref.invalidateSelf,
    );
    ref.onDispose(timer.cancel);
  }
  return letters;
});

String letterTitle(LetterInfo letter, String senderName) =>
    letter.card.kind == capsuleKind
    ? letter.card.title
    : letter.isOwn
    ? 'Dein Brief'
    : 'Brief von $senderName';

/// Sagt Bescheid, wenn ein Brief ankommt oder eine Zeitkapsel aufgeht, auch
/// nachträglich für die Zeit, in der Simul nicht lief.
final letterNoticeProvider = Provider<void>((ref) {
  final session = ref.watch(sessionProvider).value;
  final enabled = ref.watch(settingsProvider.select((s) => s.notifications));
  if (session == null || !enabled) return;

  void check(List<LetterInfo> letters) {
    final settings = ref.read(settingsProvider);
    final now = ref.read(clockProvider)().millisecondsSinceEpoch;
    final seen = settings.lettersUntil ?? now;
    final arrived = [
      for (final letter in letters)
        if (letter.card.data != null && letter.card.opensMs!.toInt() > seen)
          letter,
    ];
    if (arrived.isEmpty && settings.lettersUntil != null) return;
    unawaited(
      ref
          .read(settingsProvider.notifier)
          .change(settings.copyWith(lettersUntil: () => now)),
    );
    final rooms = {
      for (final room in ref.read(roomsProvider).value ?? const <RoomInfo>[])
        room.id: room,
    };
    for (final letter in arrived) {
      final room = rooms[letter.roomId];
      if (room == null || room.notify == Notify.nothing) continue;
      final capsule = letter.card.kind == capsuleKind;
      ref
          .read(systemNotifierProvider)
          .show(
            roomId: letter.roomId,
            title: room.name,
            body: capsule
                ? 'Die Zeitkapsel „${letter.card.title}“ ist offen'
                : letter.isOwn
                ? 'Dein Brief ist angekommen'
                : 'Ein Brief ist angekommen',
          );
    }
  }

  ref.listen(lettersProvider, (_, next) {
    if (next.value case final letters?) check(letters);
  });
});
