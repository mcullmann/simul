import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'post.dart';
import 'post_page.dart';
import 'store.dart';

/// Was in einer Gruppe zum Nachschlagen bleibt: Adressen, Bücher, Rechte.
List<Widget> infoList(
  BuildContext context,
  SupportStore store,
  PluginBoard group,
) {
  final infos = store.infos(group.id);
  return [
    for (final info in infos)
      Panel(
        key: Key('info-${info.key}'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              info.value.title,
              style: TextStyle(
                color: context.skin.text,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (info.value.text.isNotEmpty) ...[
              const SizedBox(height: 6),
              SelectableText(
                info.value.text,
                style: TextStyle(color: context.skin.text, height: 1.45),
              ),
            ],
            EntryHead(
              store: store,
              entry: info,
              alias: '',
              own: [
                (
                  Icons.edit_outlined,
                  'Bearbeiten',
                  () => openPage<bool>(
                    context,
                    InfoEditor(store: store, boardId: group.id, entry: info),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    if (infos.isEmpty)
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 48),
        child: EmptyHint(
          icon: Icons.menu_book_outlined,
          text: store.mayLead(group, store.host.me.id)
              ? 'Adressen, Bücher, Rechte: was sich zum Nachschlagen lohnt'
              : 'Hier stellt die Begleitung ein, was sich zum Nachschlagen lohnt',
        ),
      ),
  ];
}

class InfoEditor extends StatefulWidget {
  const InfoEditor({
    super.key,
    required this.store,
    required this.boardId,
    this.entry,
  });

  final SupportStore store;
  final String boardId;
  final Entry<Info>? entry;

  @override
  State<InfoEditor> createState() => _InfoEditorState();
}

class _InfoEditorState extends State<InfoEditor> {
  late final _title = TextEditingController(text: widget.entry?.value.title);
  late final _text = TextEditingController(text: widget.entry?.value.text);

  @override
  void dispose() {
    _title.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormPage(
    title: widget.entry == null ? 'Neuer Eintrag' : 'Eintrag bearbeiten',
    action: 'Speichern',
    missing: _title.text.trim().isEmpty
        ? 'Hier fehlt noch die Überschrift.'
        : fits(_text.text, Info.maxText)
        ? null
        : 'Der Text ist etwas zu lang.',
    onSave: (context) => attempt(
      context,
      () => widget.store.saveInfo(
        widget.boardId,
        Info(title: _title.text.trim(), text: _text.text.trim()),
        widget.entry,
      ),
    ),
    children: [
      FormText(
        key: const Key('info-title'),
        controller: _title,
        label: 'Überschrift',
        hint: 'Beratung vor Ort',
        onChanged: (_) => setState(() {}),
      ),
      FormText(
        key: const Key('info-text'),
        controller: _text,
        label: 'Text',
        maxLength: Info.maxText,
        lines: 14,
        onChanged: (_) => setState(() {}),
      ),
    ],
  );
}
