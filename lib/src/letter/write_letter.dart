import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../chat/chat_providers.dart';
import '../core/file_service.dart';
import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';
import '../meeting/meetings.dart';
import '../plugin/kit/kit.dart';
import '../skin/skin.dart';
import '../together/together.dart';
import 'letters.dart';

/// Schreibt einen Brief oder legt eine Zeitkapsel an.
Future<void> writeLetter(BuildContext context, String roomId) =>
    openPage<void>(context, _WritePage(roomId: roomId));

/// Legt etwas in eine Zeitkapsel, die es schon gibt.
Future<void> addToCapsule(BuildContext context, CardRef card, String title) =>
    openPage<void>(
      context,
      _WritePage(roomId: card.roomId, capsule: card, capsuleTitle: title),
    );

/// Wann etwas ankommen soll.
enum _When {
  tomorrow('Morgen'),
  threeDays('In 3 Tagen'),
  week('In einer Woche'),
  month('In einem Monat'),
  year('In einem Jahr'),
  day('Tag wählen');

  const _When(this.label);

  final String label;

  DateTime? from(DateTime now) => switch (this) {
    tomorrow => DateTime(now.year, now.month, now.day + 1),
    threeDays => DateTime(now.year, now.month, now.day + 3),
    week => DateTime(now.year, now.month, now.day + 7),
    month => _months(now, 1),
    year => _months(now, 12),
    day => null,
  };

  /// Aus dem 31. Januar wird Ende Februar, nicht Anfang März.
  static DateTime _months(DateTime now, int count) {
    final last = DateTime(now.year, now.month + count + 1, 0).day;
    return DateTime(now.year, now.month + count, now.day.clamp(1, last));
  }
}

const _hours = {0: '0 Uhr', 8: '8 Uhr', 12: '12 Uhr', 18: '18 Uhr'};

/// Mehr nimmt der Kern in einer Karte nicht an.
const _maxBytes = 20 * 1024;

class _WritePage extends ConsumerStatefulWidget {
  const _WritePage({required this.roomId, this.capsule, this.capsuleTitle});

  final String roomId;

  /// Die Zeitkapsel, in die es kommt. `null`: Es entsteht etwas Neues.
  final CardRef? capsule;
  final String? capsuleTitle;

  @override
  ConsumerState<_WritePage> createState() => _WritePageState();
}

class _WritePageState extends ConsumerState<_WritePage> {
  final _title = EmojiTextController();
  final _text = EmojiTextController();
  final _pictures = <PickedFile>[];

  /// Schon hochgeladene Bilder, damit ein zweiter Versuch nicht neu beginnt.
  final _uploaded = <String, CardImageInfo>{};
  bool _group = false;
  _When _when = _When.week;
  DateTime? _day;
  int _hour = 8;
  bool _busy = false;
  String? _error;

  bool get _adds => widget.capsule != null;

  DateTime _now() => ref.read(clockProvider)();

  DateTime get _opens {
    final now = _now();
    final day = _when.from(now) ?? _day ?? now;
    return DateTime(day.year, day.month, day.day, _hour);
  }

  /// Ob der Chat seine Nachrichten löscht, bevor der Brief ankommt.
  bool get _vanishesFirst {
    final lifetime = ref.read(roomProvider(widget.roomId))?.vanishMs?.toInt();
    return lifetime != null &&
        _opens.isAfter(_now().add(Duration(milliseconds: lifetime)));
  }

  @override
  void dispose() {
    _title.dispose();
    _text.dispose();
    super.dispose();
  }

  Future<void> _pickDay() async {
    final now = _now();
    final first = DateTime(now.year, now.month, now.day + 1);
    final day = await showDatePicker(
      context: context,
      initialDate: _day ?? first,
      firstDate: first,
      lastDate: DateTime(now.year + 50, now.month, now.day),
      locale: Localizations.maybeLocaleOf(context),
    );
    if (day == null || !mounted) return;
    setState(() {
      _day = day;
      _when = _When.day;
    });
  }

  Future<void> _pickPictures() async {
    final files = ref.read(fileServiceProvider);
    final picked = files.hasGallery
        ? await files.pickMedia()
        : await files.pickFiles();
    if (!mounted) return;
    setState(() {
      _error = picked.any((f) => !f.isImage)
          ? 'Hinein können nur Bilder'
          : null;
      _pictures.addAll(
        picked
            .where((f) => f.isImage)
            .take(maxLetterPictures - _pictures.length),
      );
    });
  }

  Future<LetterText> _content() async {
    final core = ref.read(coreProvider);
    for (final picture in _pictures) {
      _uploaded[picture.path] ??= await core.uploadCardImage(
        widget.roomId,
        await File(picture.path).readAsBytes(),
        width: picture.width,
        height: picture.height,
      );
    }
    return LetterText(_text.text.trim(), [
      for (final picture in _pictures) _uploaded[picture.path]!,
    ]);
  }

  Future<void> _send() async {
    final title = _title.text.trim();
    final empty = _text.text.trim().isEmpty && _pictures.isEmpty;
    final problem = _group && title.isEmpty
        ? 'Der Name der Zeitkapsel fehlt'
        : empty && !_group
        ? 'Schreib etwas oder lege ein Bild dazu'
        : !_adds && !_opens.isAfter(_now())
        ? 'Der Zeitpunkt ist schon vorbei'
        : !_adds && _vanishesFirst
        ? 'Nachrichten verschwinden in diesem Chat vorher. Wähle einen '
              'früheren Zeitpunkt.'
        : null;
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final content = await _content();
      final data = content.toJson();
      if (utf8.encode(data).length > _maxBytes) {
        throw const CoreException('Das ist zu lang für einen Brief');
      }
      if (widget.capsule case final card?) {
        await ref.read(coreProvider).sendMove(card.roomId, card.eventId, data);
      } else {
        final opens = _opens;
        final when = longTime(opens, DateTime(0));
        await ref
            .read(coreProvider)
            .startTogether(
              widget.roomId,
              TogetherInfo(
                kind: _group ? capsuleKind : letterKind,
                title: _group ? title : 'Brief',
                data: data,
                opensMs: BigInt.from(opens.millisecondsSinceEpoch),
              ),
              _group
                  ? 'Zeitkapsel „$title“, sie geht auf am $when.\n'
                        '(Zum Öffnen braucht es Simul.)'
                  : 'Ein Brief, er kommt an am $when.\n'
                        '(Zum Lesen braucht es Simul.)',
            );
      }
      if (mounted) Navigator.pop(context);
    } on CoreException catch (e) {
      _fail(e.message);
    } on FileSystemException {
      _fail('Das Bild lässt sich nicht lesen');
    }
  }

  void _fail(String text) {
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = text;
    });
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Scaffold(
      backgroundColor: skin.background,
      appBar: AppBar(
        title: EmojiText(widget.capsuleTitle ?? 'Brief oder Zeitkapsel'),
      ),
      body: Column(
        children: [
          Expanded(
            child: PageList(
              children: [
                if (!_adds) ...[
                  Segments<bool>(
                    values: const [false, true],
                    selected: _group,
                    label: (group) => group ? 'Zeitkapsel' : 'Brief',
                    keyOf: (group) => Key('letter-group-$group'),
                    onSelected: (group) => setState(() => _group = group),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _group
                        ? 'Alle im Chat können etwas hineinlegen, bis sie '
                              'aufgeht. Simul zeigt erst dann, was darin liegt.'
                        : 'Der Brief ist unterwegs, bis er ankommt. Simul '
                              'zeigt ihn erst dann.',
                    style: TextStyle(color: skin.textMuted, height: 1.35),
                  ),
                  const SizedBox(height: 16),
                ],
                if (_group) ...[
                  TextField(
                    key: const Key('letter-title'),
                    controller: _title,
                    maxLength: 60,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      labelText: 'Name der Zeitkapsel',
                      hintText: 'Silvester',
                      counterText: '',
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  key: const Key('letter-text'),
                  controller: _text,
                  minLines: 8,
                  maxLines: null,
                  maxLength: maxLetterText,
                  textCapitalization: TextCapitalization.sentences,
                  style: TextStyle(color: skin.text, fontSize: 17, height: 1.6),
                  decoration: InputDecoration(
                    labelText: _group ? 'Dein Beitrag (freiwillig)' : 'Text',
                    alignLabelWithHint: true,
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final picture in _pictures)
                      InputChip(
                        label: Text(picture.name),
                        onDeleted: () =>
                            setState(() => _pictures.remove(picture)),
                      ),
                    if (_pictures.length < maxLetterPictures)
                      OutlinedButton.icon(
                        key: const Key('letter-picture'),
                        onPressed: _busy ? null : _pickPictures,
                        icon: const Icon(Icons.image_outlined),
                        label: const Text('Bild dazulegen'),
                      ),
                  ],
                ),
                if (!_adds) ..._time(skin),
                if (_error case final error?)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Text(
                      error,
                      key: const Key('letter-error'),
                      style: TextStyle(color: skin.danger),
                    ),
                  ),
              ],
            ),
          ),
          BottomActions(
            note: _adds ? null : longTime(_opens, _now()),
            primary: FilledButton(
              key: const Key('letter-send'),
              onPressed: _busy ? null : _send,
              child: Text(
                _adds
                    ? 'Hineinlegen'
                    : _group
                    ? 'Zeitkapsel anlegen'
                    : 'Brief abschicken',
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _time(SkinTokens skin) => [
    Heading(_group ? 'Geht auf' : 'Kommt an'),
    Choices<_When>(
      values: _When.values,
      selected: (w) => w == _when,
      label: (w) => w.label,
      keyOf: (w) => Key('letter-when-${w.name}'),
      onTap: (w) => w == _When.day ? _pickDay() : setState(() => _when = w),
    ),
    const SizedBox(height: 12),
    Choices<int>(
      values: _hours.keys,
      selected: (h) => h == _hour,
      label: (h) => _hours[h]!,
      keyOf: (h) => Key('letter-hour-$h'),
      onTap: (h) => setState(() => _hour = h),
    ),
  ];
}
