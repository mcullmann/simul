import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/session_controller.dart';
import 'area_accounts.dart';

/// Hält zuletzt gezeigte Bilder im Speicher, zusammen höchstens [limit] Bytes.
/// Wird es mehr, gehen die am längsten nicht gezeigten.
class PictureStore {
  PictureStore({this.limit = 48 * 1024 * 1024});

  final int limit;
  final Map<Object, (void Function(), int)> _kept = {};
  int _total = 0;

  int get total => _total;

  void keep(Object key, void Function() release, int size) {
    forget(key);
    _kept[key] = (release, size);
    _total += size;
    while (_total > limit) {
      final oldest = _kept.keys.first;
      final (old, _) = _kept[oldest]!;
      forget(oldest);
      old();
    }
  }

  /// Das Bild ist wieder zu sehen und gilt damit als zuletzt gezeigt.
  void touch(Object key) {
    if (_kept.remove(key) case final entry?) _kept[key] = entry;
  }

  void forget(Object key) {
    if (_kept.remove(key) case (_, final size)?) _total -= size;
  }
}

final pictureStoreProvider = Provider((_) => PictureStore());

/// Verkleinertes Bild einer Karte als (Bereich, Quelle). Was zu sehen ist,
/// bleibt immer geladen, der Rest in den Grenzen von [PictureStore].
final cardPictureProvider = FutureProvider.autoDispose
    .family<Uint8List, (String, String)>((ref, key) async {
      final (area, source) = key;
      ref.watch(areaSessionProvider(area));
      final store = ref.watch(pictureStoreProvider);
      var active = true;
      ref.onDispose(() {
        active = false;
        store.forget(key);
      });
      ref.onAddListener(() => store.touch(key));
      final bytes = await ref
          .watch(coreProvider)
          .cardImage(area, source, preview: true);
      if (active) store.keep(key, ref.keepAlive().close, bytes.length);
      return bytes;
    }, retry: (_, _) => null);
