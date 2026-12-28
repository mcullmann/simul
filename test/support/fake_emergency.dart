import 'dart:async';
import 'dart:typed_data';

import 'package:messenger/src/core/messenger_core.dart';
import 'package:messenger/src/emergency/bluetooth.dart';

/// Der Teil der Kern-Attrappe für den Notfall-Betrieb.
mixin FakeEmergency implements MessengerCore {
  /// Was der Kern zuletzt eingestellt bekam, in dieser Reihenfolge.
  final List<EmergencySetup> setups = [];

  /// Gesendete Rufe als (Raum, Text, Dringlichkeit).
  final List<(String, String, Urgency)> urgent = [];
  final Set<String> refusesUrgent = {};
  EmergencyStatusInfo emergency = emergencyStatus();
  final _emergencyUpdates = StreamController<void>.broadcast();
  List<String> waiting = [];
  final List<String> exported = [];
  final List<String> imported = [];
  int newPackets = 0;
  List<String> codes = [];

  void setEmergency(EmergencyStatusInfo value) {
    emergency = value;
    _emergencyUpdates.add(null);
  }

  @override
  Future<void> configureEmergency(EmergencySetup setup) async =>
      setups.add(setup);

  @override
  Stream<EmergencyStatusInfo> watchEmergency() async* {
    yield emergency;
    await for (final _ in _emergencyUpdates.stream) {
      yield emergency;
    }
  }

  @override
  Future<void> sendUrgent(String roomId, String text, Urgency urgency) async {
    if (refusesUrgent.contains(roomId)) {
      throw const CoreException('Das ging nicht');
    }
    urgent.add((roomId, text, urgency));
  }

  @override
  Future<int> exportPackets(String path) async {
    exported.add(path);
    return waiting.length;
  }

  @override
  Future<int> importPackets(String path) async {
    imported.add(path);
    return newPackets;
  }

  @override
  Future<List<String>> waitingPackets() async => waiting;

  @override
  Future<int> importPacketText(String text) async {
    imported.add(text);
    return newPackets;
  }

  @override
  Future<List<String>> readQrCodes(
    int width,
    int height,
    Uint8List luma,
  ) async => codes;

  @override
  Stream<Uint8List> runEmergencyLink(int id) => const Stream.empty();

  @override
  Future<void> feedEmergencyLink(int id, Uint8List frame) async {}

  @override
  void closeEmergencyLink(int id) {}
}

EmergencyStatusInfo emergencyStatus({
  bool? online = true,
  bool enabled = true,
  bool running = false,
  List<EmergencyWayInfo> ways = const [],
  int foreign = 0,
  List<String> addresses = const [],
  List<ReadinessInfo> rooms = const [],
}) => EmergencyStatusInfo(
  enabled: enabled,
  online: online,
  running: running,
  ways: ways,
  ownPackets: 0,
  foreignPackets: foreign,
  addresses: addresses,
  rooms: rooms,
);

/// Ein Gerät ohne Bluetooth.
class NoBluetooth implements BluetoothRadio {
  bool allowed = true;
  int asked = 0;

  @override
  Future<bool> allow() async {
    asked++;
    return allowed;
  }

  @override
  BluetoothLinks? open(MessengerCore core) => null;
}
