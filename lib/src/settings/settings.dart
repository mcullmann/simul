import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../dock/dock_state.dart';
import '../shortcuts/key_combo.dart';
import '../core/user_files.dart';
import '../skin/skin.dart';

/// Wie sich ein Bereich meldet.
enum AreaNotify {
  /// Mit Namen und Text.
  full,

  /// Nur, dass etwas da ist, ohne den Bereich zu nennen.
  discreet,
  off,
}

/// Was der Nutzer für den Bereich eines Plugins einstellt.
@immutable
class AreaSettings {
  const AreaSettings(
    this.id, {
    this.enabled = false,
    this.notify,
    this.onStart = true,
    this.inDock = true,
    this.ownAccount = false,
  });

  /// Name des Plugins.
  final String id;
  final bool enabled;

  /// `null`: wie das Plugin es vorschlägt.
  final AreaNotify? notify;

  /// Kachel auf der Startseite.
  final bool onStart;

  /// Knopf in der Leiste zum Wechseln.
  final bool inDock;

  /// Der Bereich hat ein eigenes Konto statt des privaten.
  final bool ownAccount;

  AreaSettings copyWith({
    bool? enabled,
    AreaNotify? notify,
    bool? onStart,
    bool? inDock,
    bool? ownAccount,
  }) => AreaSettings(
    id,
    enabled: enabled ?? this.enabled,
    notify: notify ?? this.notify,
    onStart: onStart ?? this.onStart,
    inDock: inDock ?? this.inDock,
    ownAccount: ownAccount ?? this.ownAccount,
  );

  static AreaSettings? fromJson(Object? json) => switch (json) {
    {'id': final String id} => AreaSettings(
      id,
      enabled: json['enabled'] == true,
      notify: AreaNotify.values.asNameMap()[json['notify']],
      onStart: json['onStart'] != false,
      inDock: json['inDock'] != false,
      ownAccount: json['ownAccount'] == true,
    ),
    _ => null,
  };

  Map<String, dynamic> toJson() => {
    'id': id,
    'enabled': enabled,
    'notify': ?notify?.name,
    'onStart': onStart,
    'inDock': inDock,
    if (ownAccount) 'ownAccount': true,
  };
}

/// Menschen, denen man gemeinsam zeigt, dass die Tür offen ist.
@immutable
class DoorCircle {
  const DoorCircle(this.name, this.users);

  final String name;

  /// Matrix-IDs.
  final List<String> users;

  static DoorCircle? fromJson(Object? json) => switch (json) {
    {'name': final String name, 'users': final List<Object?> users} =>
      DoorCircle(name, users.whereType<String>().toList()),
    _ => null,
  };

  Map<String, dynamic> toJson() => {'name': name, 'users': users};
}

/// Wie Nachrichten ankommen sollen, wenn der Server nicht erreichbar ist.
@immutable
class EmergencySettings {
  const EmergencySettings({
    this.enabled = false,
    this.always = false,
    this.lan = true,
    this.bluetooth = true,
    this.relay = true,
    this.peers = const [],
    this.lora = '',
    this.modem = '',
    this.contacts = const [],
  });

  final bool enabled;

  /// Auch dann, wenn der Server erreichbar ist.
  final bool always;
  final bool lan;
  final bool bluetooth;

  /// Verschlüsselte Pakete anderer weitertragen.
  final bool relay;

  /// Feste Adressen weiterer Geräte, etwa eines Ortsknotens.
  final List<String> peers;

  /// Adresse eines Meshtastic-Geräts. Leer: keins.
  final String lora;

  /// Adresse eines Funkmodems. Leer: keins.
  final String modem;

  /// Chats, an die zuletzt ein Hilferuf oder Lebenszeichen ging.
  final List<String> contacts;

  EmergencySettings copyWith({
    bool? enabled,
    bool? always,
    bool? lan,
    bool? bluetooth,
    bool? relay,
    List<String>? peers,
    String? lora,
    String? modem,
    List<String>? contacts,
  }) => EmergencySettings(
    enabled: enabled ?? this.enabled,
    always: always ?? this.always,
    lan: lan ?? this.lan,
    bluetooth: bluetooth ?? this.bluetooth,
    relay: relay ?? this.relay,
    peers: peers ?? this.peers,
    lora: lora ?? this.lora,
    modem: modem ?? this.modem,
    contacts: contacts ?? this.contacts,
  );

  static EmergencySettings fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return const EmergencySettings();
    List<String> texts(String key) => switch (json[key]) {
      final List<dynamic> list => list.whereType<String>().toList(),
      _ => const [],
    };
    String text(String key) => switch (json[key]) {
      final String value => value,
      _ => '',
    };
    return EmergencySettings(
      enabled: json['enabled'] == true,
      always: json['always'] == true,
      lan: json['lan'] != false,
      bluetooth: json['bluetooth'] != false,
      relay: json['relay'] != false,
      peers: texts('peers'),
      lora: text('lora'),
      modem: text('modem'),
      contacts: texts('contacts'),
    );
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'always': always,
    'lan': lan,
    'bluetooth': bluetooth,
    'relay': relay,
    'peers': peers,
    'lora': lora,
    'modem': modem,
    'contacts': contacts,
  };
}

/// Was der Nutzer am Aussehen und Verhalten einstellt.
@immutable
class AppSettings {
  const AppSettings({
    this.skinId = 'klar',
    this.accent = defaultAccent,
    this.themeMode = ThemeMode.system,
    this.notifications = true,
    this.channelsInChats = false,
    this.shareClipboard = false,
    this.autoClipboard = false,
    this.clipboardSeen,
    this.payments = false,
    this.ringtone = true,
    this.readReceipts = true,
    this.typingNotices = true,
    this.microphone,
    this.speaker,
    this.camera,
    this.recentEmojis = const [],
    this.emojiTone = 0,
    this.statusUntil,
    this.timedStatus = '',
    this.layout = const {},
    this.soundMixer = true,
    this.chooseSharedSound = true,
    this.gifs = false,
    this.callVolume = 1,
    this.personVolumes = const {},
    this.pushToTalk = false,
    this.callCues = true,
    this.shortcuts = defaultShortcuts,
    this.lockAfter,
    this.keepRunning = true,
    this.keepRunningTold = false,
    this.areas = const [],
    this.opensOnStart = false,
    this.lettersUntil,
    this.doorCircles = const [],
    this.homeApps = const [],
    this.emergency = const EmergencySettings(),
    this.dock = const DockSettings(),
  });

  static const defaultAccent = Color(0xFF2F6FED);

  /// Akzentfarben zur schnellen Auswahl.
  static const accents = [
    defaultAccent,
    Color(0xFF7C5CFF),
    Color(0xFFE0457B),
    Color(0xFFE8590C),
    Color(0xFF12A150),
    Color(0xFF0E9AA7),
    Color(0xFF4B5563),
  ];

  final String skinId;
  final Color accent;
  final ThemeMode themeMode;
  final bool notifications;

  /// Kanäle von Communities auch in der Chatliste zeigen.
  final bool channelsInChats;

  /// Zwischenablage mit den anderen eigenen Geräten austauschen.
  final bool shareClipboard;

  /// Alles Kopierte von selbst an die anderen eigenen Geräte schicken. Gilt nur
  /// zusammen mit [shareClipboard].
  final bool autoClipboard;

  /// Am Handy: Kennung des Inhalts der Zwischenablage, der schon behandelt ist.
  /// Der Inhalt selbst steht nirgends.
  final int? clipboardSeen;

  /// Geld anfordern und Gruppenkasse im Chat anbieten.
  final bool payments;

  /// Bei eingehenden Anrufen einen Ton spielen.
  final bool ringtone;

  /// Anderen zeigen, was man gelesen hat.
  final bool readReceipts;

  /// Anderen zeigen, dass man gerade schreibt.
  final bool typingNotices;

  /// Kennung des gewählten Mikrofons für Anrufe. `null`: wie im System.
  final String? microphone;

  /// Kennung des gewählten Lautsprechers für Anrufe. `null`: wie im System.
  final String? speaker;

  /// Kennung der gewählten Kamera für Anrufe. `null`: wie im System.
  final String? camera;

  /// Zuletzt benutzte Emojis, das neueste zuerst.
  final List<String> recentEmojis;

  /// Hautton für Emojis, 1 (hell) bis 5 (dunkel). 0: gelb.
  final int emojiTone;

  /// Wann der eigene Status wieder weggeht, in Millisekunden seit 1970.
  /// `null`: gar nicht.
  final int? statusUntil;

  /// Der Status, für den [statusUntil] gilt.
  final String timedStatus;

  /// Wo der Nutzer den Aufbau des Skins überstimmt, im selben Format wie
  /// der Abschnitt `layout` einer Skin-Datei. Leer heißt: wie im Skin.
  final Map<String, dynamic> layout;

  /// Lautstärke-Regler für Anruf und andere Programme anbieten.
  final bool soundMixer;

  /// Beim Teilen auswählen lassen, wessen Ton mitgeht.
  final bool chooseSharedSound;

  /// Suche nach GIFs und Stickern anbieten. Anfangs aus, weil die Suchworte an
  /// einen fremden Dienst gehen.
  final bool gifs;

  /// Lautstärke der Stimmen im Anruf, 0 bis 2. Bei 1 bleibt sie, wie sie ist.
  final double callVolume;

  /// Lautstärke einzelner Menschen in Anrufen nach Matrix-ID, 0 bis 2. Wer
  /// fehlt, ist so laut wie alle. Bleibt auf dem Gerät.
  final Map<String, double> personVolumes;

  /// Das Mikrofon ist nur offen, solange die Sprechtaste gehalten wird.
  final bool pushToTalk;

  /// Kurze Töne beim Kommen, Gehen und Stummschalten.
  final bool callCues;

  /// Belegte Tasten. Was fehlt, hat keine.
  final Map<QuickAction, KeyCombo> shortcuts;

  /// Nach wie vielen Sekunden im Hintergrund Simul sich sperrt. `null`: nie.
  final int? lockAfter;

  /// Am Rechner nach dem Schließen des Fensters weiterlaufen.
  final bool keepRunning;

  /// Ob der einmalige Hinweis darauf schon kam.
  final bool keepRunningTold;

  /// Bereiche, zu denen es Einstellungen gibt, in der Reihenfolge der Leiste.
  final List<AreaSettings> areas;

  /// Simul beginnt mit der Startseite statt mit den Chats.
  final bool opensOnStart;

  /// Bis wann angekommene Briefe schon gemeldet sind, in Millisekunden seit
  /// 1970. `null`: noch nie nachgesehen.
  final int? lettersUntil;

  /// Kreise von Menschen, denen man die offene Tür zeigt. Bleiben auf dem Gerät.
  final List<DoorCircle> doorCircles;

  /// Apps des Telefons, die auf der Startseite stehen, wenn Simul der
  /// Startbildschirm ist.
  final List<String> homeApps;

  final EmergencySettings emergency;

  /// Am Rechner: Simul am Bildschirmrand.
  final DockSettings dock;

  AreaSettings area(String id) =>
      areas.where((a) => a.id == id).firstOrNull ?? AreaSettings(id);

  /// Mit anderen Einstellungen für einen Bereich. Ein neuer kommt ans Ende.
  AppSettings withArea(AreaSettings value) => copyWith(
    areas: areas.any((a) => a.id == value.id)
        ? [for (final a in areas) a.id == value.id ? value : a]
        : [...areas, value],
  );

  AppSettings copyWith({
    String? skinId,
    Color? accent,
    ThemeMode? themeMode,
    bool? notifications,
    bool? channelsInChats,
    bool? shareClipboard,
    bool? autoClipboard,
    int? clipboardSeen,
    bool? payments,
    bool? ringtone,
    bool? readReceipts,
    bool? typingNotices,
    String? Function()? microphone,
    String? Function()? speaker,
    String? Function()? camera,
    List<String>? recentEmojis,
    int? emojiTone,
    int? Function()? statusUntil,
    String? timedStatus,
    Map<String, dynamic>? layout,
    bool? soundMixer,
    bool? chooseSharedSound,
    bool? gifs,
    double? callVolume,
    Map<String, double>? personVolumes,
    bool? pushToTalk,
    bool? callCues,
    Map<QuickAction, KeyCombo>? shortcuts,
    int? Function()? lockAfter,
    bool? keepRunning,
    bool? keepRunningTold,
    List<AreaSettings>? areas,
    bool? opensOnStart,
    int? Function()? lettersUntil,
    List<DoorCircle>? doorCircles,
    List<String>? homeApps,
    EmergencySettings? emergency,
    DockSettings? dock,
  }) => AppSettings(
    skinId: skinId ?? this.skinId,
    accent: accent ?? this.accent,
    themeMode: themeMode ?? this.themeMode,
    notifications: notifications ?? this.notifications,
    channelsInChats: channelsInChats ?? this.channelsInChats,
    shareClipboard: shareClipboard ?? this.shareClipboard,
    autoClipboard: autoClipboard ?? this.autoClipboard,
    clipboardSeen: clipboardSeen ?? this.clipboardSeen,
    payments: payments ?? this.payments,
    ringtone: ringtone ?? this.ringtone,
    readReceipts: readReceipts ?? this.readReceipts,
    typingNotices: typingNotices ?? this.typingNotices,
    microphone: microphone != null ? microphone() : this.microphone,
    speaker: speaker != null ? speaker() : this.speaker,
    camera: camera != null ? camera() : this.camera,
    recentEmojis: recentEmojis ?? this.recentEmojis,
    emojiTone: emojiTone ?? this.emojiTone,
    statusUntil: statusUntil != null ? statusUntil() : this.statusUntil,
    timedStatus: timedStatus ?? this.timedStatus,
    layout: layout ?? this.layout,
    soundMixer: soundMixer ?? this.soundMixer,
    chooseSharedSound: chooseSharedSound ?? this.chooseSharedSound,
    gifs: gifs ?? this.gifs,
    callVolume: callVolume ?? this.callVolume,
    personVolumes: personVolumes ?? this.personVolumes,
    pushToTalk: pushToTalk ?? this.pushToTalk,
    callCues: callCues ?? this.callCues,
    shortcuts: shortcuts ?? this.shortcuts,
    lockAfter: lockAfter != null ? lockAfter() : this.lockAfter,
    keepRunning: keepRunning ?? this.keepRunning,
    keepRunningTold: keepRunningTold ?? this.keepRunningTold,
    areas: areas ?? this.areas,
    opensOnStart: opensOnStart ?? this.opensOnStart,
    lettersUntil: lettersUntil != null ? lettersUntil() : this.lettersUntil,
    doorCircles: doorCircles ?? this.doorCircles,
    homeApps: homeApps ?? this.homeApps,
    emergency: emergency ?? this.emergency,
    dock: dock ?? this.dock,
  );

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    const fallback = AppSettings();
    Color accent = fallback.accent;
    try {
      if (json['accent'] != null) accent = parseColor(json['accent'], 'accent');
    } on FormatException {
      // Unlesbare Farbe: beim Standard bleiben.
    }
    return AppSettings(
      skinId: json['skin'] is String ? json['skin'] as String : fallback.skinId,
      accent: accent,
      themeMode:
          ThemeMode.values.asNameMap()[json['themeMode']] ?? fallback.themeMode,
      notifications: json['notifications'] is bool
          ? json['notifications'] as bool
          : fallback.notifications,
      channelsInChats: json['channelsInChats'] == true,
      shareClipboard: json['shareClipboard'] == true,
      autoClipboard: json['autoClipboard'] == true,
      clipboardSeen: json['clipboardSeen'] is int
          ? json['clipboardSeen'] as int
          : null,
      payments: json['payments'] == true,
      ringtone: json['ringtone'] != false,
      readReceipts: json['readReceipts'] != false,
      typingNotices: json['typingNotices'] != false,
      microphone: json['microphone'] is String
          ? json['microphone'] as String
          : null,
      speaker: json['speaker'] is String ? json['speaker'] as String : null,
      camera: json['camera'] is String ? json['camera'] as String : null,
      recentEmojis: switch (json['recentEmojis']) {
        final List<dynamic> list => list.whereType<String>().toList(),
        _ => const [],
      },
      emojiTone: switch (json['emojiTone']) {
        final int tone when tone >= 0 && tone <= 5 => tone,
        _ => 0,
      },
      statusUntil: json['statusUntil'] is int
          ? json['statusUntil'] as int
          : null,
      timedStatus: json['timedStatus'] is String
          ? json['timedStatus'] as String
          : '',
      layout: _readLayout(json['layout']),
      soundMixer: json['soundMixer'] != false,
      chooseSharedSound: json['chooseSharedSound'] != false,
      gifs: json['gifs'] == true,
      callVolume: switch (json['callVolume']) {
        final num volume when volume >= 0 && volume <= 2 => volume.toDouble(),
        _ => fallback.callVolume,
      },
      personVolumes: switch (json['personVolumes']) {
        final Map<String, dynamic> map => {
          for (final MapEntry(:key, :value) in map.entries)
            if (value is num && value >= 0 && value <= 2) key: value.toDouble(),
        },
        _ => const {},
      },
      pushToTalk: json['pushToTalk'] == true,
      callCues: json['callCues'] != false,
      shortcuts: switch (json['shortcuts']) {
        final Map<String, dynamic> map => {
          for (final action in QuickAction.values)
            action: ?KeyCombo.parse(map[action.name]),
        },
        _ => fallback.shortcuts,
      },
      lockAfter: switch (json['lockAfter']) {
        final int seconds when seconds >= 0 => seconds,
        _ => null,
      },
      keepRunning: json['keepRunning'] != false,
      keepRunningTold: json['keepRunningTold'] == true,
      areas: switch (json['areas']) {
        final List<dynamic> list =>
          list.map(AreaSettings.fromJson).nonNulls.toList(),
        _ => const [],
      },
      opensOnStart: json['opensOnStart'] == true,
      lettersUntil: json['lettersUntil'] is int
          ? json['lettersUntil'] as int
          : null,
      doorCircles: switch (json['doorCircles']) {
        final List<dynamic> list =>
          list.map(DoorCircle.fromJson).nonNulls.toList(),
        _ => const [],
      },
      homeApps: switch (json['homeApps']) {
        final List<dynamic> list => list.whereType<String>().toList(),
        _ => const [],
      },
      emergency: EmergencySettings.fromJson(json['emergency']),
      dock: DockSettings.fromJson(json['dock']),
    );
  }

  /// Übernimmt nur, was sich als Aufbau lesen lässt.
  static Map<String, dynamic> _readLayout(Object? value) {
    if (value is! Map<String, dynamic>) return const {};
    final result = <String, dynamic>{};
    for (final entry in value.entries) {
      try {
        SkinLayout.fromJson({entry.key: entry.value});
        result[entry.key] = entry.value;
      } on FormatException {
        // Unlesbare Angabe: hier gilt der Skin.
      }
    }
    return result;
  }

  Map<String, dynamic> toJson() => {
    'skin': skinId,
    'accent': colorToHex(accent),
    'themeMode': themeMode.name,
    'notifications': notifications,
    'channelsInChats': channelsInChats,
    'shareClipboard': shareClipboard,
    'autoClipboard': autoClipboard,
    'clipboardSeen': ?clipboardSeen,
    'payments': payments,
    'ringtone': ringtone,
    'readReceipts': readReceipts,
    'typingNotices': typingNotices,
    'microphone': ?microphone,
    'speaker': ?speaker,
    'camera': ?camera,
    'recentEmojis': recentEmojis,
    'emojiTone': emojiTone,
    'statusUntil': ?statusUntil,
    if (statusUntil != null) 'timedStatus': timedStatus,
    'layout': layout,
    'soundMixer': soundMixer,
    'chooseSharedSound': chooseSharedSound,
    'gifs': gifs,
    'callVolume': callVolume,
    if (personVolumes.isNotEmpty) 'personVolumes': personVolumes,
    'pushToTalk': pushToTalk,
    'callCues': callCues,
    'shortcuts': {
      for (final MapEntry(:key, :value) in shortcuts.entries)
        key.name: value.toString(),
    },
    'lockAfter': ?lockAfter,
    'keepRunning': keepRunning,
    'keepRunningTold': keepRunningTold,
    'areas': [for (final area in areas) area.toJson()],
    'opensOnStart': opensOnStart,
    'lettersUntil': ?lettersUntil,
    'doorCircles': [for (final circle in doorCircles) circle.toJson()],
    if (homeApps.isNotEmpty) 'homeApps': homeApps,
    'emergency': emergency.toJson(),
    'dock': dock.toJson(),
  };
}

/// Ablage der Einstellungen. Tests ersetzen sie durch eine im Speicher.
abstract interface class SettingsStore {
  Future<String?> read();
  Future<void> write(String value);
}

class FileSettingsStore implements SettingsStore {
  const FileSettingsStore(this.file);

  final File file;

  @override
  Future<String?> read() async =>
      await file.exists() ? await file.readAsString() : null;

  @override
  Future<void> write(String value) async {
    await file.parent.create(recursive: true);
    await file.writeAsString(value);
  }
}

final settingsStoreProvider = FutureProvider<SettingsStore>((ref) async {
  final dir = await ref.watch(appDirProvider.future);
  return FileSettingsStore(File('${dir.path}/settings.json'));
});

/// Die Einstellungen. Bis die Datei gelesen ist, gilt der Standard.
class SettingsController extends Notifier<AppSettings> {
  /// Fertig, sobald die Datei gelesen ist oder feststeht, dass es nicht geht.
  late Future<void> loaded;

  @override
  AppSettings build() {
    loaded = _load();
    return const AppSettings();
  }

  Future<void> _load() async {
    try {
      final raw = await (await ref.read(settingsStoreProvider.future)).read();
      if (raw == null || !ref.mounted) return;
      state = AppSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      // Unlesbare Einstellungen: beim Standard bleiben.
    }
  }

  /// Der jetzige Stand, auch für den, der ihn nicht beobachtet.
  AppSettings get current => state;

  Future<void> change(AppSettings value) async {
    state = value;
    try {
      final store = await ref.read(settingsStoreProvider.future);
      await store.write(jsonEncode(value.toJson()));
    } catch (_) {
      // Gilt dann nur bis zum nächsten Start.
    }
  }
}

final settingsProvider = NotifierProvider<SettingsController, AppSettings>(
  SettingsController.new,
);

/// Ein Skin aus einer Datei des Nutzers, oder der Grund, warum er nicht lädt.
class UserSkinFile {
  const UserSkinFile(this.fileName, {this.skin, this.error});

  final String fileName;
  final Skin? skin;
  final String? error;
}

/// Ordner, in dem eigene Skins als JSON-Dateien liegen.
final skinDirProvider = FutureProvider<Directory>((ref) async {
  final dir = await ref.watch(appDirProvider.future);
  return Directory('${dir.path}/skins');
});

/// Liest einen Skin aus dem Text einer Datei. Gründe stehen auf Deutsch in
/// der [FormatException].
Skin parseSkin(String text) => Skin.fromJson(parseUserJson(text));

/// Eigene Skins aus dem Skin-Ordner.
final userSkinFilesProvider = FutureProvider<List<UserSkinFile>>((ref) async {
  final dir = await ref.watch(skinDirProvider.future);
  final result = <UserSkinFile>[];
  for (final file in userJsonFiles(dir)) {
    final name = file.uri.pathSegments.last;
    try {
      final skin = parseSkin(readUserFile(file));
      if (Skin.builtIn.any((s) => s.id == skin.id) ||
          result.any((r) => r.skin?.id == skin.id)) {
        throw FormatException('Die id „${skin.id}“ ist schon vergeben.');
      }
      result.add(UserSkinFile(name, skin: skin));
    } on FormatException catch (e) {
      result.add(UserSkinFile(name, error: e.message));
    } catch (_) {
      result.add(UserSkinFile(name, error: 'Datei ist nicht lesbar.'));
    }
  }
  return result;
});

/// Alle wählbaren Skins: die eingebauten und die eigenen.
final skinsProvider = Provider<List<Skin>>((ref) {
  final own = ref.watch(userSkinFilesProvider).value ?? const [];
  return [...Skin.builtIn, ...own.map((f) => f.skin).nonNulls];
});

/// Der gewählte Skin, wie er in der Datei steht. Fehlt er (Datei gelöscht),
/// gilt der Standard.
final chosenSkinProvider = Provider<Skin>((ref) {
  final id = ref.watch(settingsProvider.select((s) => s.skinId));
  final skins = ref.watch(skinsProvider);
  return skins.where((s) => s.id == id).firstOrNull ?? Skin.klar;
});

/// Der Skin, den die Oberfläche benutzt: der gewählte, mit dem Aufbau, den
/// der Nutzer in den Einstellungen überstimmt hat. Am Bildschirmrand steht die
/// Liste außen und zeigt je Chat nur eine Zeile.
final activeSkinProvider = Provider<Skin>((ref) {
  final skin = ref.watch(chosenSkinProvider);
  final docked = ref.watch(dockedProvider);
  final layout = {
    ...ref.watch(settingsProvider.select((s) => s.layout)),
    if (docked != null) ...{
      'shell': 'split',
      'listSide': docked.edge.name,
      'listWidth': docked.listWidth,
      'chatTile': 'compact',
    },
  };
  if (layout.isEmpty) return skin;
  return skin.withLayout(SkinLayout.fromJson(layout, base: skin.layout));
});
