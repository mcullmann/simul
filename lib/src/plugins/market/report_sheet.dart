import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/picker.dart';
import '../../plugin/kit/ui.dart';
import 'listing.dart';
import 'store.dart';

/// Meldet eine Anzeige: der Aufsicht des Marktes, die sie entfernen kann, oder
/// dem Betreiber des eigenen Servers.
class ReportSheet extends StatefulWidget {
  const ReportSheet({
    super.key,
    required this.store,
    required this.ad,
    required this.supervisors,
  });

  final MarketStore store;
  final Ad ad;
  final List<PluginUser> supervisors;

  @override
  State<ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<ReportSheet> {
  static const _reasons = [
    'Betrug oder Fälschung',
    'Verboten oder gefährlich',
    'Beleidigend oder anstößig',
    'Falsche Kategorie oder doppelt',
  ];

  String? _reason;
  late PluginUser? _to = widget.supervisors.firstOrNull;
  bool _busy = false;

  Future<void> _send() async {
    setState(() => _busy = true);
    final (store, ad, reason) = (widget.store, widget.ad, _reason!);
    final done = await attempt(
      context,
      () => switch (_to) {
        final user? => store.reportTo(user, ad, reason),
        null => store.host.report(ad.card.roomId, ad.card.id, reason),
      },
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (done) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final sealed = widget.store.board(widget.ad.card.roomId)?.access;
    final encrypted = sealed != null && sealed != BoardAccess.open;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Anzeige melden',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 16),
        KeyedSubtree(
          key: const Key('market-report-reason'),
          child: Picker<String>(
            label: 'Was stimmt nicht?',
            values: _reasons,
            value: _reason,
            show: (reason) => reason,
            onChanged: (reason) => setState(() => _reason = reason),
          ),
        ),
        const SizedBox(height: 12),
        if (widget.supervisors.isNotEmpty)
          KeyedSubtree(
            key: const Key('market-report-to'),
            child: Picker<PluginUser>(
              label: 'An wen?',
              values: widget.supervisors,
              value: _to,
              show: (user) => 'Aufsicht: ${user.name}',
              none: 'Betreiber deines Servers',
              onChanged: (user) => setState(() => _to = user),
            ),
          ),
        const SizedBox(height: 12),
        Text(
          _to != null
              ? 'Die Aufsicht kann die Anzeige entfernen. Sie sieht, dass die '
                    'Meldung von dir kommt.'
              : encrypted
              ? 'Dieser Markt ist verschlüsselt. Der Betreiber deines Servers '
                    'kann die Anzeige nicht lesen, nur deinen Grund.'
              : 'Der Betreiber deines Servers sieht die Anzeige, deinen Namen '
                    'und den Grund.',
          style: TextStyle(color: context.skin.textMuted, fontSize: 13),
        ),
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('market-report-send'),
          onPressed: _busy || _reason == null ? null : _send,
          child: const Text('Melden'),
        ),
      ],
    );
  }
}
