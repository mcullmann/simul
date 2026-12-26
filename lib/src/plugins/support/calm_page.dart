import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';

/// Langsam atmen: vier Sekunden ein, sechs aus. Ein Kreis geht mit. Sind
/// Bewegungen im System abgeschaltet, stehen nur Wort und Sekunden da.
class BreathePage extends StatefulWidget {
  const BreathePage({super.key});

  static const breatheIn = 4;
  static const breatheOut = 6;

  @override
  State<BreathePage> createState() => _BreathePageState();
}

class _BreathePageState extends State<BreathePage>
    with SingleTickerProviderStateMixin {
  static const _round = BreathePage.breatheIn + BreathePage.breatheOut;

  late final _turn = AnimationController(
    vsync: this,
    duration: const Duration(seconds: _round),
    // Sonst liefe es bei abgeschalteten Bewegungen zwanzigmal so schnell.
    animationBehavior: AnimationBehavior.preserve,
  );
  bool _runs = false;

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  void _toggle() => setState(() {
    _runs = !_runs;
    if (_runs) {
      unawaited(_turn.repeat());
    } else {
      _turn
        ..stop()
        ..value = 0;
    }
  });

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final still = MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Ruhig atmen')),
      bottomNavigationBar: BottomActions(
        width: 620,
        primary: FilledButton(
          key: const Key('breathe-toggle'),
          onPressed: _toggle,
          child: Text(_runs ? 'Anhalten' : 'Beginnen'),
        ),
      ),
      body: PageList(
        width: 620,
        children: [
          Text(
            'Atme durch die Nase ein, wenn der Kreis wächst, und langsam aus, '
            'wenn er kleiner wird. Hör auf, wenn dir schwindlig wird.',
            style: TextStyle(color: skin.text, height: 1.5),
          ),
          const SizedBox(height: 32),
          SizedBox(
            height: 260,
            child: AnimatedBuilder(
              animation: _turn,
              builder: (context, _) {
                final second = _turn.value * _round;
                final grows = second < BreathePage.breatheIn;
                final part = grows
                    ? second / BreathePage.breatheIn
                    : 1 -
                          (second - BreathePage.breatheIn) /
                              BreathePage.breatheOut;
                final left = ((grows ? BreathePage.breatheIn : _round) - second)
                    .ceil();
                final size = still
                    ? 200.0
                    : 120 + 130 * Curves.easeInOut.transform(part.clamp(0, 1));
                return Center(
                  child: Container(
                    width: size,
                    height: size,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: skin.accent.withValues(alpha: .18),
                      border: Border.all(color: skin.accent, width: 2),
                    ),
                    child: Text(
                      !_runs
                          ? 'Bereit'
                          : '${grows ? 'Einatmen' : 'Ausatmen'}\n$left',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: skin.text,
                        fontSize: 18,
                        height: 1.4,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Mit den Sinnen zurück in den Raum, in fünf Schritten.
class SensesPage extends StatefulWidget {
  const SensesPage({super.key});

  static const steps = [
    ('Fünf Dinge, die du siehst', 'Nenne sie leise oder laut. Lass dir Zeit.'),
    ('Vier Dinge, die du spürst', 'Den Boden, den Stoff am Arm, die Luft.'),
    ('Drei Dinge, die du hörst', 'Auch leise, auch weit weg.'),
    ('Zwei Dinge, die du riechst', 'Oder zwei Gerüche, die du magst.'),
    ('Ein Ding, das du schmeckst', 'Ein Schluck Wasser reicht.'),
  ];

  @override
  State<SensesPage> createState() => _SensesPageState();
}

class _SensesPageState extends State<SensesPage> {
  int _step = 0;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final (title, hint) = SensesPage.steps[_step];
    final last = _step == SensesPage.steps.length - 1;
    return Scaffold(
      appBar: AppBar(title: const Text('Im Raum ankommen')),
      bottomNavigationBar: BottomActions(
        width: 620,
        secondary: _step == 0
            ? null
            : TextButton(
                onPressed: () => setState(() => _step--),
                child: const Text('Zurück'),
              ),
        primary: FilledButton(
          key: const Key('senses-next'),
          onPressed: last
              ? () => Navigator.pop(context)
              : () => setState(() => _step++),
          child: Text(last ? 'Fertig' : 'Weiter'),
        ),
      ),
      body: PageList(
        width: 620,
        children: [
          const SizedBox(height: 48),
          Text(
            'Schritt ${_step + 1} von ${SensesPage.steps.length}',
            style: TextStyle(color: skin.textMuted),
          ),
          const SizedBox(height: 8),
          Semantics(
            liveRegion: true,
            child: Text(
              title,
              style: TextStyle(
                color: skin.text,
                fontSize: 26,
                height: 1.3,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(hint, style: TextStyle(color: skin.text, height: 1.5)),
        ],
      ),
    );
  }
}
