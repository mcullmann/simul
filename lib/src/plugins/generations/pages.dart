import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'offer.dart';
import 'store.dart';

const circles = BoardWords(
  one: 'Kreis',
  many: 'Kreise',
  newOne: 'Kreis gründen',
  icon: Icons.diversity_1_outlined,
  headline: 'Jung und Alt im Gespräch',
  intro:
      'Die einen erzählen, die anderen hören zu. Die einen erklären das Handy, '
      'die anderen das Handwerk. Am besten gründet einen Kreis, wer die Leute '
      'kennt: ein Mehrgenerationenhaus, ein Verein, eine Gemeinde.',
  searchLabel: 'Ort oder Name',
  nameHint: 'Mehrgenerationenhaus Mitte',
  options: [closedBoard, sealedBoard],
);

/// Größere Schrift für alles darin, zusätzlich zur Einstellung des Systems.
class LargeText extends StatelessWidget {
  const LargeText({super.key, required this.store, required this.child});

  final GenerationsStore store;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final media = MediaQuery.of(context);
      // Nur größer, nie über das hinaus, was die Seiten noch fassen.
      final scale = (media.textScaler.scale(16) / 16 * 1.3).clamp(1.0, 2.2);
      return MediaQuery(
        data: store.large
            ? media.copyWith(textScaler: TextScaler.linear(scale))
            : media,
        child: child,
      );
    },
  );
}

Widget _page(GenerationsStore store, WidgetBuilder builder) => LargeText(
  store: store,
  child: StoreBuilder(
    store: store,
    start: BoardsView(store: store, words: circles, isStart: true),
    builder: builder,
  ),
);

void _open(BuildContext context, GenerationsStore store, Widget page) =>
    openPage<void>(context, LargeText(store: store, child: page));

class PeoplePage extends StatelessWidget {
  PeoplePage({super.key, required PluginHost host})
    : store = GenerationsStore.of(host);

  final GenerationsStore store;

  @override
  Widget build(BuildContext context) => _page(store, (context) {
    final mine = store.mine;
    final others = store.others;
    return PageList(
      children: [
        BoardBar(store: store, words: circles),
        if (mine == null)
          Panel(
            title: 'Was möchtest du?',
            hint:
                'Mit einem kurzen Eintrag finden dich die anderen, und du '
                'siehst, wer zu dir passt.',
            child: FilledButton(
              key: const Key('offer-new'),
              onPressed: () => _open(context, store, EditOffer(store: store)),
              child: const Text('Eintrag anlegen'),
            ),
          )
        else
          Panel(
            title: 'Dein Eintrag',
            hint: 'Zu sehen bis ${showDay(mine.value.until)}',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  mine.value.roles.map((role) => role.label).join(', '),
                  style: TextStyle(color: context.skin.text),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: () => _open(
                        context,
                        store,
                        EditOffer(store: store, entry: mine),
                      ),
                      child: const Text('Bearbeiten'),
                    ),
                    TextButton(
                      key: const Key('offer-remove'),
                      onPressed: () async {
                        final sure = await confirm(
                          context,
                          title: 'Eintrag entfernen?',
                          text: 'Gespräche und Geschichten bleiben.',
                          action: 'Entfernen',
                        );
                        if (sure && context.mounted) {
                          await attempt(context, () => store.removeEntry(mine));
                        }
                      },
                      child: const Text('Entfernen'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        if (others.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 40),
            child: store.isLoading
                ? const Center(child: CircularProgressIndicator())
                : const EmptyHint(
                    icon: Icons.diversity_1_outlined,
                    text: 'Hier stehen die Einträge der anderen',
                  ),
          )
        else
          const Heading('Im Kreis'),
        for (final (offer, fits) in others)
          _OfferTile(store: store, entry: offer, fits: fits),
      ],
    );
  });
}

class _OfferTile extends StatelessWidget {
  const _OfferTile({
    required this.store,
    required this.entry,
    required this.fits,
  });

  final GenerationsStore store;
  final Entry<Offer> entry;
  final Set<Role> fits;

  Future<void> _write(BuildContext context) async {
    final text = await askText(
      context,
      title: '${shortName(entry.sender)} schreiben',
      action: 'Senden',
      label: 'Ein paar Worte',
      hint: 'Wer du bist und worüber du gern reden würdest',
      maxLength: 1000,
      lines: 6,
      required: false,
    );
    if (text == null || !context.mounted) return;
    await attempt(
      context,
      () async => store.host.openChat(await store.write(entry, text)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final offer = entry.value;
    final chat = store.chats
        .where((c) => c.peer == entry.sender.id)
        .firstOrNull;
    return Panel(
      key: Key('offer-${entry.sender.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              store.host.avatar(entry.sender),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      shortName(entry.sender),
                      style: TextStyle(
                        color: skin.text,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Facts([
                      if (offer.age case final age?) age.label,
                      offer.ways.map((way) => way.label).join(', '),
                      if (offer.place case final place?) showPlace(place),
                    ]),
                  ],
                ),
              ),
              CardMenu(
                host: store.host,
                onRemove: store.removeCard,
                card: entry.card,
                moderates: store.moderates(entry.boardId),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final role in offer.roles)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(role.icon, size: 20, color: skin.accent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      role.sentence,
                      style: TextStyle(
                        color: skin.text,
                        height: 1.35,
                        fontWeight: fits.contains(role)
                            ? FontWeight.w700
                            : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (fits.isNotEmpty) ...[
            const SizedBox(height: 10),
            const Tag('Passt zu deinem Eintrag', strong: true),
          ],
          if (offer.topics.isNotEmpty) ...[
            const SizedBox(height: 10),
            EmojiText(offer.topics, style: TextStyle(color: skin.text)),
          ],
          if (offer.about.isNotEmpty) ...[
            const SizedBox(height: 8),
            EmojiText(
              offer.about,
              style: TextStyle(color: skin.textMuted, height: 1.4),
            ),
          ],
          const SizedBox(height: 14),
          OutlinedButton(
            key: Key('write-${entry.sender.id}'),
            onPressed: chat == null
                ? () => _write(context)
                : () => store.host.openChat(chat.id),
            child: Text(chat == null ? 'Schreiben' : 'Zum Gespräch'),
          ),
        ],
      ),
    );
  }
}

class EditOffer extends StatefulWidget {
  const EditOffer({super.key, required this.store, this.entry});

  final GenerationsStore store;
  final Entry<Offer>? entry;

  @override
  State<EditOffer> createState() => _EditOfferState();
}

class _EditOfferState extends State<EditOffer> {
  late Offer _offer =
      widget.entry?.value ??
      Offer(ways: const {Way.text, Way.call}, until: widget.store.now);
  late final _topics = TextEditingController(text: _offer.topics);
  late final _about = TextEditingController(text: _offer.about);
  late String? _board = widget.store.boards.firstOrNull?.id;
  late bool _adult = widget.entry != null;

  @override
  void dispose() {
    _topics.dispose();
    _about.dispose();
    super.dispose();
  }

  Set<T> _toggle<T>(Set<T> all, T value) =>
      all.contains(value) ? ({...all}..remove(value)) : {...all, value};

  @override
  Widget build(BuildContext context) => FormPage(
    title: 'Dein Eintrag',
    missing:
        _offer.missing ??
        (_adult ? null : 'Bestätige noch, dass du volljährig bist.'),
    onSave: (context) async {
      final (topics, about) = (_topics.text.trim(), _about.text.trim());
      if (!await checkPersonal(context, '$topics\n$about') ||
          !context.mounted) {
        return false;
      }
      return attempt(
        context,
        () => widget.store.save(
          _offer.copyWith(topics: topics, about: about),
          boardId: _board,
        ),
      );
    },
    children: [
      const Heading('Was möchtest du?', hint: 'Mehreres ist möglich.'),
      for (final role in Role.values)
        CheckboxListTile(
          key: Key('role-${role.name}'),
          contentPadding: EdgeInsets.zero,
          secondary: Icon(role.icon),
          title: Text(role.sentence),
          value: _offer.roles.contains(role),
          onChanged: (_) => setState(
            () => _offer = _offer.copyWith(roles: _toggle(_offer.roles, role)),
          ),
        ),
      FormText(
        controller: _topics,
        label: 'Themen',
        hint: 'Eisenbahn, Garten, Nähen, Handy einrichten',
        maxLength: Offer.maxTopics,
        lines: 2,
      ),
      FormText(
        controller: _about,
        label: 'Über dich',
        maxLength: Offer.maxAbout,
        lines: 6,
      ),
      const Heading('Wie?'),
      Choices(
        values: Way.values,
        selected: _offer.ways.contains,
        label: (way) => way.label,
        icon: (way) => way.icon,
        onTap: (way) => setState(
          () => _offer = _offer.copyWith(ways: _toggle(_offer.ways, way)),
        ),
      ),
      if (_offer.ways.contains(Way.meet)) ...[
        const SizedBox(height: 12),
        PlaceField(
          host: widget.store.host,
          value: _offer.place,
          onChanged: (place) =>
              setState(() => _offer = _offer.copyWith(place: () => place)),
        ),
      ],
      const Heading('Dein Alter', hint: 'Freiwillig'),
      Choices(
        values: AgeBand.values,
        selected: (age) => age == _offer.age,
        label: (age) => age.label,
        onTap: (age) => setState(
          () => _offer = _offer.copyWith(
            age: () => age == _offer.age ? null : age,
          ),
        ),
      ),
      if (widget.entry == null) ...[
        BoardPicker(
          boards: widget.store.boards,
          value: _board,
          label: 'In welchem Kreis?',
          onChanged: (id) => setState(() => _board = id),
        ),
        const SizedBox(height: 8),
        CheckboxListTile(
          key: const Key('offer-adult'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Ich bin mindestens 18 Jahre alt'),
          subtitle: const Text(
            'Für Jüngere braucht es eine Begleitung vor Ort, etwa in Schule '
            'oder Verein.',
          ),
          value: _adult,
          onChanged: (value) => setState(() => _adult = value!),
        ),
      ],
    ],
  );
}

/// Das Erzählcafé.
class StoriesPage extends StatelessWidget {
  StoriesPage({super.key, required PluginHost host})
    : store = GenerationsStore.of(host);

  final GenerationsStore store;

  void _tell(BuildContext context, {String prompt = '', String? boardId}) =>
      _open(
        context,
        store,
        EditStory(store: store, prompt: prompt, boardId: boardId),
      );

  Future<void> _wish(BuildContext context) async {
    final board = await pickBoard(context, store.boards);
    if (board == null || !context.mounted) return;
    final text = await askText(
      context,
      title: 'Frage an den Kreis',
      action: 'Fragen',
      label: 'Was möchtest du wissen?',
      hint: 'Wie war das, als …',
      maxLength: Story.maxPrompt,
    );
    if (text == null || !context.mounted) return;
    await attempt(context, () => store.wish(board, text));
  }

  @override
  Widget build(BuildContext context) => _page(store, (context) {
    final stories = store.stories;
    final wishes = store.wishes;
    return PageList(
      children: [
        Panel(
          title: store.prompt,
          hint: 'Die Frage dieser Woche',
          child: FilledButton(
            key: const Key('story-weekly'),
            onPressed: () => _tell(context, prompt: store.prompt),
            child: const Text('Erzählen'),
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton(
              key: const Key('story-own'),
              onPressed: () => _tell(context),
              child: const Text('Etwas anderes erzählen'),
            ),
            OutlinedButton(
              key: const Key('wish-new'),
              onPressed: () => _wish(context),
              child: const Text('Etwas fragen'),
            ),
          ],
        ),
        if (wishes.isNotEmpty) const Heading('Fragen aus dem Kreis'),
        for (final wish in wishes)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: EmojiText(wish.value),
            subtitle: Text(
              '${shortName(wish.sender)}, ${showAgo(wish.since, now: store.now)}',
            ),
            trailing: CardMenu(
              host: store.host,
              onRemove: store.removeCard,
              card: wish.card,
              moderates: store.moderates(wish.boardId),
            ),
            onTap: () =>
                _tell(context, prompt: wish.value, boardId: wish.boardId),
          ),
        if (stories.isNotEmpty)
          Heading(
            'Erzählt',
            trailing: stories.any((s) => s.isOwn)
                ? TextButton(
                    key: const Key('stories-copy'),
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(
                          text: [
                            for (final story in stories.reversed)
                              if (story.isOwn)
                                [
                                  if (story.value.prompt.isNotEmpty)
                                    story.value.prompt,
                                  story.value.text,
                                ].join('\n'),
                          ].join('\n\n'),
                        ),
                      );
                      if (context.mounted) {
                        showNote(context, 'Deine Geschichten sind kopiert.');
                      }
                    },
                    child: const Text('Meine kopieren'),
                  )
                : null,
          ),
        for (final story in stories) _StoryTile(store: store, entry: story),
        if (stories.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: EmptyHint(
              icon: Icons.menu_book_outlined,
              text: 'Hier stehen die Geschichten aus dem Kreis',
            ),
          )
        else if (store.hasOlder)
          TextButton(
            onPressed: store.isLoading
                ? null
                : () => attempt(context, store.loadOlder),
            child: const Text('Ältere laden'),
          ),
      ],
    );
  });
}

class _StoryTile extends StatelessWidget {
  const _StoryTile({required this.store, required this.entry});

  final GenerationsStore store;
  final Entry<Story> entry;

  Future<void> _answer(BuildContext context) async {
    final text = await askText(
      context,
      title: '${shortName(entry.sender)} antworten',
      action: 'Senden',
      label: 'Nur für euch beide',
      hint: 'Was du gern noch wissen würdest',
      maxLength: 1000,
      lines: 6,
    );
    if (text == null || !context.mounted) return;
    await attempt(
      context,
      () async => store.host.openChat(await store.writeAbout(entry, text)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final story = entry.value;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              store.host.avatar(entry.sender, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Facts([
                  entry.isOwn ? 'Du' : shortName(entry.sender),
                  showAgo(entry.since, now: store.now),
                ]),
              ),
              CardMenu(
                host: store.host,
                onRemove: store.removeCard,
                card: entry.card,
                moderates: store.moderates(entry.boardId),
                own: [
                  (
                    Icons.edit_outlined,
                    'Bearbeiten',
                    () => _open(
                      context,
                      store,
                      EditStory(store: store, entry: entry),
                    ),
                  ),
                ],
              ),
            ],
          ),
          if (story.prompt.isNotEmpty) ...[
            const SizedBox(height: 8),
            EmojiText(
              story.prompt,
              style: TextStyle(color: skin.text, fontWeight: FontWeight.w700),
            ),
          ],
          const SizedBox(height: 8),
          SelectableText(
            story.text,
            style: TextStyle(color: skin.text, fontSize: 16, height: 1.55),
          ),
          if (!entry.isOwn) ...[
            const SizedBox(height: 10),
            OutlinedButton(
              key: Key('answer-${entry.card.id}'),
              onPressed: () => _answer(context),
              child: const Text('Nachfragen'),
            ),
          ],
        ],
      ),
    );
  }
}

class EditStory extends StatefulWidget {
  const EditStory({
    super.key,
    required this.store,
    this.prompt = '',
    this.boardId,
    this.entry,
  });

  final GenerationsStore store;
  final String prompt;
  final String? boardId;
  final Entry<Story>? entry;

  @override
  State<EditStory> createState() => _EditStoryState();
}

class _EditStoryState extends State<EditStory> {
  late final _prompt = TextEditingController(
    text: widget.entry?.value.prompt ?? widget.prompt,
  );
  late final _text = TextEditingController(text: widget.entry?.value.text);
  late String? _board = widget.boardId ?? widget.store.boards.firstOrNull?.id;

  @override
  void dispose() {
    _prompt.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormPage(
    title: widget.entry == null ? 'Erzählen' : 'Geschichte bearbeiten',
    action: widget.entry == null ? 'Erzählen' : 'Speichern',
    missing: _text.text.trim().isEmpty ? 'Hier fehlt noch der Text.' : null,
    onSave: (context) async {
      final story = Story(prompt: _prompt.text.trim(), text: _text.text.trim());
      if (!await checkPersonal(context, story.text) || !context.mounted) {
        return false;
      }
      return attempt(
        context,
        () => widget.entry == null
            ? widget.store.tell(_board!, story)
            : widget.store.change(widget.entry!, story),
      );
    },
    children: [
      FormText(
        controller: _prompt,
        label: 'Worum geht es?',
        maxLength: Story.maxPrompt,
        lines: 3,
      ),
      FormText(
        key: const Key('story-text'),
        controller: _text,
        label: 'Deine Geschichte',
        helper: 'Namen anderer lässt du besser weg.',
        maxLength: Story.maxText,
        lines: 16,
        onChanged: (_) => setState(() {}),
      ),
      if (widget.entry == null)
        BoardPicker(
          boards: widget.store.boards,
          value: _board,
          label: 'In welchem Kreis?',
          onChanged: (id) => setState(() => _board = id),
        ),
    ],
  );
}

/// Anleitungen, Schriftgröße und Rat gegen Betrug.
class HelpPage extends StatelessWidget {
  HelpPage({super.key, required PluginHost host})
    : store = GenerationsStore.of(host);

  final GenerationsStore store;

  @override
  Widget build(BuildContext context) => LargeText(
    store: store,
    child: ListenableBuilder(
      listenable: store,
      builder: (context, _) => PageList(
        children: [
          SwitchListTile(
            key: const Key('large-text'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Größere Schrift'),
            subtitle: const Text('Gilt in diesem Bereich'),
            value: store.large,
            onChanged: (value) => attempt(context, () => store.setLarge(value)),
          ),
          Panel(
            key: const Key('open-safety'),
            title: 'Sicher bleiben',
            hint: 'Woran man Betrug am Telefon und im Netz erkennt',
            onTap: () => _open(context, store, const SafetyPage()),
            child: const Text('Ansehen'),
          ),
          const Heading(
            'Merkzettel',
            hint: 'Anleitungen aus deinen Gesprächen, nur auf diesem Gerät',
          ),
          if (store.guides.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: EmptyHint(
                icon: Icons.checklist_outlined,
                text:
                    'Hier stehen Schritt-für-Schritt-Anleitungen, die dir '
                    'jemand schickt',
              ),
            ),
          for (final guide in store.guides)
            Panel(
              title: guide.title,
              hint: guide.from.isEmpty ? null : 'Von ${guide.from}',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Steps(guide.steps),
                  TextButton(
                    onPressed: () async {
                      final sure = await confirm(
                        context,
                        title: 'Anleitung entfernen?',
                        text: 'Sie steht noch im Gespräch, bis du es löschst.',
                        action: 'Entfernen',
                      );
                      if (sure && context.mounted) {
                        await attempt(context, () => store.drop(guide));
                      }
                    },
                    child: const Text('Entfernen'),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
  );
}

/// Nummerierte Schritte.
class Steps extends StatelessWidget {
  const Steps(this.steps, {super.key});

  final List<String> steps;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Column(
      children: [
        for (final (i, step) in steps.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: MediaQuery.textScalerOf(context).scale(28),
                  child: Text(
                    '${i + 1}.',
                    style: TextStyle(
                      color: skin.accent,
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    step,
                    style: TextStyle(
                      color: skin.text,
                      fontSize: 16,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class SafetyPage extends StatelessWidget {
  const SafetyPage({super.key});

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Scaffold(
      appBar: AppBar(title: const Text('Sicher bleiben')),
      body: PageList(
        children: [
          for (final (title, text) in safetyRules)
            Panel(
              title: title,
              child: Text(
                text,
                style: TextStyle(color: skin.text, fontSize: 16, height: 1.45),
              ),
            ),
          const Heading('Hier hilft jemand', hint: 'Nummern für Deutschland'),
          for (final (name, number, hint) in safetyNumbers)
            PhoneLine(name: name, number: number, hint: hint),
        ],
      ),
    );
  }
}
