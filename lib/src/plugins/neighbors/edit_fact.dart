import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'check.dart';
import 'edit_note.dart';
import 'note.dart';
import 'store.dart';

/// Etwas unter „Gut zu wissen“ eintragen oder den eigenen [entry] ändern.
class EditFact extends StatefulWidget {
  const EditFact({
    super.key,
    required this.store,
    this.entry,
    this.draft,
    this.boardId,
  });

  final NeighborStore store;
  final Entry<Fact>? entry;

  /// Womit ein neuer Eintrag anfängt.
  final Fact? draft;
  final String? boardId;

  @override
  State<EditFact> createState() => _EditFactState();
}

class _EditFactState extends State<EditFact> {
  late final Fact? _old = widget.entry?.value ?? widget.draft;
  late final _title = TextEditingController(text: _old?.title);
  late final _text = TextEditingController(text: _old?.text);
  late FactType _type = _old?.type ?? FactType.contact;
  late DateTime? _first = _old?.first;
  late int _weeks = _old?.first == null ? 2 : _old!.weeks;
  late List<CardImage> _images = widget.entry?.card.images ?? const [];
  late String? _board =
      widget.entry?.boardId ??
      widget.boardId ??
      widget.store.boards.firstOrNull?.id;

  @override
  void dispose() {
    _title.dispose();
    _text.dispose();
    super.dispose();
  }

  Future<bool> _save(BuildContext context) async {
    final fact = Fact(
      type: _type,
      title: _title.text.trim(),
      text: _text.text.trim(),
      first: _first,
      weeks: _first == null ? 0 : _weeks,
    );
    final board = widget.store.board(_board);
    if (board == null ||
        !await checkForAll(context, board, '${fact.title}\n${fact.text}') ||
        !context.mounted) {
      return false;
    }
    return attempt(
      context,
      () => widget.entry == null
          ? widget.store.addFact(board.id, fact, _images)
          : widget.store.changeFact(widget.entry!, fact, _images),
    );
  }

  @override
  Widget build(BuildContext context) => FormPage(
    title: 'Gut zu wissen',
    action: widget.entry == null ? 'Eintragen' : 'Speichern',
    missing: _title.text.trim().isEmpty ? 'Gib dem Eintrag einen Namen.' : null,
    onSave: _save,
    children: [
      Choices(
        values: FactType.values,
        selected: (type) => type == _type,
        label: (type) => type.label,
        icon: (type) => type.icon,
        keyOf: (type) => Key('fact-${type.name}'),
        onTap: (type) => setState(() => _type = type),
      ),
      FormText(
        key: const Key('fact-title'),
        controller: _title,
        label: 'Name',
        hint: switch (_type) {
          FactType.bins => 'Biotonne',
          FactType.tip => 'Klempnerei Sommer, schnell und fair',
          _ => 'Hausmeister Herr Krüger',
        },
        maxLength: Note.maxTitle,
        onChanged: (_) => setState(() {}),
      ),
      FormText(
        controller: _text,
        label: 'Mehr dazu',
        maxLength: Note.maxText,
        lines: 6,
      ),
      const SizedBox(height: 12),
      PickImages(
        host: widget.store.host,
        images: _images,
        onChanged: (images) => setState(() => _images = images),
      ),
      const Heading('Termin'),
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.event_outlined),
        title: Text(_first == null ? 'Kein Termin' : showDay(_first!)),
        trailing: _first == null
            ? null
            : IconButton(
                tooltip: 'Termin entfernen',
                onPressed: () => setState(() => _first = null),
                icon: const Icon(Icons.close),
              ),
        onTap: () async {
          final today = dayOf(widget.store.now);
          final day = await pickDay(
            context,
            now: widget.store.now,
            initial: _first ?? today,
            first: _first != null && _first!.isBefore(today) ? _first : today,
            last: DateTime(today.year + 2),
          );
          if (day != null && mounted) setState(() => _first = day);
        },
      ),
      if (_first != null)
        Choices(
          values: const [0, 1, 2, 3, 4],
          selected: (weeks) => weeks == _weeks,
          label: Fact.rhythm,
          onTap: (weeks) => setState(() => _weeks = weeks),
        ),
      if (widget.entry == null)
        BoardPicker(
          boards: widget.store.boards,
          value: _board,
          label: 'Wo?',
          onChanged: (id) => setState(() => _board = id),
        ),
    ],
  );
}
