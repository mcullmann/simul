import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'diary.dart';
import 'diary_entry_page.dart';
import 'history_page.dart';
import 'own_store.dart';
import 'plan_page.dart';
import 'report_page.dart';
import 'take_out.dart';

/// „Für dich“: Tagebuch und Plan. Nichts davon verlässt das Gerät von selbst.
class OwnPage extends StatefulWidget {
  const OwnPage({super.key, required this.host});

  final PluginHost host;

  @override
  State<OwnPage> createState() => _OwnPageState();
}

class _OwnPageState extends State<OwnPage> {
  OwnStore get _store => OwnStore.of(widget.host);
  final _words = TextEditingController();
  bool _searching = false;
  int _shown = 20;

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  Future<void> _write({Mood? mood, DiaryEntry? entry}) => openPage<bool>(
    context,
    DiaryEntryPage(host: widget.host, store: _store, entry: entry, mood: mood),
  );

  Future<void> _backUp() => saveOwn(
    context,
    widget.host,
    name: 'fuer-dich.json',
    text: const JsonEncoder.withIndent(' ').convert(_store.backup()),
  );

  Future<void> _restore() => attempt(context, () async {
    final file = await widget.host.pickFile(const ['json']);
    if (file == null) return;
    final Object? data;
    try {
      data = jsonDecode(utf8.decode(file.bytes));
    } on FormatException {
      throw const PluginException('Die Datei ließ sich nicht lesen.');
    }
    final count = await _store.restore(
      data is Map<dynamic, dynamic> ? data : const {},
    );
    if (!mounted) return;
    showNote(
      context,
      count == 1 ? '1 Eintrag kam dazu' : '$count Einträge kamen dazu',
    );
  });

  Future<void> _clear() async {
    final sure = await confirm(
      context,
      title: 'Alles aus „Für dich“ entfernen?',
      text:
          'Tagebuch, Merkmale und dein Plan verschwinden von diesem Gerät. '
          'Hast du keine Sicherung, sind sie verloren. Das lässt sich nicht zurücknehmen.',
      action: 'Entfernen',
    );
    if (sure && mounted) {
      await attempt(context, _store.clear, done: 'Entfernt');
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_store, _words]),
    builder: (context, _) {
      final skin = context.skin;
      if (_store.error case final error?) {
        return PageList(
          children: [
            Notice(
              strong: true,
              icon: Icons.error_outline,
              text:
                  'Deine Aufzeichnungen ließen sich nicht lesen: $error. Damit '
                  'nichts verloren geht, wird gerade nichts gespeichert.',
            ),
          ],
        );
      }
      if (!_store.isReady) {
        return const Center(child: CircularProgressIndicator());
      }
      final wanted = _words.text.trim().toLowerCase();
      final found = [
        for (final entry in _store.entries)
          if (wanted.isEmpty || entry.text.toLowerCase().contains(wanted))
            entry,
      ];
      const local = Notice(
        icon: Icons.lock_outline,
        text:
            'Das hier liegt verschlüsselt nur auf diesem Gerät. Niemand sonst '
            'kann es lesen, auch deine Gruppen nicht. Meldest du dich in Simul '
            'ab oder geht das Gerät verloren, ist es weg. Mach ab und zu eine '
            'Sicherung.',
      );
      final empty = _store.entries.isEmpty && _store.plan.isEmpty;
      return PageList(
        children: [
          if (empty) local,
          if (_store.unsaved case final draft?)
            Notice(
              key: const Key('own-draft'),
              icon: Icons.history_edu_outlined,
              text: 'Du hast einen Eintrag angefangen.',
              actions: [
                TextButton(
                  key: const Key('own-draft-open'),
                  onPressed: () => _write(),
                  child: Text(
                    'Weiterschreiben, ${showWhen(draft.at, _store.now)}',
                  ),
                ),
              ],
            ),
          Panel(
            title: 'Wie geht es dir gerade?',
            child: MoodRow(onTap: (mood) => _write(mood: mood)),
          ),
          _Way(
            keyName: 'own-plan',
            icon: Icons.assignment_outlined,
            title: 'Mein Plan',
            hint: _store.plan.isEmpty
                ? 'Aufschreiben, was in schweren Zeiten hilft'
                : 'Für schwere Zeiten, Schritt für Schritt',
            onTap: () => openPage<void>(
              context,
              PlanPage(host: widget.host, store: _store),
            ),
          ),
          if (_store.entries.isNotEmpty) ...[
            _Way(
              keyName: 'own-history',
              icon: Icons.show_chart,
              title: 'Verlauf',
              hint: 'Befinden und Merkmale über die Zeit',
              onTap: () => openPage<void>(context, HistoryPage(store: _store)),
            ),
            _Way(
              keyName: 'own-report',
              icon: Icons.description_outlined,
              title: 'Zum Mitnehmen',
              hint: 'Für ein Gespräch, als Text oder Tabelle',
              onTap: () => openPage<void>(
                context,
                ReportPage(host: widget.host, store: _store),
              ),
            ),
          ],
          Heading(
            'Tagebuch',
            trailing: _store.entries.length < 6
                ? null
                : IconButton(
                    key: const Key('diary-search'),
                    tooltip: _searching ? 'Suche schließen' : 'Suchen',
                    onPressed: () => setState(() {
                      _searching = !_searching;
                      _words.clear();
                    }),
                    icon: Icon(_searching ? Icons.close : Icons.search),
                  ),
          ),
          if (_searching)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: TextField(
                key: const Key('diary-words'),
                controller: _words,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'In deinen Einträgen suchen',
                ),
              ),
            ),
          for (final entry in found.take(_shown))
            Panel(
              key: Key('diary-${entry.id}'),
              onTap: () => _write(entry: entry),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Facts([showWhen(entry.at, _store.now)]),
                  if (entry.text.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    EmojiText(
                      entry.text,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: skin.text,
                        fontSize: 16,
                        height: 1.45,
                      ),
                    ),
                  ],
                  if (entry.facts(_store.marks) case final facts
                      when facts.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Facts(facts, lines: 4),
                  ],
                ],
              ),
            ),
          if (found.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: EmptyHint(
                icon: Icons.edit_note_outlined,
                text: wanted.isEmpty
                    ? 'Hier stehen deine Einträge. Es gibt keine Pflicht und '
                          'keine Serie, schreib, wenn dir danach ist.'
                    : 'Dazu steht nichts im Tagebuch',
              ),
            )
          else if (found.length > _shown)
            TextButton(
              onPressed: () => setState(() => _shown += 40),
              child: const Text('Ältere zeigen'),
            ),
          const SizedBox(height: 12),
          if (!empty) local,
          Wrap(
            spacing: 8,
            children: [
              if (!empty)
                TextButton(
                  key: const Key('own-backup'),
                  onPressed: _backUp,
                  child: const Text('Sicherung speichern'),
                ),
              TextButton(
                key: const Key('own-restore'),
                onPressed: _restore,
                child: const Text('Sicherung zurückholen'),
              ),
              if (!empty)
                TextButton(
                  key: const Key('own-clear'),
                  onPressed: _clear,
                  child: const Text('Alles entfernen'),
                ),
            ],
          ),
        ],
      );
    },
  );
}

class _Way extends StatelessWidget {
  const _Way({
    required this.keyName,
    required this.icon,
    required this.title,
    required this.hint,
    required this.onTap,
  });

  final String keyName;
  final IconData icon;
  final String title;
  final String hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    key: Key(keyName),
    contentPadding: EdgeInsets.zero,
    leading: Icon(icon, color: context.skin.accent),
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
    subtitle: Text(hint),
    trailing: const Icon(Icons.chevron_right),
    onTap: onTap,
  );
}
