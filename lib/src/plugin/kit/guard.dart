import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import 'data.dart';
import 'ui.dart';

/// Muster bekannter Betrugsversuche. Geprüft wird nur auf diesem Gerät. Ein
/// Treffer ist ein Hinweis, kein Beweis.
enum Risk {
  emergency(
    'Klingt nach einem Notfall mit Geld. Genau so beginnen Enkeltrick und '
        'Schockanruf. Ruf die Person unter der Nummer an, die du schon kennst.',
    r'(kaution|unfall|krankenhaus|polizei|staatsanwalt|gericht).{0,80}(geld|euro|€|überweis|bezahl)'
        r'|(neue|andere) (handy)?nummer|handy.{0,20}(kaputt|verloren).{0,60}((neue|andere|diese|meine) nummer|geld|überweis)',
  ),
  code(
    'Gib Bestätigungscodes, PIN und TAN nie weiter, auch nicht „zur Prüfung“.',
    r'\btan\b|\bpin\b.{0,40}(schick|send|nenn|gib|geben|eingeb|sag|verrat|weiter)'
        r'|(schick|send|nenn|gib|sag|verrat|brauche?).{0,30}\bpin\b|sms.?code|(bestätigungs|verifizierungs|sicherheits)-?.?code'
        r'|\bcode\b.{0,30}(schick|send|nenn|weiter)',
  ),
  remote(
    'Mit einem Fernwartungsprogramm kann jemand dein Gerät ganz bedienen. '
        'Installiere so etwas nie auf Bitte eines Unbekannten.',
    r'any.?desk|team.?viewer|rust.?desk|fernwartung|fernzugriff',
  ),
  payout(
    'Um Geld zu bekommen, musst du nie einen QR-Code scannen, eine Zahlung '
        'bestätigen oder Kartendaten eingeben. Wer das verlangt, will an dein '
        'Konto.',
    r'qr.?code.{0,60}(geld|zahl|erhalt|bestätig)|(scan|fotografier).{0,40}qr.?code'
        r'|(bestätige|verifizier).{0,40}(zahlung|konto|karte)|kreditkarte.{0,40}(eingeb|nummer|daten)'
        r'|karten(daten|nummer)|sicher bezahlen'
        r'|payment.{0,40}(waiting|pending|link)|card (details|number)|(enter|confirm).{0,30}(card|bank|account)',
  ),
  overpaid(
    'Zu viel gezahlt und um Rücküberweisung gebeten: Prüf den Eingang in deinem '
        'eigenen Konto, nicht in einer Mail. Schick nichts zurück, bevor deine Bank '
        'es bestätigt.',
    r'zu ?viel.{0,30}(überwiesen|gezahlt|bezahlt|geschickt)|(überwiesen|gezahlt|bezahlt).{0,20}zu ?viel'
        r'|differenz.{0,30}(zurück|überweis)',
  ),
  prepay(
    'Bei Vorkasse, Gutscheinkarten oder Krypto bekommst du dein Geld nicht '
        'zurück.',
    r'freunde (und|&) familie|friends (and|&) family|paypal.{0,20}(freunde|friends|familie)|\bf ?& ?f\b'
        r'|(?<!ich )(überweis|zahl|schick)[^.?!]{0,60}(vorab|im voraus)|(?<!ich )vorab[^.?!]{0,40}(überweis|zahl)'
        r'|\b(via|über|per|mit) (wise|revolut)\b|paysafe|(gutschein|geschenk)karte'
        r'|western union|moneygram|bitcoin|\bkrypto|\busdt\b|vorkasse',
  ),
  deposit(
    'Zahle keine Kaution und keine Miete, bevor du die Wohnung gesehen und '
        'den Vertrag unterschrieben hast. Schlüssel per Post gegen Geld sind eine '
        'bekannte Masche.',
    r'(kaution|miete|anzahlung).{0,60}(vorab|vorher|vor der besichtigung|überweis|reservier)'
        r'|schlüssel.{0,30}((per|mit) (der |dem |einem )?(post|kurier|paket)|schick)|(bin|wohne|arbeite) (gerade |zurzeit )?im ausland',
  ),
  papers(
    'Schick Ausweis, Gehaltsnachweis oder Schufa erst, wenn es ernst wird und '
        'du weißt, mit wem du es zu tun hast. Schwärze, was niemanden angeht.',
    r'(ausweis|personalausweis|reisepass|gehaltsnachweis|schufa|kontoauszug).{0,60}(foto|kopie|schick|send|mail)'
        r'|(foto|kopie|schick|send).{0,40}(ausweis|reisepass|gehaltsnachweis|schufa|kontoauszug)',
  ),
  courier(
    'Kuriere, die Geld bringen oder die Ware abholen und vorab Gebühren '
        'wollen, sind ein verbreiteter Betrug.',
    r'kurier|spediteur|abhol(service|dienst)|courier'
        r'|(ups|dhl|fedex|gls)\W.{0,40}(agent|mitarbeiter|geld|gebühr)',
  ),
  elsewhere(
    'Wer schnell auf einen anderen Dienst wechseln will, will oft Nachweise '
        'und Meldungen umgehen.',
    r'whats?.?app|telegram|(bei|auf|über|per|via) (signal|threema|viber|discord)\b'
        r'|(gib|schick|nenn|sag).{0,30}(handy|telefon|mobil)\w{0,20}nummer|(schreib|melde).{0,30}(e-?mail|@)'
        r'|[\w.+-]{1,64}@[\w-]{1,64}\.\w{2,}',
  ),
  link(
    'Links können auf nachgebaute Seiten führen. Gib dort nie Karten- oder '
        'Zugangsdaten ein.',
    r'https?://|www\.|\b[\w-]{2,64}\.[a-z]{2,12}/\w'
        r'|\b[\w-]{2,64}\.(support|online|site|shop|top|xyz|click|link|info|live|store|cc|website|icu|vip)\b',
  );

  const Risk(this.advice, this._pattern);

  final String advice;
  final String _pattern;
}

// Fremde bestimmen den Text. Ein `+` oder `*` ohne Obergrenze kann von jeder
// Stelle bis zum Ende laufen und friert die App bei langen Nachrichten ein.
// Neue Muster gehören in test/slow_text_test.dart.
final _patterns = {
  for (final risk in Risk.values) risk: RegExp(risk._pattern, dotAll: true),
};

/// Fällt nur beim Handeln unter Fremden auf, sonst ist es alltäglich.
const tradeRisks = {Risk.courier, Risk.elsewhere};

/// Geprüft wird in Stücken, die sich überlappen. So findet sich auch, was hinter
/// viel Füllung steht. Mehr als [_maxChecked] trägt keine Matrix-Nachricht.
const _maxChecked = 64000;
const _piece = 4000;
const _overlap = 300;

/// Was in [text] auffällt, das Schwerste zuerst. Ohne [only] alles außer
/// [tradeRisks].
List<Risk> risksIn(String text, [Set<Risk>? only]) {
  final lower = visibleText(
    text.length > _maxChecked ? text.substring(0, _maxChecked) : text,
  ).toLowerCase();
  final pieces = [
    for (
      var i = 0;
      i == 0 || i + _overlap < lower.length;
      i += _piece - _overlap
    )
      lower.substring(i, min(i + _piece, lower.length)),
  ];
  return [
    for (final risk in Risk.values)
      if ((only?.contains(risk) ?? !tradeRisks.contains(risk)) &&
          pieces.any(_patterns[risk]!.hasMatch))
        risk,
  ];
}

/// Angaben, die jeder lesen könnte und die man besser erst im Gespräch nennt.
List<String> tooPersonal(String text) => [
  if (RegExp(
    r'(?<!(größe|nummer|nr\.?|artikel):? ?)(\+|\b00?)[1-9][\d\s/()-]{7,}\d',
    caseSensitive: false,
  ).hasMatch(text))
    'eine Telefonnummer',
  if (RegExp(r'[\w.+-]@[\w-]+\.\w{2,}').hasMatch(text)) 'eine E-Mail-Adresse',
  if (RegExp(r'\b[A-Z]{2}\d{2}(\s?[A-Z0-9]{4}){3,}').hasMatch(text))
    'eine IBAN',
  if (RegExp(
    r'(straße|strasse|str\.|weg|platz|allee|gasse|chaussee|\bam markt)\s+\d+',
    caseSensitive: false,
  ).hasMatch(text))
    'eine genaue Adresse',
];

/// Fragt nach, wenn [text] etwas Persönliches enthält. `true`: weitermachen.
Future<bool> checkPersonal(BuildContext context, String text) async {
  final found = tooPersonal(text);
  if (found.isEmpty) return true;
  return confirm(
    context,
    title: 'Wirklich so veröffentlichen?',
    text:
        'Im Text steht ${found.join(' und ')}. Das können alle lesen, die '
        'den Eintrag sehen. Meist reicht es, das erst im Gespräch zu nennen.',
    action: 'Trotzdem veröffentlichen',
  );
}

/// Steht über einem Gespräch, solange die jüngste Nachricht auffällt.
class RiskNotice extends StatefulWidget {
  const RiskNotice({super.key, required this.chat, this.only});

  final PluginChat chat;
  final Set<Risk>? only;

  @override
  State<RiskNotice> createState() => _RiskNoticeState();
}

class _RiskNoticeState extends State<RiskNotice> {
  final _dismissed = <Risk>{};

  @override
  Widget build(BuildContext context) {
    final risk = risksIn(
      widget.chat.lastIsOwn ? '' : widget.chat.lastText ?? '',
      widget.only,
    ).where((r) => !_dismissed.contains(r)).firstOrNull;
    if (risk == null) return const SizedBox.shrink();
    return Notice(
      key: Key('risk-${risk.name}'),
      icon: Icons.shield_outlined,
      strong: true,
      text: risk.advice,
      actions: [
        TextButton(
          onPressed: () => setState(() => _dismissed.add(risk)),
          child: const Text('Verstanden'),
        ),
      ],
    );
  }
}

/// Melden, Blockieren und, wer die Aufsicht hat, Entfernen und Ausschließen.
/// Bei eigenen Karten stehen hier [own].
class CardMenu extends StatelessWidget {
  const CardMenu({
    super.key,
    required this.host,
    required this.card,
    this.name,
    this.moderates = false,
    this.own = const [],
    this.onGone,
    this.onReport,
    this.reportNote = '',
    this.onRemove,
  });

  final PluginHost host;
  final PluginCard card;

  /// Wie die Person hier heißt, sonst nach ihrem Konto.
  final String? name;
  final bool moderates;

  String get _name => name ?? card.sender.name;

  /// Was man mit einer eigenen Karte tun kann.
  final List<(IconData, String, VoidCallback)> own;

  /// Nach dem Blockieren oder Entfernen, etwa um eine Seite zu schließen.
  final VoidCallback? onGone;

  /// Statt der Meldung an den Betreiber des Servers.
  final Future<void> Function(String reason)? onReport;

  /// Steht mit [onReport] vor dem Senden: an wen die Meldung geht und was die
  /// Person dabei erfährt.
  final String reportNote;

  /// Entfernt die Karte. Bei Einträgen aus einem [AreaStore] gehört hier dessen
  /// `removeCard` hin, sonst bleibt eine ältere Fassung stehen.
  final Future<void> Function(PluginCard card)? onRemove;

  Future<bool> _report(BuildContext context) async {
    final reason = await askText(
      context,
      title: 'Eintrag melden',
      action: 'Melden',
      label: 'Was ist damit?',
      note: onReport == null
          ? 'Die Meldung geht an den Betreiber deines Servers. Ist der Eintrag '
                'verschlüsselt, kann er ihn nicht lesen, beschreib ihn deshalb.'
          : reportNote,
    );
    if (reason == null || !context.mounted) return false;
    return attempt(
      context,
      () => onReport?.call(reason) ?? host.report(card.roomId, card.id, reason),
      done: 'Gemeldet',
    );
  }

  Future<void> _block(BuildContext context) async {
    final report = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$_name blockieren?'),
        content: const SizedBox(
          width: 400,
          child: Text(
            'Du siehst dann nichts mehr von dieser Person, auch nicht in '
            'anderen Teilen von Simul. Sie erfährt davon nichts. Melden geht '
            'danach nicht mehr, weil der Eintrag dann auch für dich weg ist.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Abbrechen'),
          ),
          TextButton(
            key: const Key('block-report'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Melden und blockieren'),
          ),
          FilledButton(
            key: const Key('block-only'),
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Blockieren'),
          ),
        ],
      ),
    );
    if (report == null || !context.mounted) return;
    // Erst wenn die Meldung angekommen ist, sonst fände der Server nichts mehr.
    if (report && !await _report(context) || !context.mounted) return;
    if (await attempt(context, () => host.block(card.sender.id))) {
      onGone?.call();
    }
  }

  Future<void> _remove(BuildContext context) async {
    final sure = await confirm(
      context,
      title: 'Eintrag entfernen?',
      text: 'Er verschwindet für alle. Das lässt sich nicht zurücknehmen.',
      action: 'Entfernen',
    );
    if (!sure || !context.mounted) return;
    if (await attempt(
      context,
      () => onRemove?.call(card) ?? host.remove(card.roomId, card.id),
    )) {
      onGone?.call();
    }
  }

  Future<void> _exclude(BuildContext context) async {
    final sure = await confirm(
      context,
      title: '$_name ausschließen?',
      text: 'Die Person kann hier nicht mehr mitlesen und nicht zurückkommen.',
      action: 'Ausschließen',
    );
    if (!sure || !context.mounted) return;
    await attempt(
      context,
      () => host.excludeFromBoard(card.roomId, card.sender.id),
      done: 'Ausgeschlossen',
    );
  }

  @override
  Widget build(BuildContext context) => PopupMenuButton<VoidCallback>(
    key: Key('card-menu-${card.id}'),
    tooltip: 'Mehr',
    icon: const Icon(Icons.more_vert),
    onSelected: (action) => action(),
    itemBuilder: (_) => [
      if (card.isOwn)
        for (final (icon, label, action) in own)
          PopupMenuItem(value: action, child: MenuLine(icon, label)),
      if (card.isOwn || moderates)
        PopupMenuItem(
          value: () => _remove(context),
          child: const MenuLine(Icons.delete_outline, 'Entfernen'),
        ),
      if (!card.isOwn) ...[
        PopupMenuItem(
          value: () => _report(context),
          child: const MenuLine(Icons.flag_outlined, 'Melden'),
        ),
        PopupMenuItem(
          value: () => _block(context),
          child: const MenuLine(Icons.block, 'Person blockieren'),
        ),
        if (moderates)
          PopupMenuItem(
            value: () => _exclude(context),
            child: const MenuLine(Icons.person_off_outlined, 'Ausschließen'),
          ),
      ],
    ],
  );
}
