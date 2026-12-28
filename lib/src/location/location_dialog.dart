import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';
import '../skin/skin.dart';
import 'location_service.dart';
import 'place_text.dart';

/// Fragt nach einem Ort und stellt ihn in den Chat.
Future<void> showLocationDialog(BuildContext context, String chatId) =>
    showDialog<void>(
      context: context,
      builder: (_) => _LocationDialog(chatId: chatId),
    );

class _LocationDialog extends ConsumerStatefulWidget {
  const _LocationDialog({required this.chatId});

  final String chatId;

  @override
  ConsumerState<_LocationDialog> createState() => _LocationDialogState();
}

class _LocationDialogState extends ConsumerState<_LocationDialog> {
  final _place = TextEditingController();
  final _name = EmojiTextController();

  /// Vom Gerät ermittelt. Sobald jemand das Feld ändert, zählt das Feld.
  DevicePosition? _position;
  bool _rough = false;
  bool _searching = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _place.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _locate() async {
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final position = await ref.read(locationServiceProvider).current();
      if (!mounted) return;
      setState(() {
        _searching = false;
        _position = position;
        _place.text = coordinates(position.place.lat, position.place.lon);
      });
    } on LocationException catch (e) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _error = e.message;
      });
    }
  }

  /// Was gerade gesendet würde.
  LocationInfo? get _chosen {
    final position = _position;
    var place = position?.place ?? parsePlace(_place.text);
    if (place == null) return null;
    var accuracy = position?.accuracy;
    if (_rough) {
      place = roughly(place);
      accuracy = accuracy == null || accuracy < roughMeters
          ? roughMeters
          : accuracy;
    }
    return LocationInfo(
      lat: place.lat,
      lon: place.lon,
      accuracy: accuracy == 0 ? null : accuracy,
      name: _name.text.trim(),
      isPosition: position != null,
    );
  }

  Future<void> _submit() async {
    final place = _chosen;
    if (place == null) {
      setState(
        () => _error = _place.text.trim().isEmpty
            ? 'Der Ort fehlt'
            : 'Darin steht kein Ort. Es gehen Koordinaten wie '
                  '52.5163, 13.3777 oder der lange Link eines Kartendienstes.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(coreProvider).sendLocation(widget.chatId, place);
      if (mounted) Navigator.of(context).pop();
    } on CoreException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final chosen = _chosen;
    return AlertDialog(
      title: const Text('Standort senden'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              OutlinedButton.icon(
                key: const Key('location-current'),
                onPressed: _searching || _busy ? null : _locate,
                icon: const Icon(Icons.my_location, size: 18),
                label: Text(
                  _searching ? 'Ort wird gesucht …' : 'Wo ich gerade bin',
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                key: const Key('location-place'),
                controller: _place,
                autocorrect: false,
                onChanged: (_) => setState(() {
                  _position = null;
                  _error = null;
                }),
                decoration: const InputDecoration(
                  labelText: 'Koordinaten oder Kartenlink',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('location-name'),
                controller: _name,
                maxLength: 120,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Bezeichnung, wenn du magst',
                  counterText: '',
                ),
              ),
              SwitchListTile(
                key: const Key('location-rough'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Nur ungefähr'),
                subtitle: const Text('Auf etwa einen Kilometer gerundet'),
                value: _rough,
                onChanged: (value) => setState(() => _rough = value),
              ),
              if (chosen != null)
                Text(
                  'Gesendet wird: ${coordinates(chosen.lat, chosen.lon)}'
                  '${chosen.accuracy == null ? '' : ', auf ${distance(chosen.accuracy!)} genau'}',
                  key: const Key('location-result'),
                  style: TextStyle(color: skin.textMuted, fontSize: 13),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _error!,
                    key: const Key('location-error'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          key: const Key('location-submit'),
          onPressed: _busy || _searching ? null : _submit,
          child: const Text('Senden'),
        ),
      ],
    );
  }
}
