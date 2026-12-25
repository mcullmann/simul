/// Lebensabschnitte. Sie ordnen das Lebensbuch und den Fragenvorrat. Die Namen
/// der Werte stehen in den Karten und ändern sich nie.
enum Chapter {
  childhood('Kindheit', [
    'Womit hast du als Kind gespielt?',
    'Wie habt ihr gewohnt, als du klein warst?',
    'Was hat ein Brötchen gekostet, als du Kind warst?',
    'Welcher Laden aus deiner Kindheit fehlt dir?',
    'Welcher Geruch bringt dich sofort in deine Kindheit?',
    'Wovor hattest du als Kind Angst?',
    'Was durftest du nicht, und hast es trotzdem getan?',
    'Wer hat auf dich aufgepasst?',
    'Wie bist du zu deinem Namen gekommen?',
  ]),
  family('Familie und Herkunft', [
    'Was hast du von deinen Großeltern gelernt?',
    'Was gab es bei euch sonntags zu essen?',
    'Wie wurde bei euch gefeiert?',
    'Was haben deine Eltern gearbeitet?',
    'Welche Geschichte erzählt man in deiner Familie immer wieder?',
    'Was machst du heute noch genauso wie deine Eltern?',
    'Woher kommt deine Familie?',
    'Welcher Gegenstand in deiner Wohnung hat eine Geschichte?',
  ]),
  youth('Jugend und Schule', [
    'Wie war deine Schule?',
    'Welches Lied hast du mit zwanzig gehört?',
    'Wie habt ihr euch verabredet, als es keine Handys gab?',
    'Wofür hast du dein erstes eigenes Geld ausgegeben?',
    'Wer war dein bester Freund oder deine beste Freundin?',
    'Welche Lehrerin oder welcher Lehrer ist dir geblieben?',
    'Wie sah ein Samstagabend aus, als du jung warst?',
    'Was wolltest du werden, und was wurde daraus?',
  ]),
  work('Arbeit und Können', [
    'Was war dein erster Arbeitstag?',
    'Welches Handwerk stirbt aus und sollte bleiben?',
    'Welche Maschine konntest du reparieren?',
    'Worauf bist du in deiner Arbeit stolz?',
    'Wer hat dir am meisten beigebracht?',
    'Was hat sich in deinem Beruf am stärksten verändert?',
    'Was kannst du, das heute kaum noch jemand kann?',
  ]),
  love('Liebe und Freundschaft', [
    'Welcher Mensch hat dich geprägt?',
    'Wie habt ihr euch kennengelernt?',
    'Welche Freundschaft hat am längsten gehalten?',
    'Wem würdest du gern noch einmal schreiben?',
    'Wann hat dir jemand sehr geholfen?',
    'Was hast du über das Zusammenleben gelernt?',
  ]),
  home('Zuhause und Unterwegs', [
    'Wie sah deine erste eigene Wohnung aus?',
    'Welche Reise ist dir geblieben?',
    'An welchem Ort warst du am glücklichsten?',
    'Wie hat sich dein Ort verändert?',
    'Was war dein erstes Auto, Moped oder Fahrrad?',
    'Hast du einmal ganz neu angefangen, wo dich niemand kannte?',
  ]),
  times('Zeitgeschehen', [
    'Wie hast du früher den Winter verbracht?',
    'Wie hast du von einem großen Ereignis erfahren?',
    'Was war früher schwerer als heute?',
    'Was war früher leichter als heute?',
    'Wie war der Tag, an dem die Mauer fiel?',
    'Wann stand bei euch der erste Fernseher oder Computer?',
    'Woran hat es gefehlt, und wie habt ihr euch geholfen?',
  ]),
  wisdom('Rat und Rückblick', [
    'Welchen Rat hast du nicht befolgt und dann bereut?',
    'Welchen Rat hast du zum Glück nicht befolgt?',
    'Was würdest du deinem jüngeren Ich schreiben?',
    'Was hast du zuletzt zum ersten Mal gemacht?',
    'Wovor hattest du Angst, und wie ging es aus?',
    'Was soll man einmal von dir weitererzählen?',
    'Was möchtest du noch lernen?',
  ]);

  const Chapter(this.label, this.prompts);

  final String label;
  final List<String> prompts;

  /// Zu welchem Abschnitt eine Frage aus dem Vorrat gehört.
  static Chapter? of(String prompt) =>
      values.where((c) => c.prompts.contains(prompt)).firstOrNull;
}

final allPrompts = [for (final chapter in Chapter.values) ...chapter.prompts];

/// Jede Woche eine, für alle dieselbe, quer durch die Abschnitte.
String weeklyPrompt(DateTime now) {
  final days = DateTime.utc(
    now.year,
    now.month,
    now.day,
    // Der 5. Januar 1970 war ein Montag.
  ).difference(DateTime.utc(1970, 1, 5)).inDays;
  // 23 ist teilerfremd zur Anzahl, jede Frage kommt also einmal dran.
  return allPrompts[(days ~/ 7) * 23 % allPrompts.length];
}
