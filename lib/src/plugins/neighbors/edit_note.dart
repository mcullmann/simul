import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'note.dart';
import 'replies.dart';
import 'store.dart';

/// Einen Zettel schreiben oder den eigenen [entry] ändern.
class EditNote extends StatefulWidget {
  const EditNote({super.key, required this.store, this.entry});

  final NeighborStore store;
  final Entry<Note>? entry;

  @override
  State<EditNote> createState() => _EditNoteState();
}

class _EditNoteState extends State<EditNote> {
  late final Note? _old = widget.entry?.value;
  late final _title = TextEditingController(text: _old?.title);
  late final _text = TextEditingController(text: _old?.text);
  late NoteType _type = _old?.type ?? NoteType.need;
  late List<CardImage> _images = widget.entry?.card.images ?? const [];
  late DateTime? _day = _old?.at;
  late int _minutes = switch (_old?.at) {
    final at? => at.hour * 60 + at.minute,
    _ => 18 * 60,
  };
  late bool _urgent = _old?.urgent ?? false;
  late String _recipient = _old?.recipient ?? '';
  late String? _board =
      widget.entry?.boardId ?? widget.store.boards.firstOrNull?.id;

  /// `null`: Es bleibt beim Üblichen, beim Ändern bei der alten Frist.
  int? _days;
  StreamSubscription<List<PluginMember>>? _watching;
  List<PluginMember> _members = const [];

  int get _span => _days ?? _type.days;
  DateTime? get _at => _day == null ? null : timeOn(_day!, _minutes);

  @override
  void initState() {
    super.initState();
    _watch();
  }

  @override
  void dispose() {
    unawaited(_watching?.cancel());
    _title.dispose();
    _text.dispose();
    super.dispose();
  }

  void _watch() {
    unawaited(_watching?.cancel());
    final board = _board;
    if (board == null) return;
    _watching = widget.store.host.members(board).listen((members) {
      setState(
        () => _members = [
          for (final member in members)
            if (!member.isOwn && !member.invited) member,
        ],
      );
    }, onError: (Object _) {});
  }

  DateTime get _until {
    // Ein Zettel mit Zeitpunkt hängt bis zum Ende dieses Tages.
    if (_at case final at?) return dayOf(addDays(at, 1));
    if (_days == null && _old != null && _old.at == null) return _old.until;
    return widget.store.now.add(Duration(days: _span));
  }

  String? get _missing {
    if (_title.text.trim().isEmpty) return 'Schreib, worum es geht.';
    final (at, now) = (_at, widget.store.now);
    if (at == null) return null;
    if (at.isBefore(now) && at != _old?.at) {
      return 'Dieser Zeitpunkt ist schon vorbei.';
    }
    final start = widget.entry?.card.at ?? now;
    return _until.difference(start).inDays >= Note.maxDays
        ? 'Ein Zettel hängt höchstens ${Note.maxDays} Tage.'
        : null;
  }

  Future<bool> _save(BuildContext context) async {
    final (title, text) = (_title.text.trim(), _text.text.trim());
    final board = widget.store.board(_board);
    if (board == null) return false;
    if (!await checkForAll(context, board, '$title\n$text')) return false;
    if (!context.mounted) return false;
    final urgent = _urgent && _type.canBeUrgent;
    if (urgent && !(_old?.urgent ?? false)) {
      final sure = await confirm(
        context,
        title: 'Allen als eilig melden?',
        text:
            'Der Zettel steht einen Tag lang ganz oben und meldet sich bei '
            'allen, die Eiliges nicht abgeschaltet haben. Simul ersetzt keinen '
            'Notruf: Bei Gefahr zuerst 112 oder 110 wählen.',
        action: 'Als eilig aufhängen',
      );
      if (!sure || !context.mounted) return false;
    }
    final note = Note(
      type: _type,
      title: title,
      text: text,
      until: _until,
      at: _at,
      urgent: urgent,
      recipient: _type == NoteType.parcel ? _recipient : '',
    );
    return attempt(
      context,
      () => widget.entry == null
          ? widget.store.hang(board.id, note, _images)
          : widget.store.change(widget.entry!, note, _images),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.store.now;
    return FormPage(
      title: widget.entry == null ? 'Zettel aufhängen' : 'Zettel ändern',
      action: widget.entry == null ? 'Aufhängen' : 'Speichern',
      missing: _missing,
      onSave: _save,
      children: [
        Choices(
          values: NoteType.values,
          selected: (type) => type == _type,
          label: (type) => type.label,
          icon: (type) => type.icon,
          keyOf: (type) => Key('type-${type.name}'),
          onTap: (type) => setState(() => _type = type),
        ),
        const SizedBox(height: 8),
        FormText(
          key: const Key('note-title'),
          controller: _title,
          label: 'Worum geht es?',
          hint: _type.example,
          maxLength: Note.maxTitle,
          lines: 3,
          onChanged: (_) => setState(() {}),
        ),
        FormText(
          key: const Key('note-text'),
          controller: _text,
          label: 'Mehr dazu',
          maxLength: Note.maxText,
          lines: 8,
        ),
        const SizedBox(height: 12),
        if (_type == NoteType.parcel && _members.isNotEmpty) ...[
          Picker<String>(
            label: 'Für wen?',
            values: [for (final member in _members) member.user.id],
            value: _recipient.isEmpty ? null : _recipient,
            show: (id) =>
                shortName(_members.firstWhere((m) => m.user.id == id).user),
            none: 'Nicht in der Liste',
            onChanged: (id) => setState(() => _recipient = id ?? ''),
          ),
          const SizedBox(height: 12),
        ],
        if (_type.canBeUrgent)
          SwitchListTile(
            key: const Key('note-urgent'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Eilig'),
            subtitle: const Text('Rohrbruch, Gasgeruch, vermisste Person'),
            value: _urgent,
            onChanged: (value) => setState(() => _urgent = value),
          ),
        PickImages(
          host: widget.store.host,
          images: _images,
          onChanged: (images) => setState(() => _images = images),
        ),
        if (_type != NoteType.parcel) ...[
          const Heading('Wann?'),
          if (_day == null)
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                key: const Key('note-when'),
                onPressed: () async {
                  final day = await pickDay(context, now: now, first: now);
                  if (day != null && mounted) setState(() => _day = day);
                },
                icon: const Icon(Icons.event_outlined),
                label: const Text('Tag und Uhrzeit nennen'),
              ),
            )
          else ...[
            DayTimeField(
              keyName: 'note',
              day: _day,
              minutes: _minutes,
              now: now,
              onDay: (day) => setState(() => _day = day),
              onMinutes: (minutes) => setState(() => _minutes = minutes),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() => _day = null),
                child: const Text('Ohne Zeitpunkt'),
              ),
            ),
          ],
        ],
        if (_day == null) ...[
          const Heading('Wie lange soll er hängen?'),
          Choices(
            values: {1, 3, 7, 14, 30, _type.days}.toList()..sort(),
            selected: (days) =>
                days == (_old == null || _old.at != null ? _span : _days),
            label: (days) => days == 1 ? '1 Tag' : '$days Tage',
            onTap: (days) => setState(() => _days = days),
          ),
          if (_old != null && _days == null && _old.at == null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Facts(['Bisher bis ${showDay(_old.until)}']),
            ),
        ],
        const SizedBox(height: 12),
        const Notice(
          icon: Icons.sell_outlined,
          text:
              'Zum Verkaufen, Verschenken oder für längeres Verleihen mit '
              'Kalender passt der Marktplatz besser.',
        ),
        if (widget.entry == null)
          BoardPicker(
            boards: widget.store.boards,
            value: _board,
            label: 'Wo?',
            onChanged: (id) {
              setState(() {
                _board = id;
                _recipient = '';
                _members = const [];
              });
              _watch();
            },
          ),
      ],
    );
  }
}

/// Bis zu vier Bilder wählen, beim Ändern auch die schon gesendeten.
class PickImages extends StatelessWidget {
  const PickImages({
    super.key,
    required this.host,
    required this.images,
    required this.onChanged,
  });

  static const most = 4;

  final PluginHost host;
  final List<CardImage> images;
  final ValueChanged<List<CardImage>> onChanged;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      for (final (i, image) in images.indexed)
        SizedBox.square(
          dimension: 72,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(context.skin.controlRadius),
                child: switch (image) {
                  NewImage(:final bytes) => Image.memory(
                    bytes,
                    fit: BoxFit.cover,
                    cacheWidth: 216,
                    errorBuilder: (_, _, _) =>
                        const NoPicture(icon: Icons.image_outlined),
                  ),
                  PluginImage() => host.picture(image),
                },
              ),
              Align(
                alignment: Alignment.topRight,
                child: IconButton.filledTonal(
                  key: Key('image-remove-$i'),
                  tooltip: 'Bild entfernen',
                  visualDensity: VisualDensity.compact,
                  iconSize: 16,
                  onPressed: () => onChanged([...images]..removeAt(i)),
                  icon: const Icon(Icons.close),
                ),
              ),
            ],
          ),
        ),
      if (images.length < most)
        OutlinedButton.icon(
          key: const Key('image-add'),
          onPressed: () => attempt(context, () async {
            final picked = await host.pickImages();
            if (picked.isNotEmpty && context.mounted) {
              onChanged([...images, ...picked].take(most).toList());
            }
          }),
          icon: const Icon(Icons.add_a_photo_outlined),
          label: const Text('Bild dazu'),
        ),
    ],
  );
}
