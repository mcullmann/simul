import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import '../../plugin/kit/rounds/rounds.dart';
import 'area.dart';
import 'pages.dart';
import 'store.dart';

/// Mitfahren: Plätze zu einem Fest, in den Verein oder zur Arbeit. Aufbau in
/// `docs/gemeinschaft.md`.
class RidesPlugin extends RoundPlugin {
  const RidesPlugin();

  static const _roadWhy =
      'Berechnet auf deinen Wunsch Länge und Dauer einer Fahrt. Der Dienst '
      'erfährt Start, Ziel und Zwischenhalte als Mitte des '
      'Postleitzahlgebiets, deine IP-Adresse und den Zeitpunkt, nicht deinen '
      'Namen.';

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
      'Namen, aber weder Strecken noch Zeiten. Einen Tag nach der Fahrt '
      'entfernt Simul Abfahrtsort und Kennzeichen aus der Gruppe und löscht '
      'deine Aufzeichnungen dazu. Suchen bleiben auf dem Gerät, deinen '
      'Standort fragt Simul nie ab.';

  @override
  Set<PluginNeed> get needs => {...super.needs, PluginNeed.services};

  @override
  List<ServiceUse> get services => const [
    ServiceUse(ServiceKind.osrm, why: _roadWhy),
    ServiceUse(ServiceKind.valhalla, why: _roadWhy),
  ];

  @override
  Widget? buildSettings(BuildContext context, PluginHost host) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ?super.buildSettings(context, host),
      RideData(store: const RideArea().ridesOf(host)),
    ],
  );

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
        run: (context) => _copy(context, host, chat),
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
  /// Vorher steht der ganze Text da, denn er nennt eine andere Person.
  static Future<void> _copy(
    BuildContext context,
    PluginHost host,
    PluginChat chat,
  ) async {
    String? text;
    final done = await attempt(context, () async {
      final owner = chat.about.text('owner', 255);
      final cards = await host.cards(chat.id).first;
      final (card, meet) = Meet.latest(cards, owner) ?? (null, null);
      if (card == null || meet == null) {
        throw const PluginException('Zu dieser Fahrt steht hier noch nichts.');
      }
      final title = const RideArea().ridesOf(host).titleOf(chat) ?? meet.title;
      text = [
        meet.cancelled ? 'Abgesagt: $title' : title,
        meet.plainWhen(DateTime.now()),
        if (meet.spot.isNotEmpty) 'Abfahrt: ${meet.spot}',
        if (meet.note.isNotEmpty) 'Auto: ${meet.note}',
        'Es fährt: ${shortName(card.sender)} (${card.sender.id})',
      ].join('\n');
    });
    if (!done || !context.mounted) return;
    final sure = await confirm(
      context,
      title: 'Das wird kopiert',
      text:
          '$text\n\nDas sind auch Angaben über die Person am Steuer. Gib sie '
          'nur jemandem, dem du vertraust. Andere Mitfahrende stehen nicht '
          'darin.',
      action: 'Kopieren',
    );
    if (!sure) return;
    await Clipboard.setData(ClipboardData(text: text!));
    if (context.mounted) {
      showNote(context, 'Kopiert. Füge es in einen privaten Chat ein.');
    }
  }
}

/// Was der Bereich nur auf diesem Gerät aufbewahrt, zum Löschen.
class RideData extends StatelessWidget {
  const RideData({super.key, required this.store});

  final RideStore store;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Heading('Auf diesem Gerät'),
        if (store.alerts.isEmpty && store.car.isEmpty)
          Text(
            'Weder eine Suche noch ein Auto gemerkt.',
            style: TextStyle(color: context.skin.textMuted),
          ),
        if (store.alerts.isNotEmpty)
          _row(
            'Gemerkte Suchen',
            '${store.alerts.map((a) => a.search.route).join(', ')}. Sie '
                'verfallen nach dem Tag, ohne Tag nach '
                '${RideAlert.life.inDays} Tagen.',
            const Key('forget-alerts'),
            () => store.alerts.toList().forEach(store.forget),
          ),
        if (store.car.isNotEmpty)
          _row(
            'Auto und Kennzeichen',
            '${store.car}. Es steht beim nächsten Anbieten schon da.',
            const Key('forget-car'),
            () => attempt(context, () => store.keepCar('')),
          ),
      ],
    ),
  );

  static Widget _row(
    String title,
    String text,
    Key key,
    VoidCallback onRemove,
  ) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(title),
    subtitle: Text(text),
    trailing: IconButton(
      key: key,
      tooltip: 'Löschen',
      icon: const Icon(Icons.delete_outline),
      onPressed: onRemove,
    ),
  );
}
