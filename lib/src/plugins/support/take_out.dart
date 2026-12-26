import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';

/// Speichert etwas aus „Für dich“ als Datei. Hier verlässt es die verschlüsselte
/// Ablage, das steht vorher da.
Future<void> saveOwn(
  BuildContext context,
  PluginHost host, {
  required String name,
  required String text,
}) async {
  final sure = await confirm(
    context,
    title: 'Als Datei speichern?',
    text:
        'Die Datei ist nicht verschlüsselt. Wer an sie herankommt, kann sie '
        'lesen, auch in einer Cloud. Leg sie nur dorthin, wo du es willst.',
    action: 'Speichern',
  );
  if (!sure || !context.mounted) return;
  await attempt(context, () async {
    final path = await host.saveFile(name, utf8.encode(text));
    if (path != null && context.mounted) {
      showNote(context, 'Gespeichert: $path');
    }
  });
}

Future<void> copyOwn(BuildContext context, PluginHost host, String text) async {
  final sure = await confirm(
    context,
    title: 'In die Zwischenablage?',
    text:
        'Andere Apps auf diesem Gerät können sie lesen. An deine anderen Geräte '
        'schickt Simul es nicht. Kopier danach etwas Belangloses.',
    action: 'Kopieren',
  );
  if (!sure || !context.mounted) return;
  final done = await host.copyPrivate(text);
  if (context.mounted) {
    showNote(
      context,
      done ? 'Kopiert' : 'Kopieren ging nicht. Speichere es als Datei.',
    );
  }
}

/// Führt mit einem Tippen aus dem Bereich hinaus zur Chatliste.
class QuitButton extends StatelessWidget {
  const QuitButton({super.key, required this.host});

  final PluginHost host;

  @override
  Widget build(BuildContext context) => IconButton(
    key: const Key('quit'),
    tooltip: 'Schnell weg von hier',
    onPressed: host.leaveArea,
    icon: const Icon(Icons.exit_to_app),
  );
}
