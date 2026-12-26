import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'ui.dart';
import '../api.dart';

/// Eine Rufnummer mit Erklärung. Antippen öffnet mit [host] die Telefon-App,
/// sonst kopiert es die Nummer.
class PhoneLine extends StatelessWidget {
  const PhoneLine({
    super.key,
    required this.name,
    required this.number,
    required this.hint,
    this.host,
  });

  final String name;
  final String number;
  final String hint;
  final PluginHost? host;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Panel(
      key: Key('phone-$number'),
      onTap: () async {
        if (host case final host?) {
          if (await host.dial(number)) return;
        } else {
          await Clipboard.setData(ClipboardData(text: number));
        }
        if (context.mounted) showNote(context, '$number ist kopiert.');
      },
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: TextStyle(color: skin.text)),
                Text(
                  number,
                  style: TextStyle(
                    color: skin.text,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(hint, style: TextStyle(color: skin.textMuted)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Icon(
            host == null ? Icons.copy_outlined : Icons.call_outlined,
            color: skin.accent,
            semanticLabel: host == null ? 'Kopieren' : 'Anrufen',
          ),
        ],
      ),
    );
  }
}
