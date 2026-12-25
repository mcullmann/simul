import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'ui.dart';
import '../api.dart';

/// Eine Rufnummer mit Erklärung. Antippen kopiert sie; anrufen kann Simul im
/// Telefonnetz nicht.
class PhoneLine extends StatelessWidget {
  const PhoneLine({
    super.key,
    required this.name,
    required this.number,
    required this.hint,
  });

  final String name;
  final String number;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Panel(
      key: Key('phone-$number'),
      onTap: () async {
        await Clipboard.setData(ClipboardData(text: number));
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
            Icons.copy_outlined,
            color: skin.accent,
            semanticLabel: 'Kopieren',
          ),
        ],
      ),
    );
  }
}
