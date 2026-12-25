import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/circle/circle.dart';
import '../../plugin/kit/kit.dart';
import 'store.dart';
import 'things.dart';

/// Zum Nachschlagen, nach Art und dann nach dem Alphabet.
class InfosPage extends StatelessWidget {
  const InfosPage({super.key, required this.store});

  final FamilyStore store;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Nachschlagen')),
    body: ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final all = store.infos;
        return WithAction(
          actionKey: const Key('info-new'),
          label: 'Eintragen',
          icon: Icons.add,
          onPressed: () => openPage<bool>(context, EditInfo(store: store)),
          child: PageList(
            children: [
              for (final type in InfoType.values)
                if (all.any((i) => i.value.type == type)) ...[
                  Heading(type.label),
                  for (final info in all)
                    if (info.value.type == type)
                      Panel(
                        key: Key('info-${info.key}'),
                        onTap: () => openPage<bool>(
                          context,
                          EditInfo(store: store, info: info),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              info.value.title,
                              style: TextStyle(
                                color: context.skin.text,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (info.value.text.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              EmojiText(
                                info.value.text,
                                style: TextStyle(
                                  color: context.skin.text,
                                  height: 1.4,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                ],
              if (all.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 40),
                  child: EmptyHint(
                    icon: Icons.menu_book_outlined,
                    text:
                        'Hier steht, was sonst immer jemand suchen muss: '
                        'Schuhgrößen, Kinderarzt, Sicherungskasten',
                  ),
                ),
            ],
          ),
        );
      },
    ),
  );
}

class EditInfo extends StatefulWidget {
  const EditInfo({super.key, required this.store, this.info});

  final FamilyStore store;
  final Shared<Info>? info;

  @override
  State<EditInfo> createState() => _EditInfoState();
}

class _EditInfoState extends State<EditInfo> {
  late final _title = TextEditingController(text: widget.info?.value.title);
  late final _text = TextEditingController(text: widget.info?.value.text);
  late InfoType _type = widget.info?.value.type ?? InfoType.house;

  @override
  void dispose() {
    _title.dispose();
    _text.dispose();
    super.dispose();
  }

  Future<bool> _save(BuildContext context) async {
    final (title, text) = (_title.text.trim(), _text.text.trim());
    if (Info.looksSecret('$title\n$text')) {
      final sure = await confirm(
        context,
        title: 'Steht hier ein Passwort?',
        text:
            'Alle in diesem Kreis können das lesen, auf jedem ihrer Geräte. '
            'Passwörter und PIN gehören in einen Passwortmanager.',
        action: 'Trotzdem speichern',
      );
      if (!sure || !context.mounted) return false;
    }
    return attempt(
      context,
      () => widget.store.saveInfo(
        Info(_type, title, text),
        key: widget.info?.key,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FormPage(
    title: widget.info == null ? 'Eintragen' : 'Bearbeiten',
    action: 'Speichern',
    missing: _title.text.trim().isEmpty ? 'Gib einen Titel an.' : null,
    onSave: _save,
    children: [
      Choices(
        values: InfoType.values,
        selected: (type) => type == _type,
        label: (type) => type.label,
        onTap: (type) => setState(() => _type = type),
      ),
      const SizedBox(height: 8),
      FormText(
        key: const Key('info-title'),
        controller: _title,
        label: 'Titel',
        hint: 'Schuhgröße Mia',
        onChanged: (_) => setState(() {}),
      ),
      FormText(
        key: const Key('info-text'),
        controller: _text,
        label: 'Text',
        lines: 8,
        maxLength: 2000,
      ),
      if (widget.info case final info?) ...[
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            key: const Key('info-drop'),
            onPressed: () async {
              final sure = await confirm(
                context,
                title: '${info.value.title} entfernen?',
                text: 'Der Eintrag verschwindet für alle.',
                action: 'Entfernen',
              );
              if (!sure || !context.mounted) return;
              if (await attempt(context, () => widget.store.drop(info)) &&
                  context.mounted) {
                Navigator.pop(context);
              }
            },
            child: const Text('Entfernen'),
          ),
        ),
      ],
    ],
  );
}
