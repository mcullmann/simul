import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import 'catalog.dart';
import 'controller.dart';
import 'discover_page.dart';
import 'look.dart';
import 'meeting_points.dart';
import 'profile_editor.dart';

/// Eigene Profile, Treffpunkte und Einstellungen.
class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key, required this.host});

  final PluginHost host;

  @override
  Widget build(BuildContext context) {
    final dating = DatingController.of(host);
    return ListenableBuilder(
      listenable: dating,
      builder: (context, _) {
        if (!dating.ready) {
          return const Center(child: CircularProgressIndicator());
        }
        if (!dating.isOpen) return WelcomeGate(dating: dating);
        return LayoutBuilder(
          builder: (context, box) => ListView(
            padding: EdgeInsets.symmetric(
              horizontal: ((box.maxWidth - 680) / 2).clamp(12, double.infinity),
              vertical: 16,
            ),
            children: [
              for (final mode in Mode.values)
                _OwnProfile(dating: dating, mode: mode),
              MeetingPoints(dating: dating),
              Panel(
                title: 'Vorschläge am Tag',
                hint: 'Bei der Suche nach einer Beziehung.',
                child: Tags([
                  for (final count in const [3, 5, 10, 20])
                    Pick(
                      label: '$count',
                      selected: dating.perDay == count,
                      onTap: () => dating.setPerDay(count),
                    ),
                ]),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _OwnProfile extends StatelessWidget {
  const _OwnProfile({required this.dating, required this.mode});

  final DatingController dating;
  final Mode mode;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final has = dating.hasProfile(mode);
    final missing = dating.profile(mode).missing;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Surface(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      child: Row(
        children: [
          Icon(mode.icon, color: mode.accent(dark: dark), size: 28),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  mode.label,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  !has
                      ? 'Kein Profil'
                      : missing.isNotEmpty
                      ? 'Es fehlt noch: ${missing.join(', ')}'
                      : dating.isVanished(mode)
                      ? 'Macht Pause, es wurde an den Treffpunkten entfernt'
                      : dating.isPaused(mode)
                      ? 'Macht Pause'
                      : dating.profile(mode).isInvisible
                      ? 'Unsichtbar, nur für Leute, denen du schreibst'
                      : dating.isElsewhere(mode)
                      ? 'Auf einem anderen Gerät geändert. Speicherst du hier, '
                            'gilt diese Fassung'
                      : dating.hasMeetingPoint
                      ? 'Sichtbar'
                      : 'Noch an keinem Treffpunkt',
                  style: TextStyle(color: skin.textMuted, fontSize: 13),
                ),
              ],
            ),
          ),
          TextButton(
            key: Key('dating-edit-${mode.name}'),
            onPressed: () => editProfile(context, dating, mode),
            child: Text(has ? 'Bearbeiten' : 'Anlegen'),
          ),
          if (has)
            PopupMenuButton<VoidCallback>(
              key: Key('dating-more-${mode.name}'),
              tooltip: 'Mehr',
              onSelected: (run) => run(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: () => openPage<void>(
                    context,
                    mode,
                    PreviewPage(dating: dating, mode: mode),
                  ),
                  child: const MenuLine(
                    Icons.visibility_outlined,
                    'So sehen dich andere',
                  ),
                ),
                PopupMenuItem(
                  value: () => attempt(
                    context,
                    () => dating.setPaused(mode, !dating.isPaused(mode)),
                  ),
                  child: MenuLine(
                    dating.isPaused(mode)
                        ? Icons.play_arrow_outlined
                        : Icons.pause,
                    dating.isPaused(mode) ? 'Wieder zeigen' : 'Pause machen',
                  ),
                ),
                PopupMenuItem(
                  value: () => _export(context),
                  child: const MenuLine(
                    Icons.download_outlined,
                    'Alle Angaben speichern',
                  ),
                ),
                PopupMenuItem(
                  value: () => _delete(context),
                  child: const MenuLine(Icons.delete_outline, 'Profil löschen'),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Future<void> _export(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    // Als Datei: Zwischenablagen gleichen manche Geräte untereinander ab.
    final path = await attempt(
      context,
      () => dating.host.saveFile(
        'profil.json',
        utf8.encode(
          const JsonEncoder.withIndent('  ')
              .convert(dating.profile(mode).toJson()),
        ),
      ),
    );
    if (path == null) return;
    messenger?.showSnackBar(
      SnackBar(content: Text('Gespeichert ohne Bilder: $path')),
    );
  }

  Future<void> _delete(BuildContext context) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Profil „${mode.label}“ löschen?'),
        content: const Text(
          'Es verschwindet von allen Treffpunkten und von diesem Gerät. '
          'Deine Gespräche bleiben. Was jemand kopiert hat, kann Simul nicht '
          'zurückholen.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Behalten'),
          ),
          FilledButton(
            key: const Key('dating-delete-sure'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Löschen'),
          ),
        ],
      ),
    );
    if (sure == true && context.mounted) {
      await attempt(context, () => dating.deleteProfile(mode));
    }
  }
}
