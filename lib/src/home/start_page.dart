import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../chat/chat_providers.dart';
import '../chat/dialogs.dart';
import '../chat/format.dart';
import '../community/community_providers.dart';
import '../core/messenger_core.dart';
import '../door/door_line.dart';
import '../door/door_sheet.dart';
import '../emoji/emoji_text.dart';
import '../forum/forum_home_page.dart';
import '../letter/letters.dart';
import '../letter/letters_page.dart';
import '../meeting/agenda_dialog.dart';
import '../meeting/meeting_time.dart';
import '../meeting/meetings.dart';
import '../people/people.dart';
import '../plugin/api.dart' show SimulPlugin;
import '../plugin/area_color.dart';
import '../plugin/area_settings.dart';
import '../plugin/areas.dart';
import '../plugin/host.dart';
import '../plugin/registry.dart';
import '../settings/settings.dart';
import '../settings/settings_dialog.dart';
import '../skin/backdrop.dart';
import '../skin/skin.dart';
import '../skin/widgets.dart';
import 'all_apps.dart';
import 'phone_apps.dart';

/// So viele Menschen, Termine und Chats stehen höchstens da. Die Startseite
/// passt auf einen Blick und hat ein Ende.
const _maxPeople = 8;
const _maxMeetings = 3;
const _maxUnread = 3;

/// Die Startseite: Uhr, Suche, Lieblingsmenschen, was heute ansteht und die
/// Bereiche. Sie wirbt für nichts und wächst nicht nach.
class StartPage extends ConsumerStatefulWidget {
  const StartPage({super.key});

  @override
  ConsumerState<StartPage> createState() => _StartPageState();
}

/// Etwas, das die Suche öffnen kann.
class _Hit {
  const _Hit(this.key, this.label, this.detail, this.leading, this.open);

  final String key;
  final String label;
  final String detail;
  final Widget leading;
  final VoidCallback open;
}

class _StartPageState extends ConsumerState<StartPage> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _openRoom(String id) => context.go('/room/${Uri.encodeComponent(id)}');

  void _openMeeting(String roomId, String eventId) => context.go(
    '/room/${Uri.encodeComponent(roomId)}'
    '?event=${Uri.encodeQueryComponent(eventId)}',
  );

  Future<void> _newChat() async {
    final id = await showNewChatDialog(context, ref);
    if (id != null && mounted) _openRoom(id);
  }

  List<_Hit> _hits() {
    final skin = context.skin;
    Widget icon(IconData icon, [Color? color]) => CircleAvatar(
      radius: 18,
      backgroundColor: (color ?? skin.accent).withValues(alpha: 0.14),
      child: Icon(icon, size: 19, color: color ?? skin.accent),
    );
    final hits = [
      for (final plugin in ref.read(enabledPluginsProvider)) ...[
        _Hit(
          'area-${plugin.id}',
          plugin.name,
          'Bereich',
          icon(plugin.icon, areaColor(context, plugin.color)),
          () => context.go(areaLocation(plugin.id)),
        ),
        for (final section in plugin.sections)
          _Hit(
            'section-${plugin.id}-${section.id}',
            section.label,
            plugin.name,
            icon(section.icon, areaColor(context, plugin.color)),
            () => context.go(areaLocation(plugin.id, section: section.id)),
          ),
      ],
      for (final room in ref.read(roomsProvider).value ?? const <RoomInfo>[])
        _Hit(
          'room-${room.id}',
          room.name,
          room.isInvite ? 'Einladung' : previewLine(room),
          NameAvatar(name: room.name, picture: room.picture, size: 36),
          () => room.isInvite ? context.go('/') : _openRoom(room.id),
        ),
      for (final app in ref.read(phoneAppsProvider).value ?? const <PhoneApp>[])
        _Hit(
          'app-${app.id}',
          app.name,
          'App auf diesem Telefon',
          Image.memory(app.icon, width: 36, height: 36, cacheWidth: 108),
          () => openPhoneApp(context, ref, app),
        ),
      for (final (label, symbol, run) in <(String, IconData, VoidCallback)>[
        ('Neuer Chat', Icons.edit_outlined, _newChat),
        ('Foren', Icons.forum_outlined, () => context.go(forumHomeLocation)),
        (
          'Termine',
          Icons.event_outlined,
          () => showAgendaDialog(context, onOpen: _openMeeting),
        ),
        (
          'Tür öffnen',
          Icons.meeting_room_outlined,
          () => showDoorSheet(context),
        ),
        (
          'Briefe und Zeitkapseln',
          Icons.mail_outlined,
          () => showLetters(context, onOpen: _openMeeting),
        ),
        ('Bereiche', Icons.widgets_outlined, () => showAreasDialog(context)),
        (
          'Einstellungen',
          Icons.settings_outlined,
          () => showSettingsDialog(context),
        ),
      ])
        _Hit('action-$label', label, 'Simul', icon(symbol), run),
    ];
    final words = _query.split(RegExp(r'\s+'));
    int rank(_Hit hit) => hit.label.toLowerCase().startsWith(_query) ? 0 : 1;
    final found = [
      for (final hit in hits)
        if (words.every(
          (w) =>
              hit.label.toLowerCase().contains(w) ||
              !hit.key.startsWith('room-') &&
                  hit.detail.toLowerCase().contains(w),
        ))
          hit,
    ];
    // Gleich gute Treffer behalten ihre Reihenfolge.
    return [
      ...found.where((h) => rank(h) == 0),
      ...found.where((h) => rank(h) == 1),
    ].take(12).toList();
  }

  void _open(_Hit hit) {
    _search.clear();
    setState(() => _query = '');
    hit.open();
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    // Die Suche liest daraus.
    ref.watch(roomsProvider);
    ref.watch(enabledPluginsProvider);
    ref.watch(phoneAppsProvider);
    return Scaffold(
      body: SkinBackdrop(
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, box) {
              final side = ((box.maxWidth - 920) / 2).clamp(
                16.0,
                double.infinity,
              );
              final hits = _query.isEmpty ? const <_Hit>[] : _hits();
              return ListView(
                key: const Key('start-page'),
                padding: EdgeInsets.fromLTRB(side, 20, side, 24),
                children: [
                  const _Clock(),
                  const SizedBox(height: 20),
                  TextField(
                    key: const Key('start-search'),
                    controller: _search,
                    onChanged: (value) =>
                        setState(() => _query = value.trim().toLowerCase()),
                    onSubmitted: (_) {
                      if (_query.isEmpty) return;
                      if (_hits().firstOrNull case final hit?) _open(hit);
                    },
                    decoration: InputDecoration(
                      hintText: 'Menschen, Bereiche, Einstellungen',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Leeren',
                              icon: const Icon(Icons.close),
                              onPressed: () {
                                _search.clear();
                                setState(() => _query = '');
                              },
                            ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  if (_query.isNotEmpty) ...[
                    if (hits.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'Nichts gefunden',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: skin.textMuted),
                        ),
                      ),
                    for (final hit in hits)
                      Material(
                        color: Colors.transparent,
                        child: ListTile(
                          key: Key('hit-${hit.key}'),
                          leading: hit.leading,
                          title: EmojiText(
                            hit.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: EmojiText(
                            hit.detail,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => _open(hit),
                        ),
                      ),
                  ] else ...[
                    _People(onOpen: _openRoom),
                    const DoorLines(
                      offer: true,
                      padding: EdgeInsets.only(bottom: 20),
                    ),
                    _Tiles(
                      columns: box.maxWidth >= 900
                          ? 3
                          : box.maxWidth >= 560
                          ? 2
                          : 1,
                      onOpenRoom: _openRoom,
                      onOpenMeeting: _openMeeting,
                    ),
                    const _PhoneApps(),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Clock extends ConsumerWidget {
  const _Clock();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    final now = ref.watch(nowProvider);
    final session = ref.watch(sessionProvider).value;
    final name =
        ref.watch(ownProfileProvider).value?.name ??
        localName(session?.userId ?? '');
    final greeting = switch (now.hour) {
      < 5 => 'Gute Nacht',
      < 11 => 'Guten Morgen',
      < 18 => 'Hallo',
      _ => 'Guten Abend',
    };
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                timeOf(now),
                key: const Key('start-clock'),
                style: TextStyle(
                  color: skin.text,
                  fontSize: 56,
                  height: 1.05,
                  fontWeight: FontWeight.w300,
                  letterSpacing: -2,
                ),
              ),
              Text(
                longDay(now, now),
                style: TextStyle(color: skin.textMuted, fontSize: 15),
              ),
              const SizedBox(height: 4),
              EmojiText(
                '$greeting, $name',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: skin.text,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        IconButton(
          key: const Key('start-areas'),
          tooltip: 'Bereiche',
          onPressed: () => showAreasDialog(context),
          icon: Icon(Icons.widgets_outlined, color: skin.textMuted),
        ),
        IconButton(
          key: const Key('start-settings'),
          tooltip: 'Einstellungen',
          onPressed: () => showSettingsDialog(context),
          icon: Icon(Icons.settings_outlined, color: skin.textMuted),
        ),
      ],
    );
  }
}

/// Ausgewählte Apps des Telefons und der Weg zu allen. Nur da, wenn Simul der
/// Startbildschirm ist.
class _PhoneApps extends ConsumerWidget {
  const _PhoneApps();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(isPhoneHomeProvider).value != true) {
      return const SizedBox.shrink();
    }
    final skin = context.skin;
    final chosen = ref.watch(settingsProvider.select((s) => s.homeApps));
    final apps = {
      for (final app
          in ref.watch(phoneAppsProvider).value ?? const <PhoneApp>[])
        app.id: app,
    };
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Wrap(
        children: [
          for (final id in chosen)
            if (apps[id] case final app?)
              SizedBox(
                width: 84,
                child: PhoneAppButton(
                  app: app,
                  onTap: (app) => openPhoneApp(context, ref, app),
                ),
              ),
          SizedBox(
            width: 84,
            child: InkWell(
              key: const Key('all-apps'),
              borderRadius: BorderRadius.circular(skin.cardRadius),
              onTap: () => showAllApps(context),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: skin.surfaceRaised,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(Icons.apps, color: skin.text),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Alle Apps',
                      style: TextStyle(color: skin.text, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Favoriten zuerst, danach mit wem man zuletzt schrieb. Nur private Chats.
class _People extends ConsumerWidget {
  const _People({required this.onOpen});

  final void Function(String roomId) onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    final channels = ref.watch(communityRoomsProvider);
    final rooms = [
      for (final r in ref.watch(roomsProvider).value ?? const <RoomInfo>[])
        if (!r.isInvite && !r.isForum && !channels.contains(r.id)) r,
    ];
    // Die Liste des Kerns ist schon nach Favorit und Zeit geordnet.
    final people = [
      ...rooms.where((r) => r.favourite),
      ...rooms.where((r) => !r.favourite && r.isDirect),
    ].take(_maxPeople).toList();
    if (people.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final room in people)
              InkWell(
                key: Key('person-${room.id}'),
                borderRadius: BorderRadius.circular(skin.cardRadius),
                onTap: () => onOpen(room.id),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: SizedBox(
                    width: 68,
                    child: Column(
                      children: [
                        Badge(
                          isLabelVisible: room.unread > BigInt.zero,
                          backgroundColor: skin.accent,
                          textColor: skin.onAccent,
                          label: Text('${room.unread}'),
                          child: NameAvatar(
                            name: room.name,
                            picture: room.picture,
                            size: 54,
                            fallbackIcon: room.isDirect
                                ? Icons.person
                                : Icons.group,
                          ),
                        ),
                        const SizedBox(height: 6),
                        EmojiText(
                          room.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: skin.text, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Tiles extends ConsumerWidget {
  const _Tiles({
    required this.columns,
    required this.onOpenRoom,
    required this.onOpenMeeting,
  });

  final int columns;
  final void Function(String roomId) onOpenRoom;
  final void Function(String roomId, String eventId) onOpenMeeting;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final now = ref.watch(nowProvider);
    final rooms = ref.watch(roomsProvider).value ?? const <RoomInfo>[];
    final names = {for (final r in rooms) r.id: r.name};
    final unread = [
      for (final r in rooms)
        if (unreadIn([r]) > 0) r,
    ];
    final today = [
      for (final a in upcoming(
        ref.watch(meetingsProvider).value ?? const [],
        now,
      ))
        if (!a.planned.declined && DateUtils.isSameDay(a.start, now)) a,
    ];
    final letters = [
      for (final letter
          in ref.watch(lettersProvider).value ?? const <LetterInfo>[])
        if (letter.card.data != null &&
            DateUtils.isSameDay(timeFrom(letter.card.opensMs!), now))
          letter,
    ];
    final (plugins, icons) = (<SimulPlugin>[], <SimulPlugin>[]);
    for (final plugin in ref.watch(enabledPluginsProvider)) {
      (settings.area(plugin.id).onStart ? plugins : icons).add(plugin);
    }
    final offer =
        ref.watch(enabledPluginsProvider).isEmpty &&
        ref.watch(pluginsProvider).isNotEmpty;
    final tiles = [
      _Tile(
        key: const Key('tile-chats'),
        icon: Icons.chat_bubble_rounded,
        title: 'Chats',
        count: unreadIn(unread),
        onTap: () => context.go('/'),
        children: [
          if (unread.isEmpty) const _Line('Alles gelesen'),
          for (final room in unread.take(_maxUnread))
            _Line(
              '${room.name}: ${room.isInvite ? 'Einladung' : previewLine(room)}',
              onTap: room.isInvite ? null : () => onOpenRoom(room.id),
            ),
          if (unread.length > _maxUnread)
            _Line('und ${unread.length - _maxUnread} weitere'),
        ],
      ),
      _Tile(
        key: const Key('tile-today'),
        icon: Icons.event_rounded,
        title: 'Heute',
        onTap: () => showAgendaDialog(context, onOpen: onOpenMeeting),
        children: [
          if (today.isEmpty && letters.isEmpty) const _Line('Nichts geplant'),
          for (final letter in letters.take(_maxMeetings))
            _Line(
              letter.card.kind == capsuleKind
                  ? 'Zeitkapsel „${letter.card.title}“ ist offen'
                  : 'Ein Brief ist angekommen'
                        '${switch (names[letter.roomId]) {
                          final name? => ', $name',
                          null => '',
                        }}',
              onTap: () => onOpenMeeting(letter.roomId, letter.eventId),
            ),
          for (final (:planned, :start) in today.take(_maxMeetings))
            _Line(
              '${timeOf(start)}  ${planned.meeting.title}'
              '${switch (names[planned.roomId]) {
                final name? => ', $name',
                null => '',
              }}',
              onTap: () => onOpenMeeting(planned.roomId, planned.eventId),
            ),
          if (today.length > _maxMeetings)
            _Line('und ${today.length - _maxMeetings} weitere'),
        ],
      ),
      for (final plugin in plugins) _areaTile(context, ref, settings, plugin),
      if (offer)
        _Tile(
          key: const Key('tile-offer'),
          icon: Icons.widgets_outlined,
          title: 'Bereiche',
          onTap: () => showAreasDialog(context),
          children: const [
            _Line('Schalte ein, was du brauchst. Alles andere bleibt weg.'),
          ],
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < tiles.length; i += columns)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  for (var j = i; j < i + columns; j++)
                    Expanded(
                      child: j < tiles.length
                          ? tiles[j]
                          : const SizedBox.shrink(),
                    ),
                ],
              ),
            ),
          ),
        if (icons.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              children: [for (final plugin in icons) _AreaIcon(plugin: plugin)],
            ),
          ),
      ],
    );
  }

  Widget _areaTile(
    BuildContext context,
    WidgetRef ref,
    AppSettings settings,
    SimulPlugin plugin,
  ) {
    final unread = ref.watch(areaUnreadProvider(plugin.id));
    final discreet = areaNotify(settings, plugin) == AreaNotify.discreet;
    final own = discreet
        ? null
        : plugin.buildTile(context, ref.watch(pluginHostProvider(plugin.id)));
    return _Tile(
      key: Key('tile-${plugin.id}'),
      icon: plugin.icon,
      title: plugin.name,
      color: areaColor(context, plugin.color),
      count: unread,
      onTap: () => context.go(areaLocation(plugin.id)),
      children: [
        own ??
            _Line(
              discreet || unread == 0
                  ? plugin.tagline
                  : unread == 1
                  ? 'Etwas Neues im Postfach'
                  : '$unread neue Nachrichten im Postfach',
            ),
      ],
    );
  }
}

/// Ein Bereich ohne eigene Kachel, wie ein Programm auf dem Handy.
class _AreaIcon extends ConsumerWidget {
  const _AreaIcon({required this.plugin});

  final SimulPlugin plugin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    final unread = ref.watch(areaUnreadProvider(plugin.id));
    return InkWell(
      key: Key('icon-${plugin.id}'),
      borderRadius: BorderRadius.circular(skin.cardRadius),
      onTap: () => context.go(areaLocation(plugin.id)),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: SizedBox(
          width: 76,
          child: Column(
            children: [
              Badge(
                isLabelVisible: unread > 0,
                backgroundColor: skin.accent,
                textColor: skin.onAccent,
                label: Text(unread > 99 ? '99+' : '$unread'),
                child: Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: areaColor(
                      context,
                      plugin.color,
                    ).withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(skin.cardRadius),
                  ),
                  child: Icon(
                    plugin.icon,
                    color: areaColor(context, plugin.color),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  plugin.name,
                  style: TextStyle(color: skin.text, fontSize: 12),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
    required this.children,
    this.color,
    this.count = 0,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;
  final List<Widget> children;
  final Color? color;
  final int count;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final accent = color ?? skin.accent;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(skin.cardRadius),
      side: BorderSide(color: skin.divider),
    );
    return Material(
      color: skin.surface,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 20, color: accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: skin.text,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (count > 0) CountBadge(count: count),
                ],
              ),
              const SizedBox(height: 8),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.text, {this.onTap});

  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: EmojiText(
          text,
          maxLines: onTap == null ? 2 : 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: onTap == null ? skin.textMuted : skin.text,
            fontSize: 13,
          ),
        ),
      ),
    );
  }
}
