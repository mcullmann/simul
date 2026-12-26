import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'edit_page.dart';
import 'home.dart';
import 'info.dart';
import 'info_sheet.dart';
import 'parts.dart';
import 'pictures.dart';
import 'saved_page.dart';
import 'search.dart';
import 'store.dart';

void openHome(BuildContext context, LivingStore store, String id) =>
    openPage<void>(context, HomePage(store: store, id: id));

class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.store, required this.id});

  final LivingStore store;
  final String id;

  void _openChat(BuildContext context, String chatId) {
    Navigator.pop(context);
    store.host.openChat(chatId);
  }

  Future<void> _contact(BuildContext context, Entry<Home> entry) async {
    final seeks = entry.value.type.isSeek;
    final name = shortName(entry.sender);
    final account = store.host.hasOwnAccount
        ? ''
        : ' $name sieht dabei dieselbe Matrix-ID wie deine privaten Kontakte.';
    final text = await askText(
      context,
      title: seeks ? 'Wohnung anbieten' : 'Stell dich kurz vor',
      action: 'Senden',
      label: 'Deine Nachricht',
      hint: seeks
          ? 'Was du anbietest, ab wann und was es kostet'
          : 'Wer du bist, ab wann du kannst und was dir wichtig ist',
      note: seeks
          ? 'Nur $name liest das. Frag vor der Besichtigung nicht nach '
                'Einkommen, Schufa oder Ausweis.$account'
          : 'Nur $name liest das. Schick Ausweis, Gehaltsnachweis oder Schufa '
                'noch nicht mit.$account',
      maxLength: 2000,
      lines: 8,
      required: false,
    );
    if (text == null || !context.mounted) return;
    String? chat;
    final done = await attempt(context, () async {
      chat = await store.contact(entry, text);
    });
    if (done && context.mounted) _openChat(context, chat!);
  }

  Widget _bottom(BuildContext context, Entry<Home> entry) {
    final home = entry.value;
    if (entry.isOwn) {
      final open = home.isOpen(store.now);
      // Der Zeitraum ist vorbei: Verlängern allein hülfe nicht.
      final over = home.to != null && !dayOf(store.now).isBefore(home.end);
      return BottomActions(
        primary: FilledButton(
          key: const Key('home-extend'),
          onPressed: over
              ? () => openPage<bool>(
                  context,
                  EditHome(store: store, entry: entry),
                )
              : () => attempt(
                  context,
                  () => store.extend(entry),
                  done: 'Steht wieder ${Home.days} Tage',
                ),
          child: Text(
            over
                ? 'Zeitraum ändern'
                : open
                ? 'Verlängern'
                : 'Neu einstellen',
          ),
        ),
      );
    }
    final chat = store.chatWith(entry);
    if (chat == null && !home.isOpen(store.now)) {
      return const SizedBox.shrink();
    }
    return BottomActions(
      primary: FilledButton.icon(
        key: const Key('home-contact'),
        onPressed: chat == null
            ? () => _contact(context, entry)
            : () => _openChat(context, chat.id),
        icon: const Icon(Icons.mail_outline),
        label: Text(
          chat == null
              ? '${shortName(entry.sender)} schreiben'
              : 'Zum Gespräch',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }

  /// Was vor dem Schreiben auffällt. Geprüft wird nur auf diesem Gerät.
  List<Widget> _warnings(Entry<Home> entry) {
    final home = entry.value;
    if (entry.isOwn) return const [];
    return [
      for (final risk in risksIn('${home.title}\n${home.text}'))
        Notice(
          key: Key('risk-${risk.name}'),
          icon: Icons.shield_outlined,
          strong: true,
          text: risk.advice,
        ),
      if (isSuspiciouslyCheap(entry, store.open))
        const Notice(
          key: Key('home-cheap'),
          icon: Icons.shield_outlined,
          strong: true,
          text:
              'Diese Wohnung kostet je Quadratmeter viel weniger als andere '
              'in der Nähe. Das ist oft ein Lockangebot.',
        ),
      if (home.type.hasHome)
        const Notice(
          icon: Icons.shield_outlined,
          text:
              'Zahle nichts, bevor du die Wohnung gesehen und den Vertrag '
              'unterschrieben hast.',
        ),
    ];
  }

  List<(String, String?)> _rows(Home home) {
    String? money(int? cents) =>
        cents == null ? null : showMoney(cents, home.currency);
    return [
      ('Kaltmiete', money(home.cold)),
      (
        'Nebenkosten',
        home.extra == null
            ? (home.cold == null ? null : 'nicht angegeben')
            : '${money(home.extra)}${home.heatingExtra ? ', ohne Heizung' : ''}',
      ),
      ('Warmmiete', money(home.warm)),
      ('Kalt je m²', money(home.perMeter)),
      ('Kaution', money(home.deposit)),
      ('Ablöse', money(home.takeover)),
      (
        home.type == HomeType.room ? 'Zimmergröße' : 'Fläche',
        home.size == null ? null : '${home.size} m²',
      ),
      (
        home.type == HomeType.room ? 'Wohnung' : 'Zimmer',
        home.rooms == null
            ? null
            : home.type == HomeType.room
            ? showRooms(home.rooms!)
            : roomsNumber(home.rooms!),
      ),
      ('Lage', home.floor == null ? null : showFloor(home.floor!)),
      (
        home.type == HomeType.seekFlat ? 'Ziehen ein' : 'Mitbewohner',
        home.people == null
            ? null
            : home.people == 1
            ? '1 Person'
            : '${home.people} Personen',
      ),
      (
        'Wohnberechtigungsschein',
        !home.wbs
            ? null
            : home.type.isSeek
            ? 'vorhanden'
            : 'nötig',
      ),
      ('Ab', home.from == null ? null : showDay(home.from!)),
      ('Bis', home.to == null ? null : showDay(home.to!)),
      ('Bietet an', home.giver?.shown),
    ];
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final skin = context.skin;
      final entry = store.home(id);
      if (entry == null) {
        return Scaffold(
          appBar: AppBar(),
          body: EmptyHint(
            icon: Icons.apartment_outlined,
            text: store.knowsAll
                ? 'Diesen Eintrag gibt es nicht mehr'
                : 'Dieser Eintrag ist noch nicht geladen',
          ),
        );
      }
      final home = entry.value;
      final open = home.isOpen(store.now);
      final saved = store.savedHome(id);
      final matches = entry.isOwn
          ? store.matches(entry)
          : const <Entry<Home>>[];
      return Scaffold(
        appBar: AppBar(
          title: Text(home.type.label),
          actions: [
            if (!entry.isOwn) SaveButton(store: store, entry: entry),
            CardMenu(
              host: store.host,
              card: entry.card,
              moderates: store.moderates(entry.boardId),
              onRemove: (_) => removeHome(context, store, entry),
              onGone: () => Navigator.maybePop(context),
              own: [
                (
                  Icons.edit_outlined,
                  'Bearbeiten',
                  () => openPage<bool>(
                    context,
                    EditHome(store: store, entry: entry),
                  ),
                ),
                (
                  Icons.bookmark_outline,
                  home.reserved ? 'Wieder frei' : 'Als reserviert zeigen',
                  () => attempt(
                    context,
                    () => store.update(
                      entry,
                      home.copyWith(reserved: !home.reserved),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        bottomNavigationBar: _bottom(context, entry),
        body: PageList(
          children: [
            if (entry.card.images.isNotEmpty) ...[
              Pictures(host: store.host, images: entry.card.images),
              const SizedBox(height: 16),
            ],
            if (home.showRent case final rent? when home.type.hasHome)
              Text(
                rent,
                style: TextStyle(
                  color: skin.text,
                  fontSize: 25,
                  fontWeight: FontWeight.w700,
                ),
              ),
            SelectableText(
              home.title,
              style: TextStyle(
                color: skin.text,
                fontSize: 19,
                height: 1.3,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Facts([
              if (home.place != null) showPlace(home.place!),
              showDistance(store.filter.place, home.place),
              if (home.reserved) 'reserviert',
              open ? 'steht bis ${showDay(home.end)}' : 'abgelaufen',
            ]),
            Facts([
              entry.isOwn
                  ? 'von dir'
                  : 'von ${shortName(entry.sender)}, seit '
                        '${showDay(entry.since)}',
            ]),
            if (entry.isOwn)
              _Askers(
                store: store,
                entry: entry,
                onOpen: (chat) => _openChat(context, chat),
              ),
            if (saved != null) ...[
              for (final change in saved.changes(home))
                Notice(
                  key: const Key('home-changed'),
                  icon: Icons.edit_outlined,
                  text: change,
                ),
              if (saved.note.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Deine Notiz: ${saved.note}',
                    style: TextStyle(color: skin.text),
                  ),
                ),
              SavedTools(store: store, saved: saved),
            ],
            ..._warnings(entry),
            const SizedBox(height: 8),
            Details(_rows(home)),
            if (home.place case final place? when store.spots.isNotEmpty)
              Details([
                for (final spot in store.spots)
                  (
                    'Zu ${spot.name}',
                    '${showDistance(spot.place, place)} (Luftlinie)',
                  ),
              ]),
            if (home.place?.country == 'DE' &&
                home.cold != null &&
                (home.deposit ?? 0) > home.cold! * 3)
              const Notice(
                icon: Icons.gavel_outlined,
                text:
                    'Die Kaution ist höher als drei Kaltmieten. Mehr darf ein '
                    'Vermieter in Deutschland nicht verlangen, und du kannst '
                    'sie in drei Monatsraten zahlen.',
              ),
            if (home.features.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [for (final f in home.features) Tag(f.label)],
              ),
            ],
            if (home.text.isNotEmpty) ...[
              const Heading('Beschreibung'),
              SelectableText(
                home.text,
                style: TextStyle(color: skin.text, fontSize: 16, height: 1.5),
              ),
            ],
            if (!home.energy.isEmpty) ...[
              const Heading('Energie'),
              Details(home.energy.rows),
            ],
            if (home.type.hasWish && home.wish.facts.isNotEmpty) ...[
              const Heading('Gesucht'),
              Text(
                home.wish.facts.join(' · '),
                style: TextStyle(color: skin.text),
              ),
            ],
            if (home.type == HomeType.swap)
              Notice(
                icon: home.landlordKnows
                    ? Icons.check_circle_outline
                    : Icons.gavel_outlined,
                text: home.landlordKnows
                    ? 'Der Vermieter weiß nach eigener Angabe vom Tauschwunsch.'
                    : 'Der Vermieter weiß noch nichts vom Tauschwunsch.',
              ),
            if (home.type == HomeType.sublet && !entry.isOwn)
              const Notice(
                icon: Icons.gavel_outlined,
                text:
                    'Lass dir zeigen, dass der Vermieter der Untermiete '
                    'zugestimmt hat.',
              ),
            if (home.habits.isNotEmpty) ...[
              Heading(
                home.type.isSeek ? 'So wohnt man gern' : 'So wohnt man hier',
              ),
              HabitTable(
                theirs: home.habits,
                mine: entry.isOwn ? const {} : store.myHabits,
              ),
            ],
            if (matches.isNotEmpty) ...[
              Heading(home.type.isSeek ? 'Passt zu dir' : 'Passende Gesuche'),
              for (final match in matches)
                HomeTile(
                  store: store,
                  entry: match,
                  onOpen: () => openHome(context, store, match.id),
                ),
            ],
          ],
        ),
      );
    },
  );
}

/// Wer sich auf einen eigenen Eintrag gemeldet hat.
class _Askers extends StatefulWidget {
  const _Askers({
    required this.store,
    required this.entry,
    required this.onOpen,
  });

  final LivingStore store;
  final Entry<Home> entry;
  final ValueChanged<String> onOpen;

  @override
  State<_Askers> createState() => _AskersState();
}

class _AskersState extends State<_Askers> {
  LivingStore get store => widget.store;
  Entry<Home> get entry => widget.entry;

  @override
  void initState() {
    super.initState();
    unawaited(store.syncAnswers(store.askersOf(entry)));
  }

  /// Zusagen und Absagen gehen immer hinaus, den Rest sieht nur man selbst.
  Future<void> _setStep(PluginChat chat, AskerStep step) async {
    for (final answer in Answer.values) {
      if (answer.step == step) {
        return sendAnswer(context, store, chat, answer);
      }
    }
    await attempt(context, () => store.setAsker(chat.id, step));
  }

  Future<void> _declineRest(
    BuildContext context,
    List<PluginChat> waiting,
  ) async {
    final text = await askDecline(context, waiting);
    if (text == null || !context.mounted) return;
    await attempt(
      context,
      () => store.decline(waiting, text),
      done: 'Abgesagt',
    );
  }

  String _last(PluginChat chat) => chat.lastText == null
      ? ''
      : '${chat.lastIsOwn ? 'Du' : chat.name}: ${chat.lastText}';

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final asked = store.askersOf(entry);
    if (asked.isEmpty) return const SizedBox.shrink();
    final (waiting, old) = (store.waitingFor(entry), store.declined(entry));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Heading(
          asked.length == 1 ? '1 Gespräch' : '${asked.length} Gespräche',
          hint: 'Den Stand siehst nur du, auf diesem Gerät.',
        ),
        for (final step in AskerStep.values)
          for (final chat in asked)
            if (store.stepOf(chat.id) == step)
              ListTile(
                key: Key('asker-${chat.id}'),
                contentPadding: EdgeInsets.zero,
                title: Text(
                  chat.name,
                  style: TextStyle(
                    fontWeight: chat.unread > 0
                        ? FontWeight.w700
                        : FontWeight.w500,
                  ),
                ),
                subtitle: Text(
                  [
                    step.label,
                    _last(chat),
                  ].where((t) => t.isNotEmpty).join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: skin.textMuted),
                ),
                trailing: PopupMenuButton<AskerStep>(
                  key: Key('asker-step-${chat.id}'),
                  tooltip: 'Stand ändern',
                  icon: const Icon(Icons.flag_outlined),
                  initialValue: step,
                  onSelected: (step) => _setStep(chat, step),
                  itemBuilder: (_) => [
                    for (final step in AskerStep.values)
                      if (step != AskerStep.yes && step != AskerStep.no)
                        PopupMenuItem(value: step, child: Text(step.label)),
                    if (entry.value.type.hasHome) ...const [
                      PopupMenuDivider(),
                      PopupMenuItem(
                        value: AskerStep.yes,
                        child: Text('Zusagen'),
                      ),
                      PopupMenuItem(
                        value: AskerStep.no,
                        child: Text('Absagen'),
                      ),
                    ],
                  ],
                ),
                onTap: () => widget.onOpen(chat.id),
              ),
        if (waiting.isNotEmpty)
          OutlinedButton(
            key: const Key('decline-rest'),
            onPressed: () => _declineRest(context, waiting),
            child: const Text('Allen übrigen absagen'),
          ),
        if (old.isNotEmpty) LeaveDeclined(store: store, chats: old),
      ],
    );
  }
}
