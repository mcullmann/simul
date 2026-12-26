import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'home_page.dart';
import 'parts.dart';
import 'search.dart';
import 'store.dart';

/// Suchaufträge und gemerkte Wohnungen. Alles hier liegt nur auf diesem Gerät.
class SavedPage extends StatelessWidget {
  SavedPage({super.key, required this.host}) : store = LivingStore.of(host);

  final PluginHost host;
  final LivingStore store;

  Widget _alert(BuildContext context, HomeAlert alert) {
    final skin = context.skin;
    final news = store.news(alert).length;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        Icons.saved_search,
        color: news > 0 ? skin.accent : skin.textMuted,
      ),
      title: Text(alert.filter.label),
      subtitle: Text(switch (news) {
        0 => 'Nichts Neues',
        1 => '1 neuer Treffer',
        _ => '$news neue Treffer',
      }),
      trailing: IconButton(
        tooltip: 'Suchauftrag entfernen',
        onPressed: () => attempt(context, () => store.removeAlert(alert)),
        icon: const Icon(Icons.close),
      ),
      onTap: () async {
        if (await attempt(context, () => store.openAlert(alert))) {
          host.openSection('find');
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) => StoreBuilder(
    store: store,
    start: livingStart(store),
    builder: (context) {
      if (store.saved.isEmpty && store.alerts.isEmpty) {
        return EmptyHint(
          icon: Icons.bookmark_outline,
          text:
              'Hier stehen Wohnungen, die du dir merkst, und deine '
              'Suchaufträge.',
          action: 'Wohnungen ansehen',
          onAction: () => host.openSection('find'),
        );
      }
      return PageList(
        children: [
          if (store.alerts.isNotEmpty) ...[
            const Heading('Suchaufträge'),
            for (final alert in store.alerts) _alert(context, alert),
          ],
          if (store.saved.isNotEmpty) ...[
            const Heading(
              'Gemerkt',
              hint: 'Stand und Notizen siehst nur du, auf diesem Gerät.',
            ),
            for (final step in SavedStep.values)
              for (final saved in store.saved)
                if (saved.step == step) _SavedTile(store: store, saved: saved),
          ],
        ],
      );
    },
  );
}

class _SavedTile extends StatelessWidget {
  const _SavedTile({required this.store, required this.saved});

  final LivingStore store;
  final SavedHome saved;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final entry = store.home(saved.id);
    final home = entry?.value;
    final state = switch (home) {
      null => store.knowsAll ? 'Nicht mehr da' : 'Noch nicht geladen',
      final home when !home.isOpen(store.now) => 'Abgelaufen',
      final home when home.reserved => 'Reserviert',
      _ => null,
    };
    return Panel(
      key: Key('saved-${saved.id}'),
      onTap: entry == null ? null : () => openHome(context, store, entry.id),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Facts([saved.step.label, ?state]),
          const SizedBox(height: 2),
          EmojiText(
            home?.title ?? saved.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: home == null ? skin.textMuted : skin.text,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (home != null) ...[
            const SizedBox(height: 4),
            Text(
              [?home.place?.name, ...home.facts].join(' · '),
              style: TextStyle(color: skin.text),
            ),
            for (final change in saved.changes(home))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  change,
                  style: TextStyle(
                    color: skin.accent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
          if (saved.note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Deine Notiz: ${saved.note}',
                style: TextStyle(color: skin.textMuted),
              ),
            ),
          const SizedBox(height: 4),
          SavedTools(store: store, saved: saved),
        ],
      ),
    );
  }
}

/// Stand, Notiz und Vergessen, in der Liste und auf der Seite der Wohnung.
class SavedTools extends StatelessWidget {
  const SavedTools({super.key, required this.store, required this.saved});

  final LivingStore store;
  final SavedHome saved;

  Future<void> _note(BuildContext context) async {
    final note = await askText(
      context,
      title: 'Notiz',
      action: 'Speichern',
      label: 'Nur für dich',
      hint: 'Laut zur Straße, Küche bleibt drin',
      initial: saved.note,
      maxLength: SavedHome.maxNote,
      lines: 8,
      required: false,
    );
    if (note == null || !context.mounted) return;
    await attempt(context, () => store.setNote(saved.id, note));
  }

  Future<void> _forget(BuildContext context) async {
    if (saved.note.isNotEmpty) {
      final sure = await confirm(
        context,
        title: 'Nicht mehr merken?',
        text: 'Deine Notiz dazu geht verloren.',
        action: 'Vergessen',
      );
      if (!sure || !context.mounted) return;
    }
    await attempt(context, () => store.forget(saved.id));
  }

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 4,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      PopupMenuButton<SavedStep>(
        key: Key('step-${saved.id}'),
        tooltip: 'Stand ändern',
        initialValue: saved.step,
        onSelected: (step) =>
            attempt(context, () => store.setStep(saved.id, step)),
        itemBuilder: (_) => [
          for (final step in SavedStep.values)
            PopupMenuItem(value: step, child: Text(step.label)),
        ],
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                saved.step.label,
                style: TextStyle(
                  color: context.skin.accent,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Icon(Icons.arrow_drop_down, color: context.skin.accent),
            ],
          ),
        ),
      ),
      TextButton(
        key: Key('note-${saved.id}'),
        onPressed: () => _note(context),
        child: Text(saved.note.isEmpty ? 'Notiz' : 'Notiz ändern'),
      ),
      TextButton(
        onPressed: () => _forget(context),
        child: const Text('Vergessen'),
      ),
    ],
  );
}
