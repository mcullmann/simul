import 'package:material_ui/material_ui.dart';

import '../../plugin/kit/kit.dart';
import 'question.dart';

/// Wo Antworten aus dem Kreis nicht reichen. Geprüft wird nur auf diesem Gerät,
/// anhand deutscher Wendungen. Ein Hinweis hält nie etwas auf.
enum Caution {
  emergency(
    'Das klingt nach einem Notfall. Warte nicht auf Antworten: Der Notruf 112 '
        'gilt in Deutschland, Österreich und der Schweiz. Bei Vergiftungen '
        'hilft auch der Giftnotruf deiner Region.',
    r'bewusstlos|ohnmächtig|atmet (\S+ )?(nicht|kaum|schwer)|keine luft|atemnot'
        r'|(starke|plötzliche) (brust)?schmerzen|brustschmerz|schlaganfall|herzinfarkt'
        r'|vergiftet|vergiftung|(putzmittel|reiniger|tabletten?|batterie|knopfzelle)\b.{0,30}(getrunken|verschluckt|gegessen)'
        r'|blutet (\S+ )?(stark|sehr)|es brennt\b|gasgeruch|riecht (\S+ )?nach gas',
    strong: true,
  ),
  crisis(
    'Wenn es dir gerade so geht: Du musst damit nicht allein bleiben. Die '
        'TelefonSeelsorge ist rund um die Uhr kostenlos da, in Deutschland unter '
        '0800 1110111, in Österreich unter 142, in der Schweiz hilft die 143. '
        'Bei akuter Gefahr hilft die 112.',
    r'(nicht mehr|nimmer) leben|(will|möchte) (ich )?(nur noch |einfach )?(sterben|tot sein)'
        r'|(mich|mir) (\S+ ){0,3}(umbringen|umzubringen|das leben (zu )?nehmen)'
        r'|suizid|selbstmord|selbsttötung|lebensmüde',
    strong: true,
  ),
  health(
    'Bei Beschwerden und Medikamenten ersetzt eine Antwort hier keinen Arzt '
        'und keine Apotheke. Der ärztliche Bereitschaftsdienst hat in '
        'Deutschland die 116117.',
    r'medikament|tabletten?\b|dosierung|nebenwirkung|antibiotik|ausschlag|fieber\b'
        r'|schmerzen|symptom|schwanger',
  ),
  power(
    'Arbeiten an Stromleitungen, Sicherungskasten und Gas gehören in die Hände '
        'von Fachleuten. Fass nichts an, was unter Spannung stehen könnte.',
    r'steckdose|sicherungskasten|stromleitung|stromkabel|lichtschalter|herdanschluss'
        r'|starkstrom|gasherd|gastherme|gasleitung|gasflasche',
  );

  const Caution(this.advice, this._pattern, {this.strong = false});

  final String advice;
  final String _pattern;
  final bool strong;
}

final _patterns = {
  for (final caution in Caution.values)
    caution: RegExp(caution._pattern, dotAll: true),
};

/// Das Wichtigste, was zu [text] zu sagen ist.
Caution? cautionFor(String text) {
  final lower = text.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  return Caution.values.where((c) => _patterns[c]!.hasMatch(lower)).firstOrNull;
}

/// Wer Hilfe anbietet und dann Zugriff will: So läuft der Betrug mit falschem
/// Kundendienst.
const screenAdvice =
    'Bevor du deinen Bildschirm zeigst: Schließ Bank, Post und Passwörter. Wer '
    'hilft, braucht nie einen Code, ein Passwort oder ein Programm zur '
    'Fernwartung. Du kannst jederzeit beenden.';

/// Ob auf Bildern zu [topic] leicht etwas Vertrauliches steht.
bool showsPapers(Topic? topic) => topic == Topic.money || topic == Topic.papers;

/// Der Hinweis zu einer Frage, wenn es einen braucht.
class QuestionCaution extends StatelessWidget {
  const QuestionCaution({super.key, required this.text, this.topic});

  final String text;
  final Topic? topic;

  @override
  Widget build(BuildContext context) => switch (cautionFor(text)) {
    final caution? => Notice(
      key: Key('caution-${caution.name}'),
      icon: caution.strong ? Icons.emergency_outlined : Icons.info_outline,
      strong: caution.strong,
      text: caution.advice,
    ),
    null when showsPapers(topic) => const Notice(
      text:
          'Antworten kommen von Privatleuten und ersetzen keine Rechts- oder '
          'Steuerberatung.',
    ),
    null => const SizedBox.shrink(),
  };
}

/// Steht vor dem Senden einer Meldung. An wen sie geht, entscheidet sich nach
/// den Mitgliedern in diesem Augenblick, deshalb nennt der Text beide Wege.
const reportNote =
    'Die Meldung geht verschlüsselt an die Aufsicht des Kreises. Betrifft sie '
    'die Aufsicht oder gibt es keine, geht sie an den Betreiber deines Servers. '
    'Er kann verschlüsselte Einträge nicht lesen, beschreib deshalb, was los '
    'ist. Wer die Meldung bekommt, sieht deine Matrix-ID. Die gemeldete Person '
    'erfährt von Simul nichts.';

/// Warnt bei einem fremden Text, der nach Betrug aussieht.
class ScamCaution extends StatelessWidget {
  const ScamCaution(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final risk = risksIn(text, const {
      Risk.code,
      Risk.remote,
      Risk.prepay,
      Risk.papers,
      Risk.link,
    }).firstOrNull;
    if (risk == null) return const SizedBox.shrink();
    return Notice(
      key: Key('risk-${risk.name}'),
      icon: Icons.shield_outlined,
      strong: risk != Risk.link,
      text: risk.advice,
    );
  }
}
