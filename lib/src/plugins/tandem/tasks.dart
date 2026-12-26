import 'language.dart';
import 'profile.dart';

/// Eine Aufgabe für das Gespräch, vom ersten Satz bis zum Rollenspiel.
class Task {
  const Task(this.id, this.goal, this.from, this.lines);

  /// Steht auf den Karten und ändert sich nie.
  final String id;
  final Goal goal;

  /// Ab diesem Niveau zu schaffen.
  final Level from;

  /// Je Sprache eine Fassung.
  final Map<String, String> lines;

  /// Die Fassungen in [languages], fehlt eine, dafür Deutsch.
  List<String> inLanguages(Iterable<String> languages) => {
    for (final code in [...languages, 'de']) ?lines[code],
  }.take(2).toList();
}

/// Passende Aufgaben: nichts, was für [level] zu schwer ist. Zuerst die zu den
/// eigenen Zielen, dann die übrigen.
List<Task> tasksFor({Level? level, Set<Goal> goals = const {}}) {
  final fit = [
    for (final task in tasks)
      if (level == null || task.from.index <= level.index) task,
  ];
  return [
    ...fit.where((task) => goals.contains(task.goal)),
    ...fit.where((task) => !goals.contains(task.goal)),
  ];
}

Task? taskOf(String id) => tasks.where((task) => task.id == id).firstOrNull;

/// Die Übersetzungen hat noch niemand geprüft, der die Sprache spricht.
const tasks = <Task>[
  Task('today', Goal.talk, Level.a1, {
    'de': 'Was hast du heute schon gemacht?',
    'en': 'What have you done today so far?',
    'fr': 'Qu’est-ce que tu as fait aujourd’hui ?',
    'es': '¿Qué has hecho hoy?',
    'it': 'Che cosa hai fatto oggi?',
    'pt': 'O que já fizeste hoje?',
    'pl': 'Co dzisiaj już robiłeś lub robiłaś?',
    'tr': 'Bugün neler yaptın?',
    'uk': 'Що ти сьогодні вже встиг або встигла зробити?',
    'ru': 'Что ты сегодня уже успел или успела сделать?',
    'ar': 'ماذا فعلت اليوم حتى الآن؟',
    'fa': 'امروز تا حالا چه کار کرده‌ای؟',
    'ro': 'Ce ai făcut astăzi până acum?',
  }),
  Task('cafe', Goal.daily, Level.a1, {
    'de': 'Bestellt zusammen in einem Café. Einer bedient, dann tauscht ihr.',
    'en': 'Order together in a café. One of you serves, then you swap.',
    'fr': 'Commandez dans un café. L’un sert, puis vous échangez.',
    'es': 'Pedid algo en una cafetería. Uno atiende y luego cambiáis.',
    'it': 'Ordinate in un bar. Uno serve, poi vi scambiate.',
    'pt': 'Façam um pedido num café. Um atende e depois trocam.',
    'pl': 'Zamówcie coś w kawiarni. Jedna osoba obsługuje, potem zmiana.',
    'tr': 'Bir kafede sipariş verin. Biriniz servis yapsın, sonra değişin.',
    'uk': 'Зробіть замовлення в кав’ярні. Один обслуговує, потім міняєтеся.',
  }),
  Task('room', Goal.daily, Level.a1, {
    'de': 'Zeig oder beschreib fünf Dinge in deinem Zimmer.',
    'en': 'Show or describe five things in your room.',
    'fr': 'Montre ou décris cinq objets dans ta chambre.',
    'es': 'Enseña o describe cinco cosas de tu habitación.',
    'it': 'Mostra o descrivi cinque cose nella tua stanza.',
    'pt': 'Mostra ou descreve cinco coisas no teu quarto.',
    'pl': 'Pokaż lub opisz pięć rzeczy w swoim pokoju.',
    'tr': 'Odandaki beş şeyi göster ya da anlat.',
    'uk': 'Покажи або опиши п’ять речей у своїй кімнаті.',
    'ru': 'Покажи или опиши пять вещей в своей комнате.',
    'ar': 'أرِني أو صِف خمسة أشياء في غرفتك.',
    'fa': 'پنج چیز از اتاقت را نشان بده یا توصیف کن.',
    'ro': 'Arată sau descrie cinci lucruri din camera ta.',
  }),
  Task('dish', Goal.culture, Level.a2, {
    'de': 'Welches Gericht kochst du am liebsten, und wie geht es?',
    'en': 'What is your favourite dish to cook, and how do you make it?',
    'fr': 'Quel plat préfères-tu cuisiner, et comment le prépares-tu ?',
    'es': '¿Qué plato te gusta más cocinar y cómo se hace?',
    'it': 'Qual è il piatto che cucini più volentieri e come si prepara?',
    'pt': 'Que prato gostas mais de cozinhar e como se faz?',
    'pl': 'Jakie danie najbardziej lubisz gotować i jak się je robi?',
    'tr': 'En çok hangi yemeği yapmayı seversin ve nasıl yapılır?',
    'uk': 'Яку страву ти найбільше любиш готувати і як її роблять?',
    'ru': 'Какое блюдо ты больше всего любишь готовить и как его делают?',
    'ar': 'ما الطبق الذي تحب أن تطبخه، وكيف يُحضَّر؟',
    'fa': 'بیشتر از همه دوست داری چه غذایی بپزی و چطور درست می‌شود؟',
    'ro': 'Ce fel de mâncare îți place cel mai mult să gătești și cum se face?',
  }),
  Task('way', Goal.travel, Level.a2, {
    'de': 'Beschreib den Weg von einem Bahnhof zu einem Ort, den du magst.',
    'en': 'Describe the way from a station to a place you like.',
    'fr': 'Décris le chemin d’une gare à un endroit que tu aimes.',
    'es': 'Describe el camino de una estación a un lugar que te guste.',
    'it': 'Descrivi la strada da una stazione a un posto che ti piace.',
    'pt': 'Descreve o caminho de uma estação até um lugar de que gostas.',
    'pl': 'Opisz drogę z dworca do miejsca, które lubisz.',
    'tr': 'Bir istasyondan sevdiğin bir yere giden yolu tarif et.',
    'uk': 'Опиши шлях від вокзалу до місця, яке тобі подобається.',
  }),
  Task('place', Goal.talk, Level.a2, {
    'de': 'Erzähl von einem Ort, an den du gern zurückkehrst.',
    'en': 'Tell me about a place you like to go back to.',
    'fr': 'Parle-moi d’un endroit où tu aimes retourner.',
    'es': 'Háblame de un lugar al que te gusta volver.',
    'it': 'Parlami di un posto in cui torni volentieri.',
    'pt': 'Fala-me de um lugar a que gostas de voltar.',
    'pl': 'Opowiedz o miejscu, do którego chętnie wracasz.',
    'tr': 'Tekrar gitmeyi sevdiğin bir yeri anlat.',
    'uk': 'Розкажи про місце, куди ти любиш повертатися.',
    'ru': 'Расскажи о месте, куда ты любишь возвращаться.',
    'ar': 'احكِ عن مكان تحب العودة إليه.',
    'fa': 'از جایی بگو که دوست داری دوباره به آن برگردی.',
    'ro': 'Povestește despre un loc în care îți place să te întorci.',
  }),
  Task('birthday', Goal.culture, Level.a2, {
    'de': 'Wie wird bei dir ein Geburtstag gefeiert?',
    'en': 'How do you celebrate birthdays where you live?',
    'fr': 'Comment fête-t-on un anniversaire chez toi ?',
    'es': '¿Cómo se celebra un cumpleaños donde vives?',
    'it': 'Come si festeggia un compleanno da te?',
    'pt': 'Como se festeja um aniversário onde vives?',
    'pl': 'Jak obchodzi się u ciebie urodziny?',
    'tr': 'Sizde doğum günü nasıl kutlanır?',
    'uk': 'Як у вас святкують день народження?',
    'ru': 'Как у вас празднуют день рождения?',
    'ar': 'كيف يُحتفل بعيد الميلاد عندكم؟',
    'fa': 'پیش شما تولد را چطور جشن می‌گیرند؟',
    'ro': 'Cum se sărbătorește ziua de naștere la voi?',
  }),
  Task('doctor', Goal.daily, Level.a2, {
    'de': 'Vereinbart einen Termin beim Arzt. Einer ruft an, einer nimmt ab.',
    'en': 'Make a doctor’s appointment. One calls, the other answers.',
    'fr': 'Prenez rendez-vous chez le médecin. L’un appelle, l’autre répond.',
    'es': 'Pedid cita con el médico. Uno llama y el otro contesta.',
    'it': 'Prendete un appuntamento dal medico. Uno chiama, l’altro risponde.',
    'pt': 'Marquem uma consulta médica. Um liga e o outro atende.',
    'pl': 'Umówcie wizytę u lekarza. Jedna osoba dzwoni, druga odbiera.',
    'tr': 'Doktordan randevu alın. Biriniz arasın, diğeri cevap versin.',
    'uk': 'Запишіться до лікаря. Один телефонує, інший відповідає.',
    'ru': 'Запишитесь к врачу. Один звонит, другой отвечает.',
    'ar': 'احجزا موعدًا عند الطبيب. أحدكما يتصل والآخر يجيب.',
    'fa': 'از پزشک وقت بگیرید. یکی زنگ می‌زند و دیگری جواب می‌دهد.',
    'ro': 'Faceți o programare la medic. Unul sună, celălalt răspunde.',
  }),
  Task('story', Goal.grammar, Level.a2, {
    'de': 'Erzähl eine kleine Geschichte. Nach jedem Satz ist der andere dran.',
    'en': 'Tell a short story together, taking turns after each sentence.',
    'fr': 'Racontez une petite histoire, une phrase chacun à tour de rôle.',
    'es': 'Contad una historia corta, una frase cada uno por turnos.',
    'it': 'Raccontate una breve storia, una frase a testa a turno.',
    'pt': 'Contem uma pequena história, uma frase cada um à vez.',
    'pl': 'Opowiedzcie krótką historię, na zmianę po jednym zdaniu.',
    'tr': 'Kısa bir hikâye anlatın, sırayla birer cümle söyleyin.',
    'uk': 'Розкажіть коротку історію по черзі, по одному реченню.',
  }),
  Task('train', Goal.travel, Level.b1, {
    'de': 'Dein Zug fällt aus. Klär am Schalter, wie du trotzdem ankommst.',
    'en': 'Your train is cancelled. Ask at the desk how to get there anyway.',
    'fr': 'Ton train est supprimé. Demande au guichet comment arriver.',
    'es': 'Tu tren se ha cancelado. Pregunta en taquilla cómo llegar.',
    'it': 'Il tuo treno è cancellato. Chiedi allo sportello come arrivare.',
    'pt': 'O teu comboio foi cancelado. Pergunta no balcão como chegar.',
    'pl': 'Twój pociąg odwołano. Zapytaj w kasie, jak mimo to dojechać.',
    'tr': 'Trenin iptal oldu. Gişede yine de nasıl gidebileceğini sor.',
    'uk': 'Твій потяг скасували. Запитай у касі, як усе-таки доїхати.',
  }),
  Task('job', Goal.work, Level.b1, {
    'de': 'Was machst du beruflich, und was war daran überraschend?',
    'en': 'What do you do for work, and what surprised you about it?',
    'fr': 'Quel est ton travail, et qu’est-ce qui t’a surpris ?',
    'es': '¿En qué trabajas y qué te sorprendió de tu trabajo?',
    'it': 'Che lavoro fai e che cosa ti ha sorpreso?',
    'pt': 'Em que trabalhas e o que te surpreendeu nesse trabalho?',
    'pl': 'Czym zajmujesz się zawodowo i co cię w tym zaskoczyło?',
    'tr': 'Ne iş yapıyorsun ve bu işte seni ne şaşırttı?',
    'uk': 'Ким ти працюєш і що тебе в цій роботі здивувало?',
  }),
  Task('book', Goal.culture, Level.b1, {
    'de': 'Welches Buch oder welchen Film würdest du empfehlen, und warum?',
    'en': 'Which book or film would you recommend, and why?',
    'fr': 'Quel livre ou quel film conseillerais-tu, et pourquoi ?',
    'es': '¿Qué libro o película recomendarías y por qué?',
    'it': 'Quale libro o film consiglieresti e perché?',
    'pt': 'Que livro ou filme recomendarias e porquê?',
    'pl': 'Jaką książkę lub jaki film polecasz i dlaczego?',
    'tr': 'Hangi kitabı ya da filmi önerirsin, neden?',
    'uk': 'Яку книжку або який фільм ти порадиш і чому?',
  }),
  Task('freeday', Goal.grammar, Level.b1, {
    'de': 'Was würdest du mit einem freien Tag ohne Pläne anfangen?',
    'en': 'What would you do with a free day and no plans?',
    'fr': 'Que ferais-tu d’une journée libre sans projet ?',
    'es': '¿Qué harías con un día libre y sin planes?',
    'it': 'Che cosa faresti con un giorno libero e senza programmi?',
    'pt': 'O que farias com um dia livre e sem planos?',
    'pl': 'Co byś zrobił lub zrobiła z wolnym dniem bez planów?',
    'tr': 'Plansız, boş bir günün olsa ne yapardın?',
    'uk': 'Що б ти робив або робила у вільний день без планів?',
  }),
  Task('interview', Goal.work, Level.b1, {
    'de': 'Spielt ein Bewerbungsgespräch, danach tauscht ihr die Rollen.',
    'en': 'Act out a job interview, then swap roles.',
    'fr': 'Jouez un entretien d’embauche, puis échangez les rôles.',
    'es': 'Representad una entrevista de trabajo y cambiad los papeles.',
    'it': 'Simulate un colloquio di lavoro, poi scambiatevi i ruoli.',
    'pt': 'Simulem uma entrevista de emprego e depois troquem os papéis.',
    'pl': 'Odegrajcie rozmowę o pracę, a potem zamieńcie się rolami.',
    'tr': 'Bir iş görüşmesi canlandırın, sonra rolleri değiştirin.',
    'uk': 'Розіграйте співбесіду, а потім поміняйтеся ролями.',
    'ru': 'Разыграйте собеседование, а потом поменяйтесь ролями.',
    'ar': 'مثِّلا مقابلة عمل، ثم تبادلا الأدوار.',
    'fa': 'یک مصاحبهٔ کاری بازی کنید و بعد نقش‌ها را عوض کنید.',
    'ro': 'Jucați un interviu de angajare, apoi schimbați rolurile.',
  }),
  Task('city', Goal.exam, Level.b1, {
    'de':
        'Sprich zwei Minuten über deine Stadt. Der andere stellt drei Fragen.',
    'en': 'Talk about your town for two minutes. Then answer three questions.',
    'fr': 'Parle de ta ville pendant deux minutes, puis réponds à trois questions.',
    'es': 'Habla dos minutos de tu ciudad y responde a tres preguntas.',
    'it': 'Parla della tua città per due minuti, poi rispondi a tre domande.',
    'pt':
        'Fala da tua cidade durante dois minutos e responde a três perguntas.',
    'pl': 'Mów o swoim mieście dwie minuty, a potem odpowiedz na trzy pytania.',
    'tr': 'İki dakika şehrini anlat, sonra üç soruyu cevapla.',
    'uk': 'Говори про своє місто дві хвилини, а тоді дай відповідь на три запитання.',
  }),
  Task('untranslatable', Goal.talk, Level.b2, {
    'de': 'Welches Wort deiner Sprache lässt sich kaum übersetzen?',
    'en': 'Which word in your language is hard to translate?',
    'fr': 'Quel mot de ta langue est difficile à traduire ?',
    'es': '¿Qué palabra de tu idioma es difícil de traducir?',
    'it': 'Quale parola della tua lingua è difficile da tradurre?',
    'pt': 'Que palavra da tua língua é difícil de traduzir?',
    'pl': 'Które słowo z twojego języka trudno przetłumaczyć?',
    'tr': 'Dilindeki hangi kelimeyi çevirmek zordur?',
    'uk': 'Яке слово твоєї мови важко перекласти?',
    'ru': 'Какое слово твоего языка трудно перевести?',
    'ar': 'أي كلمة في لغتك يصعب ترجمتها؟',
    'fa': 'کدام واژهٔ زبانت به‌سختی ترجمه می‌شود؟',
    'ro': 'Ce cuvânt din limba ta este greu de tradus?',
  }),
  Task('polite', Goal.culture, Level.b2, {
    'de': 'Was ist in deiner Sprache höflich und klingt in anderen seltsam?',
    'en': 'What is polite in your language but sounds odd in others?',
    'fr': 'Qu’est-ce qui est poli dans ta langue mais étrange dans d’autres ?',
    'es': '¿Qué es cortés en tu idioma pero suena raro en otros?',
    'it': 'Che cosa è gentile nella tua lingua ma suona strano in altre?',
    'pt': 'O que é educado na tua língua mas soa estranho noutras?',
    'pl': 'Co w twoim języku jest uprzejme, a w innych brzmi dziwnie?',
    'tr': 'Dilinde kibar olan ama başka dillerde garip duran ne var?',
    'uk': 'Що у твоїй мові ввічливо, а в інших звучить дивно?',
  }),
  Task('homework', Goal.exam, Level.b2, {
    'de': 'Nenn zwei Gründe für und zwei gegen das Arbeiten von zu Hause.',
    'en': 'Give two reasons for and two against working from home.',
    'fr': 'Donne deux arguments pour et deux contre le télétravail.',
    'es': 'Da dos razones a favor y dos en contra del teletrabajo.',
    'it': 'Indica due motivi a favore e due contro il lavoro da casa.',
    'pt': 'Dá duas razões a favor e duas contra o teletrabalho.',
    'pl': 'Podaj dwa argumenty za pracą z domu i dwa przeciw.',
    'tr': 'Evden çalışmak için iki, karşısında iki neden söyle.',
    'uk': 'Назви дві причини за роботу з дому і дві проти.',
  }),
];
