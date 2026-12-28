import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/core/messenger_core.dart';
import 'package:messenger/src/auth/session_controller.dart';
import 'package:messenger/src/plugin/area_accounts.dart';
import 'package:messenger/src/plugin/picture_store.dart';

import 'support/fakes.dart';

class _Pictures extends FakeCore {
  final List<String> sources = [];
  bool offline = false;

  @override
  Future<Uint8List> cardImage(
    String area,
    String source, {
    required bool preview,
  }) async {
    sources.add(source);
    if (offline) throw const CoreException('Kein Netz');
    return Uint8List(10);
  }
}

void main() {
  late _Pictures core;
  late PictureStore store;
  late ProviderContainer container;

  setUp(() {
    core = _Pictures();
    store = PictureStore(limit: 25);
    container = ProviderContainer(
      overrides: [
        areaSessionProvider.overrideWith((_, _) => const AsyncData(null)),
        coreProvider.overrideWithValue(core),
        pictureStoreProvider.overrideWithValue(store),
      ],
    );
    addTearDown(container.dispose);
  });

  ProviderSubscription<Object?> open(String source) =>
      container.listen(cardPictureProvider(('', source)), (_, _) {});

  Future<void> show(String source) async {
    final shown = open(source);
    await pumpEventQueue();
    shown.close();
    await pumpEventQueue();
  }

  test('zuletzt gezeigte Bilder bleiben, die ältesten gehen', () async {
    for (final source in ['a', 'b', 'a', 'c']) {
      await show(source);
    }
    expect(core.sources, ['a', 'b', 'c']);
    expect(store.total, 20);
    // a wurde nach b noch einmal gezeigt, also ging b.
    await show('a');
    expect(core.sources, ['a', 'b', 'c']);
    await show('b');
    expect(core.sources, ['a', 'b', 'c', 'b']);
    expect(store.total, 20);
  });

  test('was zu sehen ist, wird nie verworfen', () async {
    final shown = open('a');
    await pumpEventQueue();
    for (final source in ['b', 'c', 'd']) {
      await show(source);
    }
    expect(container.read(cardPictureProvider(('', 'a'))).value, hasLength(10));
    expect(core.sources, ['a', 'b', 'c', 'd']);
    shown.close();
  });

  test('ein Fehler gilt nicht für immer', () async {
    core.offline = true;
    await show('a');
    core.offline = false;
    await show('a');
    expect(core.sources, ['a', 'a']);
    expect(store.total, 10);
  });
}
