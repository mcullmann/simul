import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import 'place_text.dart';

/// Warum es keinen Standort gibt, in Worten für den Nutzer.
class LocationException implements Exception {
  const LocationException(this.message);

  final String message;

  @override
  String toString() => message;
}

typedef DevicePosition = ({LatLon place, int accuracy});

/// Fragt das Gerät einmal nach seinem Ort. Nichts läuft im Hintergrund mit.
abstract interface class LocationService {
  Future<DevicePosition> current();
}

final locationServiceProvider = Provider<LocationService>(
  (ref) => const DeviceLocationService(),
);

const _timeout = Duration(seconds: 30);

class DeviceLocationService implements LocationService {
  const DeviceLocationService();

  @override
  Future<DevicePosition> current() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw const LocationException(
          'Die Ortung ist auf diesem Gerät ausgeschaltet',
        );
      }
      var allowed = await Geolocator.checkPermission();
      if (allowed == LocationPermission.denied) {
        allowed = await Geolocator.requestPermission();
      }
      if (allowed == LocationPermission.denied ||
          allowed == LocationPermission.deniedForever) {
        throw const LocationException(
          'Simul darf den Standort nicht abfragen. Das lässt sich in den '
          'Einstellungen des Geräts ändern.',
        );
      }
      final position = await _caught(
        () => Geolocator.getCurrentPosition(
          locationSettings: Platform.isAndroid
              // Ohne Umweg über Google.
              ? AndroidSettings(forceLocationManager: true, timeLimit: _timeout)
              : const LocationSettings(timeLimit: _timeout),
        ),
      ).timeout(_timeout + const Duration(seconds: 5));
      return (
        place: (lat: position.latitude, lon: position.longitude),
        accuracy: position.accuracy.isFinite ? position.accuracy.ceil() : 0,
      );
    } on LocationException {
      rethrow;
    } on TimeoutException {
      throw const LocationException(
        'Das Gerät hat seinen Ort nicht gefunden. Draußen klappt es oft besser.',
      );
    } on PermissionDeniedException {
      throw const LocationException('Simul darf den Standort nicht abfragen');
    } on LocationServiceDisabledException {
      throw const LocationException(
        'Die Ortung ist auf diesem Gerät ausgeschaltet',
      );
    } on PlatformException {
      throw const LocationException('Das Gerät gibt keinen Standort heraus');
    } on Exception {
      // Unter Linux, wenn der Ortungsdienst GeoClue fehlt oder ablehnt.
      throw const LocationException(
        'Die Ortung ist hier nicht verfügbar. Koordinaten oder ein Kartenlink '
        'gehen trotzdem.',
      );
    }
  }
}

/// Unter Linux wirft geolocator manche Fehler neben dem Ergebnis her, etwa wenn
/// es keinen D-Bus gibt. Auch die kommen hier als gewöhnlicher Fehler an.
Future<T> _caught<T>(Future<T> Function() run) {
  final result = Completer<T>();
  void fail(Object error, StackTrace stack) {
    if (!result.isCompleted) result.completeError(error, stack);
  }

  runZonedGuarded(
    () => run().then((value) {
      if (!result.isCompleted) result.complete(value);
    }, onError: fail),
    fail,
  );
  return result.future;
}
