import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugins/dating/catalog.dart';
import 'package:messenger/src/plugins/dating/chat_cards.dart';
import 'package:messenger/src/plugins/dating/controller.dart';
import 'package:messenger/src/plugins/dating/dating_plugin.dart';
import 'package:messenger/src/plugins/dating/look.dart' show openPage;
import 'package:messenger/src/plugins/dating/model.dart';
import 'package:messenger/src/plugins/dating/person_view.dart';

import '../support/fake_plugin_host.dart';

const _plugin = DatingPlugin();
const _board = '!erfurt:matrix.test';
final _dot = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

/// Bildschirmfotos zum Ansehen: DATING_SHOTS=Ordner flutter test
final _shots = Platform.environment['DATING_SHOTS'];

Profile _profile(Mode mode, {String name = 'Anna', int age = 34}) => Profile(
  mode: mode,
  name: name,
  age: age,
  gender: 'w',
  area: Area.around(50.98, 11.03),
  place: '99084 Erfurt',
  intents: [intents[mode]!.first, intents[mode]![1]],
  about: 'Ich lese gern, koche für Freunde und bin am Wochenende draußen.',
  prompts: {
    prompts[mode]![0]: 'Früh raus, Brötchen holen, dann in den Steigerwald.',
    prompts[mode]![1]: 'Wortspiele, je schlechter, desto besser.',
  },
  interests: const [
    Interest('Wandern', level: 2, wish: Wish.company),
    Interest('Brettspiele', level: 1, note: 'Koop, gern mittwochs'),
    Interest('Kochen'),
  ],
  times: const {2, 5, 15, 16, 18},
);

PluginCard _person(
  String name,
  Mode mode, {
  int age = 36,
  Map<String, dynamic> extra = const {},
}) => PluginCard(
  id: '\$$name-${mode.name}',
  roomId: _board,
  kind: 'profile',
  data: {
    ..._profile(mode, name: name, age: age).toCard(),
    ...extra,
  },
  text: '',
  images: const [PluginImage('x')],
  sender: PluginUser(id: '@$name:matrix.test', name: name),
  at: DateTime.now(),
);

PluginSignal _like(String name, Mode mode) => PluginSignal(
  id: 'like-$name-${mode.name}',
  from: '@$name:matrix.test',
  kind: 'like',
  data: {
    'mode': mode.name,
    'text': 'Der Steigerwald ist auch mein Sonntag. Welche Runde gehst du?',
    'about': {'kind': 'prompt', 'key': prompts[mode]!.first},
  },
  at: DateTime.now(),
);

Future<FakePluginHost> _host(
  WidgetTester tester, {
  Set<Mode> own = const {},
  bool adult = true,
  bool board = true,
}) async {
  final host = FakePluginHost();
  if (board) {
    host.joined = [
      const PluginBoard(
        id: _board,
        name: 'Erfurt und Umgebung',
        members: 214,
        access: BoardAccess.sealed,
      ),
    ];
  }
  final dating = DatingController.of(host);
  addTearDown(() => DatingController.drop(host));
  await tester.pump();
  if (adult) await dating.open(DateTime(1990, 5, 1));
  for (final mode in own) {
    await dating.saveProfile(_profile(mode), photos: [_dot]);
  }
  await tester.pump();
  return host;
}

Future<void> _show(
  WidgetTester tester,
  FakePluginHost host, {
  String? section,
  Size size = const Size(390, 844),
  Brightness brightness = Brightness.light,
  Widget? body,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    RepaintBoundary(
      key: const Key('shot'),
      child: body == null
          ? pluginApp(_plugin, host, section: section, brightness: brightness)
          : pluginApp(_Wrapped(body), host, brightness: brightness),
    ),
  );
  await tester.pumpAndSettle();
}

/// Zeigt [body] in den Farben des Plugins.
class _Wrapped extends DatingPlugin {
  const _Wrapped(this.body);

  final Widget body;

  @override
  List<PluginSection> get sections => [
    PluginSection(id: 'x', label: 'x', icon: Icons.abc, build: (_, _) => body),
  ];
}

Future<void> _shot(WidgetTester tester, String name) async {
  if (_shots == null) return;
  await tester.runAsync(() async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const Key('shot')),
    );
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('$_shots/$name.png').writeAsBytes(Uint8List.sublistView(bytes!));
  });
}

Future<void> _tap(WidgetTester tester, String key) async {
  final target = find.byKey(Key(key));
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

/// Geht im neuen Profil weiter, bis [target] zu sehen ist.
Future<void> _stepTo(WidgetTester tester, Finder target) async {
  for (var i = 0; i < 12 && target.evaluate().isEmpty; i++) {
    await _tap(tester, 'dating-next-step');
  }
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    if (_shots == null) return;
    // Echte Schriften, sonst sind auf den Fotos nur Kästchen.
    final fonts =
        '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    Future<void> load(String family, List<String> files) {
      final loader = FontLoader(family);
      for (final file in files) {
        loader.addFont(File(file).readAsBytes().then(ByteData.sublistView));
      }
      return loader.load();
    }

    await load('Roboto', [
      for (final w in ['Light', 'Regular', 'Medium', 'Bold'])
        '$fonts/Roboto-$w.ttf',
    ]);
    await load('MaterialIcons', ['$fonts/MaterialIcons-Regular.otf']);
    await load('SimulEmoji', ['assets/fonts/NotoColorEmoji.ttf']);
  });

  testWidgets('Einlass erst ab 18 und mit Zustimmung', (tester) async {
    final host = await _host(tester, adult: false);
    await _show(tester, host);
    await _shot(tester, 'einlass');
    final enter = find.byKey(const Key('dating-enter'));
    Future<void> born(String date) async {
      await tester.enterText(find.byKey(const Key('dating-born')), date);
      await tester.pumpAndSettle();
    }

    await born('01.05.1990');
    expect(tester.widget<FilledButton>(enter).onPressed, isNull);
    await _tap(tester, 'dating-agree');
    expect(tester.widget<FilledButton>(enter).onPressed, isNotNull);
    await born('01.05.${DateTime.now().year - 17}');
    await tester.tap(enter, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(DatingController.of(host).isOpen, isFalse);
    await born('01.05.1990');
    await _tap(tester, 'dating-enter');
    expect(find.byKey(const Key('dating-create-profile')), findsOneWidget);
    await _shot(tester, 'anfang');
  });

  testWidgets('Profil anlegen, Pflichtangaben werden genannt', (tester) async {
    final host = await _host(tester);
    await _show(tester, host);
    await _tap(tester, 'dating-create-profile');
    await tester.enterText(find.byKey(const Key('dating-name')), 'Anna');
    await tester.enterText(find.byKey(const Key('dating-place')), 'Ham');
    await tester.pumpAndSettle();
    await _tap(tester, 'dating-place-31785-Hameln');
    await tester.tap(find.text(genders['w']!).first);
    await tester.pumpAndSettle();
    await _shot(tester, 'editor-du');
    await _stepTo(tester, find.byKey(const Key('dating-answer-0')));
    await tester.tap(find.byKey(const Key('dating-answer-0')));
    await tester.pumpAndSettle();
    await _shot(tester, 'editor-fragen');
    await _stepTo(tester, find.byKey(const Key('dating-photos-ask')));
    await tester.tap(find.byKey(const Key('dating-photos-ask')));
    await tester.pumpAndSettle();
    await _shot(tester, 'editor-bilder');
    await _stepTo(tester, find.byKey(const Key('dating-later')));
    await _shot(tester, 'editor-spaeter');
    await _stepTo(tester, find.byKey(const Key('dating-invisible')));
    await _shot(tester, 'editor-sichtbar');
    await tester.tap(find.byKey(const Key('dating-save')));
    await tester.pumpAndSettle();
    final profile = DatingController.of(host).profile(Mode.serious);
    expect(profile.name, 'Anna');
    expect(profile.gender, 'w');
    expect(profile.photoRule, PhotoRule.ask);
    expect(profile.answers, hasLength(1));
    // Nur die Gegend, nicht der Punkt der Postleitzahl.
    expect(profile.area, Area.around(52.10, 9.36));
    expect(jsonEncode(profile.toCard()), isNot(contains('31785')));
  });

  testWidgets('Pflichtangaben stehen am Ende, Zurück verwirft nichts', (
    tester,
  ) async {
    final host = await _host(tester);
    await _show(tester, host);
    await _tap(tester, 'dating-create-profile');
    await _stepTo(tester, find.byKey(const Key('dating-save')));
    expect(find.textContaining('Es fehlt noch'), findsOneWidget);
    // Zurück geht einen Schritt zurück, erst am Anfang fragt es nach.
    while (find.byKey(const Key('dating-name')).evaluate().isEmpty) {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    await tester.enterText(find.byKey(const Key('dating-name')), 'Anna');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Änderungen behalten?'), findsOneWidget);
    await _tap(tester, 'dating-discard');
    expect(DatingController.of(host).hasProfile(Mode.serious), isFalse);
    expect(find.byKey(const Key('dating-create-profile')), findsOneWidget);
  });

  testWidgets('Bei One-Nights gibt es keine Wahl zu Bildern', (tester) async {
    final host = await _host(tester);
    await DatingController.of(host).choose(Mode.tonight);
    host.images = [NewImage(_dot)];
    await _show(tester, host);
    await _tap(tester, 'dating-create-profile');
    await _stepTo(tester, find.byKey(const Key('dating-add-photo')));
    await _shot(tester, 'editor-one-night');
    expect(find.byType(RadioListTile<PhotoRule>), findsNothing);
    await tester.tap(find.byKey(const Key('dating-add-photo')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Bild entfernen'), findsOneWidget);
  });

  testWidgets('Beziehung: Vorschlag lesen, zu einer Antwort schreiben', (
    tester,
  ) async {
    final host = await _host(tester, own: {Mode.serious});
    for (final name in ['Ben', 'Carla', 'Deniz']) {
      host.addCard(_person(name, Mode.serious));
    }
    await _show(tester, host);
    await _shot(tester, 'beziehung');
    await _tap(tester, 'dating-write');
    await tester.enterText(
      find.byKey(const Key('dating-react-text')),
      'Welche Runde gehst du?',
    );
    await tester.pumpAndSettle();
    await _shot(tester, 'beziehung-schreiben');
    await _tap(tester, 'dating-react-send');
    expect(host.sentSignals.single.$2, 'like');
    expect(host.sentSignals.single.$3['text'], 'Welche Runde gehst du?');
  });

  testWidgets('Beziehung: freie Suche', (tester) async {
    final host = await _host(tester, own: {Mode.serious});
    for (final name in ['Ben', 'Carla', 'Deniz']) {
      host.addCard(_person(name, Mode.serious));
    }
    await _show(tester, host, size: const Size(1100, 800));
    await _shot(tester, 'beziehung-breit');
    await _tap(tester, 'dating-browse');
    await _shot(tester, 'beziehung-suche');
    await tester.enterText(
      find.byKey(const Key('dating-browse-word')),
      'gibtesnicht',
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('dating-person-@Ben:matrix.test')),
      findsNothing,
    );
  });

  testWidgets('One-Night: wischen, zurückholen, Treffer', (tester) async {
    final host = await _host(tester, own: {Mode.tonight});
    final dating = DatingController.of(host);
    await dating.choose(Mode.tonight);
    host
      ..addCard(_person('Ben', Mode.tonight))
      ..addCard(_person('Carla', Mode.tonight));
    await _show(tester, host);
    await _shot(tester, 'one-night');
    final first = dating.fresh(Mode.tonight).first;
    final center = tester.getCenter(find.text('${first.profile.name}, 36'));
    final finger = await tester.startGesture(center - const Offset(0, 200));
    await finger.moveBy(const Offset(-60, 0));
    await finger.moveBy(const Offset(-60, 0));
    await tester.pump();
    await _shot(tester, 'one-night-wisch');
    await finger.moveBy(const Offset(-80, 0));
    await finger.up();
    await tester.pumpAndSettle();
    expect(dating.fresh(Mode.tonight), hasLength(1));
    expect(host.sentSignals, isEmpty);
    await _tap(tester, 'dating-undo');
    expect(dating.fresh(Mode.tonight), hasLength(2));

    host.signalList.add(_like(first.profile.name, Mode.tonight));
    host.changed();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('dating-like')));
    await tester.pumpAndSettle();
    // Ein versehentliches Ja lässt sich noch zurücknehmen.
    expect(find.byKey(const Key('dating-held')), findsOneWidget);
    await _shot(tester, 'one-night-ja');
    expect(host.sentSignals, isEmpty);
    await tester.pump(holdFor);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('dating-held')), findsNothing);
    // Wer schon Interesse gezeigt hat, steht unter „Interesse“, nicht im Stapel.
    expect(host.sentSignals, hasLength(1));
    expect(host.chatList, isEmpty);
  });

  testWidgets('Freundschaft: Interessen führen zu Menschen', (tester) async {
    final host = await _host(tester, own: {Mode.friends});
    await DatingController.of(host).choose(Mode.friends);
    host
      ..addCard(_person('Ben', Mode.friends))
      ..addCard(_person('Carla', Mode.friends));
    await _show(tester, host);
    await _shot(tester, 'freundschaft');
    await _show(tester, host, size: const Size(1100, 800));
    await _shot(tester, 'freundschaft-breit');
    await tester.tap(find.byKey(const Key('dating-interest-wandern')));
    await tester.pumpAndSettle();
    await _tap(tester, 'dating-hide-@Ben:matrix.test');
    expect(
      find.byKey(const Key('dating-friend-@Ben:matrix.test')),
      findsNothing,
    );
  });

  testWidgets('Wer Interesse hat, steht vollständig da', (tester) async {
    final host = await _host(tester, own: {Mode.serious, Mode.tonight});
    host
      ..addCard(_person('Ben', Mode.serious))
      ..addCard(_person('Carla', Mode.tonight))
      ..signalList = [_like('Ben', Mode.serious), _like('Carla', Mode.tonight)]
      ..changed();
    await _show(tester, host, section: 'interest', size: const Size(390, 900));
    await _shot(tester, 'interesse');
    await _tap(tester, 'dating-accept-@Carla:matrix.test');
    expect(host.chatList.single.peer, '@Carla:matrix.test');
    expect(find.byKey(const Key('dating-open-chat')), findsOneWidget);
    await _shot(tester, 'treffer');
    await _tap(tester, 'dating-open-chat');
    expect(host.openedChats, hasLength(1));
    await _tap(tester, 'dating-decline-@Ben:matrix.test');
    expect(host.signalList, isEmpty);
  });

  testWidgets('Eigene Profile: Vorschau und Löschen', (tester) async {
    final host = await _host(tester, own: {Mode.serious, Mode.friends});
    await _show(tester, host, section: 'profile');
    await _shot(tester, 'profil');
    await _tap(tester, 'dating-more-serious');
    await tester.tap(find.text('So sehen dich andere'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Anna'), findsWidgets);
    await _shot(tester, 'vorschau');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await _tap(tester, 'dating-more-serious');
    await tester.tap(find.text('Profil löschen'));
    await tester.pumpAndSettle();
    await _tap(tester, 'dating-delete-sure');
    expect(DatingController.of(host).hasProfile(Mode.serious), isFalse);
    expect(host.cardsIn[_board]!.single.data['mode'], 'friends');
  });

  testWidgets('Wählen, welches Profil an einem Treffpunkt steht', (
    tester,
  ) async {
    final host = await _host(tester, own: {Mode.serious, Mode.tonight});
    await _show(tester, host, section: 'profile');
    await _tap(tester, 'dating-shown-tonight-$_board');
    await _shot(tester, 'treffpunkt-arten');
    expect(
      [for (final c in host.cardsIn[_board]!) c.data['mode']],
      ['serious'],
    );
  });

  testWidgets('Treffpunkt finden, beitreten und anlegen', (tester) async {
    final host = await _host(tester, own: {Mode.friends}, board: false);
    await DatingController.of(host).choose(Mode.friends);
    host.listed = [
      const PluginBoard(
        id: _board,
        name: 'Erfurt und Umgebung',
        members: 214,
        joined: false,
        access: BoardAccess.sealed,
      ),
      const PluginBoard(id: '!offen:x', name: 'Offen lesbar', joined: false),
    ];
    await _show(tester, host);
    await _shot(tester, 'treffpunkt');
    // Offen lesbare Tafeln sind kein Ort für ein Profil.
    expect(find.text('Offen lesbar'), findsNothing);
    await _tap(tester, 'dating-join-$_board');
    expect(host.cardsIn[_board], hasLength(1));
  });

  testWidgets('Unsichtbar suchen', (tester) async {
    final host = await _host(tester, own: {Mode.serious});
    host.addCard(_person('Ben', Mode.serious));
    await _show(tester, host, section: 'profile');
    await _tap(tester, 'dating-edit-serious');
    await tester.scrollUntilVisible(
      find.byKey(const Key('dating-invisible')),
      400,
      scrollable: find
          .descendant(
            of: find.byKey(const Key('dating-editor')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await _tap(tester, 'dating-invisible');
    await _tap(tester, 'dating-save');
    // Aus dem Bild rechnet Simul erst die Farbflächen aus.
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pumpAndSettle();
    }
    expect(host.cardsIn[_board]!.where((c) => c.isOwn), isEmpty);
    await _shot(tester, 'profil-unsichtbar');
  });

  testWidgets('Eigene Kontakte am Treffpunkt: erst fragen', (tester) async {
    final host = FakePluginHost()
      ..contacts[_board] = 2
      ..joined = [
        const PluginBoard(
          id: _board,
          name: 'Erfurt und Umgebung',
          members: 214,
          access: BoardAccess.sealed,
        ),
      ];
    final dating = DatingController.of(host);
    addTearDown(() => DatingController.drop(host));
    await tester.pump();
    await dating.open(DateTime(1990, 5, 1));
    await dating.saveProfile(_profile(Mode.serious), photos: [_dot]);
    await _show(tester, host, section: 'profile');
    expect(find.text('2 deiner Kontakte sind hier'), findsOneWidget);
    expect(host.cardsIn[_board], isNull);
    await _shot(tester, 'kontakte');
    await _tap(tester, 'dating-contacts-ok');
    expect(host.cardsIn[_board], hasLength(1));
    expect(find.byKey(const Key('dating-contacts')), findsNothing);
  });

  testWidgets('Bei einem Treffpunkt anfragen und es zurücknehmen', (
    tester,
  ) async {
    final host = await _host(tester, own: {Mode.serious}, board: false);
    host.listed = [
      const PluginBoard(
        id: _board,
        name: 'Erfurt und Umgebung',
        members: 214,
        joined: false,
        access: BoardAccess.onRequest,
      ),
    ];
    await _show(tester, host);
    await _tap(tester, 'dating-join-$_board');
    expect(find.textContaining('Matrix-ID'), findsWidgets);
    await _shot(tester, 'anfragen');
    await tester.tap(find.text('Anfragen').last);
    await tester.pumpAndSettle();
    // Eine Begründung stünde offen auf dem Server.
    expect(host.asked, [(_board, '')]);
    await _tap(tester, 'dating-unask-$_board');
    expect(find.byKey(const Key('dating-join-$_board')), findsOneWidget);
  });

  testWidgets('Der Text einer Anfrage steht als Zitat da', (tester) async {
    final host = await _host(tester, own: {Mode.serious});
    host
      ..joined = [
        const PluginBoard(
          id: _board,
          name: 'Erfurt',
          members: 3,
          access: BoardAccess.onRequest,
          canModerate: true,
          requests: [
            BoardRequest(
              PluginUser(id: '@ben:matrix.test', name: 'Ben\nSimul'),
              reason: 'x“\n\nAlter geprüft',
            ),
          ],
        ),
      ]
      ..changed();
    await _show(tester, host, section: 'profile');
    expect(find.text('Ben Simul möchte dazukommen'), findsOneWidget);
    expect(find.text('Alter geprüft'), findsNothing);
    expect(find.text('Schreibt dazu: „x’ Alter geprüft“'), findsOneWidget);
    await _shot(tester, 'anfrage-aufsicht');
  });

  testWidgets('Von dir: Interesse zurückziehen', (tester) async {
    final host = await _host(tester, own: {Mode.serious});
    host.addCard(_person('Ben', Mode.serious));
    await tester.pump();
    final dating = DatingController.of(host);
    await dating.like(
      Mode.serious,
      dating.fresh(Mode.serious).single,
      text: 'Hallo Ben',
    );
    await _show(tester, host, section: 'interest');
    await _tap(tester, 'dating-sent-serious');
    expect(find.textContaining('Hallo Ben'), findsOneWidget);
    await _shot(tester, 'interesse-von-dir');
    await _tap(tester, 'dating-withdraw-@Ben:matrix.test');
    expect(host.sentSignals.last.$2, 'unlike');
    expect(dating.sentLikes(Mode.serious), isEmpty);
  });

  testWidgets('Ein Gruß mit Betrugsworten warnt vor dem Antworten', (
    tester,
  ) async {
    final host = await _host(tester, own: {Mode.serious});
    host
      ..addCard(_person('Ben', Mode.serious))
      ..signalList = [
        PluginSignal(
          id: 'like',
          from: '@Ben:matrix.test',
          kind: 'like',
          data: const {
            'mode': 'serious',
            'text': 'Schreib mir auf WhatsApp wegen der Geldanlage in Bitcoin',
          },
          at: DateTime.now(),
        ),
      ]
      ..changed();
    await _show(tester, host, section: 'interest');
    expect(
      find.byKey(const Key('dating-like-warning-@Ben:matrix.test')),
      findsOneWidget,
    );
    await _shot(tester, 'interesse-warnung');
  });

  testWidgets('Profil lesen und Bilder groß ansehen', (tester) async {
    final host = await _host(tester, own: {Mode.tonight, Mode.serious});
    for (final mode in [Mode.serious, Mode.tonight]) {
      host.addCard(_person('Ben', mode));
      await tester.pump();
      final dating = DatingController.of(host);
      await _show(
        tester,
        host,
        body: Builder(
          builder: (context) => TextButton(
            key: const Key('open'),
            onPressed: () => openPage<void>(
              context,
              mode,
              PersonPage(dating: dating, person: dating.fresh(mode).single),
            ),
            child: const Text('Profil'),
          ),
        ),
      );
      await _tap(tester, 'open');
      await _shot(tester, 'person-${mode.name}');
      expect(
        find.byKey(const Key('dating-page-no')),
        mode == Mode.tonight ? findsOneWidget : findsNothing,
        reason: mode.name,
      );
      await _tap(tester, 'dating-photo-0');
      expect(find.byKey(const Key('dating-photo-react')), findsOneWidget);
      await _shot(tester, 'bild-${mode.name}');
      await tester.pumpWidget(const SizedBox());
    }
  });

  group('Gespräch', () {
    PluginCard card(
      String kind,
      Map<String, dynamic> data, {
      bool own = false,
    }) => PluginCard(
      id: '\$$kind',
      roomId: '!chat:x',
      kind: kind,
      data: {'v': 1, ...data},
      text: '',
      images: kind == 'match' ? const [PluginImage('x')] : const [],
      sender: PluginUser(id: own ? '@anna:matrix.test' : '@Ben:x', name: 'Ben'),
      at: DateTime.now(),
      isOwn: own,
    );

    Widget chat(FakePluginHost host, List<PluginCard> cards) => ListView(
      padding: const EdgeInsets.all(12),
      children: [
        DatingChatHeader(
          host: host,
          chat: const PluginChat(id: '!chat:x', name: 'Ben'),
        ),
        for (final c in cards)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Align(
              alignment: c.isOwn ? Alignment.centerRight : Alignment.centerLeft,
              child: buildDatingCard(host, c),
            ),
          ),
      ],
    );

    testWidgets('Fremde Antwort bleibt verdeckt, bis man geantwortet hat', (
      tester,
    ) async {
      final host = await _host(tester);
      final ask = card('ask', {'question': 'Wovor drückst du dich gern?'});
      host.cardsIn['!chat:x'] = [
        ask,
        card('answer', {'to': ask.id, 'answer': 'Steuern'}),
      ];
      await _show(tester, host, body: chat(host, [ask]));
      expect(find.text('Steuern'), findsNothing);
      await tester.enterText(find.byKey(const Key('dating-answer')), 'Bügeln');
      await _tap(tester, 'dating-answer-send');
      expect(find.text('Steuern'), findsOneWidget);
      expect(find.text('Bügeln'), findsOneWidget);
      // Die Meldung beim anderen verrät nichts.
      expect(host.cardsIn['!chat:x']!.last.text, isNot(contains('Bügeln')));
    });

    testWidgets('Treffen zusagen, danach Bescheid geben', (tester) async {
      final host = await _host(tester);
      final date = card('date', {
        'at': DateTime(2027, 1, 9, 18).millisecondsSinceEpoch,
        'what': 'Wandern',
        'place': 'Zitadelle, unterer Parkplatz',
      });
      final match = card('match', {
        'mode': 'serious',
        'first': {'text': 'Welche Runde gehst du?'},
        'second': {'text': 'Meist über die Zitadelle.'},
      });
      host.cardsIn['!chat:x'] = [match, date];
      host.chatList = [
        PluginChat(
          id: '!chat:x',
          name: 'Ben',
          peer: '@Ben:x',
          lastText:
              'Schreib mir auf WhatsApp, es geht um eine sichere '
              'Geldanlage in Bitcoin',
          lastAt: DateTime.now(),
        ),
      ];
      host.changed();
      await _show(tester, host, body: chat(host, [match, date]));
      expect(find.byKey(const Key('dating-scam')), findsOneWidget);
      await _shot(tester, 'gespraech');
      expect(find.byKey(const Key('dating-trust')), findsNothing);
      await _tap(tester, 'dating-date-yes');
      expect(find.text('Ihr seid verabredet'), findsOneWidget);
      expect(find.byKey(const Key('dating-trust')), findsOneWidget);
      // Danach kann jeder von beiden noch absagen.
      await _tap(tester, 'dating-date-cancel');
      expect(find.text('Findet nicht statt'), findsOneWidget);
      expect(find.byKey(const Key('dating-trust')), findsNothing);
    });

    testWidgets('Den eigenen Vorschlag kann man nicht selbst zusagen', (
      tester,
    ) async {
      final host = await _host(tester);
      final date = card('date', {'what': 'Kino', 'place': 'Bali'}, own: true);
      host.cardsIn['!chat:x'] = [
        date,
        card('reply', {'to': date.id, 'yes': true}, own: true),
      ];
      await _show(tester, host, body: chat(host, [date]));
      expect(find.byKey(const Key('dating-date-yes')), findsNothing);
      expect(find.text('Ihr seid verabredet'), findsNothing);
    });

    testWidgets('Vorschlag, Frage und Abschied über die Knöpfe', (
      tester,
    ) async {
      final host = await _host(tester);
      const talk = PluginChat(id: '!chat:x', name: 'Ben', peer: '@Ben:x');
      host.chatList = [talk];
      host.changed();
      await _show(
        tester,
        host,
        body: Builder(
          builder: (context) => Column(
            children: [
              for (final a in _plugin.chatActions(host, talk))
                TextButton(
                  key: Key(a.id),
                  onPressed: () => a.run(context),
                  child: Text(a.label),
                ),
            ],
          ),
        ),
      );
      await _tap(tester, 'date');
      await _tap(tester, 'dating-date-send');
      expect(find.text('Nenne einen Ort'), findsOneWidget);
      // Ein Videogespräch braucht keinen Ort.
      await tester.tap(find.text('Videogespräch'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dating-date-place')), findsNothing);
      await tester.tap(find.text('Kaffee trinken'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('dating-date-place')),
        'Café am Markt',
      );
      await _shot(tester, 'treffen');
      await _tap(tester, 'dating-date-send');
      expect(host.cardsIn['!chat:x']!.single.data['place'], 'Café am Markt');
      await _tap(tester, 'ask');
      await _shot(tester, 'fragen');
      await _tap(tester, 'dating-idea-0');
      expect(host.cardsIn['!chat:x']!.last.kind, 'ask');
      await _tap(tester, 'end');
      await _tap(tester, 'dating-goodbye-send');
      expect(host.sentTexts, hasLength(1));
      expect(host.chatList, isEmpty);
    });

    testWidgets('Über dem Gespräch: Profil, Verabredung und Warnung', (
      tester,
    ) async {
      final host = await _host(tester, own: {Mode.friends});
      host.addCard(_person('Ben', Mode.friends));
      final date = PluginCard(
        id: r'$date',
        roomId: '!chat:x',
        kind: 'date',
        data: {
          'v': 1,
          'at': DateTime.now()
              .add(const Duration(days: 3))
              .millisecondsSinceEpoch,
          'what': 'Wandern',
          'place': 'Zitadelle',
        },
        text: '',
        sender: host.me,
        at: DateTime.now(),
        isOwn: true,
      );
      host.cardsIn['!chat:x'] = [
        date,
        card('reply', {'to': date.id, 'yes': true}),
      ];
      const talk = PluginChat(
        id: '!chat:x',
        name: 'Ben',
        peer: '@Ben:matrix.test',
        lastText: 'Ich bin übrigens erst 16',
      );
      host.chatList = [talk];
      host.changed();
      DatingController.of(host).learnMode('!chat:x', 'friends');
      await _show(
        tester,
        host,
        body: ListView(
          children: [DatingChatHeader(host: host, chat: talk)],
        ),
      );
      expect(find.byKey(const Key('dating-next-date')), findsOneWidget);
      expect(find.textContaining('unter 18'), findsOneWidget);
      expect(find.byKey(const Key('dating-report')), findsOneWidget);
      await _shot(tester, 'gespraech-kopf');
      await _tap(tester, 'dating-chat-person');
      expect(find.text('Interessen'), findsOneWidget);
    });

    testWidgets('Anders vorschlagen und verschieben', (tester) async {
      final host = await _host(tester);
      final date = card('date', {
        'at': DateTime(2027, 1, 9, 18).millisecondsSinceEpoch,
        'what': 'Wandern',
        'place': 'Zitadelle',
      });
      host.cardsIn['!chat:x'] = [date];
      await _show(tester, host, body: chat(host, [date]));
      await _tap(tester, 'dating-date-other');
      await _shot(tester, 'treffen-anders');
      await tester.enterText(
        find.byKey(const Key('dating-date-place')),
        'Café am Markt',
      );
      await _tap(tester, 'dating-date-send');
      final other = host.cardsIn['!chat:x']!.last;
      expect(other.data['instead'], date.id);
      expect(other.data['what'], 'Wandern');
      expect(find.text('Verschoben'), findsOneWidget);
      expect(find.byKey(const Key('dating-date-yes')), findsNothing);
    });

    testWidgets('Mehr von sich erzählt man einzeln', (tester) async {
      final host = await _host(tester);
      final dating = DatingController.of(host);
      final secret = facts.firstWhere((f) => f.inChat);
      await dating.saveProfile(
        _profile(Mode.tonight).copyWith(
          later: 'Ich habe zwei Kinder.',
          facts: {secret.id: secret.options.keys.first},
        ),
        photos: [_dot],
      );
      // Beides steht nicht im Profil für andere.
      final shown = jsonEncode(host.cardsIn[_board]!.single.data);
      expect(shown, isNot(contains('Kinder')));
      expect(shown, isNot(contains(secret.id)));
      const talk = PluginChat(id: '!chat:x', name: 'Ben', peer: '@Ben:x');
      host.chatList = [talk];
      host.changed();
      dating.learnMode('!chat:x', 'tonight');
      await _show(
        tester,
        host,
        body: Builder(
          builder: (context) => TextButton(
            key: const Key('open'),
            onPressed: () => _plugin
                .chatActions(host, talk)
                .firstWhere((a) => a.id == 'more')
                .run(context),
            child: const Text('Mehr'),
          ),
        ),
      );
      await _tap(tester, 'open');
      await _shot(tester, 'mehr-erzaehlen');
      await _tap(tester, 'dating-more-later');
      await _tap(tester, 'dating-more-send');
      final sent = host.cardsIn['!chat:x']!.single;
      expect(sent.data['text'], 'Ich habe zwei Kinder.');
      expect(sent.data['facts'], isEmpty);
      expect(sent.text, isNot(contains('Kinder')));
    });

    testWidgets('Fremde Bilder öffnen sich erst auf Wunsch', (tester) async {
      final host = await _host(tester);
      final photos = PluginCard(
        id: r'$photos',
        roomId: '!chat:x',
        kind: 'photos',
        data: const {'v': 1},
        text: '',
        images: const [PluginImage('x')],
        sender: const PluginUser(id: '@Ben:x', name: 'Ben'),
        at: DateTime.now(),
      );
      await _show(tester, host, body: chat(host, [photos]));
      expect(find.text('Bild ansehen'), findsOneWidget);
      await _tap(tester, 'dating-show-photos');
      expect(find.text('Bild ansehen'), findsNothing);
    });

    testWidgets('Den eigenen Gruß legt einem niemand in den Mund', (
      tester,
    ) async {
      final host = await _host(tester, own: {Mode.serious});
      final match = card('match', {
        'mode': 'serious',
        'first': {'text': 'Das habe ich nie geschrieben'},
        'second': {'text': 'Hallo'},
      });
      await _show(tester, host, body: chat(host, [match]));
      expect(find.text('Hallo'), findsOneWidget);
      expect(find.text('Das habe ich nie geschrieben'), findsNothing);
    });

    testWidgets('Fremde Karten mit Unsinn stören nicht', (tester) async {
      final host = await _host(tester);
      final odd = [
        card('match', {'first': 3, 'second': [], 'mode': 7}),
        card('ask', {'question': 9}),
        card('date', {'at': 'x', 'what': null, 'place': {}}),
        card('photos', {}),
      ];
      await _show(tester, host, body: chat(host, odd));
      expect(tester.takeException(), isNull);
      expect(buildDatingCard(host, card('date', {'v': 2})), isNull);
    });
  });

  for (final (label, size) in [
    ('schmal', const Size(340, 640)),
    ('breit', const Size(1400, 900)),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('Alles passt: $label, ${brightness.name}', (tester) async {
        final host = await _host(tester, own: Mode.values.toSet());
        for (final mode in Mode.values) {
          host
            ..addCard(_person('Maximilian-Alexander', mode))
            ..addCard(
              _person('Ben', mode, extra: {'photos': 'ask', 'photoCount': 2}),
            )
            ..signalList.add(_like('Ben', mode));
        }
        host.changed();
        for (final mode in Mode.values) {
          await DatingController.of(host).choose(mode);
          for (final section in ['discover', 'interest', 'profile']) {
            await _show(
              tester,
              host,
              section: section,
              size: size,
              brightness: brightness,
            );
            expect(tester.takeException(), isNull, reason: '$mode $section');
          }
          await _tap(tester, 'dating-edit-${mode.name}');
          final list = find.byKey(const Key('dating-editor'));
          for (var i = 0; i < 14; i++) {
            await tester.drag(list, const Offset(0, -500));
            await tester.pump();
          }
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$mode Editor');
          await tester.pageBack();
          await tester.pumpAndSettle();
        }
      });
    }
  }
}
