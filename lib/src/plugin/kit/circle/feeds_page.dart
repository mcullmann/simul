import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../api.dart';
import '../kit.dart';
import 'calendar.dart';
import 'feeds.dart';
import 'ics.dart';
import 'occasion.dart';
import 'store.dart';

/// Eigene Kalender einbinden, einlesen und mitnehmen.
List<PopupMenuEntry<VoidCallback>> calendarMenu(
  BuildContext context,
  CircleStore store,
  CalendarWords words,
) => [
  if (store is ForeignCalendars)
    PopupMenuItem(
      key: const Key('calendar-feeds'),
      value: () =>
          openPage<void>(context, FeedsPage(store: store, words: words)),
      child: const MenuLine(Icons.add_link, 'Eigene Kalender einbinden'),
    ),
  if (words.imports(store))
    PopupMenuItem(
      key: const Key('calendar-import'),
      value: () => importCalendar(context, store, words),
      child: const MenuLine(
        Icons.upload_file_outlined,
        'Kalenderdatei einlesen',
      ),
    ),
  if (store.host.canSaveFile && store.occasions.isNotEmpty)
    PopupMenuItem(
      key: const Key('calendar-export'),
      value: () => exportCalendar(context, store),
      child: const MenuLine(
        Icons.save_alt_outlined,
        'Als Kalenderdatei speichern',
      ),
    ),
];

Future<void> importCalendar(
  BuildContext context,
  CircleStore store,
  CalendarWords words,
) async {
  PluginFile? file;
  final picked = await attempt(context, () async {
    file = await store.host.pickFile(const ['ics']);
  });
  if (!picked || file == null || !context.mounted) return;
  final IcsFile calendar;
  try {
    calendar = IcsFile.parseBytes(file!.bytes);
  } on FormatException catch (e) {
    showNote(context, e.message);
    return;
  }
  final offers = offersOf(calendar, store.now);
  if (offers.isEmpty) {
    showNote(context, 'Darin steht kein kommender Termin.');
    return;
  }
  await openPage<bool>(
    context,
    ImportPage(
      store: store,
      words: words,
      offers: offers,
      hints: calendar.hints,
    ),
  );
}

Future<void> exportCalendar(BuildContext context, CircleStore store) async {
  final sure = await confirm(
    context,
    title: 'Als Kalenderdatei speichern?',
    text:
        'Die Datei ist nicht verschlüsselt. Darin stehen Titel, Zeiten und '
        'Orte, aber keine Notizen, Antworten und Personen.',
    action: 'Speichern',
  );
  if (!sure || !context.mounted) return;
  final text = writeIcs(
    store.circle!.name,
    draftsOf(store.occasions),
    now: store.now,
  );
  String? path;
  await attempt(context, () async {
    path = await store.host.saveFile('Kalender.ics', utf8.encode(text));
  });
  if (path != null && context.mounted) showNote(context, 'Gespeichert');
}

/// Zeigt, was alle lesen werden, bevor etwas eingetragen wird.
class ImportPage extends StatefulWidget {
  const ImportPage({
    super.key,
    required this.store,
    required this.words,
    required this.offers,
    this.hints = const [],
  });

  final CircleStore store;
  final CalendarWords words;
  final List<IcsOffer> offers;
  final List<String> hints;

  @override
  State<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends State<ImportPage> {
  static const _max = 100;

  final _chosen = <String>{};
  final _groups = <String>{};
  late String _type = widget.words.types.keys.first;
  bool _notes = false;

  @override
  void initState() {
    super.initState();
    _chosen.addAll(
      [
        for (final offer in widget.offers)
          if (!_isKnown(offer)) offer.key,
      ].take(_max),
    );
  }

  Occasion? _known(IcsOffer offer) => widget.store.occasion(offer.key)?.value;

  /// Steht schon da und ist unverändert.
  bool _isKnown(IcsOffer offer) => switch (_known(offer)) {
    final old? =>
      old.title == offer.occasion.title &&
          old.day == offer.occasion.day &&
          old.minutes == offer.occasion.minutes &&
          old.length == offer.occasion.length &&
          old.last == offer.occasion.last &&
          old.place == offer.occasion.place &&
          old.repeatText == offer.occasion.repeatText &&
          old.until == offer.occasion.until,
    null => false,
  };

  bool get _hasNotes => widget.offers.any((o) => o.occasion.note.isNotEmpty);

  Future<bool> _save(BuildContext context) async {
    final some = [
      for (final offer in widget.offers)
        if (_chosen.contains(offer.key)) offer,
    ];
    return attempt(context, () async {
      for (final offer in some) {
        final old = _known(offer);
        await widget.store.save(
          Occasion.of({
            ...offer.occasion.toData(),
            // Was hier schon ergänzt wurde, bleibt beim erneuten Einlesen.
            'type': old?.type ?? _type,
            'groups': old?.groups ?? _groups.toList(),
            'remind': ?old?.remind,
            if (old?.asks ?? false) 'asks': true,
            'answerBy': ?old?.answerBy,
            'places': ?old?.places,
            'meet': ?old?.meet,
            'tasks': ?old?.tasks,
            if (old?.rides ?? false) 'rides': true,
            'note': _notes ? offer.occasion.note : old?.note ?? '',
          })!,
          key: offer.key,
          quiet: some.length > 3,
        );
        // Auch wenn es unterbrochen wird, bleibt das Übrige gewählt.
        if (mounted) setState(() => _chosen.remove(offer.key));
      }
    }, done: some.length == 1 ? 'Eingetragen' : '${some.length} eingetragen');
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final (store, words) = (widget.store, widget.words);
    final groups = words.groups(store);
    return FormPage(
      title: 'Termine übernehmen',
      action: switch (_chosen.length) {
        1 => '1 Termin eintragen',
        final n => '$n Termine eintragen',
      },
      missing: _chosen.isEmpty
          ? 'Wähle mindestens einen Termin.'
          : _chosen.length > _max
          ? 'Höchstens $_max auf einmal.'
          : null,
      onSave: _save,
      children: [
        Notice(
          icon: Icons.visibility_outlined,
          text: 'Was du auswählst, sehen dann alle in ${store.circle!.name}.',
        ),
        for (final hint in widget.hints.take(5)) Notice(text: hint),
        if (widget.hints.length > 5)
          Text(
            'und ${widget.hints.length - 5} weitere Hinweise',
            style: TextStyle(color: skin.textMuted),
          ),
        const Heading('Art'),
        Choices(
          values: [
            for (final type in words.types.keys)
              if (type != 'birthday') type,
          ],
          selected: (type) => type == _type,
          label: (type) => words.types[type]!.$1,
          keyOf: (type) => Key('import-type-$type'),
          onTap: (type) => setState(() => _type = type),
        ),
        if (groups.isNotEmpty) ...[
          Heading(words.groupsTitle, hint: 'Ohne Auswahl gilt es für alle.'),
          Choices(
            values: groups.keys,
            selected: _groups.contains,
            label: (id) => groups[id]!,
            keyOf: (id) => Key('import-group-$id'),
            onTap: (id) => setState(() {
              if (!_groups.remove(id)) _groups.add(id);
            }),
          ),
        ],
        if (_hasNotes)
          SwitchListTile(
            key: const Key('import-notes'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Notizen mit übernehmen'),
            subtitle: const Text(
              'Darin stehen manchmal Zugangsdaten oder Namen anderer',
            ),
            value: _notes,
            onChanged: (value) => setState(() => _notes = value),
          ),
        Heading(
          'Termine',
          trailing: TextButton(
            key: const Key('import-all'),
            onPressed: () => setState(() {
              if (_chosen.isEmpty) {
                _chosen.addAll(widget.offers.map((o) => o.key).take(_max));
              } else {
                _chosen.clear();
              }
            }),
            child: Text(_chosen.isEmpty ? 'Alle wählen' : 'Keinen wählen'),
          ),
        ),
        for (final offer in widget.offers) _tile(offer),
      ],
    );
  }

  Widget _tile(IcsOffer offer) {
    final o = offer.occasion;
    final day = o.next(dayOf(widget.store.now)) ?? o.day;
    return CheckboxListTile(
      key: Key('import-${offer.key}'),
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      value: _chosen.contains(offer.key),
      onChanged: (value) => setState(
        () => value! ? _chosen.add(offer.key) : _chosen.remove(offer.key),
      ),
      title: EmojiText(o.title),
      subtitle: Text(
        [
          '${showDay(day, now: widget.store.now)}, ${o.timeText(day)}',
          if (o.repeat != Repeat.none) o.repeatText,
          if (o.place.isNotEmpty) o.place,
          if (_notes && o.note.isNotEmpty) o.note.replaceAll('\n', ' '),
          if (_isKnown(offer))
            'steht schon da'
          else if (_known(offer) != null)
            'geändert',
        ].join(' · '),
        maxLines: 4,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

/// Eigene Kalender, die nur auf diesem Gerät erscheinen.
class FeedsPage extends StatelessWidget {
  const FeedsPage({super.key, required this.store, required this.words});

  final ForeignCalendars store;
  final CalendarWords words;

  Future<void> _connect(BuildContext context, ServiceKind kind) async {
    PluginService? service;
    await attempt(context, () async {
      service = await store.host.connectService(context, kind);
    });
    if (service == null || !context.mounted) return;
    // Der Strom der Dienste meldet den neuen gleich darauf.
    await Future<void>.delayed(Duration.zero);
    final feed = store.feeds
        .where((f) => f.service.id == service!.id)
        .firstOrNull;
    if (feed == null || !context.mounted) return;
    feed.needsChoice
        ? await _choose(context, feed)
        : await store.readFeed(feed);
  }

  Future<void> _choose(BuildContext context, CalendarFeed feed) async {
    var all = const <DavCalendar>[];
    final ok = await attempt(context, () async {
      all = await store.calendarsOf(feed);
    });
    if (!ok || !context.mounted) return;
    if (all.isEmpty) {
      showNote(context, 'Dieser Zugang hat keine Kalender mit Terminen.');
      return;
    }
    final chosen = await openSheet<List<DavCalendar>>(
      context,
      _ChooseSheet(all: all, chosen: {for (final c in feed.chosen) c.path}),
    );
    if (chosen != null) await store.chooseCalendars(feed, chosen);
  }

  String _state(CalendarFeed feed) => [
    if (feed.service.kind == ServiceKind.caldav)
      feed.needsChoice
          ? 'Noch kein Kalender gewählt'
          : feed.chosen.map((c) => c.name).join(', '),
    if (feed.isLoading)
      'wird gelesen'
    else if (feed.at case final at?) ...[
      feed.count == 1 ? '1 Termin' : '${feed.count} Termine',
      'gelesen ${showAgo(at, now: store.now)}',
    ],
  ].join(' · ');

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Eigene Kalender')),
    body: ListenableBuilder(
      listenable: store,
      builder: (context, _) => PageList(
        children: [
          Text(
            'Ferien, Müllabfuhr oder deine Arbeit: Eingebundene Kalender '
            'stehen neben den gemeinsamen Terminen. Nur du siehst sie, und '
            'Simul ändert darin nichts.',
            style: TextStyle(color: context.skin.textMuted, height: 1.4),
          ),
          const SizedBox(height: 12),
          for (final feed in store.feeds) _feed(context, feed),
          const Heading('Hinzufügen'),
          for (final (kind, icon, hint) in const [
            (
              ServiceKind.ics,
              Icons.rss_feed_outlined,
              'Eine Adresse vom Anbieter, oft mit .ics am Ende',
            ),
            (
              ServiceKind.caldav,
              Icons.dns_outlined,
              'Nextcloud, Radicale und andere eigene Server',
            ),
          ])
            ListTile(
              key: Key('connect-${kind.name}'),
              contentPadding: EdgeInsets.zero,
              leading: Icon(icon),
              title: Text(kind.label),
              subtitle: Text(hint),
              trailing: const Icon(Icons.add),
              onTap: () => _connect(context, kind),
            ),
          const SizedBox(height: 12),
          Text(
            'Der Anbieter eines Kalenders erfährt deine IP-Adresse und wann '
            'Simul ihn liest. Gelesen wird höchstens alle sechs Stunden, '
            'solange der Bereich offen ist.',
            style: TextStyle(color: context.skin.textMuted, height: 1.4),
          ),
        ],
      ),
    ),
  );

  Widget _feed(BuildContext context, CalendarFeed feed) => Panel(
    key: Key('feed-${feed.service.id}'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          key: Key('feed-shown-${feed.service.id}'),
          contentPadding: EdgeInsets.zero,
          title: Text(feed.name),
          subtitle: Text(_state(feed)),
          value: feed.shown,
          onChanged: (value) => store.showFeed(feed, value),
        ),
        if (feed.error case final error?)
          Notice(strong: true, icon: Icons.error_outline, text: error),
        for (final hint in feed.hints.take(3)) Notice(text: hint),
        Wrap(
          spacing: 8,
          children: [
            if (feed.service.kind == ServiceKind.caldav)
              TextButton(
                key: Key('feed-choose-${feed.service.id}'),
                onPressed: () => _choose(context, feed),
                child: const Text('Kalender wählen'),
              ),
            if (!feed.needsChoice)
              TextButton(
                key: Key('feed-read-${feed.service.id}'),
                onPressed: feed.isLoading ? null : () => store.readFeed(feed),
                child: const Text('Jetzt lesen'),
              ),
            if (words.imports(store) && feed.count > 0)
              TextButton(
                key: Key('feed-share-${feed.service.id}'),
                onPressed: () => openPage<bool>(
                  context,
                  ImportPage(
                    store: store,
                    words: words,
                    offers: store.offersFrom(feed),
                  ),
                ),
                child: const Text('Termine für alle übernehmen'),
              ),
          ],
        ),
      ],
    ),
  );
}

class _ChooseSheet extends StatefulWidget {
  const _ChooseSheet({required this.all, required this.chosen});

  final List<DavCalendar> all;
  final Set<String> chosen;

  @override
  State<_ChooseSheet> createState() => _ChooseSheetState();
}

class _ChooseSheetState extends State<_ChooseSheet> {
  late final _chosen = {...widget.chosen};

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Heading('Welche Kalender?', hint: 'Simul liest nur die gewählten.'),
      for (final (i, one) in widget.all.indexed)
        CheckboxListTile(
          key: Key('dav-$i'),
          contentPadding: EdgeInsets.zero,
          title: Text(one.name),
          value: _chosen.contains(one.path),
          onChanged: (value) => setState(
            () => value! ? _chosen.add(one.path) : _chosen.remove(one.path),
          ),
        ),
      const SizedBox(height: 12),
      FilledButton(
        key: const Key('dav-ok'),
        onPressed: () => Navigator.pop(context, [
          for (final one in widget.all)
            if (_chosen.contains(one.path)) one,
        ]),
        child: const Text('Übernehmen'),
      ),
    ],
  );
}
