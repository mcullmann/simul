import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:bluetooth_low_energy/bluetooth_low_energy.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;

import '../core/messenger_core.dart';

/// Woran sich Geräte mit Simul erkennen.
final emergencyService = UUID.fromString(
  '6d1f0001-51a1-4b8e-9c2a-73696d756c01',
);

/// Hierhin schreibt, wer die Verbindung aufgebaut hat.
final emergencyInbox = UUID.fromString('6d1f0002-51a1-4b8e-9c2a-73696d756c01');

/// Hierüber antwortet das andere Gerät.
final emergencyOutbox = UUID.fromString('6d1f0003-51a1-4b8e-9c2a-73696d756c01');

/// Größer wird kein Rahmen des Abgleichs.
const maxLinkFrame = 1100;

/// Zerlegt [frame] in Stücke von höchstens [size] Byte. Das erste Byte jedes
/// Stücks sagt, ob noch eins folgt.
Iterable<Uint8List> splitFrame(Uint8List frame, int size) sync* {
  final room = size - 1;
  for (var start = 0; ; start += room) {
    final end = math.min(start + room, frame.length);
    final last = end == frame.length;
    yield Uint8List(end - start + 1)
      ..[0] = last ? 0 : 1
      ..setRange(1, end - start + 1, frame, start);
    if (last) return;
  }
}

/// Setzt solche Stücke wieder zusammen.
class FrameJoiner {
  final _parts = BytesBuilder(copy: false);

  /// Ein fertiger Rahmen, sobald sein letztes Stück da ist.
  Uint8List? add(Uint8List piece) {
    if (piece.isEmpty) return null;
    _parts.add(Uint8List.sublistView(piece, 1));
    if (_parts.length > maxLinkFrame) {
      throw const FormatException('Rahmen zu lang');
    }
    return piece[0] == 0 ? _parts.takeBytes() : null;
  }
}

enum BluetoothState {
  /// Bluetooth ist ausgeschaltet oder noch nicht bereit.
  off,

  /// Dieses Gerät hat kein Bluetooth LE.
  missing,

  /// Simul darf es nicht benutzen.
  forbidden,
  searching,
}

/// Findet Geräte mit Simul in der Nähe und gleicht über Bluetooth LE mit ihnen
/// ab. Jedes Gerät sucht und lässt sich zugleich finden, soweit das System es
/// zulässt. Bauen zwei Geräte die Verbindung doppelt auf, beendet der Kern eine.
class BluetoothLinks {
  BluetoothLinks(this._core, this._central, this._peripheral);

  static int _nextId = 1;
  static const _maxLinks = 4;
  static const _searchFor = Duration(seconds: 12);
  static const _pause = Duration(seconds: 18);

  /// So lange bleibt ein Gerät nach dem Ende einer Verbindung in Ruhe.
  static const _rest = Duration(minutes: 2);

  final MessengerCore _core;
  final CentralManager _central;

  /// Fehlt, wo das System sich nicht finden lassen kann.
  final PeripheralManager? _peripheral;

  final state = ValueNotifier(BluetoothState.off);
  final _listening = <StreamSubscription<void>>[];
  final _outgoing = <UUID, _Link>{};
  final _incoming = <UUID, _Link>{};
  final _resting = <UUID, DateTime>{};

  /// Beim Zurückschreiben muss es dasselbe Merkmal sein wie beim Anmelden.
  final _outbox = GATTCharacteristic.mutable(
    uuid: emergencyOutbox,
    properties: [GATTCharacteristicProperty.notify],
    permissions: [GATTCharacteristicPermission.read],
    descriptors: [],
  );
  Timer? _timer;
  bool _searching = false;
  bool _visible = false;
  bool _connecting = false;
  bool _closed = false;

  Future<void> start() async {
    _listen(_central.stateChanged, (_) => unawaited(_update()));
    _listen(_central.discovered, (e) => unawaited(_found(e.peripheral)));
    _listen(_central.connectionStateChanged, (e) {
      if (e.state == ConnectionState.disconnected) {
        _outgoing[e.peripheral.uuid]?.close();
      }
    });
    _listen(_central.characteristicNotified, (e) {
      if (e.characteristic.uuid == emergencyOutbox) {
        _outgoing[e.peripheral.uuid]?.receive(e.value);
      }
    });
    if (_peripheral case final peripheral?) {
      _listen(peripheral.stateChanged, (_) => unawaited(_update()));
      _listen(peripheral.characteristicNotifyStateChanged, (e) {
        if (e.characteristic.uuid != emergencyOutbox) return;
        _incoming[e.central.uuid]?.close();
        if (e.state) _answer(e.central);
      });
      _listen(peripheral.characteristicWriteRequested, (e) async {
        await _quietly(() => peripheral.respondWriteRequest(e.request));
        if (e.characteristic.uuid == emergencyInbox) {
          _incoming[e.central.uuid]?.receive(e.request.value);
        }
      });
      // Meldet nicht jedes System. Sonst merkt es der Kern an der Stille.
      try {
        _listen(peripheral.connectionStateChanged, (e) {
          if (e.state == ConnectionState.disconnected) {
            _incoming[e.central.uuid]?.close();
          }
        });
      } on UnsupportedError {
        // Siehe oben.
      }
    }
    await _update();
  }

  void _listen<T>(Stream<T> stream, void Function(T event) onEvent) =>
      _listening.add(stream.listen(onEvent, onError: (_) {}));

  Future<void> _update() async {
    if (_closed) return;
    state.value = switch (_central.state) {
      BluetoothLowEnergyState.poweredOn => BluetoothState.searching,
      BluetoothLowEnergyState.unauthorized => BluetoothState.forbidden,
      BluetoothLowEnergyState.unsupported => BluetoothState.missing,
      _ => BluetoothState.off,
    };
    if (state.value != BluetoothState.searching) {
      _timer?.cancel();
      _timer = null;
      _searching = false;
      _visible = false;
      return;
    }
    if (_timer == null) unawaited(_search());
    if (_peripheral case final peripheral?
        when !_visible && peripheral.state == .poweredOn) {
      _visible = true;
      if (!await _quietly(() => _showUp(peripheral))) _visible = false;
    }
  }

  Future<void> _showUp(PeripheralManager peripheral) async {
    await peripheral.removeAllServices();
    await peripheral.addService(
      GATTService(
        uuid: emergencyService,
        isPrimary: true,
        includedServices: [],
        characteristics: [
          GATTCharacteristic.mutable(
            uuid: emergencyInbox,
            properties: [GATTCharacteristicProperty.write],
            permissions: [GATTCharacteristicPermission.write],
            descriptors: [],
          ),
          _outbox,
        ],
      ),
    );
    // Kein Name und keine Kennung: Wer mithört, erfährt nur, dass hier ein
    // Gerät mit Simul ist.
    await peripheral.startAdvertising(
      Advertisement(serviceUUIDs: [emergencyService]),
    );
  }

  /// Sucht mit Pausen, das schont den Akku.
  Future<void> _search() async {
    _timer = Timer(_searchFor + _pause, () => unawaited(_search()));
    if (_connecting) return;
    // Vorher gesetzt: Das erste Gerät meldet sich womöglich sofort.
    _searching = true;
    final started = await _quietly(
      () => _central.startDiscovery(serviceUUIDs: [emergencyService]),
    );
    if (!started) _searching = false;
    if (_closed) return _stopSearch();
    Timer(_searchFor, () => unawaited(_stopSearch()));
  }

  Future<void> _stopSearch() async {
    if (!_searching) return;
    _searching = false;
    await _quietly(_central.stopDiscovery);
  }

  Future<void> _found(Peripheral peripheral) async {
    final id = peripheral.uuid;
    final now = DateTime.now();
    _resting.removeWhere((_, until) => until.isBefore(now));
    if (_closed ||
        _connecting ||
        _outgoing.length >= _maxLinks ||
        _outgoing.containsKey(id) ||
        _resting.containsKey(id)) {
      return;
    }
    _connecting = true;
    _resting[id] = now.add(_rest);
    // Manche Geräte können nicht zugleich suchen und verbinden.
    await _stopSearch();
    final connected = await _quietly(
      () => _connect(peripheral).timeout(const Duration(seconds: 30)),
    );
    _connecting = false;
    if (!connected || _closed) {
      _outgoing[id]?.close();
      await _quietly(() => _central.disconnect(peripheral));
    }
  }

  Future<void> _connect(Peripheral peripheral) async {
    await _central.connect(peripheral);
    if (Platform.isAndroid) {
      await _quietly(() => _central.requestMTU(peripheral, mtu: 517));
    }
    final services = await _central.discoverGATT(peripheral);
    final own = services.firstWhere((s) => s.uuid == emergencyService);
    GATTCharacteristic find(UUID uuid) =>
        own.characteristics.firstWhere((c) => c.uuid == uuid);
    final inbox = find(emergencyInbox);
    final size = await _central.getMaximumWriteLength(
      peripheral,
      // Mit Bestätigung meldet iOS eine Länge, die das Gerät erst zerlegt.
      type: GATTCharacteristicWriteType.withoutResponse,
    );
    if (_closed) return;
    // Vorher nimmt das andere Gerät nichts an.
    final accepted = Completer<void>();
    _open(
      _outgoing,
      peripheral.uuid,
      Future.value(size),
      (piece) async {
        await accepted.future;
        await _central.writeCharacteristic(
          peripheral,
          inbox,
          value: piece,
          type: GATTCharacteristicWriteType.withResponse,
        );
      },
      onClose: () {
        _resting[peripheral.uuid] = DateTime.now().add(_rest);
        unawaited(_quietly(() => _central.disconnect(peripheral)));
      },
    );
    await _central.setCharacteristicNotifyState(
      peripheral,
      find(emergencyOutbox),
      state: true,
    );
    accepted.complete();
  }

  void _answer(Central central) {
    if (_closed) return;
    final peripheral = _peripheral!;
    _open(
      _incoming,
      central.uuid,
      peripheral.getMaximumNotifyLength(central),
      (piece) =>
          peripheral.notifyCharacteristic(central, _outbox, value: piece),
    );
  }

  void _open(
    Map<UUID, _Link> links,
    UUID peer,
    Future<int> size,
    Future<void> Function(Uint8List piece) send, {
    void Function()? onClose,
  }) {
    late final _Link link;
    link = _Link(_core, _nextId++, size, send, () {
      if (identical(links[peer], link)) links.remove(peer);
      onClose?.call();
    });
    links[peer] = link;
  }

  Future<void> dispose() async {
    _closed = true;
    _timer?.cancel();
    for (final subscription in _listening) {
      unawaited(subscription.cancel());
    }
    for (final link in [..._outgoing.values, ..._incoming.values]) {
      link.close();
    }
    await _stopSearch();
    if (_visible) {
      await _quietly(_peripheral!.stopAdvertising);
      await _quietly(_peripheral.removeAllServices);
    }
    state.dispose();
  }
}

/// Eine Verbindung zu einem Gerät.
class _Link {
  _Link(this._core, this._id, Future<int> size, this._send, this._onClose) {
    // Der nächste Rahmen erst, wenn der vorige draußen ist.
    _outgoing = _core
        .runEmergencyLink(_id)
        .asyncMap((frame) async {
          if (!_running.isCompleted) _running.complete();
          final room = (await size).clamp(20, 512);
          for (final piece in splitFrame(frame, room)) {
            await _send(piece).timeout(const Duration(seconds: 15));
          }
        })
        .listen(null, onError: (_) => close(), onDone: close);
  }

  final MessengerCore _core;
  final int _id;
  final Future<void> Function(Uint8List piece) _send;
  final void Function() _onClose;
  final _joiner = FrameJoiner();
  late final StreamSubscription<void> _outgoing;

  /// Der Kern spricht zuerst. Vorher kennt er die Verbindung noch nicht.
  final _running = Completer<void>();
  late Future<void> _feeding = _running.future;
  bool _closed = false;

  void receive(Uint8List piece) {
    if (_closed) return;
    try {
      final frame = _joiner.add(piece);
      if (frame == null) return;
      _feeding = _feeding
          .then((_) => _core.feedEmergencyLink(_id, frame))
          .catchError((_) => close());
    } on FormatException {
      close();
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _core.closeEmergencyLink(_id);
    unawaited(_outgoing.cancel());
    _onClose();
  }
}

/// Bluetooth darf jederzeit wegfallen, das ist kein Fehler der App.
Future<bool> _quietly(Future<void> Function() action) async {
  try {
    await action();
    return true;
  } catch (_) {
    return false;
  }
}

/// Der Zugang zum Bluetooth des Geräts. Tests ersetzen ihn.
abstract interface class BluetoothRadio {
  /// Fragt um Erlaubnis, wo das System sie nicht von selbst erfragt.
  Future<bool> allow();

  /// `null`: Dieses Gerät kann es nicht.
  BluetoothLinks? open(MessengerCore core);
}

class DeviceBluetooth implements BluetoothRadio {
  const DeviceBluetooth();

  @override
  Future<bool> allow() async {
    if (!Platform.isAndroid) return true;
    var allowed = false;
    await _quietly(() async {
      allowed =
          await CentralManager().authorize() &&
          await PeripheralManager().authorize();
    });
    return allowed;
  }

  @override
  BluetoothLinks? open(MessengerCore core) {
    // Ohne Bluetooth-Dienst meldet Linux den Fehler erst später und an niemanden.
    return runZonedGuarded(() {
      PeripheralManager? peripheral;
      try {
        peripheral = PeripheralManager();
      } on UnimplementedError {
        // Linux kann nur suchen.
      }
      return BluetoothLinks(core, CentralManager(), peripheral);
    }, (_, _) {});
  }
}
