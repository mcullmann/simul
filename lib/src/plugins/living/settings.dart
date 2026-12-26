import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'search.dart';
import 'store.dart';

/// Eigene Orte, eigene Einträge und was nur auf diesem Gerät liegt.
class LivingSettings extends StatelessWidget {
  const LivingSettings({super.key, required this.store});

  final LivingStore store;

  Future<void> _addSpot(BuildContext context) async {
    final spot = await showDialog<Spot>(
      context: context,
      builder: (_) => _SpotDialog(host: store.host),
    );
    if (spot == null || !context.mounted) return;
    await attempt(context, () => store.setSpots([...store.spots, spot]));
  }

  Future<void> _forget(BuildContext context) async {
    final sure = await confirm(
      context,
      title: 'Alles Gemerkte löschen?',
      text:
          'Merkliste mit Notizen, Suchaufträge, deine Orte, deine '
          'Selbstauskunft und der Stand der Anfragen verschwinden von diesem '
          'Gerät. Einträge und Gespräche bleiben. Das lässt sich nicht '
          'zurücknehmen.',
      action: 'Löschen',
    );
    if (!sure || !context.mounted) return;
    await attempt(context, store.forgetLocal, done: 'Gelöscht');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Heading(
          'Deine Orte',
          hint:
              'Etwa Arbeit oder Schule. Bei Wohnungen steht dann, wie weit es '
              'dorthin ist, als Luftlinie und auf diesem Gerät berechnet.',
        ),
        for (final spot in store.spots)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.place_outlined),
            title: Text(spot.name),
            subtitle: Text(showPlace(spot.place)),
            trailing: IconButton(
              tooltip: 'Entfernen',
              onPressed: () => attempt(
                context,
                () => store.setSpots([...store.spots]..remove(spot)),
              ),
              icon: const Icon(Icons.close),
            ),
          ),
        if (store.spots.length < Spot.max)
          OutlinedButton(
            key: const Key('spot-add'),
            onPressed: () => _addSpot(context),
            child: const Text('Ort hinzufügen'),
          ),
        OwnData(store: store),
        const Heading(
          'Auf diesem Gerät',
          hint:
              'Merkliste, Notizen, Suchaufträge, Orte und Selbstauskunft '
              'liegen nur hier.',
        ),
        TextButton(
          key: const Key('living-forget'),
          onPressed: () => _forget(context),
          child: const Text('Alles Gemerkte löschen'),
        ),
      ],
    ),
  );
}

class _SpotDialog extends StatefulWidget {
  const _SpotDialog({required this.host});

  final PluginHost host;

  @override
  State<_SpotDialog> createState() => _SpotDialogState();
}

class _SpotDialogState extends State<_SpotDialog> {
  final _name = TextEditingController();
  PluginPlace? _place;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final name = _name.text.trim();
    return AlertDialog(
      title: const Text('Ort hinzufügen'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FormText(
                key: const Key('spot-name'),
                controller: _name,
                label: 'Name',
                hint: 'Arbeit',
                maxLength: 30,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              PlaceField(
                fieldKey: const Key('spot-place'),
                host: widget.host,
                value: _place,
                onChanged: (place) => setState(() => _place = place),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          key: const Key('spot-ok'),
          onPressed: name.isEmpty || _place == null
              ? null
              : () => Navigator.pop(context, Spot(name, _place!)),
          child: const Text('Hinzufügen'),
        ),
      ],
    );
  }
}
