import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/file_service.dart';
import '../settings/settings.dart';
import 'skin.dart';

/// Lässt eine Skin-Datei wählen, prüft sie und nimmt sie in Betrieb.
/// Liefert den Text für die Rückmeldung oder `null` bei Abbruch.
Future<String?> importSkin(BuildContext context, WidgetRef ref) async {
  final picked = await ref.read(fileServiceProvider).pickFiles();
  if (picked.isEmpty) return null;
  final String text;
  final Skin skin;
  try {
    text = readSkinText(File(picked.first.path));
    skin = parseSkin(text);
  } on FormatException catch (e) {
    return 'Nicht übernommen: ${e.message}';
  } on FileSystemException {
    return 'Nicht übernommen: Die Datei ist nicht lesbar.';
  }
  if (Skin.builtIn.any((s) => s.id == skin.id)) {
    return 'Nicht übernommen: „${skin.id}“ gehört zu einem eingebauten Skin. '
        'Gib deinem Skin in der Datei eine andere id.';
  }

  final own = await ref.read(userSkinFilesProvider.future);
  final old = own.where((f) => f.skin?.id == skin.id).firstOrNull;
  if (old != null) {
    if (!context.mounted) return null;
    final replace = await _confirm(
      context,
      title: 'Skin ersetzen?',
      text:
          '„${old.skin!.name}“ hat dieselbe id „${skin.id}“ und wird durch '
          'die neue Datei ersetzt.',
      action: 'Ersetzen',
    );
    if (!replace) return null;
  }
  try {
    final dir = await ref.read(skinDirProvider.future);
    dir.createSync(recursive: true);
    // Eine fremde Datei, die zufällig so heißt, bleibt unberührt.
    final name = old?.fileName ?? _freeName(dir, skin.id);
    File('${dir.path}/$name').writeAsStringSync(text);
  } on FileSystemException {
    return 'Der Skin ließ sich nicht speichern.';
  }
  ref.invalidate(userSkinFilesProvider);
  final settings = ref.read(settingsProvider);
  ref
      .read(settingsProvider.notifier)
      .change(settings.copyWith(skinId: skin.id));
  return '„${skin.name}“ ist übernommen.';
}

String _freeName(Directory dir, String id) {
  var name = '$id.json';
  for (var i = 2; File('${dir.path}/$name').existsSync(); i++) {
    name = '$id-$i.json';
  }
  return name;
}

/// Speichert [skin] als Datei zum Weitergeben oder Umbauen. Kopien der
/// eingebauten Skins bekommen eine eigene id, sonst ließen sie sich nicht
/// wieder einlesen.
Future<String?> exportSkin(WidgetRef ref, Skin skin) async {
  final json = skin.toJson();
  if (Skin.builtIn.any((s) => s.id == skin.id)) {
    json['id'] = '${skin.id}-eigen';
    json['name'] = '${skin.name} (eigen)';
  }
  final target = await ref
      .read(fileServiceProvider)
      .pickSaveTarget('${json['id']}.json');
  if (target == null) return null;
  try {
    File(target)
        .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(json));
  } on FileSystemException {
    return 'Die Datei ließ sich nicht speichern.';
  }
  return 'Gespeichert: $target';
}

/// Entfernt einen eigenen Skin nach Rückfrage.
Future<String?> removeSkin(
  BuildContext context,
  WidgetRef ref,
  UserSkinFile file,
) async {
  final name = file.skin?.name ?? file.fileName;
  final remove = await _confirm(
    context,
    title: 'Skin entfernen?',
    text: 'Die Datei „${file.fileName}“ wird von diesem Gerät gelöscht.',
    action: 'Entfernen',
  );
  if (!remove) return null;
  try {
    final dir = await ref.read(skinDirProvider.future);
    File('${dir.path}/${file.fileName}').deleteSync();
  } on FileSystemException {
    return 'Die Datei ließ sich nicht löschen.';
  }
  final settings = ref.read(settingsProvider);
  if (settings.skinId == file.skin?.id) {
    ref
        .read(settingsProvider.notifier)
        .change(settings.copyWith(skinId: Skin.klar.id));
  }
  ref.invalidate(userSkinFilesProvider);
  return '„$name“ ist entfernt.';
}

Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required String text,
  required String action,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            key: const Key('skin-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

/// Beispiel aus der Anleitung. Ein Test liest es ein, damit es gültig bleibt.
const skinExample = '''
{
  "format": 1,
  "id": "nordlicht",
  "name": "Nordlicht",
  "base": "klar",
  "accent": "#3DDC97",
  "bubbleRadius": 12,
  "dark": {
    "background": "#0B1320",
    "surface": "#0F1A2B",
    "surfaceRaised": "#18263B",
    "bubbleOther": "#18263B"
  }
}''';

const _fields = [
  ('format', 'Immer 1.'),
  ('id', 'Kennung aus Kleinbuchstaben, Ziffern, - und _.'),
  ('name', 'So heißt der Skin in der Auswahl.'),
  (
    'base',
    'Grundlage: klar, papier, kante, linie, zeichenregen oder nostalgie. '
        'Nur was anders sein soll, muss in der Datei stehen.',
  ),
  ('accent', 'Farbe für Knöpfe und eigene Nachrichten.'),
  ('light, dark', 'Farben für hell und dunkel, als #RRGGBB.'),
  ('brightness', 'light oder dark, wenn der Skin nur eines davon kann.'),
  ('bubbleRadius, cardRadius, controlRadius', 'Rundungen von 0 bis 40.'),
  ('fontFamily', 'Eine Schrift, die auf dem Gerät installiert ist.'),
  ('backdrop', 'rain für fallende Zeichen, none für keinen Hintergrund.'),
  ('bevel', 'true für Kanten wie in alten Programmen.'),
  ('layout', 'Aufbau, zum Beispiel "message": "flat" oder "bubble".'),
];

/// Erklärt in der App, wie ein eigener Skin entsteht.
Future<void> showSkinHelp(BuildContext context) => showDialog<void>(
  context: context,
  builder: (context) {
    final skin = context.skin;
    Widget step(int number, String text) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text('$number. $text'),
    );
    return AlertDialog(
      title: const Text('Eigenen Skin erstellen'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              step(
                1,
                'Wähle den Skin, der deiner Idee am nächsten kommt, und tippe '
                'auf „Als Vorlage speichern“.',
              ),
              step(
                2,
                'Öffne die Datei mit einem Texteditor. Ändere id und name, '
                'danach die Farben und Formen.',
              ),
              step(
                3,
                'Tippe auf „Skin importieren“ und wähle die Datei. Der Skin '
                'gilt sofort. Stimmt etwas nicht, steht der Grund dabei.',
              ),
              step(
                4,
                'Zum Weitergeben schickst du die Datei einfach im Chat. '
                'Skins enthalten nur Werte und führen nichts aus.',
              ),
              const SizedBox(height: 8),
              Text(
                'Die wichtigsten Angaben',
                style: TextStyle(color: skin.text, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              for (final (field, meaning) in _fields)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '$field: ',
                          style: TextStyle(
                            color: skin.text,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        TextSpan(text: meaning),
                      ],
                    ),
                    style: TextStyle(color: skin.textMuted, fontSize: 13),
                  ),
                ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Kleines Beispiel',
                      style: TextStyle(
                        color: skin.text,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  TextButton(
                    key: const Key('skin-example-copy'),
                    onPressed: () => Clipboard.setData(
                      const ClipboardData(text: skinExample),
                    ),
                    child: const Text('Kopieren'),
                  ),
                ],
              ),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: skin.surface,
                  borderRadius: BorderRadius.circular(skin.controlRadius),
                  border: Border.all(color: skin.divider),
                ),
                child: SelectableText(
                  skinExample,
                  style: TextStyle(
                    color: skin.text,
                    fontSize: 12,
                    fontFamily: 'monospace',
                    fontFamilyFallback: const ['Consolas', 'Menlo'],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Schließen'),
        ),
      ],
    );
  },
);
