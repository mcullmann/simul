import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import 'catalog.dart';
import 'controller.dart';
import 'look.dart';
import 'model.dart';

/// Ein ganzes Profil zum Lesen. Auf jeden Teil lässt sich einzeln antworten.
class PersonView extends StatelessWidget {
  const PersonView({
    super.key,
    required this.dating,
    required this.person,
    this.surprise = false,
    this.onReact,
    this.trailing,
  });

  final DatingController dating;
  final Person person;

  /// Zufällig gezogen.
  final bool surprise;
  final void Function(About about)? onReact;
  final Widget? trailing;

  /// So viele Bilder gibt es zu sehen, verdeckte mitgezählt.
  int get _count => person.profile.photoRule == PhotoRule.open
      ? person.photos.length
      : person.profile.photoCount;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide = box.maxWidth >= 860;
      final photo = _Photo(
        dating: dating,
        person: person,
        index: 0,
        count: _count,
        onReact: onReact,
      );
      final why = _Why(person: person, surprise: surprise);
      final name = _Name(person: person);
      final facts = _Facts(person: person);
      // Beim Abend zählt das Bild, sonst zuerst, was euch verbindet.
      final pictureFirst = person.profile.mode == Mode.tonight;
      return Padding(
        padding: EdgeInsets.symmetric(
          horizontal: ((box.maxWidth - 1040) / 2).clamp(16.0, double.infinity),
          vertical: 12,
        ),
        child: wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 5,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [photo, const SizedBox(height: 8), ?trailing],
                    ),
                  ),
                  const SizedBox(width: 28),
                  Expanded(
                    flex: 6,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [name, why, facts, ..._body(context)],
                    ),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!pictureFirst) ...[name, why],
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: photo,
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (pictureFirst) ...[name, why],
                  facts,
                  ..._body(context),
                  ?trailing,
                ],
              ),
      );
    },
  );

  List<Widget> _body(BuildContext context) {
    final skin = context.skin;
    final p = person.profile;
    Widget photo(int index) => Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: _Photo(
        dating: dating,
        person: person,
        index: index,
        count: _count,
        onReact: onReact,
      ),
    );
    final prompts = p.prompts.entries.toList();
    return [
      if (p.about.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: EmojiText(
            p.about,
            style: const TextStyle(fontSize: 17, height: 1.5),
          ),
        ),
      for (final (i, MapEntry(:key, :value)) in prompts.indexed) ...[
        _Prompt(
          question: key,
          answer: value,
          onReact: _react(About(AboutKind.prompt, key)),
        ),
        if (i + 1 < _count) photo(i + 1),
      ],
      if (p.interests.isNotEmpty)
        Panel(
          title: 'Interessen',
          child: InterestTags(person: person, onReact: onReact),
        ),
      for (var i = prompts.length + 1; i < _count; i++) photo(i),
      if (p.times.isNotEmpty)
        Panel(
          title: 'Hat meist Zeit',
          child: Tags([
            for (final slot in p.times.toList()..sort())
              Tag(
                slotName(slot),
                strong: person.fit.sharedTimes.contains(slot),
              ),
          ]),
        ),
      if (person.fit.differing.isNotEmpty)
        Panel(
          title: 'Darüber könnt ihr reden',
          hint: 'Hier seht ihr es verschieden.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final q in person.fit.differing.take(4))
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(q.text, style: TextStyle(color: skin.textMuted)),
                      EmojiText(
                        '${p.name}: ${q.options[p.answers[q.id]!.own]}',
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
    ];
  }

  VoidCallback? _react(About about) =>
      onReact == null ? null : () => onReact!(about);
}

/// Ein Bild im Profil. Antippen zeigt es groß.
class _Photo extends StatelessWidget {
  const _Photo({
    required this.dating,
    required this.person,
    required this.index,
    required this.count,
    required this.onReact,
  });

  final DatingController dating;
  final Person person;
  final int index;
  final int count;
  final void Function(About about)? onReact;

  About _about(int index) => About(AboutKind.photo, '$index');

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final isOpen = index < person.photos.length;
    return AspectRatio(
      aspectRatio: 4 / 5,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(skin.cardRadius),
        child: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              key: Key('dating-photo-$index'),
              onTap: isOpen
                  ? () => showPhotos(
                      context,
                      count: person.photos.length,
                      first: index,
                      build: (i) => dating.host.picture(
                        person.photos[i],
                        fit: BoxFit.contain,
                      ),
                      onReact: onReact == null
                          ? null
                          : (i) => onReact!(_about(i)),
                    )
                  : null,
              child: ProfilePhoto(
                host: dating.host,
                person: person,
                index: index,
                showHint: index == 0,
              ),
            ),
            if (onReact != null && isOpen)
              Positioned(
                right: 12,
                bottom: 12,
                child: _ReactButton(onTap: () => onReact!(_about(index))),
              ),
          ],
        ),
      ),
    );
  }
}

class _Name extends StatelessWidget {
  const _Name({required this.person});

  final Person person;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        EmojiText(
          '${person.profile.name}, ${person.profile.age}',
          style: const TextStyle(
            fontSize: 28,
            height: 1.15,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          distanceLabel(person.fit.km),
          style: TextStyle(color: context.skin.textMuted, fontSize: 15),
        ),
      ],
    ),
  );
}

/// Klein, damit das Bild zählt und unten nur ein Knopf auffällt.
class _ReactButton extends StatelessWidget {
  const _ReactButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return IconButton(
      tooltip: 'Darauf antworten',
      onPressed: onTap,
      style: IconButton.styleFrom(
        backgroundColor: skin.background.withValues(alpha: 0.88),
        foregroundColor: skin.accent,
      ),
      icon: const Icon(Icons.reply, size: 20),
    );
  }
}

class _Facts extends StatelessWidget {
  const _Facts({required this.person});

  final Person person;

  @override
  Widget build(BuildContext context) {
    final p = person.profile;
    final shared = {for (final i in person.fit.sharedIntents) i.toLowerCase()};
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Tags([
        for (final i in p.intents)
          Tag(i, strong: shared.contains(i.toLowerCase())),
        for (final l in p.limits) Tag(l, icon: Icons.block),
        for (final MapEntry(:key, :value) in p.facts.entries)
          if (factById(key)?.options[value] case final label?) Tag(label),
      ]),
    );
  }
}

/// Nachprüfbare Gründe statt einer Prozentzahl.
class _Why extends StatelessWidget {
  const _Why({required this.person, required this.surprise});

  final Person person;
  final bool surprise;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final fit = person.fit;
    final answered = fit.agreed.length + fit.differing.length;
    final lines = [
      if (person.isInvisible)
        (
          Icons.visibility_off_outlined,
          'Sucht unsichtbar. Dieses Profil hast nur du bekommen',
        ),
      if (surprise)
        (Icons.shuffle, 'Zufällig gezogen, damit auch Unerwartetes vorkommt'),
      if (answered > 0)
        (
          Icons.check,
          'Bei ${fit.agreed.length} von $answered Fragen passt eure Antwort',
        ),
      if (fit.common.isNotEmpty)
        (
          Icons.interests_outlined,
          'Ihr mögt beide ${fit.common.take(3).map((c) => c.mine.name).join(', ')}',
        ),
      if (fit.unknown.isNotEmpty || fit.genderUnknown)
        (
          Icons.help_outline,
          'Keine Angabe zu ${[if (fit.genderUnknown) 'Geschlecht', for (final f in fit.unknown) f.label].join(', ')}',
        ),
    ];
    if (lines.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (icon, line) in lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, size: 20, color: skin.accent),
                  const SizedBox(width: 10),
                  Expanded(child: EmojiText(line)),
                ],
              ),
            ),
          if (fit.agreed.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Tags([
                for (final topic in {for (final q in fit.agreed) q.topic})
                  Tag(topic, strong: true),
              ]),
            ),
        ],
      ),
    );
  }
}

class _Prompt extends StatelessWidget {
  const _Prompt({
    required this.question,
    required this.answer,
    required this.onReact,
  });

  final String question;
  final String answer;
  final VoidCallback? onReact;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(20, 18, 12, 10),
      decoration: BoxDecoration(
        color: skin.surface,
        borderRadius: BorderRadius.circular(skin.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          EmojiText(question, style: TextStyle(color: skin.textMuted)),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: EmojiText(
              answer,
              style: const TextStyle(fontSize: 21, height: 1.35),
            ),
          ),
          if (onReact != null)
            Align(
              alignment: Alignment.centerRight,
              child: _ReactButton(onTap: onReact!),
            )
          else
            const SizedBox(height: 8),
        ],
      ),
    );
  }
}

/// Alle Interessen, die gemeinsamen vorn und farbig.
class InterestTags extends StatelessWidget {
  const InterestTags({super.key, required this.person, this.onReact});

  final Person person;
  final void Function(About about)? onReact;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final shared = {for (final c in person.fit.common) c.theirs.key};
    final sorted = [
      for (final c in person.fit.common) c.theirs,
      for (final i in person.profile.interests)
        if (!shared.contains(i.key)) i,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final i in sorted)
          InkWell(
            onTap: onReact == null
                ? null
                : () => onReact!(About(AboutKind.interest, i.name)),
            borderRadius: BorderRadius.circular(skin.controlRadius),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                children: [
                  Icon(
                    interestIcon(i.name),
                    size: 22,
                    color: shared.contains(i.key)
                        ? interestColor(context, i.name)
                        : skin.textMuted,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        EmojiText(
                          i.name,
                          style: TextStyle(
                            fontWeight: shared.contains(i.key)
                                ? FontWeight.w700
                                : FontWeight.w400,
                          ),
                        ),
                        EmojiText(
                          [
                            interestLevels[i.level],
                            if (i.wish != Wish.none) i.wish.label,
                            if (i.note.isNotEmpty) i.note,
                          ].join(' · '),
                          style: TextStyle(color: skin.textMuted, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                  if (shared.contains(i.key))
                    Text(
                      'Ihr beide',
                      style: TextStyle(
                        color: interestColor(context, i.name),
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Ein Profil auf eigener Seite, etwa aus der Liste oder einem Gespräch.
class PersonPage extends StatelessWidget {
  const PersonPage({super.key, required this.dating, required this.person});

  final DatingController dating;
  final Person person;

  @override
  Widget build(BuildContext context) {
    final mode = person.profile.mode;
    return ListenableBuilder(
      listenable: dating,
      builder: (context, _) {
        final done =
            dating.isLiked(mode, person.id) ||
            dating.held?.id == person.id ||
            dating.chatWith(person.id) != null;
        final isNight = mode == Mode.tonight;
        Future<void> write(About about) async {
          final navigator = Navigator.of(context);
          if (await react(context, dating, person, about)) navigator.pop();
        }

        return Scaffold(
          appBar: AppBar(title: EmojiText(person.profile.name)),
          body: SingleChildScrollView(
            child: PersonView(
              dating: dating,
              person: person,
              onReact: done ? null : write,
              trailing: ReportButton(dating: dating, person: person),
            ),
          ),
          bottomNavigationBar: done
              ? null
              : BottomActions(
                  secondary: isNight
                      ? OutlinedButton(
                          key: const Key('dating-page-no'),
                          onPressed: () {
                            Navigator.of(context).pop();
                            unawaited(dating.pass(mode, person));
                          },
                          child: const Text('Nein'),
                        )
                      : null,
                  primary: FilledButton(
                    key: const Key('dating-page-yes'),
                    onPressed: () {
                      if (!isNight) {
                        unawaited(write(const About(AboutKind.profile)));
                        return;
                      }
                      final navigator = Navigator.of(context);
                      navigator.pop();
                      unawaited(sendYes(navigator, dating, person));
                    },
                    child: Text(isNight ? 'Ja' : 'Anschreiben'),
                  ),
                ),
        );
      },
    );
  }
}

/// Schreibt jemandem zu einem Teil des Profils. Liefert, ob gesendet wurde.
Future<bool> react(
  BuildContext context,
  DatingController dating,
  Person person,
  About about, {
  String draft = '',
}) async {
  final mode = person.profile.mode;
  final text = await openSheet<String>(
    context,
    mode,
    _ReactSheet(dating: dating, person: person, about: about, draft: draft),
  );
  if (text == null || !context.mounted) return false;
  return sendLike(context, dating, person, about: about, text: text);
}

/// Zeigt Interesse und sagt es, wenn es gegenseitig ist.
Future<bool> sendLike(
  BuildContext context,
  DatingController dating,
  Person person, {
  About about = const About(AboutKind.profile),
  String text = '',
}) async {
  final mode = person.profile.mode;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final navigator = Navigator.of(context);
  var sent = false;
  final chat = await attempt(context, () async {
    final chat = await dating.like(mode, person, about: about, text: text);
    sent = true;
    return chat;
  });
  if (!sent) return false;
  if (chat != null) {
    await _celebrate(navigator, dating, person, chat);
  } else {
    messenger?.showSnackBar(
      SnackBar(content: Text('Gesendet an ${person.profile.name}')),
    );
  }
  return true;
}

/// Ein Ja beim Wischen. Es lässt sich ein paar Sekunden zurücknehmen, solange
/// geht nichts hinaus.
Future<void> sendYes(
  NavigatorState navigator,
  DatingController dating,
  Person person,
) async {
  final mode = person.profile.mode;
  // Beruht es schon auf Gegenseitigkeit, wartet jemand auf die Antwort.
  final chat = await attempt(
    navigator.context,
    () => dating.interested(mode).any((i) => i.person.id == person.id)
        ? dating.like(mode, person)
        : dating.hold(mode, person),
  );
  if (chat != null) await _celebrate(navigator, dating, person, chat);
}

Future<void> _celebrate(
  NavigatorState navigator,
  DatingController dating,
  Person person,
  String chatId,
) async {
  if (!navigator.mounted) return;
  final theme = modeTheme(navigator.context, person.profile.mode);
  await showDialog<void>(
    context: navigator.context,
    builder: (_) => Theme(
      data: theme,
      child: _MatchDialog(dating: dating, person: person, chatId: chatId),
    ),
  );
}

class _ReactSheet extends StatefulWidget {
  const _ReactSheet({
    required this.dating,
    required this.person,
    required this.about,
    required this.draft,
  });

  final DatingController dating;
  final Person person;
  final About about;
  final String draft;

  @override
  State<_ReactSheet> createState() => _ReactSheetState();
}

class _ReactSheetState extends State<_ReactSheet> {
  late final _text = TextEditingController(text: widget.draft);
  bool _missing = false;

  bool get _isNight => widget.person.profile.mode == Mode.tonight;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _send() {
    // Bei One-Nights genügt ein Ja.
    if (_text.text.trim().isEmpty && !_isNight) {
      setState(() => _missing = true);
      return;
    }
    Navigator.of(context).pop(_text.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final p = widget.person.profile;
    final about = widget.about;
    final (label, quote) = switch (about.kind) {
      AboutKind.prompt => (about.key, p.prompts[about.key]),
      AboutKind.interest => ('Zum Interesse', about.key),
      AboutKind.photo => (
        about.photo == 0 ? 'Zum Bild' : 'Zum ${about.photo + 1}. Bild',
        null,
      ),
      AboutKind.profile => (null, null),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        EmojiText(
          '${p.name} schreiben',
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
        ),
        if (label != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.only(left: 12),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: skin.accent, width: 3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                EmojiText(label, style: TextStyle(color: skin.textMuted)),
                if (quote != null) EmojiText(quote),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        TextField(
          key: const Key('dating-react-text'),
          controller: _text,
          autofocus: true,
          minLines: 3,
          maxLines: 6,
          maxLength: maxLikeText,
          decoration: InputDecoration(
            hintText: _isNight
                ? 'Ein paar Worte, freiwillig'
                : 'Eine Frage bringt am meisten',
            errorText: _missing ? 'Schreib ein paar Worte dazu' : null,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          [
            'Ein Gespräch beginnt erst, wenn ${p.name} auch Interesse zeigt.',
            if (widget.dating.profile(p.mode).isInvisible)
              'Dein Profil geht mit, verschlüsselt und nur an diese Person. '
                  'Sie kann es behalten.',
          ].join(' '),
          style: TextStyle(color: skin.textMuted),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            key: const Key('dating-react-send'),
            onPressed: _send,
            child: const Text('Senden'),
          ),
        ),
      ],
    );
  }
}

class _MatchDialog extends StatelessWidget {
  const _MatchDialog({
    required this.dating,
    required this.person,
    required this.chatId,
  });

  final DatingController dating;
  final Person person;
  final String chatId;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final p = person.profile;
    return AlertDialog(
      contentPadding: const EdgeInsets.fromLTRB(24, 28, 24, 8),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(
              dimension: 132,
              child: ClipOval(
                child: ProfilePhoto(
                  host: dating.host,
                  person: person,
                  showHint: false,
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              p.mode == Mode.friends
                  ? 'Ihr wollt euch beide kennenlernen'
                  : 'Es beruht auf Gegenseitigkeit',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            EmojiText(
              'Du und ${p.name} könnt jetzt schreiben.',
              textAlign: TextAlign.center,
              style: TextStyle(color: skin.textMuted),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Später'),
        ),
        FilledButton(
          key: const Key('dating-open-chat'),
          onPressed: () {
            Navigator.of(context).pop();
            dating.host.openChat(chatId);
          },
          child: const Text('Zum Gespräch'),
        ),
      ],
    );
  }
}

const _reasons = [
  'Fordert Geld oder will betrügen',
  'Falsches Profil',
  'Belästigung',
  'Wirkt minderjährig',
  'Etwas anderes',
];

class ReportButton extends StatelessWidget {
  const ReportButton({super.key, required this.dating, required this.person});

  final DatingController dating;
  final Person person;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    key: const Key('dating-report'),
    onPressed: () async {
      final messenger = ScaffoldMessenger.maybeOf(context);
      final reason = await openSheet<String>(
        context,
        person.profile.mode,
        _ReportSheet(
          name: person.profile.name,
          excludes: dating.moderatedWith(person).isNotEmpty,
        ),
      );
      if (reason == null || !context.mounted) return;
      final done = await attempt(context, () => dating.report(person, reason));
      if (done != null) {
        messenger?.showSnackBar(SnackBar(content: Text(done)));
      }
    },
    icon: const Icon(Icons.flag_outlined, size: 18),
    label: const Text('Melden und blockieren'),
  );
}

class _ReportSheet extends StatelessWidget {
  const _ReportSheet({required this.name, required this.excludes});

  final String name;

  /// Der Treffpunkt wird von hier aus betreut.
  final bool excludes;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      EmojiText(
        '$name melden',
        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 8),
      Text(
        'Simul blockiert $name sofort, davon erfährt $name nichts. Danach geht '
        'eine Meldung an den Betreiber deines Servers. Verschlüsseltes kann er '
        'nicht lesen.'
        '${excludes ? ' Weil du den Treffpunkt betreust, wird $name dort auch ausgeschlossen.' : ''}',
        style: TextStyle(color: context.skin.textMuted),
      ),
      const SizedBox(height: 8),
      for (final reason in _reasons)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(reason),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).pop(reason),
        ),
    ],
  );
}
