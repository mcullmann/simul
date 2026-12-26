import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';

/// Die Bedenkzeit einer Partie.
enum Clock {
  blitz('5 Minuten, plus 3 je Zug', limit: 300, increment: 3),
  rapid('10 Minuten', limit: 600, increment: 0),
  slow('30 Minuten', limit: 1800, increment: 0),
  days('3 Tage je Zug');

  const Clock(this.label, {this.limit, this.increment});

  final String label;
  final int? limit;
  final int? increment;

  /// Nur die Bedenkzeit. Weder Namen noch etwas über die Gruppe gehen mit.
  String get form => limit == null
      ? 'rated=false&days=3'
      : 'rated=false&clock.limit=$limit&clock.increment=$increment';
}

/// Legt eine offene Partie an und liefert ihre Adresse. Mit ihr können zwei
/// Personen ohne Konto spielen.
Future<String> openGame(PluginHost host, String serviceId, Clock clock) async {
  final answer = await host.request(
    serviceId,
    ServiceRequest(
      'api/challenge/open',
      method: 'POST',
      headers: const {
        'content-type': 'application/x-www-form-urlencoded',
        'accept': 'application/json',
      },
      body: clock.form.codeUnits,
    ),
  );
  if (answer.status == 429) {
    throw const PluginException(
      'Lichess nimmt gerade keine weiteren Partien an. Versuch es in einer '
      'Minute noch einmal.',
    );
  }
  final link = answer.ok ? gameLink(answer.json) : null;
  if (link == null) {
    throw const PluginException(
      'Es kam keine Partie auf lichess.org zurück. Andere Server gehen hier '
      'nicht.',
    );
  }
  return link;
}

/// Die Adresse aus der Antwort, wenn sie wirklich zu dieser Partie auf
/// lichess.org führt. Die
/// Gruppe soll nichts bekommen, was der Dienst ihr unterschiebt.
String? gameLink(Object? json) {
  if (json case {'id': final String id, 'url': final String url}) {
    final uri = Uri.tryParse(url);
    if (uri != null &&
        RegExp(r'^[A-Za-z0-9]{6,16}$').hasMatch(id) &&
        uri.isScheme('https') &&
        uri.host == 'lichess.org' &&
        uri.port == 443 &&
        uri.userInfo.isEmpty &&
        uri.path == '/$id' &&
        !uri.hasQuery &&
        !uri.hasFragment) {
      return '$uri';
    }
  }
  return null;
}

/// Eine Schachpartie für die Gruppe: Bedenkzeit wählen, der Link geht danach
/// ins Gespräch.
class ChessSheet extends StatefulWidget {
  const ChessSheet({super.key, required this.host, required this.chatId});

  final PluginHost host;
  final String chatId;

  @override
  State<ChessSheet> createState() => _ChessSheetState();
}

class _ChessSheetState extends State<ChessSheet> {
  Clock _clock = Clock.rapid;
  bool _busy = false;

  Future<void> _start(PluginService service) async {
    setState(() => _busy = true);
    final done = await attempt(context, () async {
      final link = await openGame(widget.host, service.id, _clock);
      await widget.host.sendText(
        widget.chatId,
        'Schachpartie, ${_clock.label}. Die ersten zwei, die den Link öffnen, '
        'spielen: $link',
      );
    }, done: 'Der Link steht im Gespräch');
    if (!mounted) return;
    if (done) {
      Navigator.pop(context);
    } else {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Heading('Schachpartie auf Lichess'),
      Text(
        'Ungewertet und ohne Konto, der Link gilt 24 Stunden. Lichess sieht '
        'deine IP-Adresse und die Bedenkzeit, wer den Link öffnet, ebenso. '
        'Euer Gespräch und eure Namen erfährt Lichess nicht.',
        style: TextStyle(color: context.skin.textMuted),
      ),
      const Heading('Bedenkzeit'),
      Choices(
        values: Clock.values,
        selected: (clock) => clock == _clock,
        label: (clock) => clock.label,
        keyOf: (clock) => Key('clock-${clock.name}'),
        onTap: (clock) => setState(() => _clock = clock),
      ),
      const SizedBox(height: 16),
      ServiceGate(
        host: widget.host,
        kind: ServiceKind.lichess,
        builder: (context, services) {
          final service = services.where((s) => s.canWrite).firstOrNull;
          if (service == null) {
            return const Notice(
              key: Key('chess-readonly'),
              text:
                  'Erlaube dem Bereich in seinen Einstellungen, bei Lichess '
                  'etwas anzulegen.',
            );
          }
          return FilledButton(
            key: const Key('chess-go'),
            onPressed: _busy ? null : () => _start(service),
            child: const Text('Partie anlegen und Link senden'),
          );
        },
      ),
    ],
  );
}
