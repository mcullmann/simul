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

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide = box.maxWidth >= 860;
      final photo = _Photo(
        dating: dating,
        person: person,
        onReact: onReact,
        aspect: wide ? 4 / 5 : 1,
      );
      final text = [
        _Why(person: person, surprise: surprise),
        ..._body(context),
      ];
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
                      children: [photo, ?trailing],
                    ),
                  ),
                  const SizedBox(width: 28),
                  Expanded(
                    flex: 6,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _Facts(person: person),
                        ...text,
                      ],
                    ),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  photo,
                  const SizedBox(height: 16),
                  _Facts(person: person),
                  ...text,
                  ?trailing,
                ],
              ),
      );
    },
  );

  List<Widget> _body(BuildContext context) {
    final skin = context.skin;
    final p = person.profile;
    final more = [for (var i = 1; i < p.photoCount; i++) i];
    return [
      if (p.about.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: EmojiText(
            p.about,
            style: const TextStyle(fontSize: 17, height: 1.5),
          ),
        ),
      for (final (i, MapEntry(:key, :value)) in p.prompts.entries.indexed) ...[
        _Prompt(
          question: key,
          answer: value,
          onReact: _react(About(AboutKind.prompt, key)),
        ),
        if (i < more.length)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: AspectRatio(
              aspectRatio: 4 / 3,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(skin.cardRadius),
                child: ProfilePhoto(
                  host: dating.host,
                  person: person,
                  index: more[i],
                  showHint: false,
                ),
              ),
            ),
          ),
      ],
      if (p.interests.isNotEmpty)
        Panel(
          title: 'Interessen',
          child: InterestTags(person: person, onReact: onReact),
        ),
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
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '${q.text}\n',
                          style: TextStyle(color: skin.textMuted),
                        ),
                        TextSpan(
                          text:
                              '${p.name}: '
                              '${q.options[p.answers[q.id]!.own]}',
                        ),
                      ],
                    ),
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

class _Photo extends StatelessWidget {
  const _Photo({
    required this.dating,
    required this.person,
    required this.onReact,
    required this.aspect,
  });

  final DatingController dating;
  final Person person;
  final void Function(About about)? onReact;
  final double aspect;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final p = person.profile;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AspectRatio(
          aspectRatio: aspect,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(skin.cardRadius),
            child: Stack(
              fit: StackFit.expand,
              children: [
                ProfilePhoto(host: dating.host, person: person),
                if (onReact != null && person.photos.isNotEmpty)
                  Positioned(
                    right: 12,
                    bottom: 12,
                    child: _ReactButton(
                      onTap: () => onReact!(const About(AboutKind.photo)),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        EmojiText(
          '${p.name}, ${p.age}',
          style: const TextStyle(
            fontSize: 30,
            height: 1.15,
            fontWeight: FontWeight.w500,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          distanceLabel(person.fit.km),
          style: TextStyle(color: skin.textMuted, fontSize: 15),
        ),
      ],
    );
  }
}

class _ReactButton extends StatelessWidget {
  const _ReactButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => FilledButton.icon(
    onPressed: onTap,
    style: FilledButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    ),
    icon: const Icon(Icons.reply, size: 18),
    label: const Text('Antworten'),
  );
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
      if (fit.unknown.isNotEmpty)
        (
          Icons.help_outline,
          'Keine Angabe zu ${fit.unknown.map((f) => f.label).join(', ')}',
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
              child: TextButton.icon(
                onPressed: onReact,
                icon: const Icon(Icons.reply, size: 18),
                label: const Text('Antworten'),
              ),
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
            dating.chatWith(person.id, mode) != null;
        return Scaffold(
          appBar: AppBar(title: EmojiText(person.profile.name)),
          body: SingleChildScrollView(
            child: PersonView(
              dating: dating,
              person: person,
              onReact: done
                  ? null
                  : (about) async {
                      if (await react(context, dating, person, about) &&
                          context.mounted) {
                        Navigator.of(context).pop();
                      }
                    },
              trailing: ReportButton(dating: dating, person: person),
            ),
          ),
          bottomNavigationBar: done
              ? null
              : SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Center(
                      heightFactor: 1,
                      child: FilledButton.icon(
                        onPressed: () async {
                          if (await react(
                                context,
                                dating,
                                person,
                                const About(AboutKind.profile),
                              ) &&
                              context.mounted) {
                            Navigator.of(context).pop();
                          }
                        },
                        icon: const Icon(Icons.edit_outlined),
                        label: const Text('Anschreiben'),
                      ),
                    ),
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
    _ReactSheet(person: person, about: about, draft: draft),
  );
  if (text == null || !context.mounted) return false;
  return sendLike(context, dating, person, about: about, text: text);
}

/// Zeigt Interesse und feiert, wenn es gegenseitig ist.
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
  if (chat != null && navigator.mounted) {
    final theme = modeTheme(navigator.context, mode);
    await showDialog<void>(
      context: navigator.context,
      builder: (_) => Theme(
        data: theme,
        child: _MatchDialog(dating: dating, person: person, chatId: chat),
      ),
    );
  } else if (mode != Mode.tonight) {
    messenger?.showSnackBar(
      SnackBar(content: Text('Gesendet an ${person.profile.name}')),
    );
  }
  return true;
}

class _ReactSheet extends StatefulWidget {
  const _ReactSheet({
    required this.person,
    required this.about,
    required this.draft,
  });

  final Person person;
  final About about;
  final String draft;

  @override
  State<_ReactSheet> createState() => _ReactSheetState();
}

class _ReactSheetState extends State<_ReactSheet> {
  late final _text = TextEditingController(text: widget.draft);
  bool _missing = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _send() {
    if (_text.text.trim().isEmpty) {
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
      AboutKind.interest => ('Gemeinsames Interesse', about.key),
      AboutKind.photo => ('Zum Bild', null),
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
            hintText: 'Eine Frage bringt am meisten',
            errorText: _missing ? 'Schreib ein paar Worte dazu' : null,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Ein Gespräch beginnt erst, wenn ${p.name} auch Interesse zeigt.',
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
      final done = await attempt(context, () async {
        await dating.report(person, reason);
        return true;
      });
      if (done ?? false) {
        messenger?.showSnackBar(
          const SnackBar(content: Text('Gemeldet und blockiert')),
        );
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
        '$name wird blockiert und erfährt davon nichts. Die Meldung geht an den '
        'Betreiber deines Servers. Verschlüsseltes kann er nicht lesen.'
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
