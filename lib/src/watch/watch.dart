import '../together/program.dart' show Json, ProgramMove, intIn, textIn;

/// Gemeinsam schauen und hören.
const watchKind = 'gemeinsam-schauen';

const maxWatchItems = 50;

/// Ein Film oder ein Musikstück.
class WatchItem {
  const WatchItem({
    required this.name,
    required this.video,
    this.eventId,
    this.mime,
  });

  final String name;
  final bool video;

  /// Die Nachricht mit der Datei. `null`: Alle haben sie selbst.
  final String? eventId;
  final String? mime;

  Json toJson() => {
    'name': name,
    'video': video,
    'event': ?eventId,
    'mime': ?mime,
  };

  static WatchItem? fromJson(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final name = textIn(json['name'], 120);
    return name == null
        ? null
        : WatchItem(
            name: name,
            video: json['video'] == true,
            eventId: textIn(json['event'], 255),
            mime: textIn(json['mime'], 100),
          );
  }
}

/// Was gerade läuft. Alle errechnen dieselbe Stelle aus der Zeit des Servers.
class WatchState {
  WatchState._(this.items);

  factory WatchState.read(Json data, Iterable<ProgramMove> moves) {
    final state = WatchState._([
      if (data['items'] case final List<Object?> all)
        for (final item in all.take(maxWatchItems)) ?WatchItem.fromJson(item),
    ]);
    for (final move in moves) {
      state._apply(move);
    }
    return state;
  }

  final List<WatchItem> items;
  int item = 0;
  bool playing = false;

  /// Die Stelle zur Zeit [since].
  Duration at = Duration.zero;
  DateTime? since;

  /// Wer zuletzt etwas gedrückt hat.
  String? by;

  /// Wer da ist, und welches Stück bei wem bereitliegt.
  final here = <String, int?>{};

  int get ready => here.values.where((i) => i == item).length;

  Duration position(DateTime now) {
    final since = this.since;
    if (!playing || since == null) return at;
    final passed = now.difference(since);
    return passed.isNegative ? at : at + passed;
  }

  void _apply(ProgramMove move) {
    final data = move.data;
    switch (data['here']) {
      case true:
        here[move.by] = intIn(data['ready'], 0, items.length - 1);
      case false:
        here.remove(move.by);
    }
    final next = intIn(data['item'], 0, items.length - 1);
    if (next == null) return;
    // „Weiter“ gilt nur von dem Stück aus, das der Absender sah: Am Ende eines
    // Stücks melden sich alle Geräte zugleich.
    if (data['from'] != null && data['from'] != item) return;
    item = next;
    playing = data['play'] == true;
    at = Duration(milliseconds: intIn(data['at'], 0, 24 * 60 * 60 * 1000) ?? 0);
    since = move.at;
    by = move.by;
  }
}
