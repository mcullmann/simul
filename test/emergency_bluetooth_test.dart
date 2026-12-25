import 'dart:async';
import 'dart:typed_data';

import 'package:bluetooth_low_energy/bluetooth_low_energy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/emergency/bluetooth.dart';

import 'support/fakes.dart';

class _Peer implements Peripheral, Central {
  _Peer(int n) : uuid = UUID.short(n);

  @override
  final UUID uuid;
}

class _Write implements GATTWriteRequest {
  _Write(this.value);

  @override
  int get offset => 0;
  @override
  final Uint8List value;
}

/// Verbindet das suchende Gerät mit dem gefundenen, ohne Funk.
class _Air {
  _Air({required this.writeLength, required this.notifyLength});

  final int writeLength;
  final int notifyLength;
  final seen = _Peer(0x1001);
  final seeker = _Peer(0x1002);
  late final central = _Central(this);
  late final peripheral = _Peripheral(this);
  GATTService? service;
  bool advertising = false;
  int connects = 0;
  int disconnects = 0;
  int longest = 0;
}

class _Central implements CentralManager {
  _Central(this.air);

  final _Air air;
  final states =
      StreamController<BluetoothLowEnergyStateChangedEventArgs>.broadcast();
  final found = StreamController<DiscoveredEventArgs>.broadcast();
  final connections =
      StreamController<PeripheralConnectionStateChangedEventArgs>.broadcast();
  final notified =
      StreamController<GATTCharacteristicNotifiedEventArgs>.broadcast();
  bool searching = false;

  @override
  BluetoothLowEnergyState state = BluetoothLowEnergyState.poweredOn;
  @override
  Stream<BluetoothLowEnergyStateChangedEventArgs> get stateChanged =>
      states.stream;
  @override
  Stream<DiscoveredEventArgs> get discovered => found.stream;
  @override
  Stream<PeripheralConnectionStateChangedEventArgs>
  get connectionStateChanged => connections.stream;
  @override
  Stream<GATTCharacteristicNotifiedEventArgs> get characteristicNotified =>
      notified.stream;

  @override
  Future<void> startDiscovery({List<UUID>? serviceUUIDs}) async {
    expect(serviceUUIDs, [emergencyService]);
    searching = true;
    if (air.advertising) {
      found.add(DiscoveredEventArgs(air.seen, -60, Advertisement()));
    }
  }

  @override
  Future<void> stopDiscovery() async => searching = false;

  @override
  Future<void> connect(Peripheral peripheral) async {
    expect(searching, isFalse);
    air.connects++;
  }

  @override
  Future<void> disconnect(Peripheral peripheral) async => air.disconnects++;

  @override
  Future<List<GATTService>> discoverGATT(Peripheral peripheral) async => [
    air.service!,
  ];

  @override
  Future<int> getMaximumWriteLength(
    Peripheral peripheral, {
    required GATTCharacteristicWriteType type,
  }) async => air.writeLength;

  @override
  Future<void> writeCharacteristic(
    Peripheral peripheral,
    GATTCharacteristic characteristic, {
    required Uint8List value,
    required GATTCharacteristicWriteType type,
  }) async {
    expect(value.length, lessThanOrEqualTo(air.writeLength));
    await Future<void>.delayed(const Duration(milliseconds: 1));
    air.peripheral.writes.add(
      GATTCharacteristicWriteRequestedEventArgs(
        air.seeker,
        characteristic,
        _Write(value),
      ),
    );
  }

  @override
  Future<void> setCharacteristicNotifyState(
    Peripheral peripheral,
    GATTCharacteristic characteristic, {
    required bool state,
  }) async {
    air.peripheral.subscribed.add(
      GATTCharacteristicNotifyStateChangedEventArgs(
        air.seeker,
        characteristic,
        state,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Peripheral implements PeripheralManager {
  _Peripheral(this.air);

  final _Air air;
  final writes =
      StreamController<GATTCharacteristicWriteRequestedEventArgs>.broadcast();
  final subscribed =
      StreamController<
        GATTCharacteristicNotifyStateChangedEventArgs
      >.broadcast();

  @override
  BluetoothLowEnergyState state = BluetoothLowEnergyState.poweredOn;
  @override
  Stream<BluetoothLowEnergyStateChangedEventArgs> get stateChanged =>
      const Stream.empty();
  // Wie unter iOS.
  @override
  Stream<CentralConnectionStateChangedEventArgs> get connectionStateChanged =>
      throw UnsupportedError('nicht hier');
  @override
  Stream<GATTCharacteristicWriteRequestedEventArgs>
  get characteristicWriteRequested => writes.stream;
  @override
  Stream<GATTCharacteristicNotifyStateChangedEventArgs>
  get characteristicNotifyStateChanged => subscribed.stream;

  @override
  Future<void> addService(GATTService service) async => air.service = service;
  @override
  Future<void> removeAllServices() async => air.service = null;

  @override
  Future<void> startAdvertising(Advertisement advertisement) async {
    expect(advertisement.name, isNull);
    expect(advertisement.serviceUUIDs, [emergencyService]);
    air.advertising = true;
  }

  @override
  Future<void> stopAdvertising() async => air.advertising = false;
  @override
  Future<int> getMaximumNotifyLength(Central central) async => air.notifyLength;
  @override
  Future<void> respondWriteRequest(GATTWriteRequest request) async {}

  @override
  Future<void> notifyCharacteristic(
    Central central,
    GATTCharacteristic characteristic, {
    required Uint8List value,
  }) async {
    expect(value.length, lessThanOrEqualTo(air.notifyLength));
    air.central.notified.add(
      GATTCharacteristicNotifiedEventArgs(air.seen, characteristic, value),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Ein Kern, der auf jeder Verbindung sofort spricht, wie der echte.
class _TalkingCore extends FakeCore {
  _TalkingCore(this.says);

  final List<Uint8List> says;
  final List<Uint8List> heard = [];
  final links = <int, StreamController<Uint8List>>{};

  @override
  Stream<Uint8List> runEmergencyLink(int id) {
    final link = links[id] = StreamController<Uint8List>();
    says.forEach(link.add);
    return link.stream;
  }

  @override
  Future<void> feedEmergencyLink(int id, Uint8List frame) async =>
      heard.add(frame);

  @override
  void closeEmergencyLink(int id) => links.remove(id)?.close();
}

Uint8List _bytes(int length, int seed) =>
    Uint8List.fromList(List.generate(length, (i) => (i * 7 + seed) & 0xff));

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 300));

void main() {
  test('Rahmen überstehen das Zerlegen bei jeder Länge', () {
    for (final length in [0, 1, 18, 19, 20, 38, 500, maxLinkFrame]) {
      for (final size in [20, 185, 512]) {
        final frame = _bytes(length, 3);
        final joiner = FrameJoiner();
        final pieces = splitFrame(frame, size).toList();
        expect(pieces.every((p) => p.length <= size), isTrue);
        final done = pieces.map(joiner.add).toList();
        expect(done.last, frame);
        expect(done.take(done.length - 1).nonNulls, isEmpty);
        // Danach geht es von vorn los.
        expect(joiner.add(Uint8List.fromList([0, 9])), [9]);
      }
    }
  });

  test('wer endlos sendet, wird abgewiesen', () {
    final joiner = FrameJoiner();
    final piece = Uint8List(500)..[0] = 1;
    expect(() {
      for (var i = 0; i < 4; i++) {
        joiner.add(piece);
      }
    }, throwsFormatException);
  });

  test(
    'zwei Geräte finden sich und tauschen Rahmen in beide Richtungen',
    () async {
      // Je kleiner die Stücke, desto mehr davon sind zugleich unterwegs.
      final air = _Air(writeLength: 20, notifyLength: 182);
      final one = _TalkingCore([_bytes(40, 1), _bytes(1100, 2), _bytes(5, 3)]);
      final two = _TalkingCore([_bytes(60, 4), _bytes(900, 5)]);
      final seen = BluetoothLinks(
        two,
        _Central(_Air(writeLength: 20, notifyLength: 20)),
        air.peripheral,
      );
      await seen.start();
      final seeker = BluetoothLinks(one, air.central, null);
      await seeker.start();
      await _settle();
      await _settle();

      expect(seeker.state.value, BluetoothState.searching);
      expect(air.connects, 1);
      expect(two.heard, one.says);
      expect(one.heard, two.says);

      // Reißt die Verbindung ab, erfährt es der Kern.
      air.central.connections.add(
        PeripheralConnectionStateChangedEventArgs(
          air.seen,
          ConnectionState.disconnected,
        ),
      );
      await _settle();
      expect(one.links, isEmpty);

      // Gleich danach verbindet es sich nicht wieder.
      air.central.found.add(
        DiscoveredEventArgs(air.seen, -60, Advertisement()),
      );
      await _settle();
      expect(air.connects, 1);

      await seeker.dispose();
      await seen.dispose();
      expect(air.advertising, isFalse);
      expect(two.links, isEmpty);
    },
  );

  test('beendet der Kern die Verbindung, trennt sich das Gerät', () async {
    final air = _Air(writeLength: 100, notifyLength: 100);
    final seen = BluetoothLinks(
      _TalkingCore([_bytes(5, 1)]),
      _Central(_Air(writeLength: 20, notifyLength: 20)),
      air.peripheral,
    );
    await seen.start();
    final core = _TalkingCore([_bytes(5, 2)]);
    final seeker = BluetoothLinks(core, air.central, null);
    await seeker.start();
    await _settle();
    expect(core.links, hasLength(1));
    await core.links.values.single.close();
    await _settle();
    expect(air.disconnects, 1);
    await seeker.dispose();
    await seen.dispose();
  });

  test('ausgeschaltetes Bluetooth sucht nicht und fängt später an', () async {
    final air = _Air(writeLength: 100, notifyLength: 100);
    air.central.state = BluetoothLowEnergyState.poweredOff;
    final links = BluetoothLinks(_TalkingCore([]), air.central, null);
    await links.start();
    expect(links.state.value, BluetoothState.off);
    expect(air.central.searching, isFalse);
    air.central.state = BluetoothLowEnergyState.poweredOn;
    air.central.states.add(
      BluetoothLowEnergyStateChangedEventArgs(
        BluetoothLowEnergyState.poweredOn,
      ),
    );
    await _settle();
    expect(links.state.value, BluetoothState.searching);
    expect(air.central.searching, isTrue);
    await links.dispose();
    expect(air.central.searching, isFalse);
  });
}
