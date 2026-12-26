import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app/router.dart';
import '../auth/session_controller.dart';
import '../chat/chat_providers.dart';
import '../core/file_service.dart';
import '../core/messenger_core.dart';
import '../devices/clipboard_sync.dart';
import '../notify/reminders.dart';
import '../payment/payment_providers.dart' show linkOpenerProvider;
import '../people/people.dart';
import '../people/pick_person.dart' as people;
import '../services/immich_picker.dart';
import '../services/service_dialogs.dart';
import '../services/services.dart';
import '../skin/widgets.dart';
import 'api.dart';
import 'area_accounts.dart';
import 'areas.dart';
import 'card_times.dart';
import 'card_sound.dart';
import 'group_tools.dart';

/// Der Ort für Abgelegtes, das dem Menschen gehört und nicht dem Konto eines
/// Bereichs. Kein Plugin darf so heißen.
const personalArea = 'simul-personal';

/// Verbindet ein Plugin mit dem Kern, begrenzt auf dessen Bereich und auf das,
/// was es in [SimulPlugin.needs] nennt.
class AppPluginHost implements PluginHost {
  AppPluginHost(
    this._ref,
    this._plugin,
    this._userId, {
    required this._onUnlisted,
  }) {
    if (_userId.isNotEmpty) {
      _ref.listen(
        profileProvider(_plugin.id),
        (_, next) => _profile = next.value,
      );
    }
    _ref.onDispose(() {
      for (final close in [..._open]) {
        close();
      }
    });
  }

  final Ref _ref;
  final SimulPlugin _plugin;
  final String _userId;

  /// Eine neue Tafel steht in keinem Verzeichnis.
  final void Function(String address) _onUnlisted;
  final _open = <void Function()>{};

  /// Eben angelegte Räume, die der Abgleich noch nicht nennt.
  final _created = <String>{};
  ProfileInfo? _profile;

  /// Was sich zuletzt nicht lesen ließ. Das Plugin hält es für leer, sein
  /// nächstes Schreiben überschriebe den Bestand.
  final _unread = <(String, String)>{};

  String get _area => _plugin.id;
  MessengerCore get _core => _ref.read(coreProvider);

  void _need(PluginNeed need) {
    if (_plugin.needs.contains(need)) return;
    throw PluginException('${_plugin.name} hat das nicht angemeldet: $need');
  }

  Future<T> _run<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on CoreException catch (e) {
      throw PluginException(e.message);
    }
  }

  /// Ob der Raum zu diesem Bereich gehört.
  bool _owns(String roomId) {
    final room = _ref
        .read(allRoomsProvider)
        .value
        ?.where((r) => r.id == roomId)
        .firstOrNull;
    final area = room?.area;
    return area == null ? _created.contains(roomId) : area.area == _area;
  }

  /// Führt [call] nur aus, wenn der Raum zu diesem Bereich gehört.
  Future<T> _inRoom<T>(String roomId, Future<T> Function() call) {
    if (!_owns(roomId)) throw const PluginException('Chat nicht gefunden');
    return _run(call);
  }

  String _json(Object? value) {
    try {
      return jsonEncode(value);
    } on JsonUnsupportedObjectError {
      throw const PluginException('Diese Angaben lassen sich nicht speichern');
    }
  }

  /// Ein Strom, der mit dem Host endet. [listen] beginnt das Beobachten und
  /// liefert, was es beendet.
  Stream<T> _stream<T>(
    void Function() Function(StreamController<T> out) listen,
  ) {
    late final StreamController<T> out;
    void Function()? cancel;
    void close() {
      cancel?.call();
      cancel = null;
      _open.remove(close);
      if (!out.isClosed) out.close();
    }

    out = StreamController<T>(
      onListen: () {
        _open.add(close);
        cancel = listen(out);
      },
      onCancel: close,
    );
    return out.stream;
  }

  Stream<T> _rooms<T>(T Function(List<RoomInfo> rooms) read) => _stream((out) {
    final subscription = _ref.listen(allRoomsProvider, (_, next) {
      if (next.value case final all?) {
        out.add(
          read([
            for (final room in all)
              if (room.area?.area == _area) room,
          ]),
        );
      }
    }, fireImmediately: true);
    return subscription.close;
  });

  Stream<T> _fromCore<S, T>(Stream<S> source, T Function(S value) read) =>
      _stream((out) {
        final subscription = source.listen(
          (value) => out.add(read(value)),
          onError: (Object error) =>
              out.addError(PluginException(error.toString())),
        );
        return () => unawaited(subscription.cancel());
      });

  @override
  PluginUser get me => PluginUser(
    id: _userId,
    name: _profile?.name ?? localName(_userId),
    picture: _profile?.picture,
  );

  @override
  bool get hasOwnAccount => _ref.read(ownAccountAreasProvider).contains(_area);

  // Tafeln.

  @override
  Stream<List<PluginBoard>> boards() {
    _need(PluginNeed.boards);
    return _rooms(
      (rooms) => [
        for (final room in rooms)
          if (room.area!.access case final access?)
            PluginBoard(
              id: room.id,
              name: room.name,
              about: room.area!.topic,
              members: room.area!.members.toInt(),
              data: readMap(room.area!.about),
              isLoaded: room.area!.about != null,
              joined: !room.isInvite,
              invited: room.isInvite,
              access: _access(access),
              kind: room.area!.boardKind,
              address: room.area!.address,
              canModerate: room.area!.canModerate,
              isFounder: room.area!.isFounder,
              requests: [
                for (final waiting in room.area!.waiting)
                  BoardRequest(
                    PluginUser(id: waiting.userId, name: waiting.name),
                    reason: waiting.reason,
                  ),
              ],
            ),
      ],
    );
  }

  @override
  Future<List<PluginBoard>> findBoards(
    String query, {
    String? server,
    String? kind,
  }) async {
    _need(PluginNeed.boards);
    final found = await _run(
      () => _core.findBoards(_area, query, server: server, kind: kind),
    );
    // Damit sich eine Anfrage auch nach einem Neustart zurückziehen lässt.
    _created.addAll([
      for (final board in found)
        if (board.isAsked) board.id,
    ]);
    return [
      for (final board in found)
        PluginBoard(
          id: board.id,
          name: board.name,
          about: board.topic,
          members: board.members.toInt(),
          joined: board.isJoined,
          asked: board.isAsked,
          server: board.server,
          access: _access(board.access),
          kind: board.kind,
          isLoaded: false,
        ),
    ];
  }

  @override
  Future<String> createBoard(
    String name, {
    String about = '',
    Map<String, dynamic> data = const {},
    BoardAccess access = BoardAccess.open,
    String? kind,
  }) async {
    _need(PluginNeed.boards);
    final json = _json(data);
    final board = await _run(
      () => _core.createBoard(
        area: _area,
        kind: kind,
        access: switch (access) {
          BoardAccess.open => BoardAccessInfo.open,
          BoardAccess.sealed => BoardAccessInfo.sealed,
          BoardAccess.onRequest => BoardAccessInfo.onRequest,
          BoardAccess.closed => BoardAccessInfo.closed,
        },
        name: name,
        topic: about,
        about: json,
      ),
    );
    _created.add(board.id);
    if (access != BoardAccess.closed && !board.isListed) {
      _onUnlisted(board.address);
    }
    return board.id;
  }

  @override
  Future<void> joinBoard(PluginBoard board) {
    _need(PluginNeed.boards);
    return _run(() => _core.joinBoard(_area, board.id, server: board.server));
  }

  @override
  Future<void> askToJoin(PluginBoard board, {String reason = ''}) async {
    _need(PluginNeed.boards);
    await _run(
      () => _core.askToJoin(
        _area,
        board.id,
        server: board.server,
        reason: reason,
      ),
    );
    _created.add(board.id);
  }

  @override
  Future<void> answerRequest(
    String boardId,
    String userId, {
    required bool accept,
  }) => _inRoom(
    boardId,
    () => accept
        ? _core.invite(boardId, userId)
        : _core.removeMember(boardId, userId),
  );

  @override
  Future<void> requireRequest(String boardId) =>
      _inRoom(boardId, () => _core.requireRequest(boardId));

  @override
  Future<void> restrictInvites(String roomId) =>
      _inRoom(roomId, () => _core.restrictInvites(roomId));

  @override
  Future<void> leaveBoard(String boardId) =>
      _inRoom(boardId, () => _core.leaveRoom(boardId));

  @override
  Future<void> inviteToBoard(
    String boardId,
    String userId, {
    bool pardon = false,
  }) => _inRoom(boardId, () async {
    final user = userId.trim();
    if (await _isExcluded(boardId, user)) {
      if (!pardon) throw const ExcludedException();
      await _core.unbanMember(boardId, user);
    }
    await _core.invite(boardId, user);
  });

  Future<bool> _isExcluded(String roomId, String userId) async {
    final all = await _core.people(roomId);
    return all.people.any(
      (p) => p.userId == userId && p.presence == Presence.banned,
    );
  }

  @override
  Stream<List<PluginMember>> members(String roomId) => _stream((out) {
    if (!_owns(roomId)) {
      out.addError(const PluginException('Chat nicht gefunden'));
      return () {};
    }
    final subscription = _ref.listen(peopleProvider(roomId), (_, next) {
      if (next.value case final all?) {
        out.add([
          for (final person in all.people)
            if (person.presence != Presence.banned) memberOf(person),
        ]);
      }
    }, fireImmediately: true);
    return subscription.close;
  });

  @override
  Future<int> contactsOn(String boardId) async {
    final contacts = {
      for (final room in _ref.read(roomsProvider).value ?? const <RoomInfo>[])
        if (room.isDirect && !room.isInvite) ?room.peer,
    };
    if (contacts.isEmpty) return 0;
    final present = await members(boardId).first;
    return present
        .where((m) => !m.isOwn && !m.invited && contacts.contains(m.user.id))
        .length;
  }

  @override
  Future<void> setModerator(
    String roomId,
    String userId,
    bool moderates, {
    bool canPassOn = false,
  }) => _inRoom(
    roomId,
    () => _core.setRole(
      roomId,
      userId,
      !moderates
          ? Role.member
          : canPassOn
          ? Role.admin
          : Role.moderator,
    ),
  );

  @override
  Future<void> excludeFromBoard(String boardId, String userId) =>
      _inRoom(boardId, () => _core.banMember(boardId, userId));

  // Karten.

  @override
  Stream<List<PluginCard>> cards(String roomId) => _fromCore(
    _core.watchMessages(roomId),
    (messages) => withPlausibleTimes([
      for (final message in messages)
        if (message.card?.area == _area) ?cardOf(roomId, message),
    ], DateTime.now()),
  );

  @override
  Future<bool> loadOlder(String roomId) =>
      _inRoom(roomId, () => _core.loadOlder(roomId));

  Future<CardInfo> _upload(String roomId, CardDraft draft) async {
    final data = _json(draft.data);
    final images = <CardImageInfo>[];
    for (final image in draft.images) {
      images.add(switch (image) {
        PluginImage(:final source, :final width, :final height) =>
          CardImageInfo(source: source, width: width, height: height),
        NewImage(:final bytes, :final width, :final height) =>
          await _core.uploadCardImage(
            roomId,
            bytes,
            width: width,
            height: height,
          ),
      });
    }
    return CardInfo(area: _area, kind: draft.kind, data: data, images: images);
  }

  @override
  Future<void> post(String roomId, CardDraft draft) => _inRoom(
    roomId,
    () async =>
        _core.postCard(roomId, await _upload(roomId, draft), draft.text),
  );

  @override
  Future<void> edit(String roomId, String cardId, CardDraft draft) => _inRoom(
    roomId,
    () async => _core.editCard(
      roomId,
      cardId,
      await _upload(roomId, draft),
      draft.text,
    ),
  );

  @override
  Future<void> remove(String roomId, String cardId) =>
      _inRoom(roomId, () => _core.deleteMessage(roomId, cardId));

  @override
  Future<void> report(String roomId, String cardId, String reason) =>
      _inRoom(roomId, () => _core.reportMessage(roomId, cardId, reason));

  @override
  Future<Uint8List> image(PluginImage image, {bool preview = true}) =>
      _run(() => _core.cardImage(_area, image.source, preview: preview));

  // Gespräche.

  @override
  Stream<List<PluginChat>> chats() {
    _need(PluginNeed.chats);
    return _rooms(
      (rooms) => [
        for (final room in rooms)
          if (room.area!.access == null) chatOf(room),
      ],
    );
  }

  @override
  void filterRequests(bool Function(PluginChat request)? shows) {
    // Ein Plugin ruft das beim Starten auf, dann darf sich hier noch nichts
    // ändern.
    scheduleMicrotask(() {
      if (_ref.mounted) {
        _ref.read(requestFilterProvider(_area).notifier).set(shows);
      }
    });
  }

  @override
  Future<String> startChat(
    String userId, {
    Map<String, dynamic> about = const {},
    CardDraft? first,
  }) async {
    _need(PluginNeed.chats);
    final json = _json(about);
    final chat = await _run(() => _core.startAreaChat(_area, userId, json));
    _created.add(chat.id);
    if (chat.isNew && first != null) await post(chat.id, first);
    return chat.id;
  }

  @override
  Future<String> createGroup(
    String name, {
    Map<String, dynamic> about = const {},
    List<String> invite = const [],
    bool membersInvite = false,
  }) async {
    _need(PluginNeed.chats);
    final json = _json(about);
    final id = await _run(
      () => _core.createAreaGroup(
        _area,
        name,
        json,
        invite,
        membersInvite: membersInvite,
      ),
    );
    _created.add(id);
    return id;
  }

  @override
  Future<void> inviteToGroup(String chatId, String userId) =>
      _inRoom(chatId, () => _core.invite(chatId, userId));

  @override
  Future<void> sendText(String chatId, String text) =>
      _inRoom(chatId, () => _core.sendText(chatId, text));

  @override
  Future<void> acceptChat(String chatId) =>
      _inRoom(chatId, () => _core.joinRoom(chatId));

  @override
  Future<void> leaveChat(String chatId) =>
      _inRoom(chatId, () => _core.leaveRoom(chatId));

  @override
  Future<void> block(String userId) =>
      _run(() => _core.setBlocked(userId, true, area: _area));

  // Zeichen.

  @override
  Future<void> sendSignal(
    String userId,
    String kind, [
    Map<String, dynamic> data = const {},
  ]) {
    _need(PluginNeed.signals);
    final json = _json(data);
    return _run(() => _core.sendSignal(_area, userId, kind, json));
  }

  @override
  Stream<List<PluginSignal>> signals() {
    _need(PluginNeed.signals);
    return _fromCore(
      _core.watchSignals(_area),
      (signals) => [
        for (final signal in signals)
          PluginSignal(
            id: signal.id,
            from: signal.sender,
            kind: signal.kind,
            data: readMap(signal.data),
            at: _time(signal.receivedMs),
          ),
      ],
    );
  }

  @override
  Future<void> forgetSignal(String id) =>
      _run(() => _core.forgetSignal(_area, id));

  // Ablage.

  /// Wo ein Eintrag liegt. Einen Bereich namens [personalArea] gibt es nicht,
  /// also auch nie ein eigenes Konto dafür. Bereichsnamen enthalten keinen
  /// Schrägstrich, deshalb trifft kein Plugin den Ort eines anderen.
  (String, String) _place(String key, bool personal) =>
      personal ? (personalArea, '$_area/$key') : (_area, key);

  @override
  Future<Object?> read(String key, {bool personal = false}) async {
    final place = _place(key, personal);
    final String? value;
    try {
      value = await _run(() => _core.areaValue(place.$1, place.$2));
    } on PluginException {
      _unread.add(place);
      rethrow;
    }
    _unread.remove(place);
    try {
      return value == null ? null : jsonDecode(value);
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> write(String key, Object? value, {bool personal = false}) async {
    final (area, name) = _place(key, personal);
    final json = value == null ? null : _json(value);
    if (_unread.isNotEmpty) {
      throw const PluginException(
        'Der Speicher dieses Bereichs ließ sich nicht lesen. Damit nichts '
        'verloren geht, wird gerade nichts gespeichert.',
      );
    }
    await _run(() => _core.setAreaValue(area, name, json));
  }

  @override
  Future<bool> copyPrivate(String text) =>
      _ref.read(clipboardSyncProvider).copyPrivate(text);

  // Oberfläche.

  @override
  void notify(String text) => unawaited(
    _ref
        .read(areaNotesProvider)
        .show(
          _area,
          payload: '$areaPayload$_area',
          title: _plugin.name,
          text: text,
        ),
  );

  @override
  Future<void> remind(String id, DateTime at, String text) =>
      _run(() => _ref.read(remindersProvider).set(_area, id, at, text));

  @override
  Future<void> cancelReminder(String id) =>
      _run(() => _ref.read(remindersProvider).cancel(_area, id));

  @override
  Future<List<PluginPlace>> places(String query) async => [
    for (final place in await _run(() => _core.places(query)))
      PluginPlace(
        postcode: place.postcode,
        name: place.name,
        region: place.region,
        country: place.country,
        lat: place.lat,
        lon: place.lon,
      ),
  ];

  @override
  Future<PluginUser?> pickPerson(
    BuildContext context, {
    required String title,
    String note = '',
    Set<String> without = const {},
  }) async {
    final person = await people.pickPerson(
      context,
      title: title,
      note: note,
      without: without,
    );
    return person == null ? null : PluginUser(id: person.$1, name: person.$2);
  }

  @override
  Future<List<NewImage>> pickImages() async {
    _need(PluginNeed.pictures);
    final libraries = [
      for (final s in await _ref.read(servicesProvider.future))
        if (s.kind == ServiceKind.immich) s,
    ];
    final context = _ref
        .read(routerProvider)
        .routerDelegate
        .navigatorKey
        .currentContext;
    if (libraries.isNotEmpty && context != null && context.mounted) {
      final source = await askPictureSource(context, libraries);
      if (source == null) return const [];
      if (source case (PictureSource.immich, final id)) {
        if (!context.mounted) return const [];
        return pickFromImmich(context, libraries.firstWhere((s) => s.id == id));
      }
    }
    final files = _ref.read(fileServiceProvider);
    final picked = files.hasGallery
        ? await files.pickMedia()
        : await files.pickFiles();
    final images = <NewImage>[];
    for (final file in picked) {
      final bytes = await File(file.path).readAsBytes();
      if (!_isImage(bytes)) {
        throw const PluginException('Möglich sind JPEG, PNG und WebP');
      }
      images.add(NewImage(bytes, width: file.width, height: file.height));
    }
    return images;
  }

  @override
  Future<NewSound?> recordSound(
    BuildContext context, {
    required String audience,
  }) {
    _need(PluginNeed.voice);
    return showSoundRecorder(context, audience);
  }

  @override
  Future<PluginSound> uploadSound(String roomId, NewSound sound) {
    _need(PluginNeed.voice);
    return _inRoom(
      roomId,
      () async => PluginSound(
        await _core.uploadCardSound(roomId, sound.bytes),
        duration: sound.duration,
        wave: sound.wave,
      ),
    );
  }

  @override
  Widget sound(CardSound sound) => SoundPlayer(area: _area, sound: sound);

  @override
  Future<Uint8List> soundBytes(PluginSound sound) =>
      _run(() => _core.cardSound(_area, sound.source));

  // Externe Dienste.

  @override
  Stream<List<PluginService>> services() {
    _need(PluginNeed.services);
    return _stream((out) {
      final subscription = _ref.listen(servicesProvider, (_, next) {
        if (next.value case final all?) {
          out.add([for (final s in all) ?s.forArea(_area)]);
        }
      }, fireImmediately: true);
      return subscription.close;
    });
  }

  @override
  Future<PluginService?> connectService(
    BuildContext context,
    ServiceKind kind,
  ) async {
    _need(PluginNeed.services);
    final use = _plugin.services.where((u) => u.kind == kind).firstOrNull;
    if (use == null) {
      throw PluginException('${_plugin.name} hat das nicht angemeldet: $kind');
    }
    final id = await showServiceConsent(context, _plugin, use);
    return _ref
        .read(servicesProvider)
        .value
        ?.where((s) => s.id == id)
        .firstOrNull
        ?.forArea(_area);
  }

  @override
  Future<ServiceAnswer> request(String serviceId, ServiceRequest request) {
    _need(PluginNeed.services);
    return _ref
        .read(servicesProvider.notifier)
        .request(_area, serviceId, request);
  }

  // Dateien und andere Apps.

  @override
  Future<PluginFile?> pickFile(List<String> extensions) async {
    final picked = await _ref.read(fileServiceProvider).pickFiles();
    if (picked.isEmpty) return null;
    final file = picked.first;
    final extension = file.name.split('.').last.toLowerCase();
    if (!extensions.contains(extension)) {
      throw PluginException('Möglich sind: ${extensions.join(', ')}');
    }
    try {
      if (await File(file.path).length() > _maxFileBytes) {
        throw const PluginException('Die Datei ist größer als 32 MB');
      }
      return PluginFile(file.name, await File(file.path).readAsBytes());
    } on FileSystemException {
      throw const PluginException('Die Datei ließ sich nicht lesen');
    }
  }

  @override
  bool get canSaveFile => !Platform.isAndroid && !Platform.isIOS;

  @override
  Future<String?> saveFile(String name, List<int> bytes) async {
    final target = await _ref.read(fileServiceProvider).pickSaveTarget(name);
    if (target == null) return null;
    try {
      await File(target).writeAsBytes(bytes, flush: true);
    } on FileSystemException {
      throw const PluginException('Die Datei ließ sich nicht speichern');
    }
    return target;
  }

  @override
  Future<bool> openMap(String address) {
    final query = Uri.encodeComponent(address.trim());
    return _ref.read(linkOpenerProvider)(switch (Platform.operatingSystem) {
      'android' => 'geo:0,0?q=$query',
      'ios' => 'https://maps.apple.com/?q=$query',
      _ => 'https://www.openstreetmap.org/search?query=$query',
    });
  }

  @override
  Future<bool> dial(String number) async {
    final plain = number.replaceAll(RegExp('[^0-9+*#]'), '');
    if (plain.isEmpty) return false;
    final isPhone = Platform.isAndroid || Platform.isIOS;
    if (isPhone &&
        await _ref.read(linkOpenerProvider)(
          'tel:${Uri.encodeComponent(plain)}',
        )) {
      return true;
    }
    await Clipboard.setData(ClipboardData(text: plain));
    return false;
  }

  @override
  Widget picture(PluginImage image, {BoxFit fit = BoxFit.cover}) =>
      CardPicture(area: _area, source: image.source, fit: fit);

  @override
  Widget avatar(PluginUser user, {double size = 44}) =>
      NameAvatar(name: user.name, picture: user.picture, size: size);

  @override
  void openChat(String chatId) =>
      _ref.read(routerProvider).go('/room/${Uri.encodeComponent(chatId)}');

  @override
  Future<void> openTool(BuildContext context, String chatId, GroupTool tool) =>
      _inRoom(chatId, () => openGroupTool(context, chatId, tool));

  @override
  Widget toolList(String chatId, GroupTool tool) => _owns(chatId)
      ? GroupToolList(key: ValueKey((chatId, tool)), roomId: chatId, tool: tool)
      : const SizedBox.shrink();

  @override
  void openSection(String sectionId) =>
      _ref.read(routerProvider).go(areaLocation(_area, section: sectionId));

  @override
  void leaveArea() {
    final router = _ref.read(routerProvider);
    router.routerDelegate.navigatorKey.currentState?.popUntil((r) => r.isFirst);
    router.go('/');
  }
}

/// Größte Datei, die ein Plugin auf einmal lesen kann.
const _maxFileBytes = 32 * 1024 * 1024;

/// Der vordere Teil einer Matrix-ID.
String localName(String userId) =>
    userId.split(':').first.replaceFirst('@', '');

/// JSON von anderen. Was kein Objekt ist, zählt als leer.
Map<String, dynamic> readMap(String? json) {
  try {
    return switch (jsonDecode(json ?? '')) {
      final Map<String, dynamic> map => map,
      _ => const {},
    };
  } on FormatException {
    return const {};
  }
}

DateTime _time(BigInt ms) => DateTime.fromMillisecondsSinceEpoch(ms.toInt());

BoardAccess _access(BoardAccessInfo access) => switch (access) {
  BoardAccessInfo.open => BoardAccess.open,
  BoardAccessInfo.sealed => BoardAccess.sealed,
  BoardAccessInfo.onRequest => BoardAccess.onRequest,
  BoardAccessInfo.closed => BoardAccess.closed,
};

bool _isImage(Uint8List b) =>
    b.length > 12 &&
    (b[0] == 0xFF && b[1] == 0xD8 ||
        b[0] == 0x89 && b[1] == 0x50 ||
        latin1.decode(b.sublist(8, 12)) == 'WEBP');

PluginChat chatOf(RoomInfo room) => PluginChat(
  id: room.id,
  name: room.name,
  peer: room.peer,
  about: readMap(room.area?.about),
  founder: room.area?.creator,
  isGroup: room.area?.isGroup ?? false,
  members: room.area?.members.toInt() ?? 2,
  isRequest: room.isInvite,
  unread: room.unread.toInt(),
  lastText: room.preview?.text,
  lastIsOwn: room.preview?.isOwn ?? false,
  lastIsText: room.preview?.kind == MessageKind.text,
  lastAt: switch (room.lastActivityMs) {
    final ms? => _time(ms),
    null => null,
  },
);

PluginMember memberOf(PersonInfo person) => PluginMember(
  user: PluginUser(
    id: person.userId,
    name: person.name,
    picture: person.picture,
  ),
  isOwn: person.isOwn,
  invited: person.presence == Presence.invited,
  moderates: person.role != Role.member,
);

PluginCard? cardOf(String roomId, MessageInfo message) {
  final card = message.card;
  if (card == null) return null;
  return PluginCard(
    // Solange sie unterwegs ist, hat sie nur eine eigene Kennung.
    id: message.eventId ?? message.id,
    roomId: roomId,
    kind: card.kind,
    data: readMap(card.data),
    text: message.body,
    images: [
      for (final image in card.images)
        PluginImage(image.source, width: image.width, height: image.height),
    ],
    sender: PluginUser(
      id: message.sender,
      name: message.senderName ?? localName(message.sender),
      picture: message.senderPicture,
    ),
    at: _time(message.timestampMs),
    isOwn: message.isOwn,
    edited: message.edited,
    pending: message.sendState != SendState.sent,
  );
}

/// Verkleinertes Bild einer Karte. Bleibt im Speicher, solange Simul läuft.
final _cardImageProvider = FutureProvider.family<Uint8List, (String, String)>((
  ref,
  key,
) {
  final (area, source) = key;
  ref.watch(areaSessionProvider(area));
  return ref.watch(coreProvider).cardImage(area, source, preview: true);
}, retry: (_, _) => null);

/// Steht für das private Konto. Kein Bereich darf so heißen.
const privateArea = '';

class CardPicture extends ConsumerWidget {
  const CardPicture({
    super.key,
    required this.area,
    required this.source,
    this.fit = BoxFit.cover,
  });

  final String area;
  final String source;
  final BoxFit fit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    Widget empty(IconData icon) => ColoredBox(
      color: skin.surfaceRaised,
      child: Center(child: Icon(icon, color: skin.textMuted)),
    );
    return ref
        .watch(_cardImageProvider((area, source)))
        .when(
          loading: () => empty(Icons.image_outlined),
          error: (_, _) => empty(Icons.broken_image_outlined),
          data: (bytes) => Image(
            image: switch (fit) {
              // Beschnitten steht es klein in einer Liste. Ganz entpackt
              // brauchte ein Foto dort bis zu 100 MB.
              BoxFit.cover => ResizeImage(
                MemoryImage(bytes),
                width: 1200,
                height: 1200,
                policy: ResizeImagePolicy.fit,
              ),
              _ => MemoryImage(bytes),
            },
            fit: fit,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => empty(Icons.broken_image_outlined),
          ),
        );
  }
}
