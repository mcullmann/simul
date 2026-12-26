import '../../plugin/kit/kit.dart';

/// Etwas, das in einer Nachricht auffällt.
class Warning {
  const Warning(this.id, this.advice);

  final String id;
  final String advice;
}

const _trouble =
    '(kaution|unfall|krankenhaus|polizei|staatsanwalt|gericht|notfall)';
const _money = '(geld|euro|€|kaution)';
const _demand =
    '(brauch|bräucht|überweis|bezahl|zahl|schick|leih|sofort|dringend)';

/// Maschen, die sich vor allem gegen Ältere richten und die das Kit nicht
/// kennt. Alle Abstände sind begrenzt, damit eine lange Nachricht die Prüfung
/// nicht aufhält.
const _tricks = [
  (
    Warning(
      'emergency',
      'Klingt nach einem Notfall mit Geld. Genau so beginnen Enkeltrick und '
          'Schockanruf. Ruf die Person unter der Nummer an, die du schon '
          'kennst.',
    ),
    '$_trouble.{0,80}$_demand.{0,60}$_money'
        '|$_trouble.{0,80}$_money.{0,60}$_demand'
        '|$_demand.{0,60}$_money.{0,80}$_trouble'
        r'|(neue|andere) (handy)?nummer'
        r'|handy.{0,20}(kaputt|verloren).{0,60}(nummer|geld|überweis)',
  ),
  (
    Warning(
      'secret',
      'Wer sagt, dass du mit niemandem darüber sprechen sollst, hat etwas zu '
          'verbergen. Sprich gerade dann mit jemandem, dem du vertraust.',
    ),
    r'(sag|erzähl|sprich|red)\w{0,3}.{0,30}(niemand|keinem|nicht weiter|nichts davon)'
        r'|(bleibt|behalt\w{0,2}).{0,20}unter uns|behalt\w{0,2}.{0,20}für dich'
        r'|darf (niemand|keiner).{0,20}(wissen|erfahren)',
  ),
  (
    Warning(
      'money',
      'Gib Leuten, die du nur von hier kennst, kein Geld, auch nicht geliehen. '
          'Ist es jemand aus deiner Familie, ruf unter der alten Nummer an.',
    ),
    r'(brauche?|bräuchte).{0,30}(dringend|sofort|schnell|heute).{0,30}(geld|euro|€)'
        r'|(brauche?|bräuchte).{0,20}(geld|\d+ ?(euro|€))'
        r'|(geld|\d+ ?(euro|€)).{0,30}(leihen|leih mir|borgen|vorstrecken|auslegen)'
        r'|(leih|borg|überweis|schick)\w{0,3} (mir|uns|ihm|ihr|es).{0,30}(geld|\d+ ?(euro|€))'
        r'|(leihen|borgen|vorstrecken|auslegen).{0,30}(geld|\d+ ?(euro|€))',
  ),
  (
    Warning(
      'pickup',
      'Polizei, Bank und Gericht holen nie Geld, Schmuck oder Karten ab. '
          'Gib niemandem etwas mit und ruf die 110.',
    ),
    r'(geld|schmuck|gold|bargeld|karte).{0,40}(abhol|abzuhol|holt? .{0,20}ab\b|mitgeben|übergeben)'
        r'|(hole?|holt|holen|komme?n?).{0,40}(geld|schmuck|gold|bargeld).{0,40}\bab\b'
        r'|(kollege|mitarbeiter|beamter|bote|kurier).{0,40}(kommt|vorbei|holt)',
  ),
  (
    Warning(
      'code',
      'Gib Bestätigungscodes, PIN und TAN nie weiter, auch nicht „zur Prüfung“ '
          'oder „aus Versehen an dich geschickt“.',
    ),
    r'(schick|send|nenn|gib|sag|lies).{0,40}(code|\bpin\b|\btan\b|ziffern|passwort)'
        r'|\d.?stellig\w{0,3}.{0,20}(code|zahl|nummer)|passwort.{0,30}(schick|send|nenn|gib|sag)',
  ),
  (
    Warning(
      'account',
      'Deine Bank sperrt nichts per Nachricht und fragt so nie nach Daten. Ruf '
          'sie unter der Nummer auf deiner Karte an.',
    ),
    r'(konto|karte|zugang|paypal|online.?banking).{0,30}(gesperrt|eingeschränkt|sperr|läuft ab|abgelaufen)'
        r'|(bestätig|verifizier|aktualisier)\w{0,4}.{0,30}(konto|daten|karte|identität|zahlung)'
        r'|(konto|daten|identität).{0,30}(bestätigen|verifizieren|aktualisieren)',
  ),
  (
    Warning(
      'power',
      'Eine Vollmacht oder ein neuer Vertrag gehört nie in eine Nachricht. Zeig '
          'es vorher jemandem, dem du vertraust, oder einer Beratungsstelle.',
    ),
    r'vollmacht|(konto|bank).{0,30}(zugriff|mitbenutz)|testament.{0,40}(ändern|eintrag|einsetz)'
        r'|(unterschreib|unterschrift).{0,40}(schnell|heute|sofort|noch vor)',
  ),
  (
    Warning(
      'elsewhere',
      'Wer schnell in eine andere App wechseln will, will oft Hinweise und '
          'Meldungen umgehen. Ihr könnt hier bleiben, bis du die Person kennst.',
    ),
    r'whats?.?app|telegram|(bei|auf|über|per|via) (signal|threema|viber|discord)\b'
        r'|(gib|schick|nenn|sag).{0,30}(handy|telefon|mobil)\w{0,4}nummer',
  ),
  (
    Warning(
      'remote',
      'Mit einem Fernwartungsprogramm kann jemand dein Gerät ganz bedienen. '
          'Installiere so etwas nie auf Bitte von jemandem, den du nicht kennst.',
    ),
    r'quick.?support|ultra.?viewer|air.?droid|teile?.{0,20}(deinen )?bildschirm'
        r'|(installier|lad).{0,40}(app|programm).{0,40}(helf|zugriff|steuer|sehen)',
  ),
  (
    Warning(
      'cards',
      'Gutscheinkarten sind Bargeld. Keine Behörde, keine Firma und kein '
          'Enkel braucht die Nummern darauf.',
    ),
    r'(google.?play|apple|itunes|steam|amazon|paysafe|neosurf).{0,20}(karte|guthaben|code|gutschein)',
  ),
  (
    Warning(
      'prize',
      'Für einen echten Gewinn oder ein echtes Erbe zahlst du nie vorab '
          'Gebühren.',
    ),
    r'(gewonnen|gewinn|erbschaft|erbe|lotterie).{0,80}(gebühr|überweis|zahl|steuer|notar|konto)',
  ),
  (
    Warning(
      'parcel',
      'Paketdienste und Zoll kassieren nicht über einen Link in einer '
          'Nachricht. Schau selbst auf der Seite nach, die du kennst.',
    ),
    r'(paket|sendung|zoll|lieferung).{0,80}(gebühr|zahl|link|https?:|www\.|bestätig)',
  ),
];

final _patterns = [
  for (final (warning, pattern) in _tricks)
    (warning, RegExp(pattern, dotAll: true)),
];

/// Ohne den Notfall aus dem Kit: Dort reicht es, dass jemand von früher
/// erzählt, von Polizei und wenig Geld.
final _fromKit = {...Risk.values}..remove(Risk.emergency);

/// Wörter, in denen etwas nur so aussieht.
final _innocent = RegExp('pinn?-?wand');

final _byId = {
  for (final (warning, _) in _tricks) warning.id: warning,
  // Dieselbe Kennung heißt: hier steht der passendere Rat.
  for (final risk in Risk.values)
    if (!_tricks.any((t) => t.$1.id == risk.name))
      risk.name: Warning(risk.name, risk.advice),
};

/// Mehr trägt keine Matrix-Nachricht.
const maxChecked = 64000;
const _piece = 4000;
const _overlap = 300;

/// Steuerzeichen und Unsichtbares, mit dem sich Wörter zerlegen lassen.
final _invisible = RegExp(
  r'[\u0000-\u0008\u000B-\u001F\u007F-\u009F\u00AD\u061C\u180E\u200B-\u200F'
  r'\u2028-\u202E\u2060-\u206F\uFEFF]',
);

/// Was in [text] auffällt. Nichts zu finden heißt nicht, dass er harmlos ist.
List<Warning> warningsIn(String text) {
  final clean =
      (text.length > maxChecked ? text.substring(0, maxChecked) : text)
          .replaceAll(_invisible, '');
  final lower = clean.toLowerCase().replaceAll(_innocent, '');
  final found = <String>{};
  // In Stücken, die sich überlappen: So bleibt es schnell, und hinter viel
  // Füllung versteckt sich nichts.
  for (
    var i = 0;
    i == 0 || i + _overlap < lower.length;
    i += _piece - _overlap
  ) {
    final end = i + _piece < lower.length ? i + _piece : lower.length;
    final piece = lower.substring(i, end);
    for (final (warning, pattern) in _patterns) {
      if (pattern.hasMatch(piece)) found.add(warning.id);
    }
    for (final risk in risksIn(piece, _fromKit)) {
      found.add(risk.name);
    }
  }
  return _sorted(found);
}

List<Warning> _sorted(Iterable<String> ids) => [
  for (final MapEntry(:key, :value) in _byId.entries)
    if (ids.contains(key)) value,
];

/// Was in einem Gespräch auffiel und noch nicht gelesen ist.
class Alert {
  const Alert(this.at, this.ids);

  static Alert? fromJson(Map<dynamic, dynamic> json) =>
      switch (json.time('at')) {
        final at? => Alert(at, json.texts('ids').toSet()),
        null => null,
      };

  /// Die jüngste Nachricht, die geprüft ist.
  final DateTime at;
  final Set<String> ids;

  List<Warning> get open => _sorted(ids);

  Map<String, dynamic> toJson() => {
    'at': at.millisecondsSinceEpoch,
    'ids': ids.toList(),
  };
}
