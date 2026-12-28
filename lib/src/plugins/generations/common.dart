import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'scam.dart';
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
        data: store.large ?? false
            ? media.copyWith(textScaler: TextScaler.linear(scale))
            : media,
        child: child,
      );
    },
  );
}

/// Öffnet eine Seite dieses Bereichs, immer in der gewählten Schriftgröße, auch
/// aus einem Gespräch.
Future<T?> openLarge<T>(
  BuildContext context,
  GenerationsStore store,
  Widget page,
) => openPage<T>(context, LargeText(store: store, child: page));

/// Eine Hauptseite, die ohne Kreis zum Finden und Gründen einlädt.
class CirclePage extends StatelessWidget {
  const CirclePage({super.key, required this.store, required this.builder});

  final GenerationsStore store;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) => StoreBuilder(
    store: store,
    start: BoardsView(
      store: store,
      words: circles,
      isStart: true,
      header: LargeQuestion(store: store),
    ),
    builder: builder,
  );
}

/// Fragt einmal nach der Schriftgröße, bevor jemand sie suchen muss.
class LargeQuestion extends StatelessWidget {
  const LargeQuestion({super.key, required this.store});

  final GenerationsStore store;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) => store.large != null || !store.restored
        ? const SizedBox.shrink()
        : Panel(
            title: 'Ist die Schrift groß genug?',
            hint: 'Du kannst das unter „Hilfe“ jederzeit ändern.',
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  key: const Key('large-yes'),
                  onPressed: () => attempt(context, () => store.setLarge(true)),
                  child: const Text('Größer, bitte'),
                ),
                TextButton(
                  key: const Key('large-no'),
                  onPressed: () =>
                      attempt(context, () => store.setLarge(false)),
                  child: const Text('Passt so'),
                ),
              ],
            ),
          ),
  );
}

/// Fragt einmal, vor der ersten eigenen Handlung unter anderen.
Future<bool> isAdult(BuildContext context, GenerationsStore store) async {
  if (store.adult) return true;
  final sure = await confirm(
    context,
    title: 'Bist du mindestens 18?',
    text:
        'Hier lernen sich Menschen kennen, die sich noch nicht kennen. Das geht '
        'nur unter Erwachsenen. Jüngere machen am besten mit einer Begleitung '
        'vor Ort mit, etwa in Schule oder Verein.',
    action: 'Ja, ich bin mindestens 18',
  );
  if (!sure || !context.mounted) return false;
  return attempt(context, store.setAdult);
}

/// Das Menü einer fremden oder eigenen Karte aus einem Kreis.
class CircleMenu extends StatelessWidget {
  const CircleMenu({
    super.key,
    required this.store,
    required this.card,
    this.own = const [],
  });

  final GenerationsStore store;
  final PluginCard card;
  final List<(IconData, String, VoidCallback)> own;

  @override
  Widget build(BuildContext context) {
    final carers = store.reportTo(card);
    return CardMenu(
      host: store.host,
      card: card,
      moderates: store.moderates(card.roomId),
      own: own,
      onRemove: store.removeCard,
      onReport: carers.isEmpty ? null : (reason) => store.report(card, reason),
      reportNote:
          'Die Meldung geht an die Ansprechperson des Kreises: '
          '${carers.map((c) => shortName(c.user)).join(', ')}. Sie sieht dabei '
          'deinen Namen und deine Matrix-ID.',
    );
  }
}

/// Hinweise zu einem Text, der Schwerste zuerst.
class Warnings extends StatelessWidget {
  const Warnings(this.warnings, {super.key, this.onRead});

  final List<Warning> warnings;
  final ValueChanged<Warning>? onRead;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final warning in warnings)
        Notice(
          key: Key('warning-${warning.id}'),
          icon: Icons.shield_outlined,
          strong: true,
          text: warning.advice,
          actions: [
            if (onRead case final onRead?)
              TextButton(
                key: Key('warning-read-${warning.id}'),
                onPressed: () => onRead(warning),
                child: const Text('Gelesen'),
              ),
          ],
        ),
    ],
  );
}

/// Suche über einer langen Liste.
class SearchField extends StatelessWidget {
  const SearchField({super.key, required this.label, required this.onChanged});

  final String label;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 4),
    child: TextField(
      onChanged: onChanged,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: const Icon(Icons.search),
      ),
    ),
  );
}

/// Ab so vielen Einträgen lohnen sich Suche und Filter.
const manyEntries = 8;
