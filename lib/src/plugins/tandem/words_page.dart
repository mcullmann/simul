import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'language.dart';
import 'parts.dart';
import 'store.dart';
import 'words.dart';

/// Gemerkte Wörter und das Wiederholen. Ist alles durch, ist Schluss.
class WordsPage extends StatefulWidget {
  const WordsPage({super.key, required this.host});

  final PluginHost host;

  @override
  State<WordsPage> createState() => _WordsPageState();
}

class _WordsPageState extends State<WordsPage> {
  late final _store = TandemStore.of(widget.host);
  final _search = TextEditingController();
  String _lang = '';

  /// Ab so vielen Wörtern lohnen sich Suche und Auswahl.
  static const _many = 8;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final made = await askWord(
      context,
      offered: _store.offered,
      lang: _store.profile?.learns.keys.firstOrNull ?? '',
    );
    if (made == null || !mounted) return;
    await attempt(
      context,
      () => _store.learn(
        made.word,
        made.meaning,
        lang: made.lang,
        example: made.example,
      ),
    );
  }

  Future<void> _change(Word word) async {
    final made = await askWord(context, offered: _store.offered, word: word);
    if (made == null || !mounted) return;
    await attempt(context, () => _store.changeWord(word, made));
  }

  void _setDrill(Drill drill) =>
      unawaited(attempt(context, () => _store.setDrill(drill)));

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: wordsAsText(_store.words)));
    if (mounted) showNote(context, 'Kopiert');
  }

  Future<void> _save() => attempt(context, () async {
    final path = await widget.host.saveFile(
      'woerter.txt',
      utf8.encode(wordsAsText(_store.words)),
    );
    if (path != null && mounted) showNote(context, 'Gespeichert');
  });

  Future<void> _clear() async {
    final sure = await confirm(
      context,
      title: 'Alle Wörter löschen?',
      text:
          '${_store.words.length} Einträge samt Lernstand verschwinden von '
          'diesem Gerät. Eine Kopie gibt es nur, wenn du sie vorher '
          'gespeichert hast.',
      action: 'Löschen',
    );
    if (sure && mounted) await attempt(context, _store.forgetAllWords);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _store,
    builder: (context, _) {
      if (!_store.loaded) {
        return _store.restored
            ? const PageList(
                children: [
                  SizedBox(height: 12),
                  Notice(
                    text:
                        'Deine Wörter lassen sich gerade nicht lesen. Simul '
                        'versucht es weiter, bis dahin wird nichts geändert.',
                  ),
                ],
              )
            : const Center(child: CircularProgressIndicator());
      }
      final words = _store.words;
      final codes = {
        for (final word in words)
          if (word.lang.isNotEmpty) word.lang,
      };
      final lang = codes.contains(_lang) ? _lang : '';
      final shown = [
        for (final word in words)
          if ((lang.isEmpty || word.lang == lang) &&
              word.contains(_search.text.trim()))
            word,
      ];
      final due = [
        for (final word in _store.due)
          if (lang.isEmpty || word.lang == lang) word,
      ];
      final word = due.firstOrNull;
      return WithAction(
        actionKey: const Key('word-new'),
        label: 'Wort',
        icon: Icons.add,
        onPressed: _add,
        child: PageList(
          children: [
            if (codes.length > 1) ...[
              const SizedBox(height: 12),
              Choices(
                values: codes,
                selected: (code) => code == lang,
                label: (code) => languages[code]!,
                keyOf: (code) => Key('words-$code'),
                onTap: (code) =>
                    setState(() => _lang = code == lang ? '' : code),
              ),
            ],
            if (word != null) ...[
              Heading(
                due.length == 1
                    ? '1 Wort zum Wiederholen'
                    : '${due.length} Wörter zum Wiederholen',
              ),
              // Bei großer Schrift passen die drei nicht in eine Zeile.
              if (MediaQuery.textScalerOf(context).scale(10) > 14)
                Choices(
                  values: Drill.values,
                  selected: (drill) => drill == _store.drill,
                  label: (drill) => drill.label,
                  keyOf: (drill) => Key('drill-${drill.name}'),
                  onTap: _setDrill,
                )
              else
                Segments(
                  values: Drill.values,
                  selected: _store.drill,
                  label: (drill) => drill.label,
                  keyOf: (drill) => Key('drill-${drill.name}'),
                  onSelected: _setDrill,
                ),
              const SizedBox(height: 12),
              DrillCard(
                key: ValueKey((word.id, word.due, _store.drill)),
                word: word,
                drill: _store.drill,
                onAnswer: (knew) =>
                    attempt(context, () => _store.answer(word, knew: knew)),
              ),
            ] else if (words.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Notice(
                icon: Icons.check_circle_outline,
                text: 'Für heute ist alles wiederholt.',
              ),
            ],
            if (words.isNotEmpty) ...[
              Heading(
                'Alle Wörter',
                hint: 'Nur auf diesem Gerät',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Alle kopieren',
                      onPressed: _copy,
                      icon: const Icon(Icons.copy_outlined),
                    ),
                    PopupMenuButton<VoidCallback>(
                      key: const Key('words-menu'),
                      tooltip: 'Mehr',
                      onSelected: (action) => action(),
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          key: const Key('words-import'),
                          value: () => openPage<void>(
                            context,
                            ImportPage(store: _store),
                          ),
                          child: const MenuLine(
                            Icons.input,
                            'Wörter übernehmen',
                          ),
                        ),
                        PopupMenuItem(
                          key: const Key('words-save'),
                          value: _save,
                          child: const MenuLine(
                            Icons.download_outlined,
                            'Als Datei speichern',
                          ),
                        ),
                        PopupMenuItem(
                          key: const Key('words-clear'),
                          value: _clear,
                          child: const MenuLine(
                            Icons.delete_outline,
                            'Alle löschen',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (words.length > _many)
                TextField(
                  key: const Key('words-search'),
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Suchen',
                    prefixIcon: Icon(Icons.search),
                  ),
                ),
              for (final word in shown)
                ListTile(
                  key: Key('word-${word.id}'),
                  contentPadding: EdgeInsets.zero,
                  title: Spoken(word.word),
                  subtitle: word.isFix
                      ? Spoken('Statt: ${word.meaning}')
                      : Spoken(word.meaning),
                  onTap: () => _change(word),
                  trailing: IconButton(
                    tooltip: 'Entfernen',
                    onPressed: () =>
                        attempt(context, () => _store.forget(word)),
                    icon: const Icon(Icons.close),
                  ),
                ),
              if (shown.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Text('Nichts gefunden'),
                ),
            ] else
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: EmptyHint(
                  icon: Icons.style_outlined,
                  text: 'Hier landen Wörter aus deinen Gesprächen',
                  action: 'Aus Anki oder einer Tabelle übernehmen',
                  onAction: () =>
                      openPage<void>(context, ImportPage(store: _store)),
                ),
              ),
          ],
        ),
      );
    },
  );
}

/// Eine Abfrage: erst die Frage, dann die Lösung.
class DrillCard extends StatefulWidget {
  const DrillCard({
    super.key,
    required this.word,
    required this.drill,
    required this.onAnswer,
  });

  final Word word;
  final Drill drill;
  final ValueChanged<bool> onAnswer;

  @override
  State<DrillCard> createState() => _DrillCardState();
}

class _DrillCardState extends State<DrillCard> {
  final _typed = TextEditingController();
  bool _open = false;

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  void _reveal() => setState(() => _open = true);

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final word = widget.word;
    final writes = widget.drill == Drill.write;
    final read = widget.drill == Drill.read && !word.isFix;
    final (front, back) = read
        ? (word.word, word.meaning)
        : (word.meaning, word.word);
    final right = writes && isRight(_typed.text, back, whole: word.isFix);
    return Panel(
      key: const Key('word-card'),
      onTap: _open || writes ? null : _reveal,
      child: Column(
        children: [
          // Gibt der Spalte die ganze Breite, damit alles mittig steht.
          const SizedBox(height: 4, width: double.infinity),
          if (word.isFix || word.lang.isNotEmpty)
            Text(
              word.isFix
                  ? 'Wie heißt es besser?'
                  : read
                  ? languages[word.lang]!
                  : 'Auf ${languages[word.lang]}',
              style: TextStyle(color: skin.textMuted, fontSize: 13),
            ),
          const SizedBox(height: 8),
          Spoken(
            front,
            align: TextAlign.center,
            style: TextStyle(
              color: skin.text,
              fontSize: word.isFix || front.length > 40 ? 18 : 26,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          if (!_open && writes) ...[
            TextField(
              key: const Key('drill-typed'),
              controller: _typed,
              autocorrect: false,
              // Vorschläge der Tastatur verrieten die Lösung.
              enableSuggestions: false,
              textAlign: TextAlign.center,
              textDirection: directionOf(back),
              onSubmitted: (_) => _reveal(),
              decoration: const InputDecoration(labelText: 'Deine Antwort'),
            ),
            const SizedBox(height: 12),
            FilledButton(
              key: const Key('drill-check'),
              onPressed: _reveal,
              child: const Text('Prüfen'),
            ),
          ] else if (!_open)
            Text(
              'Antippen zum Aufdecken',
              textAlign: TextAlign.center,
              style: TextStyle(color: skin.textMuted, fontSize: 14),
            )
          else ...[
            if (writes) ...[
              Text(
                right
                    ? 'Richtig'
                    : _typed.text.trim().isEmpty
                    ? 'Die Lösung'
                    : 'Du hast geschrieben: ${_typed.text.trim()}',
                key: const Key('drill-result'),
                textAlign: TextAlign.center,
                style: TextStyle(color: skin.textMuted),
              ),
              const SizedBox(height: 6),
            ],
            if (word.isFix)
              FixedText(word.meaning, word.word)
            else
              Spoken(
                back,
                align: TextAlign.center,
                style: TextStyle(color: skin.text, fontSize: 18),
              ),
            if (word.example.isNotEmpty) ...[
              const SizedBox(height: 8),
              Spoken(
                word.example,
                align: TextAlign.center,
                style: TextStyle(color: skin.textMuted, height: 1.4),
              ),
            ],
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                OutlinedButton(
                  key: const Key('word-unknown'),
                  onPressed: () => widget.onAnswer(false),
                  child: const Text('Noch nicht'),
                ),
                FilledButton(
                  key: const Key('word-known'),
                  onPressed: () => widget.onAnswer(true),
                  child: const Text('Gewusst'),
                ),
              ],
            ),
          ],
          const SizedBox(height: 4),
        ],
      ),
    );
  }
}

/// Wörter aus Anki oder einer Tabelle übernehmen, mit Vorschau.
class ImportPage extends StatefulWidget {
  const ImportPage({super.key, required this.store});

  final TandemStore store;

  @override
  State<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends State<ImportPage> {
  final _text = TextEditingController();
  late String _lang = widget.store.profile?.learns.keys.firstOrNull ?? '';
  List<WordDraft> _found = const [];

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _read() =>
      setState(() => _found = wordsFromText(_text.text, lang: _lang));

  Future<void> _pick() => attempt(context, () async {
    final file = await widget.store.host.pickFile(const ['txt', 'csv', 'tsv']);
    if (file == null || !mounted) return;
    if (file.bytes.length > 4000000) {
      throw const PluginException('Die Datei ist zu groß.');
    }
    _text.text = utf8.decode(file.bytes, allowMalformed: true);
    _read();
  });

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final offered = {...widget.store.offered, if (_lang.isNotEmpty) _lang};
    return FormPage(
      title: 'Wörter übernehmen',
      action: _found.isEmpty
          ? 'Übernehmen'
          : _found.length == 1
          ? '1 Wort übernehmen'
          : '${_found.length} Wörter übernehmen',
      missing: _text.text.trim().isEmpty
          ? 'Füge Text ein oder öffne eine Datei.'
          : _found.isEmpty
          ? 'Darin sind keine Paare aus Wort und Bedeutung zu erkennen.'
          : null,
      onSave: (context) => attempt(context, () async {
        final added = await widget.store.learnAll(_found);
        if (context.mounted) {
          showNote(
            context,
            added == 1 ? '1 Wort ist neu' : '$added Wörter sind neu',
          );
        }
      }),
      children: [
        const SizedBox(height: 12),
        Text(
          'Je Zeile ein Wort und seine Bedeutung, getrennt durch Tabulator, '
          'Semikolon oder Komma. In Anki heißt das „Notizen als reiner Text“. '
          'Bilder und Ton bleiben weg. Was du schon hast, bleibt samt '
          'Lernstand.',
          style: TextStyle(color: skin.textMuted, height: 1.4),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          key: const Key('import-file'),
          onPressed: _pick,
          icon: const Icon(Icons.folder_open_outlined),
          label: const Text('Datei öffnen'),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('import-text'),
          controller: _text,
          minLines: 4,
          maxLines: 8,
          onChanged: (_) => _read(),
          decoration: const InputDecoration(
            labelText: 'Text',
            alignLabelWithHint: true,
          ),
        ),
        if (offered.isNotEmpty) ...[
          const SizedBox(height: 12),
          Picker<String>(
            label: 'Sprache der Wörter',
            values: offered.toList(),
            value: _lang.isEmpty ? null : _lang,
            show: fullName,
            none: 'Keine Angabe',
            onChanged: (code) {
              _lang = code ?? '';
              _read();
            },
          ),
        ],
        if (_found.isNotEmpty) ...[
          const Heading('Vorschau'),
          for (final word in _found.take(5))
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Spoken(word.word, maxLines: 2),
              subtitle: Spoken(word.meaning, maxLines: 2),
            ),
          if (_found.length > 5)
            Text(
              'und ${_found.length - 5} weitere',
              style: TextStyle(color: skin.textMuted),
            ),
        ],
      ],
    );
  }
}
