import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/services/service_client.dart';
import 'package:messenger/src/services/service_rules.dart';
import 'package:messenger/src/services/service_setup.dart';

class _RealHttp extends HttpOverrides {}

/// Der Testrahmen von Flutter sperrt sonst jede Verbindung.
Future<T> online<T>(Future<T> Function() body) =>
    HttpOverrides.runWithHttpOverrides(body, _RealHttp());

TypeMatcher<ServiceException> trouble(ServiceTrouble reason) =>
    isA<ServiceException>().having((e) => e.reason, 'reason', reason);

const _token = 'tk_geheim';

void main() {
  group('Was erlaubt ist', () {
    test('Vikunja kennt kein endgültiges Löschen und keine Konten', () {
      final spec = specOf(ServiceKind.vikunja);
      bool any(String method, String path) =>
          spec.canRead(method, path) || spec.canWrite(method, path);

      expect(spec.canRead('GET', 'tasks/12'), isTrue);
      expect(spec.canRead('PATCH', 'tasks/12'), isFalse);
      expect(spec.canWrite('PATCH', 'tasks/12'), isTrue);
      expect(spec.canWrite('DELETE', 'tasks/12'), isTrue);
      for (final (method, path) in [
        // PUT ersetzt alle Felder und löscht, was der Bereich nicht kennt.
        ('PUT', 'tasks/12'),
        ('PUT', 'tasks/12/comments/4'),
        ('PUT', 'projects/3'),
        ('DELETE', 'tasks/deleted'),
        ('DELETE', 'tasks/12/permanent'),
        ('DELETE', 'projects/3'),
        ('DELETE', 'projects/3/permanent'),
        ('GET', 'tokens'),
        ('POST', 'tokens'),
        ('GET', 'user'),
        ('POST', 'projects/3/shares'),
        ('POST', 'projects/3/users'),
        ('GET', ''),
        ('GET', 'tasks/'),
      ]) {
        expect(any(method, path), isFalse, reason: '$method $path');
      }
    });

    test('Suchen in Immich liest, obwohl es POST ist', () {
      final spec = specOf(ServiceKind.immich);
      expect(spec.canRead('POST', 'search/metadata'), isTrue);
      expect(spec.canRead('POST', 'albums'), isFalse);
      expect(spec.canWrite('DELETE', 'assets'), isFalse);
      expect(spec.canRead('GET', 'api-keys'), isFalse);
      expect(spec.canRead('GET', 'api-keys/me'), isFalse);
    });
  });

  group('Adressen', () {
    test('werden zur Schnittstelle ergänzt', () {
      String at(ServiceKind kind, String text) =>
          '${serviceAddress(kind, text)}';
      expect(
        at(ServiceKind.vikunja, ' todo.example.org '),
        'https://todo.example.org/api/v2/',
      );
      expect(
        at(ServiceKind.vikunja, 'https://example.org/todo/api/v1/'),
        'https://example.org/todo/api/v2/',
      );
      expect(
        at(ServiceKind.immich, 'http://192.168.1.5:2283/api'),
        'http://192.168.1.5:2283/api/',
      );
      expect(
        at(ServiceKind.caldav, 'https://example.org/dav.php'),
        'https://example.org/dav.php/',
      );
      expect(
        at(ServiceKind.ics, 'webcal://example.org/k.ics?key=abc'),
        'https://example.org/k.ics?key=abc',
      );
    });

    test('Zugangsdaten und andere Wege gehören nicht hinein', () {
      for (final text in [
        '',
        'file:///etc/passwd',
        'ftp://example.org',
        'https://anna:geheim@example.org',
        'https://example.org/?token=1',
      ]) {
        expect(
          () => serviceAddress(ServiceKind.vikunja, text),
          throwsFormatException,
          reason: text,
        );
      }
    });

    test('Das eigene Netz wird erkannt', () {
      bool private(String ip) => isPrivateAddress(InternetAddress(ip));
      for (final ip in [
        '127.0.0.1',
        '10.1.2.3',
        '172.16.0.1',
        '172.31.255.255',
        '192.168.178.20',
        '100.64.0.1',
        '::1',
        'fd00::1',
        'fe80::1',
        '::ffff:10.0.0.1',
      ]) {
        expect(private(ip), isTrue, reason: ip);
      }
      for (final ip in [
        '8.8.8.8',
        '172.32.0.1',
        '100.128.0.1',
        '192.169.0.1',
        '2001:db8::1',
        '::ffff:8.8.8.8',
      ]) {
        expect(private(ip), isFalse, reason: ip);
      }
    });
  });

  group('Anfragen', () {
    late HttpServer server;
    late List<HttpRequest> seen;
    late FutureOr<void> Function(HttpRequest request) reply;
    final clients = <ServiceClient>[];

    ServiceClient client([
      ServiceKind kind = ServiceKind.vikunja,
      String path = 'api/v2/',
      Duration time = const Duration(seconds: 5),
      Future<List<InternetAddress>> Function(String host)? lookup,
    ]) {
      final made = HttpOverrides.runWithHttpOverrides(
        () => ServiceClient(
          ServiceAccess(
            kind: kind,
            address: Uri.parse('http://127.0.0.1:${server.port}/$path'),
            user: 'anna',
            secret: _token,
          ),
          time: time,
          maxBytes: 1000,
          lookup: lookup ?? InternetAddress.lookup,
        ),
        _RealHttp(),
      );
      clients.add(made);
      return made;
    }

    setUp(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      seen = [];
      reply = (request) => request.response.write('{}');
      server.listen((request) async {
        seen.add(request);
        try {
          await reply(request);
          await request.response.close();
        } on Exception {
          // Simul hat vorher aufgelegt.
        }
      });
    });
    tearDown(() async {
      for (final made in clients) {
        made.close();
      }
      clients.clear();
      await server.close(force: true);
    });

    test('tragen die Anmeldung und nur harmlose Kopfzeilen zurück', () async {
      reply = (request) => request.response
        ..headers.set('etag', '"7"')
        ..headers.set('set-cookie', 'sitzung=1')
        ..headers.set('x-pagination-total-pages', '3')
        ..write('{"items":[]}');
      final answer = await client().send(
        const ServiceRequest('tasks', query: {'s': 'a&b #c', 'page': '2'}),
      );
      expect(answer.json, {'items': <Object?>[]});
      expect(answer.headers['etag'], '"7"');
      expect(answer.headers['x-pagination-total-pages'], '3');
      expect(answer.headers, isNot(contains('set-cookie')));
      final request = seen.single;
      expect(request.headers.value('authorization'), 'Bearer $_token');
      expect(request.headers.value('user-agent'), 'Simul');
      expect(request.uri.path, '/api/v2/tasks');
      expect(request.uri.queryParameters, {'s': 'a&b #c', 'page': '2'});
    });

    test('Jeder Dienst bekommt seine Art der Anmeldung', () async {
      await client(
        ServiceKind.immich,
        'api/',
      ).send(const ServiceRequest('albums'));
      expect(seen.last.headers.value('x-api-key'), _token);
      expect(seen.last.headers.value('authorization'), isNull);
      await client(ServiceKind.webdav, 'dav/').send(
        const ServiceRequest('', method: 'PROPFIND', headers: {'Depth': '1'}),
      );
      expect(
        seen.last.headers.value('authorization'),
        'Basic ${base64Encode(utf8.encode('anna:$_token'))}',
      );
      await client(
        ServiceKind.osrm,
        '',
      ).send(const ServiceRequest('route/v1/driving/1,2;3,4'));
      expect(seen.last.headers.value('authorization'), isNull);
    });

    test('Lichess legt nur offene Partien an, ohne Anmeldung', () async {
      final lichess = client(ServiceKind.lichess, '');
      const open = ServiceRequest('api/challenge/open', method: 'POST');
      expect((await lichess.send(open, canWrite: true)).ok, isTrue);
      expect(seen.single.uri.path, '/api/challenge/open');
      expect(seen.single.headers.value('authorization'), isNull);
      for (final other in const [
        ServiceRequest('api/account'),
        ServiceRequest('api/challenge/anna', method: 'POST'),
        ServiceRequest('inbox/anna', method: 'POST'),
      ]) {
        expect(
          specOf(ServiceKind.lichess).canRead(other.method, other.path),
          isFalse,
        );
        await expectLater(
          lichess.send(other, canWrite: true),
          throwsA(isA<ServiceException>()),
        );
      }
      expect(seen, hasLength(1));
    });

    test('Kein Pfad führt aus dem Dienst hinaus', () async {
      final dav = client(ServiceKind.webdav, 'dav/anna/');
      for (final path in [
        '../bert/a.txt',
        '%2e%2e/bert/a.txt',
        '..%2fbert',
        'a/../../bert',
        './a',
        '/dav/bert/a.txt',
        '/etc/passwd',
        '//boese.example/a',
        r'\\boese.example\a',
        'https://boese.example/a',
        '@boese.example/',
        ':81/a',
        'a?token=1',
        'a#b',
        'a\r\nx: y',
        'a b',
      ]) {
        try {
          await dav.send(ServiceRequest(path));
          // Was durchgeht, bleibt auf dem Server und unter seinem Pfad.
          expect(seen.last.uri.path, startsWith('/dav/anna/'), reason: path);
        } on ServiceException catch (error) {
          expect(error.reason, ServiceTrouble.refused, reason: path);
        }
      }
      expect(seen.every((r) => r.uri.path.startsWith('/dav/anna/')), isTrue);
      await dav.send(const ServiceRequest('/dav/anna/Fotos/a%20b.txt'));
      expect(seen.last.uri.path, '/dav/anna/Fotos/a%20b.txt');
    });

    test('Eigene Anmeldung und fremde Kopfzeilen lehnt Simul ab', () async {
      for (final headers in [
        {'Authorization': 'Bearer x'},
        {'Host': 'boese.example'},
        {'Cookie': 'a=b'},
        {'Accept': 'a\r\nX-Api-Key: b'},
      ]) {
        await expectLater(
          client().send(ServiceRequest('tasks', headers: headers)),
          throwsA(trouble(ServiceTrouble.refused)),
        );
      }
      expect(seen, isEmpty);
    });

    test('Ändern braucht die eigene Erlaubnis', () async {
      final change = ServiceRequest.json('PATCH', 'tasks/1', {'done': true});
      await expectLater(
        client().send(change),
        throwsA(trouble(ServiceTrouble.revoked)),
      );
      expect(seen, isEmpty);
      late String body;
      reply = (request) async {
        body = await utf8.decodeStream(request);
      };
      await client().send(change, canWrite: true);
      expect(body, '{"done":true}');
      expect(seen.single.headers.contentType?.mimeType, 'application/json');
      await expectLater(
        client().send(
          const ServiceRequest('tasks/deleted', method: 'DELETE'),
          canWrite: true,
        ),
        throwsA(trouble(ServiceTrouble.refused)),
      );
    });

    test('Kalender ändert nur, wer den Stand kennt', () async {
      final dav = client(ServiceKind.caldav, 'dav/');
      Future<void> send(String method, String path, Map<String, String> h) =>
          dav.send(
            ServiceRequest(path, method: method, headers: h, body: const [1]),
            canWrite: true,
          );
      for (final (method, path, headers) in [
        ('PUT', 'k/a.ics', <String, String>{}),
        ('DELETE', 'k/a.ics', <String, String>{}),
        ('DELETE', 'k/a.ics', {'If-Match': '*'}),
        ('DELETE', 'k/a.ics', {'If-None-Match': '*'}),
        ('DELETE', 'k/', {'If-Match': '"1"'}),
        ('DELETE', '', {'If-Match': '"1"'}),
      ]) {
        await expectLater(
          send(method, path, headers),
          throwsA(trouble(ServiceTrouble.refused)),
          reason: '$method $path $headers',
        );
      }
      expect(seen, isEmpty);
      await send('PUT', 'k/a.ics', {'If-None-Match': '*'});
      await send('DELETE', 'k/a.ics', {'If-Match': '"1"'});
      expect(seen, hasLength(2));
      await expectLater(
        dav.send(const ServiceRequest('', method: 'PROPFIND')),
        throwsA(trouble(ServiceTrouble.refused)),
      );
    });

    test('Umleitungen auf andere Server bekommen nichts', () async {
      final other = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => other.close(force: true));
      var reached = false;
      other.listen((request) {
        reached = true;
        request.response.close();
      });
      for (final to in [
        'http://127.0.0.1:${other.port}/api/v2/tasks',
        'http://localhost:${server.port}/api/v2/tasks',
        '/anderswo',
      ]) {
        reply = (request) => request.response
          ..statusCode = 302
          ..headers.set('location', to);
        await expectLater(
          client().send(const ServiceRequest('tasks')),
          throwsA(trouble(ServiceTrouble.refused)),
          reason: to,
        );
      }
      expect(reached, isFalse);
    });

    test('Umleitungen im Dienst gehen, aber nicht endlos', () async {
      reply = (request) => request.uri.path.endsWith('tasks')
          ? (request.response
              ..statusCode = 308
              ..headers.set('location', '/api/v2/tasks/1'))
          : request.response.write('da');
      expect((await client().send(const ServiceRequest('tasks'))).text, 'da');
      reply = (request) => request.response
        ..statusCode = 302
        ..headers.set('location', '/api/v2/tasks');
      seen.clear();
      await expectLater(
        client().send(const ServiceRequest('tasks')),
        throwsA(trouble(ServiceTrouble.refused)),
      );
      expect(seen.length, lessThan(6));
    });

    test('401 ist ein Fehler, 404 und 429 sind Antworten', () async {
      reply = (request) => request.response.statusCode = 401;
      await expectLater(
        client().send(const ServiceRequest('tasks')),
        throwsA(trouble(ServiceTrouble.unauthorized)),
      );
      reply = (request) => request.response
        ..statusCode = 429
        ..headers.set('retry-after', '30');
      final answer = await client().send(const ServiceRequest('tasks'));
      expect((answer.status, answer.ok), (429, false));
      expect(answer.headers['retry-after'], '30');
    });

    test('Große Antworten enden, auch gepackte', () async {
      reply = (request) => request.response.write('x' * 1001);
      await expectLater(
        client().send(const ServiceRequest('tasks')),
        throwsA(trouble(ServiceTrouble.tooLarge)),
      );
      reply = (request) => request.response
        ..headers.set('content-encoding', 'gzip')
        ..add(gzip.encode(List.filled(100000, 65)));
      await expectLater(
        client().send(const ServiceRequest('tasks')),
        throwsA(trouble(ServiceTrouble.tooLarge)),
      );
    });

    test('Langsame und stumme Server zählen als nicht erreichbar', () async {
      reply = (_) => Future<void>.delayed(const Duration(seconds: 1));
      await expectLater(
        client(
          ServiceKind.vikunja,
          'api/v2/',
          const Duration(milliseconds: 200),
        ).send(ServiceRequest.json('POST', 'labels', {}), canWrite: true),
        throwsA(
          trouble(ServiceTrouble.offline).having((e) => e.sent, 'sent', isTrue),
        ),
      );
      expect(seen, hasLength(1));
      final gone = client();
      await server.close(force: true);
      await expectLater(
        gone.send(const ServiceRequest('tasks')),
        throwsA(
          trouble(ServiceTrouble.offline)
              .having((e) => e.sent, 'sent', isFalse),
        ),
      );
    });

    test('Unverschlüsselt geht nichts ins Internet', () async {
      // Der Name zeigt auf einmal woandershin.
      final moved = client(
        ServiceKind.vikunja,
        'api/v2/',
        const Duration(seconds: 5),
        (_) async => [InternetAddress('203.0.113.7')],
      );
      await expectLater(
        moved.send(const ServiceRequest('tasks')),
        throwsA(trouble(ServiceTrouble.refused)),
      );
      await expectLater(
        ServiceSetup(lookup: (_) async => [InternetAddress('203.0.113.7')])
            .inspect(Uri.parse('http://todo.example.org/api/v2/')),
        throwsA(trouble(ServiceTrouble.refused)),
      );
    });

    test('Nach dem Trennen antwortet der Dienst nicht mehr', () async {
      reply = (_) => Future<void>.delayed(const Duration(seconds: 2));
      final cut = client();
      final running = expectLater(
        cut.send(const ServiceRequest('tasks')),
        throwsA(trouble(ServiceTrouble.revoked)),
      );
      await Future<void>.delayed(const Duration(milliseconds: 200));
      cut.close();
      await running;
      await expectLater(
        cut.send(const ServiceRequest('tasks')),
        throwsA(trouble(ServiceTrouble.revoked)),
      );
    });

    test('Fehler nennen weder Adresse noch Token', () async {
      final secret = client(ServiceKind.ics, 'geheim.ics?key=$_token');
      await server.close(force: true);
      try {
        await secret.send(const ServiceRequest(''));
        fail('ohne Server');
      } on ServiceException catch (error) {
        expect('$error', isNot(contains('geheim')));
        expect('$error', isNot(contains('127.0.0.1')));
      }
    });

    group('Prüfen', () {
      Future<(ServiceAccess, String?)> verify(ServiceKind kind, String path) =>
          HttpOverrides.runWithHttpOverrides(
            () => const ServiceSetup().verify(
              ServiceAccess(
                kind: kind,
                address: Uri.parse('http://127.0.0.1:${server.port}/$path'),
                user: 'anna',
                secret: _token,
              ),
            ),
            _RealHttp(),
          );

      test('findet den Kalender, ohne sich dabei anzumelden', () async {
        reply = (request) {
          if (request.uri.path == '/.well-known/caldav') {
            request.response
              ..statusCode = 301
              // Hinter einem Proxy nennen Server oft das falsche Schema.
              ..headers.set('location', 'http://127.0.0.1/remote.php/dav');
          } else {
            request.response.statusCode = 207;
          }
        };
        final (access, _) = await verify(ServiceKind.caldav, '');
        expect(access.address.path, '/remote.php/dav/');
        expect(access.address.port, server.port);
        expect(seen.first.headers.value('authorization'), isNull);
        expect(seen.last.headers.value('authorization'), startsWith('Basic'));
      });

      test('warnt vor einem Immich-Schlüssel, der alles darf', () async {
        reply = (request) => request.response.write('{"permissions":["all"]}');
        expect((await verify(ServiceKind.immich, 'api/')).$2, isNotNull);
        reply = (request) =>
            request.response.write('{"permissions":["album.read"]}');
        expect((await verify(ServiceKind.immich, 'api/')).$2, isNull);
      });

      test('merkt, wenn dort etwas anderes antwortet', () async {
        reply = (request) => request.response.write('<html>');
        for (final kind in ServiceKind.values) {
          await expectLater(
            verify(kind, ''),
            throwsA(trouble(ServiceTrouble.refused)),
            reason: kind.name,
          );
        }
      });
    });
  });

  final openssl = _hasOpenssl();
  group('Eigenes Zertifikat', skip: openssl ? null : 'ohne openssl', () {
    late Directory dir;

    /// Ein Server, dessen Zertifikat niemand bestätigt.
    Future<HttpServer> secure(String name, List<String> seen) async {
      final key = '${dir.path}/$name.key';
      final cert = '${dir.path}/$name.pem';
      final made = await Process.run('openssl', [
        ...['req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '2'],
        ...['-subj', '/CN=$name', '-keyout', key, '-out', cert],
      ]);
      expect(made.exitCode, 0, reason: '${made.stderr}');
      final server = await HttpServer.bindSecure(
        InternetAddress.loopbackIPv4,
        0,
        SecurityContext()
          ..useCertificateChain(cert)
          ..usePrivateKey(key),
      );
      server.listen((request) {
        seen.add('${request.method} ${request.uri}');
        request.response.write('{"items":[]}');
        request.response.close();
      });
      addTearDown(() => server.close(force: true));
      return server;
    }

    setUp(() async => dir = await Directory.systemTemp.createTemp('simul-tls'));
    tearDown(() => dir.delete(recursive: true));

    test('gilt nur nach Bestätigung und nur genau dieses', () async {
      final seen = <String>[];
      final server = await secure('eins', seen);
      final address = Uri.parse('https://127.0.0.1:${server.port}/api/v2/');
      final access = ServiceAccess(
        kind: ServiceKind.vikunja,
        address: address,
        secret: _token,
      );
      Future<ServiceAnswer> ask(ServiceAccess access) => online(() async {
        final client = ServiceClient(access);
        addTearDown(client.close);
        return client.send(const ServiceRequest('tasks'));
      });

      await expectLater(ask(access), throwsA(trouble(ServiceTrouble.refused)));
      final findings = await online(
        () => const ServiceSetup().inspect(address),
      );
      expect(findings.isPrivate, isTrue);
      expect(findings.certificate!.subject, contains('eins'));
      expect(seen, isEmpty, reason: 'Vor der Bestätigung geht nichts hin');

      final trusted = access.copyWith(
        certificate: findings.certificate!.fingerprint,
      );
      expect((await ask(trusted)).ok, isTrue);
      expect(seen, ['GET /api/v2/tasks']);

      final otherSeen = <String>[];
      final other = await secure('zwei', otherSeen);
      await expectLater(
        ask(trusted.copyWith(address: address.replace(port: other.port))),
        throwsA(trouble(ServiceTrouble.refused)),
      );
      expect(otherSeen, isEmpty);
    });
  });
}

bool _hasOpenssl() {
  try {
    return Process.runSync('openssl', ['version']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}
