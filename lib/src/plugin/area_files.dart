import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../chat/dialogs.dart';
import '../core/file_service.dart';
import '../core/user_files.dart';
import '../plugins/blueprint/blueprint.dart';
import '../plugins/blueprint/blueprint_plugin.dart';
import '../plugins/blueprint/example.dart';
import '../settings/settings.dart';
import 'area_accounts.dart';

/// Ein Bereich aus einer Datei, oder der Grund, warum er nicht lädt.
class AreaFile {
  const AreaFile(this.fileName, this.text, {this.plugin, this.error});

  final String fileName;
  final String text;
  final BlueprintPlugin? plugin;
  final String? error;
}

Blueprint parseBlueprint(String text) =>
    Blueprint.fromJson(parseUserJson(text));

final _areaDirProvider = FutureProvider<Directory>((ref) async {
  final dir = await ref.watch(appDirProvider.future);
  return Directory('${dir.path}/areas');
});

/// Die Bereiche aus dem Ordner dieses Geräts. Unveränderte behalten nach dem
/// Hinzufügen eines weiteren ihr Objekt und laufen weiter.
class AreaFiles extends AsyncNotifier<List<AreaFile>> {
  @override
  Future<List<AreaFile>> build() async {
    final dir = await ref.watch(_areaDirProvider.future);
    return _read(dir, const []);
  }

  List<AreaFile> _read(Directory dir, List<AreaFile> known) {
    final result = <AreaFile>[];
    for (final file in userJsonFiles(dir)) {
      final name = file.uri.pathSegments.last;
      var text = '';
      try {
        text = readUserFile(file);
        final same = known
            .where((f) => f.fileName == name && f.text == text)
            .firstOrNull;
        if (same?.plugin != null) {
          result.add(same!);
          continue;
        }
        final blueprint = parseBlueprint(text);
        if (result.any((r) => r.plugin?.id == blueprint.id)) {
          throw FormatException('Die id „${blueprint.id}“ gibt es schon.');
        }
        result.add(AreaFile(name, text, plugin: BlueprintPlugin(blueprint)));
      } on FormatException catch (e) {
        result.add(AreaFile(name, text, error: e.message));
      } on FileSystemException {
        result.add(AreaFile(name, text, error: 'Datei ist nicht lesbar.'));
      }
    }
    return result;
  }

  /// Legt [text] ab, statt [old], wenn es das gibt.
  Future<void> put(String id, String text, {AreaFile? old}) async {
    final dir = await ref.read(_areaDirProvider.future);
    dir.createSync(recursive: true);
    final name = old?.fileName ?? freeFileName(dir, id);
    File('${dir.path}/$name').writeAsStringSync(text);
    state = AsyncData(_read(dir, state.value ?? const []));
  }

  Future<void> remove(AreaFile file) async {
    final dir = await ref.read(_areaDirProvider.future);
    File('${dir.path}/${file.fileName}').deleteSync();
    state = AsyncData(_read(dir, state.value ?? const []));
  }
}

final areaFilesProvider = AsyncNotifierProvider<AreaFiles, List<AreaFile>>(
  AreaFiles.new,
  retry: (_, _) => null,
);

/// Lässt eine Datei wählen, prüft sie und nimmt den Bereich auf. Liefert den
/// Text für die Rückmeldung oder `null` bei Abbruch.
Future<String?> importArea(BuildContext context, WidgetRef ref) async {
  final files = ref.read(areaFilesProvider.notifier);
  final picked = await ref.read(fileServiceProvider).pickFiles();
  if (picked.isEmpty) return null;
  final String text;
  final Blueprint blueprint;
  try {
    text = readUserFile(File(picked.first.path));
    blueprint = parseBlueprint(text);
  } on FormatException catch (e) {
    return 'Nicht übernommen: ${e.message}';
  } on FileSystemException {
    return 'Nicht übernommen: Die Datei ist nicht lesbar.';
  }
  final old = (await ref.read(areaFilesProvider.future))
      .where((f) => f.plugin?.id == blueprint.id)
      .firstOrNull;
  if (old != null) {
    if (old.text == text) return '„${blueprint.name}“ ist schon da.';
    if (!context.mounted) return null;
    final replace = await showConfirmDialog(
      context,
      title: 'Bereich ersetzen?',
      text:
          '„${old.plugin!.name}“ hat dieselbe id „${blueprint.id}“ und wird '
          'durch die neue Fassung ersetzt. Einträge und Gespräche bleiben.',
      action: 'Ersetzen',
    );
    if (!replace) return null;
  }
  try {
    await files.put(blueprint.id, text, old: old);
  } on FileSystemException {
    return 'Der Bereich ließ sich nicht speichern.';
  }
  return old == null
      ? '„${blueprint.name}“ ist da. Schalte es ein, wenn du es nutzen willst.'
      : '„${blueprint.name}“ ist ersetzt.';
}

/// Speichert einen Bereich als Datei zum Weitergeben, ohne [file] eine Vorlage
/// zum Umbauen.
Future<String?> exportArea(WidgetRef ref, [AreaFile? file]) async {
  final name = file?.plugin?.id ?? exampleBlueprint['id']! as String;
  final target = await ref
      .read(fileServiceProvider)
      .pickSaveTarget('$name.json');
  if (target == null) return null;
  try {
    File(target).writeAsStringSync(
      file?.text ??
          const JsonEncoder.withIndent('  ').convert(exampleBlueprint),
    );
  } on FileSystemException {
    return 'Die Datei ließ sich nicht speichern.';
  }
  return 'Gespeichert: $target';
}

/// Entfernt einen Bereich nach Rückfrage. Was er auf dem Server hat, bleibt.
Future<String?> removeArea(
  BuildContext context,
  WidgetRef ref,
  AreaFile file,
) async {
  final name = file.plugin?.name ?? file.fileName;
  final files = ref.read(areaFilesProvider.notifier);
  final settings = ref.read(settingsProvider.notifier);
  final id = file.plugin?.id;
  final sure = await showConfirmDialog(
    context,
    title: '$name entfernen?',
    text:
        'Die Datei wird von diesem Gerät gelöscht. Deine Einträge und Gespräche '
        'bleiben auf dem Server. Nimmst du die Datei wieder auf, sind sie '
        'wieder da.',
    action: 'Entfernen',
  );
  if (!sure || !context.mounted) return null;
  if (id != null) {
    if (ref.read(ownAccountAreasProvider).contains(id)) {
      await logoutArea(ref, id);
    }
    // Erst ausschalten, damit das Plugin noch ordentlich endet.
    final now = ref.read(settingsProvider);
    await settings.change(
      now.copyWith(areas: [...now.areas.where((a) => a.id != id)]),
    );
  }
  try {
    await files.remove(file);
  } on FileSystemException {
    return 'Die Datei ließ sich nicht löschen.';
  }
  return '„$name“ ist entfernt.';
}
