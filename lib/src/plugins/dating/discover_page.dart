import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import 'catalog.dart';
import 'controller.dart';
import 'friends_view.dart';
import 'look.dart';
import 'meeting_points.dart';
import 'model.dart';
import 'profile_editor.dart';
import 'serious_view.dart';
import 'tonight_view.dart';

/// Die Startseite des Bereichs: oben die Art der Suche, darunter eine
/// Oberfläche, die zu ihr passt.
class DiscoverPage extends StatelessWidget {
  const DiscoverPage({super.key, required this.host});

  final PluginHost host;

  @override
  Widget build(BuildContext context) {
    final dating = DatingController.of(host);
    return ListenableBuilder(
      listenable: dating,
      builder: (context, _) {
        if (!dating.ready) {
          return const Center(child: CircularProgressIndicator());
        }
        if (!dating.isOpen) return WelcomeGate(dating: dating);
        final mode = dating.mode;
        return ModeScope(
          mode: mode,
          child: Column(
            children: [
              ModeSwitch(selected: mode, onSelect: dating.choose),
              Expanded(
                child: AnimatedSwitcher(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 220),
                  child: KeyedSubtree(
                    key: ValueKey(mode),
                    child: _content(dating, mode),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _content(DatingController dating, Mode mode) {
    if (!dating.hasProfile(mode) || dating.profile(mode).missing.isNotEmpty) {
      return _Intro(dating: dating, mode: mode);
    }
    if (dating.isPaused(mode)) return _Paused(dating: dating, mode: mode);
    if (!dating.hasMeetingPoint) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: MeetingPoints(dating: dating),
          ),
        ),
      );
    }
    return switch (mode) {
      Mode.serious => SeriousView(dating: dating),
      Mode.tonight => TonightView(dating: dating),
      Mode.friends => FriendsView(dating: dating),
    };
  }
}

/// Wechselt zwischen den drei Arten der Suche.
class ModeSwitch extends StatelessWidget {
  const ModeSwitch({super.key, required this.selected, required this.onSelect});

  final Mode selected;
  final void Function(Mode mode) onSelect;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Surface(
            margin: EdgeInsets.zero,
            padding: const EdgeInsets.all(4),
            child: Row(
              children: [
                for (final mode in Mode.values)
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: mode == selected,
                      child: InkWell(
                        key: Key('dating-mode-${mode.name}'),
                        onTap: () => onSelect(mode),
                        borderRadius: BorderRadius.circular(skin.controlRadius),
                        child: Ink(
                          padding: const EdgeInsets.symmetric(
                            vertical: 10,
                            horizontal: 4,
                          ),
                          decoration: BoxDecoration(
                            color: mode == selected ? skin.accent : null,
                            borderRadius: BorderRadius.circular(
                              skin.controlRadius,
                            ),
                          ),
                          child: Text(
                            mode.label,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: mode == selected
                                  ? skin.onAccent
                                  : skin.textMuted,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Alter und Einwilligung, bevor irgendetwas angelegt wird.
class WelcomeGate extends StatefulWidget {
  const WelcomeGate({super.key, required this.dating});

  final DatingController dating;

  @override
  State<WelcomeGate> createState() => _WelcomeGateState();
}

class _WelcomeGateState extends State<WelcomeGate> {
  final _born = TextEditingController();
  bool _agreed = false;
  String? _error;

  @override
  void dispose() {
    _born.dispose();
    super.dispose();
  }

  static DateTime? _parse(String text) {
    final match = RegExp(r'^\s*(\d{1,2})\.\s*(\d{1,2})\.\s*(\d{4})\s*$')
        .firstMatch(text);
    if (match == null) return null;
    final [day, month, year] = [
      for (var i = 1; i <= 3; i++) int.parse(match[i]!),
    ];
    final date = DateTime(year, month, day);
    // DateTime rechnet den 31.2. sonst stillschweigend um.
    return date.month == month && date.day == day && year > 1900 ? date : null;
  }

  void _continue() {
    final born = _parse(_born.text);
    setState(() {
      _error = born == null
          ? 'So: 24.12.1990'
          : ageOn(born, widget.dating.now) < minAge
          ? 'Dieser Bereich ist erst ab $minAge.'
          : null;
    });
    if (_error == null) widget.dating.open(born!);
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 12),
                const Text(
                  'Drei Arten, jemanden kennenzulernen',
                  style: TextStyle(
                    fontSize: 30,
                    height: 1.15,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 20),
                for (final mode in Mode.values)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Row(
                      children: [
                        Icon(
                          mode.icon,
                          size: 28,
                          color: mode.accent(
                            dark:
                                Theme.of(context).brightness == Brightness.dark,
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                mode.label,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                mode.tagline,
                                style: TextStyle(color: skin.textMuted),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 8),
                TextField(
                  key: const Key('dating-born'),
                  controller: _born,
                  keyboardType: TextInputType.datetime,
                  decoration: InputDecoration(
                    labelText: 'Dein Geburtsdatum',
                    hintText: 'TT.MM.JJJJ',
                    helperText:
                        'Bleibt auf diesem Gerät. Andere sehen nur dein Alter.',
                    helperMaxLines: 2,
                    errorText: _error,
                  ),
                  onSubmitted: (_) => _agreed ? _continue() : null,
                ),
                const SizedBox(height: 8),
                CheckboxListTile(
                  key: const Key('dating-agree'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _agreed,
                  onChanged: (v) => setState(() => _agreed = v ?? false),
                  title: const Text(
                    'Ich bin einverstanden, dass andere Mitglieder der '
                    'Treffpunkte lesen, was ich in mein Profil schreibe. Das '
                    'kann verraten, wen ich liebe und was ich suche.',
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const Key('dating-enter'),
                    onPressed: _agreed ? _continue : null,
                    child: const Text('Weiter'),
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

class _Intro extends StatelessWidget {
  const _Intro({required this.dating, required this.mode});

  final DatingController dating;
  final Mode mode;

  static const _points = {
    Mode.serious: [
      (
        Icons.menu_book_outlined,
        'Wenige Vorschläge am Tag, dafür ganze Profile',
      ),
      (Icons.checklist, 'Fragen zu Werten und Alltag, mit deinen Bedingungen'),
      (Icons.visibility_off_outlined, 'Bilder auf Wunsch erst später'),
    ],
    Mode.tonight: [
      (Icons.swipe_outlined, 'Wischen, mit Bildern, ohne Umwege'),
      (Icons.schedule, 'Sag, wenn du heute Abend Zeit hast'),
      (Icons.handshake_outlined, 'Wünsche und Grenzen stehen vorher fest'),
    ],
    Mode.friends: [
      (Icons.interests_outlined, 'Es zählt, was ihr beide gern tut'),
      (Icons.calendar_month_outlined, 'Und wann ihr beide Zeit habt'),
      (Icons.no_photography_outlined, 'Bilder sind freiwillig'),
    ],
  };

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final started = dating.hasProfile(mode);
    final missing = dating.profile(mode).missing;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                mode.tagline,
                style: const TextStyle(
                  fontSize: 28,
                  height: 1.2,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 24),
              for (final (icon, text) in _points[mode]!)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Row(
                    children: [
                      Icon(icon, color: skin.accent),
                      const SizedBox(width: 14),
                      Expanded(child: Text(text)),
                    ],
                  ),
                ),
              if (started && missing.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(
                    'Es fehlt noch: ${missing.join(', ')}.',
                    style: TextStyle(color: skin.textMuted),
                  ),
                ),
              const SizedBox(height: 8),
              FilledButton(
                key: const Key('dating-create-profile'),
                onPressed: () => editProfile(context, dating, mode),
                child: Text(
                  started ? 'Profil vervollständigen' : 'Profil anlegen',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Paused extends StatelessWidget {
  const _Paused({required this.dating, required this.mode});

  final DatingController dating;
  final Mode mode;

  @override
  Widget build(BuildContext context) => EmptyHint(
    icon: Icons.pause_circle_outline,
    text: 'Dein Profil macht Pause',
    action: 'Wieder zeigen',
    onAction: () => attempt(context, () => dating.setPaused(mode, false)),
  );
}
