import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:messenger/src/core/file_service.dart';
import 'package:messenger/src/core/messenger_core.dart';
import 'package:messenger/src/people/pictures.dart';

import 'support/fakes.dart';

const verein = '!verein:matrix.test';
const bert = '@bert:matrix.test';

PersonInfo person(
  String name, {
  bool own = false,
  Role role = Role.member,
  Presence presence = Presence.joined,
  bool blocked = false,
  bool may = false,
}) => PersonInfo(
  userId: '@${name.toLowerCase()}:matrix.test',
  name: name,
  isOwn: own,
  role: role,
  presence: presence,
  isBlocked: blocked,
  canRemove: may && presence != Presence.banned,
  canBan: may && presence != Presence.banned,
  canUnban: may && presence == Presence.banned,
  roles: may && presence == Presence.joined
      ? const [Role.admin, Role.moderator, Role.member]
      : const [],
);

Future<void> tap(WidgetTester tester, String key) async {
  final finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<TestApp> start(WidgetTester tester, FakeCore core) => pumpApp(
  tester,
  core: core,
  secrets: MemorySecretStore(value: savedAnna),
);

Future<TestApp> openGroup(
  WidgetTester tester,
  List<PersonInfo> people, {
  bool admin = true,
}) async {
  // Hoch genug, dass die ganze Liste zu sehen ist.
  tester.view.physicalSize =
      const Size(800, 720) * tester.view.devicePixelRatio;
  addTearDown(tester.view.resetPhysicalSize);
  final app = await start(
    tester,
    FakeCore()
      ..rooms = [room(verein, 'Verein', direct: false)]
      ..roomPeople = PeopleInfo(
        people: people,
        canInvite: admin,
        canRename: admin,
        canSetPicture: admin,
        canSetVanishing: admin,
      ),
  );
  await tap(tester, 'room-$verein');
  await tap(tester, 'chat-menu');
  await tap(tester, 'room-info');
  return app;
}

void main() {
  testWidgets('eine Gruppe entsteht mit den Eingeladenen', (tester) async {
    final app = await start(tester, FakeCore());
    await tap(tester, 'main-menu');
    await tap(tester, 'new-group');
    await tap(tester, 'group-submit');
    expect(find.text('Der Name fehlt'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('group-name')), 'Fest');
    await tester.enterText(
      find.byKey(const Key('group-people')),
      '$bert, @clara:matrix.test\n$bert',
    );
    await tap(tester, 'group-submit');
    expect(app.core.peopleLog, ['group Fest $bert @clara:matrix.test']);
    // Die neue Gruppe ist gleich offen.
    expect(find.byKey(const Key('message-input')), findsOneWidget);
  });

  testWidgets('Admins verwalten Mitglieder', (tester) async {
    final app = await openGroup(tester, [
      person('Anna', own: true, role: Role.admin),
      person('Bert', may: true),
      person('Clara', presence: Presence.invited, may: true),
      person('Dieb', presence: Presence.banned, may: true),
    ]);
    final log = app.core.peopleLog;
    expect(find.text('2 MITGLIEDER'), findsOneWidget);
    expect(find.text('EINGELADEN'), findsOneWidget);
    expect(find.text('GESPERRT'), findsOneWidget);
    expect(find.text('Anna (du)'), findsOneWidget);

    await tap(tester, 'person-$bert');
    await tap(tester, 'person-role-moderator');
    expect(log.removeLast(), 'moderator $bert');

    // Nach einem Admin wird gefragt, Abbrechen ändert nichts.
    await tap(tester, 'person-$bert');
    await tap(tester, 'person-role-admin');
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(log, isEmpty);

    await tap(tester, 'person-$bert');
    await tap(tester, 'person-remove');
    await tap(tester, 'dialog-confirm');
    expect(log.removeLast(), 'remove $bert');

    await tap(tester, 'person-$bert');
    await tap(tester, 'person-ban');
    await tap(tester, 'dialog-confirm');
    expect(log.removeLast(), 'ban $bert');

    await tap(tester, 'person-@dieb:matrix.test');
    expect(find.byKey(const Key('person-ban')), findsNothing);
    await tap(tester, 'person-unban');
    expect(log.removeLast(), 'unban @dieb:matrix.test');

    app.core.peopleError = 'Der Server lehnt ab';
    await tap(tester, 'person-$bert');
    await tap(tester, 'person-role-moderator');
    expect(find.text('Der Server lehnt ab'), findsOneWidget);
  });

  testWidgets('ohne Rechte bleibt nur, was jeder darf', (tester) async {
    await openGroup(tester, [
      person('Anna', own: true),
      person('Bert', role: Role.admin),
    ], admin: false);
    for (final key in ['room-rename', 'room-picture', 'room-invite']) {
      expect(find.byKey(Key(key)), findsNothing, reason: key);
    }
    await tap(tester, 'person-$bert');
    expect(find.byKey(const Key('person-remove')), findsNothing);
    expect(find.byKey(const Key('person-role-admin')), findsNothing);
    expect(find.byKey(const Key('person-message')), findsOneWidget);
    expect(find.byKey(const Key('person-block')), findsOneWidget);
  });

  testWidgets('Name und Bild einer Gruppe ändern', (tester) async {
    final app = await openGroup(tester, [
      person('Anna', own: true, role: Role.admin),
    ]);
    await tap(tester, 'room-rename');
    final field = find.byKey(const Key('dialog-input'));
    expect(tester.widget<TextField>(field).controller!.text, 'Verein');
    await tester.enterText(field, 'Sportverein');
    await tap(tester, 'dialog-submit');
    expect(app.core.peopleLog.removeLast(), 'rename Sportverein');

    app.files.toPick = const [PickedFile(path: '/tmp/logo.png')];
    await tap(tester, 'room-picture');
    expect(app.core.peopleLog.removeLast(), 'picture /tmp/logo.png');
  });

  testWidgets('blockieren mit Nachfrage, aufheben im Profil', (tester) async {
    final app = await openGroup(tester, [
      person('Anna', own: true),
      person('Bert'),
    ]);
    await tap(tester, 'person-$bert');
    await tap(tester, 'person-block');
    expect(app.core.blocked, isEmpty);
    await tap(tester, 'dialog-confirm');
    expect(app.core.blocked, {bert});
    await tap(tester, 'room-dialog-done');

    await tap(tester, 'main-menu');
    await tap(tester, 'profile-button');
    await tap(tester, 'unblock-$bert');
    expect(app.core.blocked, isEmpty);
    expect(find.text(bert), findsNothing);
  });

  testWidgets('eine Gruppe verlassen fragt nach', (tester) async {
    final app = await openGroup(tester, [person('Anna', own: true)]);
    await tap(tester, 'room-leave');
    await tap(tester, 'dialog-confirm');
    expect(app.core.rooms, isEmpty);
    expect(find.byKey(const Key('message-input')), findsNothing);
    expect(find.byKey(const Key('room-dialog-name')), findsNothing);
  });

  testWidgets('eigener Name und eigenes Bild', (tester) async {
    final app = await start(tester, FakeCore());
    await tap(tester, 'main-menu');
    await tap(tester, 'profile-button');
    final name = find.byKey(const Key('profile-name'));
    expect(tester.widget<TextField>(name).controller!.text, 'Anna');
    await tester.enterText(name, 'Anna B.');
    await tap(tester, 'profile-save');
    expect(app.core.peopleLog.removeLast(), 'name Anna B.');
    expect(find.text('Name gespeichert'), findsOneWidget);

    // Nichts gewählt heißt nichts gespeichert.
    await tap(tester, 'profile-picture');
    expect(app.core.peopleLog, isEmpty);
    expect(find.byKey(const Key('profile-note')), findsNothing);

    app.files
      ..hasGallery = true
      ..toPick = const [PickedFile(path: '/tmp/ich.jpg')];
    await tap(tester, 'profile-picture');
    expect(app.core.peopleLog, ['me /tmp/ich.jpg']);
    expect(find.text('Bild gespeichert'), findsOneWidget);
  });

  testWidgets('Bilder stehen in der Chatliste und im Chat', (tester) async {
    final core = FakeCore()
      ..rooms = [room(verein, 'Verein', picture: 'mxc://matrix.test/bild')];
    await start(tester, core);
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('V'), findsNothing);
    await tap(tester, 'room-$verein');
    expect(find.byType(Image), findsNWidgets(2));
  });

  test('Bilder werden quadratisch und kleiner', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = Directory.systemTemp.createTempSync('bild-test-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder)
      ..drawColor(const Color(0xFFFF0000), BlendMode.src)
      ..drawRect(
        const Rect.fromLTWH(200, 0, 600, 600),
        Paint()..color = const Color(0xFF00FF00),
      );
    final wide = await recorder.endRecording().toImage(1000, 600);
    final data = await wide.toByteData(format: ui.ImageByteFormat.png);
    final file = File('${dir.path}/breit.png')
      ..writeAsBytesSync(data!.buffer.asUint8List());

    final cut = File((await cutPicture(file.path))!);
    addTearDown(() => cut.parent.deleteSync(recursive: true));
    final codec = await ui.instantiateImageCodec(cut.readAsBytesSync());
    final image = (await codec.getNextFrame()).image;
    expect((image.width, image.height), (pictureSide, pictureSide));
    // Nur die grüne Mitte ist übrig.
    final pixels = (await image.toByteData())!.buffer.asUint8List();
    expect(pixels.sublist(0, 4), [0, 255, 0, 255]);

    final text = File('${dir.path}/text.png')..writeAsStringSync('kein Bild');
    expect(await cutPicture(text.path), isNull);
  });
}
