import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';
import '../payment/payment_providers.dart';
import 'place_text.dart';

/// Ein Standort im Verlauf. Eine Karte lädt erst, wer darauf tippt: Sonst
/// erführe der Kartendienst von jedem Leser, wen welcher Ort angeht.
class LocationPart extends ConsumerWidget {
  const LocationPart({
    super.key,
    required this.message,
    required this.foreground,
  });

  final MessageInfo message;
  final Color foreground;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final place = message.place!;
    final muted = foreground.withValues(alpha: 0.75);
    final where = coordinates(place.lat, place.lon);

    void say(String text) => ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));

    Future<void> open() async {
      final opened = await ref.read(linkOpenerProvider)(mapLink(place));
      if (!opened && context.mounted) say('Kartenlink kopiert');
    }

    Future<void> copy() async {
      await Clipboard.setData(ClipboardData(text: where));
      if (context.mounted) say('Koordinaten kopiert');
    }

    final style = OutlinedButton.styleFrom(
      foregroundColor: foreground,
      side: BorderSide(color: muted),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      visualDensity: VisualDensity.compact,
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 400),
      child: Column(
        key: Key('location-${message.id}'),
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                place.isPosition
                    ? Icons.my_location
                    : Icons.location_on_outlined,
                size: 16,
                color: muted,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  place.isPosition ? 'Standort beim Senden' : 'Ort',
                  style: TextStyle(color: muted, fontSize: 13),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          if (place.name.isNotEmpty)
            EmojiText(
              place.name,
              style: TextStyle(
                color: foreground,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          Text(
            [
              where,
              if (place.accuracy case final meters? when meters > 0)
                'auf ${distance(meters)} genau',
            ].join(' · '),
            style: place.name.isEmpty
                ? TextStyle(color: foreground, fontSize: 15)
                : TextStyle(color: muted, fontSize: 13),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              OutlinedButton(
                key: Key('location-open-${message.id}'),
                style: style,
                onPressed: open,
                child: const Text('In Karte öffnen'),
              ),
              OutlinedButton(
                key: Key('location-copy-${message.id}'),
                style: style,
                onPressed: copy,
                child: const Text('Kopieren'),
              ),
            ],
          ),
          const SizedBox(height: 6),
        ],
      ),
    );
  }
}
