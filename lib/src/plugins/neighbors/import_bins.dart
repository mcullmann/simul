import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/ical.dart';
import '../../plugin/kit/kit.dart';
import 'check.dart';
import 'note.dart';
import 'store.dart';

/// Übernimmt Abfuhrtermine aus einer Kalenderdatei oder einem Abo. An die
/// Nachbarschaft gehen nur die gewählten Namen und Tage: Adresse des Abos, Ort
/// und Beschreibung können die Anschrift enthalten.
class ImportBins extends StatefulWidget {
  const ImportBins({super.key, required this.store});

  static const maxTitles = 20;

  final NeighborStore store;

  /// Die Tage je Name ab [now], ein Jahr weit.
  static Map<String, List<DateTime>> read(IcsFile file, DateTime now) {
    final bins = <String, Set<DateTime>>{};
    final hits = file.between(now, DateTime(now.year + 1, now.month, now.day));
    for (final hit in hits) {
      final title = String.fromCharCodes(
        hit.event.title.trim().runes.take(Note.maxTitle),
      );
      if (title.isEmpty) continue;
      if (!bins.containsKey(title) && bins.length >= maxTitles) continue;
      final days = bins[title] ??= {};
      if (days.length < Fact.maxDays) days.add(dayOf(hit.start));
    }
    return {
      for (final MapEntry(:key, :value) in bins.entries)
        key: value.toList()..sort(),
    };
  }

  @override
  State<ImportBins> createState() => _ImportBinsState();
}

class _ImportBinsState extends State<ImportBins> {
  Map<String, List<DateTime>>? _bins;
  Set<String> _chosen = {};
  List<String> _hints = const [];
  late String? _board = widget.store.boards.firstOrNull?.id;

  PluginHost get _host => widget.store.host;

  Future<void> _read(Future<List<int>?> Function() load) =>
      attempt(context, () async {
        final bytes = await load();
        if (bytes == null) return;
        final IcsFile file;
        try {
          file = IcsFile.parseBytes(bytes);
        } on FormatException catch (error) {
          throw PluginException(error.message);
        }
        final bins = ImportBins.read(file, widget.store.now);
        if (bins.isEmpty) {
          throw const PluginException(
            'Darin steht kein Termin für das nächste Jahr.',
          );
        }
        if (!mounted) return;
        setState(() {
          _bins = bins;
          _chosen = {...bins.keys};
          _hints = file.hints;
        });
      });

  Future<List<int>> _load(PluginService service) async {
    final answer = await _host.request(service.id, const ServiceRequest(''));
    if (!answer.ok) {
      throw PluginException('Der Kalender antwortet nicht (${answer.status}).');
    }
    return answer.bytes;
  }

  Future<bool> _save(BuildContext context) async {
    final board = widget.store.board(_board);
    if (board == null ||
        !await checkForAll(context, board, _chosen.join('\n')) ||
        !context.mounted) {
      return false;
    }
    return attempt(
      context,
      () => widget.store.setBins(board.id, {
        for (final MapEntry(:key, :value) in _bins!.entries)
          if (_chosen.contains(key)) key: value,
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bins = _bins;
    return FormPage(
      title: 'Müllkalender übernehmen',
      action: 'Übernehmen',
      missing: bins == null
          ? 'Wähl zuerst einen Kalender.'
          : _chosen.isEmpty
          ? 'Wähl aus, was alle sehen sollen.'
          : null,
      onSave: _save,
      children: [
        const SizedBox(height: 12),
        Text(
          'Viele Städte und Entsorger bieten die Abfuhrtermine als '
          'Kalenderdatei (ICS) an. Verschobene Tage an Feiertagen sind darin '
          'schon berücksichtigt.',
          style: TextStyle(color: context.skin.textMuted, height: 1.4),
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.tonalIcon(
            key: const Key('bins-file'),
            onPressed: () =>
                _read(() async => (await _host.pickFile(const ['ics']))?.bytes),
            icon: const Icon(Icons.upload_file_outlined, size: 18),
            label: const Text('Datei wählen'),
          ),
        ),
        const SizedBox(height: 8),
        ServiceGate(
          host: _host,
          kind: ServiceKind.ics,
          builder: (context, services) => Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final service in services)
                OutlinedButton.icon(
                  key: Key('bins-${service.id}'),
                  onPressed: () => _read(() => _load(service)),
                  icon: const Icon(Icons.sync, size: 18),
                  label: Text('Aus „${service.name}“ lesen'),
                ),
            ],
          ),
        ),
        if (bins != null) ...[
          const Heading('Was sollen alle sehen?'),
          for (final MapEntry(key: title, value: days) in bins.entries)
            CheckboxListTile(
              key: Key('bin-$title'),
              contentPadding: EdgeInsets.zero,
              title: Text(title),
              subtitle: Text(
                '${days.length == 1 ? '1 Termin' : '${days.length} Termine'}, '
                'zuerst ${showDay(days.first, now: widget.store.now)}',
              ),
              value: _chosen.contains(title),
              onChanged: (value) => setState(
                () =>
                    value ?? false ? _chosen.add(title) : _chosen.remove(title),
              ),
            ),
          for (final hint in _hints) Notice(text: hint),
          const Notice(
            icon: Icons.lock_outline,
            text:
                'Geteilt werden nur diese Namen und Tage. Woher der Kalender '
                'kommt, bleibt auf deinem Gerät.',
          ),
          BoardPicker(
            boards: widget.store.boards,
            value: _board,
            label: 'Wo?',
            onChanged: (id) => setState(() => _board = id),
          ),
        ],
      ],
    );
  }
}
