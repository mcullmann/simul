/// Muster bekannter Betrugsversuche in einer Nachricht. Geprüft wird nur auf dem
/// Gerät. Ein Treffer ist ein Hinweis, kein Beweis.
enum Risk {
  link(
    'Links können auf nachgebaute Bezahlseiten führen. Gib dort nie Karten- '
    'oder Zugangsdaten ein.',
  ),
  courier(
    'Kuriere, die Geld bringen oder die Ware abholen und vorab Gebühren '
    'wollen, sind ein verbreiteter Betrug.',
  ),
  code('Gib Bestätigungscodes und TANs nie weiter, auch nicht „zur Prüfung“.'),
  prepay(
    'Bei „Freunde und Familie“, Gutscheinkarten oder Krypto bekommst du '
    'dein Geld nicht zurück.',
  ),
  elsewhere(
    'Wer schnell auf einen anderen Dienst wechseln will, will oft '
    'Nachweise und Meldungen umgehen.',
  );

  const Risk(this.advice);

  final String advice;
}

final _patterns = {
  Risk.courier: RegExp(
    r'kurier|spediteur|abhol(service|dienst)|(ups|dhl|fedex|gls)\W.{0,40}(agent|bezahl|geld|gebühr)|courier',
  ),
  Risk.code: RegExp(
    r'\btan\b|sms.?code|bestätigungs?.?code|verifizierungs?.?code|sicherheits?.?code|\bcode\b.{0,30}(schick|send|nenn|weiter)',
  ),
  Risk.prepay: RegExp(
    r'freunde (und|&) familie|friends (and|&) family|paysafe|gutscheinkarte|geschenkkarte|western union|moneygram|bitcoin|\bkrypto|\busdt\b|vorkasse|anzahlung',
  ),
  Risk.elsewhere: RegExp(
    r'whats?.?app|telegram|(schreib|melde).{0,30}(e-?mail|@)|[\w.+-]+@[\w-]+\.\w{2,}',
  ),
  Risk.link: RegExp(
    r'https?://|www\.|\b[\w-]+\.(com|de|net|info|shop|xyz|top|click|link)/',
  ),
};

List<Risk> risksIn(String text) {
  final lower = text.toLowerCase();
  return [
    for (final MapEntry(key: risk, value: pattern) in _patterns.entries)
      if (pattern.hasMatch(lower)) risk,
  ];
}

/// Angaben in einer Anzeige, die jeder lesen könnte und die man besser erst im
/// Gespräch nennt.
List<String> tooPersonal(String text) => [
  if (RegExp(r'(\+|\b0)[1-9][\d\s/()-]{7,}\d').hasMatch(text))
    'eine Telefonnummer',
  if (RegExp(r'[\w.+-]+@[\w-]+\.\w{2,}').hasMatch(text)) 'eine E-Mail-Adresse',
  if (RegExp(r'\b[A-Z]{2}\d{2}(\s?[A-Z0-9]{4}){3,}').hasMatch(text))
    'eine IBAN',
  if (RegExp(
    r'(straße|strasse|str\.|weg|platz|allee|gasse)\s+\d+',
    caseSensitive: false,
  ).hasMatch(text))
    'eine genaue Adresse',
];
