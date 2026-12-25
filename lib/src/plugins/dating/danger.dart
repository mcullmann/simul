/// Woran man gefährliche Nachrichten beim Kennenlernen erkennt. Geprüft wird nur
/// auf diesem Gerät. Ein Treffer ist ein Hinweis, kein Beweis.
library;

enum Danger {
  underage(
    'Das klingt nach jemandem unter 18. Schreib nicht weiter, melde und '
        'blockiere die Person.',
    // Füllwörter dürfen dazwischenstehen, aber keine, die eine Zeit nennen.
    r'\bbin ((?!mit |um |vor |ab |seit |bis |gegen |in |an |am |nach |auf |über |unter |von |zu |nr)[^\s\d]+ ){0,3}1[0-7]\b'
        r'(?!\s*(km|kilometer|uhr|min|std|stunden|tage|wochen|monate|jahren|cm|m\b|%|€|euro|[:.,]\d))'
        r'|noch nicht (18|volljährig)|\b(bin|noch) minderjährig'
        r'|werde (bald |erst )?1[0-8]\b(?!\s*uhr)',
  ),
  blackmail(
    'Das klingt nach Erpressung. Zahl nichts und schick nichts mehr, meist '
        'hören die Forderungen sonst nicht auf. Sichere die Nachrichten, '
        'blockiere die Person und geh zur Polizei. Du bist nicht schuld.',
    r'(sonst|oder ich|wenn du nicht|falls nicht).{0,40}'
        r'(schick|send|zeig|veröffentlich|post|leite|stell).{0,40}\bdein'
        r'|(veröffentlich|leak).{0,30}\b(dich|deine?n?)\b'
        r'|(zeig|schick|send).{0,20}\bdeine?\b.{0,10}(nackt|video|bild|foto).{0,40}'
        r'\b(an|allen|deine[nrm]?) .{0,20}(freund|famil|eltern|kolleg|chef|follower)',
  ),
  money(
    'Vorsicht bei Geld, Gutscheinen und Geldanlagen. So beginnen viele '
        'Betrugsversuche. Schick nichts, auch nicht, wenn ihr euch schon '
        'lange schreibt.',
    r'gutschein|guthabenkarte|geschenkkarte|gift ?card|paysafe|überweis'
        r'|western union|moneygram|krypto|bitcoin|\busdt\b|trading|investier'
        r'|geld (schick|leih|send)|(schick|leih|send)\w* mir .{0,20}geld|zollgebühr',
  ),
  elsewhere(
    'Betrüger wechseln gern schnell zu anderen Messengern. Hier könnt ihr '
        'genauso schreiben und anrufen, ohne dass jemand deine Nummer '
        'bekommt.',
    r'telegram|whats ?app|snapchat|google chat|\bwechat\b|deine (handy)?nummer',
  );

  const Danger(this.advice, this._pattern);

  final String advice;
  final String _pattern;
}

final _patterns = {
  for (final danger in Danger.values)
    danger: RegExp(danger._pattern, dotAll: true),
};

/// Das Schwerste, das in [text] auffällt.
Danger? dangerIn(String? text) {
  if (text == null) return null;
  final lower = text.toLowerCase();
  return Danger.values.where((d) => _patterns[d]!.hasMatch(lower)).firstOrNull;
}
