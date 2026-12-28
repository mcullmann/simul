import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import '../../plugin/kit/rounds/rounds.dart';
import 'area.dart';

class EditMeetup extends StatefulWidget {
  const EditMeetup({
    super.key,
    required this.area,
    required this.store,
    this.entry,
    this.template,
  });

  final MeetupArea area;
  final RoundStore store;
  final Entry<Round>? entry;
  final Round? template;

  @override
  State<EditMeetup> createState() => _EditMeetupState();
}

class _EditMeetupState extends State<EditMeetup> {
  late final Round? _from = widget.entry?.value ?? widget.template;
  late final _form = RoundForm(
    from: _from,
    now: widget.store.now,
    spot: widget.entry == null ? '' : widget.store.spotOf(widget.entry!.key),
    note: widget.entry == null ? '' : widget.store.noteOf(widget.entry!.key),
    board: widget.entry?.boardId ?? widget.store.boards.firstOrNull?.id,
  );
  late final MeetupInfo? _info = _from == null ? null : MeetupInfo.of(_from);
  late Cost _cost = _info?.cost ?? Cost.own;
  late bool _private = _info?.private ?? false;
  late bool _stepFree = _info?.stepFree ?? false;
  late CardImage? _photo = widget.entry?.card.images.firstOrNull;
  late final _youngest = TextEditingController(text: '${_info?.from ?? ''}');
  late final _oldest = TextEditingController(text: '${_info?.to ?? ''}');

  @override
  void initState() {
    super.initState();
    if (widget.entry == null) _form.taken = 0;
  }

  @override
  void dispose() {
    _form.dispose();
    _youngest.dispose();
    _oldest.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  int? _age(TextEditingController field) {
    final age = int.tryParse(field.text.trim());
    return age != null && age >= 18 && age <= 99 ? age : null;
  }

  Future<bool> _save(BuildContext context) async {
    final now = widget.store.now;
    final round = _form.build(
      now,
      more: MeetupInfo(
        from: _age(_youngest),
        to: _age(_oldest),
        cost: _cost,
        private: _private,
        stepFree: _stepFree,
      ).toData(),
    );
    if (!await checkPersonal(context, '${round.title}\n${round.text}') ||
        !context.mounted) {
      return false;
    }
    final text = widget.area.asText(round, now);
    final spot = _form.spot.text.trim();
    final images = [?_photo];
    return attempt(
      context,
      () => widget.entry == null
          ? widget.store.offer(
              _form.board!,
              round,
              text: text,
              spot: spot,
              images: images,
            )
          : widget.store.change(
              widget.entry!,
              round,
              text: text,
              spot: spot,
              images: images,
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final area = widget.area;
    return FormPage(
      title: widget.entry == null ? 'Treffen anbieten' : 'Treffen bearbeiten',
      action: widget.entry == null ? 'Anbieten' : 'Speichern',
      missing:
          _form.missing(widget.store.now) ??
          (_form.topic.isEmpty ? 'Wähle ein Thema.' : null),
      onSave: _save,
      children: [
        FormText(
          key: const Key('round-title'),
          controller: _form.title,
          label: 'Was habt ihr vor?',
          hint: 'Zusammen kochen, ligurisch',
          maxLength: Round.maxTitle,
          onChanged: (_) => _changed(),
        ),
        if (widget.entry == null)
          BoardPicker(
            boards: widget.store.boards,
            value: _form.board,
            label: 'Tafel',
            onChanged: (id) => setState(() => _form.board = id),
          ),
        const Heading('Thema'),
        Choices(
          values: area.topics.keys,
          selected: (topic) => topic == _form.topic,
          label: area.topicName,
          keyOf: (topic) => Key('round-$topic'),
          onTap: (topic) => setState(() => _form.topic = topic),
        ),
        RoundTime(
          form: _form,
          now: widget.store.now,
          canMonthly: true,
          canEnd: false,
          onChanged: _changed,
        ),
        RoundPlace(host: widget.store.host, form: _form, onChanged: _changed),
        SwitchListTile(
          key: const Key('meetup-private'),
          contentPadding: EdgeInsets.zero,
          title: const Text('In einer Wohnung'),
          subtitle: const Text('Steht dabei, damit alle es vorher wissen'),
          value: _private,
          onChanged: (value) => setState(() => _private = value),
        ),
        MoreFields(
          open: _from != null,
          summary:
              '${_form.seats} freie Plätze, ${_cost.sentence}. Dazu Ende, '
              'Foto, Alter und Beschreibung.',
          children: [
            EndField(form: _form, onChanged: _changed),
            const Heading('Wer'),
            NumberField(
              label: 'Freie Plätze',
              hint: 'Zu viert bis sechst kommt jeder zu Wort',
              value: _form.seats,
              max: 9,
              onChanged: (seats) => setState(() => _form.seats = seats),
            ),
            LeastField(form: _form, onChanged: _changed),
            Row(
              spacing: 12,
              children: [
                Expanded(
                  child: FormText(
                    controller: _youngest,
                    label: 'Alter ab',
                    number: true,
                    maxLength: 2,
                  ),
                ),
                Expanded(
                  child: FormText(
                    controller: _oldest,
                    label: 'Alter bis',
                    number: true,
                    maxLength: 2,
                  ),
                ),
              ],
            ),
            const Heading('Kosten'),
            Choices(
              values: Cost.values,
              selected: (cost) => cost == _cost,
              label: (cost) => cost.label,
              onTap: (cost) => setState(() => _cost = cost),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Ohne Stufen erreichbar'),
              value: _stepFree,
              onChanged: (value) => setState(() => _stepFree = value),
            ),
            PhotoField(
              host: widget.store.host,
              image: _photo,
              hint:
                  'Sehen alle auf der Tafel. Zeig keine Haustür und niemanden, '
                  'der nicht gefragt wurde.',
              onChanged: (image) => setState(() => _photo = image),
            ),
            const Heading('Beschreibung'),
            FormText(
              key: const Key('round-text'),
              controller: _form.text,
              label: 'Beschreibung (freiwillig)',
              hint: 'Ablauf, was mitzubringen ist, für wen es gedacht ist',
              lines: 6,
              maxLength: Round.maxText,
            ),
          ],
        ),
      ],
    );
  }
}
