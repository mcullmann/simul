import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';

/// Klingt danach, dass eine Wohnung gerade leer steht.
final _away = RegExp(
  r'(im|in|in den|vom) (\w+)?urlaub|in (den |die )?ferien|verreis|auf reisen'
  r'|im krankenhaus|in (der )?(reha|kur)\b'
  r'|\b(bin|sind|ist|fahre|fahren|fährt)\b.{0,40}\b(weg|fort|unterwegs)\b'
  r'|\b(nicht|niemand|keiner).{0,15}\b(zu ?hause|daheim|da)\b'
  r'|(wohnung|haus).{0,20}(leer|unbewohnt)',
);

/// Verdächtigungen, die oft jemanden treffen, der nichts getan hat.
final _suspicion = RegExp(
  r'verdächtig|einbrecher|\bdiebe?\b|\bdiebin|gesindel|zigeuner|ausländ|südländ'
  r'|osteuropä|araber|arabisch|dunkelhäut|schwarzafrik|flüchtling|asylant'
  r'|lunger|treib(t|en) sich|herumtreib|rumtreib|bettler|hausierer',
);

bool soundsAway(String text) => _away.hasMatch(text.toLowerCase());

bool soundsSuspicious(String text) => _suspicion.hasMatch(text.toLowerCase());

/// Fragt nach, bevor etwas Heikles an alle geht. Geprüft wird nur auf diesem
/// Gerät. `true`: weitermachen.
Future<bool> checkForAll(
  BuildContext context,
  PluginBoard board,
  String text,
) async {
  final closed = board.access == BoardAccess.closed;
  if (!closed) {
    if (!await checkPersonal(context, text)) return false;
    if (!context.mounted) return false;
  } else if (tooPersonal(text).contains('eine IBAN')) {
    // Hausnummern und Telefonnummern sind unter Nachbarn normal, das nicht.
    final sure = await confirm(
      context,
      title: 'IBAN für alle?',
      text:
          'Im Text steht eine IBAN. ${board.members} Leute können sie lesen. '
          'Schick sie besser nur denen, die sie brauchen.',
      action: 'Trotzdem aufhängen',
    );
    if (!sure || !context.mounted) return false;
  }
  if (soundsSuspicious(text)) {
    final sure = await confirm(
      context,
      title: 'Was ist passiert?',
      text:
          'Beschreib, was jemand getan hat, nicht wie jemand aussieht oder '
          'woher er kommen könnte. Ein Verdacht trifft leicht die Falschen. Bei '
          'Gefahr oder einer Straftat hilft die 110.',
      action: 'So aufhängen',
    );
    if (!sure || !context.mounted) return false;
  }
  if (soundsAway(text) && (!closed || board.members > 5)) {
    final sure = await confirm(
      context,
      title: 'Abwesenheit öffentlich machen?',
      text:
          'Das lesen ${board.members} Leute. Wer zum Blumengießen sucht, '
          'nennt die genauen Tage besser erst im Gespräch.',
      action: 'Trotzdem aufhängen',
    );
    if (!sure || !context.mounted) return false;
  }
  return true;
}
