import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import '../../plugin/kit/rounds/rounds.dart';
import 'area.dart';
import 'pages.dart';

/// Mitfahren: Plätze zu einem Fest, in den Verein oder zur Arbeit. Aufbau in
/// `docs/gemeinschaft.md`.
class RidesPlugin extends RoundPlugin {
  const RidesPlugin();

  @override
  String get id => 'rides';
  @override
  String get name => 'Mitfahren';
  @override
  String get tagline => 'Gemeinsam zum Fest, in den Verein oder zur Arbeit.';
  @override
  IconData get icon => Icons.directions_car_outlined;
  @override
  Color get color => const Color(0xFF2C5C8F);
  @override
  PluginGroup get group => PluginGroup.together;
  @override
  String get homeLabel => 'Fahrten';
  @override
  IconData get homeIcon => Icons.directions_car_outlined;
  @override
  String get privacyNote =>
      'Fahrten und Gesuche lesen die Mitglieder der Tafel, mit deinem Namen '
      'und deiner Matrix-ID. Start und Ziel stehen dort nur als '
      'Postleitzahlgebiet. Abfahrtsort, Auto und Kennzeichen lesen erst die '
      'Zugesagten, deinen Ein- und Ausstieg nur, wer die Fahrt anbietet. Der '
      'Server kennt die Mitglieder der Tafel und der Gruppen und deren '
      'Namen, aber weder Strecken noch Zeiten. Suchen bleiben auf dem Gerät, '
      'deinen Standort fragt Simul nie ab.';

  @override
  RoundArea get area => const RideArea();
  @override
  Widget home(PluginHost host) => RidesPage(host: host);

  @override
  List<PluginChatAction> chatActions(PluginHost host, PluginChat chat) => [
    for (final action in super.chatActions(host, chat))
      // Eine Fahrt hat ihren Termin schon.
      if (action.id != 'next') action,
    if (chat.isGroup) ...[
      PluginChatAction(
        id: 'share',
        label: 'Fahrt für Vertraute kopieren',
        icon: Icons.shield_outlined,
        run: (context) => attempt(context, () => _copy(context, host, chat)),
      ),
      PluginChatAction(
        id: 'costs',
        label: 'Kosten teilen',
        icon: Icons.receipt_long_outlined,
        run: (context) => host.openTool(context, chat.id, GroupTool.ledger),
      ),
    ],
  ];

  /// Damit jemand Vertrautes weiß, mit wem man unterwegs ist. Der Bereich kennt
  /// keine privaten Chats, deshalb geht es über die Zwischenablage.
  static Future<void> _copy(
    BuildContext context,
    PluginHost host,
    PluginChat chat,
  ) async {
    final owner = chat.about.text('owner', 255);
    final cards = await host.cards(chat.id).first;
    final (card, meet) = Meet.latest(cards, owner) ?? (null, null);
    if (card == null || meet == null) {
      throw const PluginException('Zu dieser Fahrt steht hier noch nichts.');
    }
    await Clipboard.setData(
      ClipboardData(
        text: [
          meet.cancelled ? 'Abgesagt: ${meet.title}' : meet.title,
          showStart(meet.start, meet.days, DateTime.now()),
          if (meet.spot.isNotEmpty) 'Abfahrt: ${meet.spot}',
          if (meet.note.isNotEmpty) 'Auto: ${meet.note}',
          'Es fährt: ${shortName(card.sender)} (${card.sender.id})',
        ].join('\n'),
      ),
    );
    if (context.mounted) {
      showNote(context, 'Kopiert. Füge es in einen privaten Chat ein.');
    }
  }
}
