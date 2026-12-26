import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/session_controller.dart';
import '../chat/chat_providers.dart';
import '../core/messenger_core.dart';
import '../settings/settings.dart';
import 'bluetooth.dart';

/// Längere Texte gehen nur über den Server. Gezählt in Byte.
const maxEmergencyText = 600;

final bluetoothRadioProvider = Provider<BluetoothRadio>(
  (ref) => const DeviceBluetooth(),
);

/// Der Zustand des Notfall-Betriebs. `null`, solange er nicht bekannt ist.
final emergencyStatusProvider = StreamProvider<EmergencyStatusInfo>((ref) {
  if (ref.watch(sessionProvider).value == null) return const Stream.empty();
  return ref.watch(coreProvider).watchEmergency();
});

/// Ob Nachrichten gerade an einem ausgefallenen Server vorbei gehen.
final serverDownProvider = Provider<bool>((ref) {
  final status = ref.watch(emergencyStatusProvider).value;
  return status != null && status.running && status.online == false;
});

/// Wie Bluetooth gerade steht. `null`: Es wird nicht gebraucht.
final bluetoothStateProvider = NotifierProvider<_Bluetooth, BluetoothState?>(
  _Bluetooth.new,
);

class _Bluetooth extends Notifier<BluetoothState?> {
  @override
  BluetoothState? build() {
    final wanted = ref.watch(
      settingsProvider.select((s) => s.emergency.bluetooth),
    );
    final running = ref.watch(
      emergencyStatusProvider.select((s) => s.value?.running ?? false),
    );
    if (!wanted || !running) return null;
    final links = ref.read(bluetoothRadioProvider).open(ref.read(coreProvider));
    if (links == null) return BluetoothState.missing;
    links.state.addListener(() => state = links.state.value);
    ref.onDispose(() => unawaited(links.dispose()));
    unawaited(links.start());
    return BluetoothState.off;
  }
}

const _channel = MethodChannel('app.simul/emergency');

/// Gibt dem Kern die Einstellungen und hält die Wege am Leben, die dieses
/// Gerät selbst bedient.
final emergencyRunnerProvider = Provider<void>((ref) {
  if (ref.watch(sessionProvider).value == null) return;
  final lan = ref.watch(settingsProvider.select((s) => s.emergency)).lan;
  final core = ref.watch(coreProvider);
  unawaited(() async {
    // Der Standard ist aus. Käme er vor den gelesenen Einstellungen an, würde
    // sich das Gerät bei allen abmelden.
    await ref.read(settingsProvider.notifier).loaded;
    if (!ref.mounted) return;
    final chosen = ref.read(settingsProvider).emergency;
    try {
      await core.configureEmergency(
        EmergencySetup(
          enabled: chosen.enabled,
          always: chosen.always,
          lan: chosen.lan,
          relay: chosen.relay,
          peers: chosen.peers,
          lora: chosen.lora,
          modem: chosen.modem,
        ),
      );
    } on CoreException {
      // Nur kurz nach dem Abmelden, dann gibt es nichts einzustellen.
    }
  }());
  ref.watch(bluetoothStateProvider);
  final nearby = ref.watch(
    emergencyStatusProvider.select((s) => lan && (s.value?.running ?? false)),
  );
  if (Platform.isAndroid) {
    unawaited(_channel.invokeMethod<void>('listenNearby', nearby));
  }
});

/// Ein Chat und wie viele darin ohne Server erreichbar wären.
typedef ReadyChat = ({RoomInfo room, List<String> ready, int people});

/// Die Chats, die für einen Ausfall infrage kommen, nach Namen geordnet.
final readyChatsProvider = Provider.autoDispose<List<ReadyChat>>((ref) {
  final rooms = {
    for (final room in ref.watch(roomsProvider).value ?? const <RoomInfo>[])
      room.id: room,
  };
  return [
    for (final chat
        in ref.watch(emergencyStatusProvider).value?.rooms ??
            const <ReadinessInfo>[])
      if (rooms[chat.roomId] case final room?)
        (room: room, ready: chat.ready, people: chat.people),
  ]..sort(
    (a, b) => a.room.name.toLowerCase().compareTo(b.room.name.toLowerCase()),
  );
});

String wayName(EmergencyWay way) => switch (way) {
  EmergencyWay.own => 'dieses Gerät',
  EmergencyWay.lan => 'WLAN',
  EmergencyWay.bluetooth => 'Bluetooth',
  EmergencyWay.lora => 'LoRa-Funk',
  EmergencyWay.modem => 'Funkmodem',
  EmergencyWay.file => 'Datei',
  EmergencyWay.code => 'Code',
};

/// Die Texte der QR-Codes in einem Foto.
Future<List<String>> qrCodesIn(MessengerCore core, String path) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(
    await File(path).readAsBytes(),
  );
  final descriptor = await ui.ImageDescriptor.encoded(buffer);
  final longest = descriptor.width > descriptor.height
      ? descriptor.width
      : descriptor.height;
  // Mehr braucht kein Code, und das Suchen bleibt schnell.
  final scale = longest > 1600 ? 1600 / longest : 1.0;
  final codec = await descriptor.instantiateCodec(
    targetWidth: (descriptor.width * scale).round(),
  );
  final image = (await codec.getNextFrame()).image;
  final pixels = (await image.toByteData())!;
  final luma = Uint8List(image.width * image.height);
  for (var i = 0; i < luma.length; i++) {
    final r = pixels.getUint8(i * 4);
    final g = pixels.getUint8(i * 4 + 1);
    final b = pixels.getUint8(i * 4 + 2);
    luma[i] = (r * 299 + g * 587 + b * 114) ~/ 1000;
  }
  final (width, height) = (image.width, image.height);
  image.dispose();
  codec.dispose();
  descriptor.dispose();
  buffer.dispose();
  return core.readQrCodes(width, height, luma);
}
