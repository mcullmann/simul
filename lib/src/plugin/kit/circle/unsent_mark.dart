import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api.dart';

/// Zeigt, dass ein Eintrag noch nicht bei den anderen ist. Erst nach [patience],
/// damit es bei gutem Netz nicht aufblitzt; vorher und danach ist es leer.
class UnsentMark extends StatefulWidget {
  const UnsentMark(this.cards, {super.key});

  /// Alles, was zu dem Eintrag gehört, etwa auch die eigene Antwort.
  final List<PluginCard?> cards;

  static const label = 'Noch nicht gesendet';
  static const patience = Duration(seconds: 4);

  @override
  State<UnsentMark> createState() => _UnsentMarkState();
}

class _UnsentMarkState extends State<UnsentMark> {
  Timer? _timer;
  bool _shown = false;

  bool get _waits => widget.cards.any((card) => card?.pending ?? false);

  @override
  void initState() {
    super.initState();
    // Was beim Öffnen schon länger wartet, ist gleich gekennzeichnet.
    _shown = widget.cards.any(
      (card) =>
          card != null &&
          card.pending &&
          DateTime.now().difference(card.at) >= UnsentMark.patience,
    );
    _update();
  }

  @override
  void didUpdateWidget(UnsentMark old) {
    super.didUpdateWidget(old);
    _update();
  }

  void _update() {
    if (!_waits) {
      _timer?.cancel();
      _timer = null;
      _shown = false;
    } else if (!_shown) {
      _timer ??= Timer(
        UnsentMark.patience,
        () => setState(() {
          _timer = null;
          _shown = true;
        }),
      );
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _shown
      ? Padding(
          padding: const EdgeInsets.only(left: 8),
          child: Tooltip(
            message: UnsentMark.label,
            excludeFromSemantics: true,
            child: Icon(
              Icons.schedule,
              size: 18,
              color: context.skin.textMuted,
              semanticLabel: UnsentMark.label,
            ),
          ),
        )
      : const SizedBox.shrink();
}
