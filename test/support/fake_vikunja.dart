import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/src/plugin/api.dart';
import 'package:messenger/src/plugin/kit/vikunja.dart';

/// Eine Vikunja im Speicher, nachgebildet nach dem, was 2.9.1 antwortet. Mit
/// `VIKUNJA_TEST=http://127.0.0.1:3456` und `VIKUNJA_TEST_TOKEN` laufen dieselben
/// Tests gegen eine echte, lokale.
class FakeVikunja {
  final projects = <int, Map<String, Object?>>{};
  final tasks = <int, Map<String, Object?>>{};
  final trash = <int, Map<String, Object?>>{};
  final labels = <int, String>{};

  /// Alle Anfragen als `METHODE pfad`.
  final calls = <String>[];
  final bodies = <Object?>[];
  int _next = 1;

  /// Scheitert vor der Ausführung.
  VikunjaFault? down;

  /// Führt aus und verliert dann die Antwort, einmal.
  bool dropAnswer = false;

  /// Antwortet stattdessen damit, einmal.
  VikunjaAnswer? instead;

  /// Das Token gilt nicht mehr.
  bool locked = false;

  /// Wie der Server `per_page` kappt.
  int perPage = 50;

  static const never = '0001-01-01T00:00:00Z';

  int addProject(String title, {int? parent, int? permission}) {
    final id = _next++;
    projects[id] = {
      'id': id,
      'title': title,
      'parent_project_id': parent ?? 0,
      'position': id,
      'is_archived': false,
      'max_permission': permission,
    };
    return id;
  }

  int addTask(
    int project,
    String title, [
    Map<String, Object?> more = const {},
  ]) {
    final id = _next++;
    tasks[id] = {
      'id': id,
      'project_id': project,
      'title': title,
      'description': '',
      'done': false,
      'done_at': never,
      'due_date': never,
      'reminders': null,
      'repeat_after': 0,
      'repeat_mode': 0,
      'priority': 0,
      'labels': null,
      'assignees': null,
      'related_tasks': <String, Object?>{},
      'updated': '2026-12-25T23:15:10Z',
      ...more,
    };
    return id;
  }

  /// Als freigegebener Dienst, so wie Simul ihn einem Bereich reicht.
  Future<ServiceAnswer> serve(ServiceRequest request) async {
    final body = request.body;
    if (request.method == 'PATCH') {
      expect(request.headers['content-type'], contains('merge-patch'));
    }
    try {
      final answer = await send(
        request.method,
        request.path,
        query: request.query.cast<String, String>(),
        body: body == null ? null : jsonDecode(utf8.decode(body)),
      );
      if (answer.status == 401) {
        throw const ServiceException(ServiceTrouble.unauthorized, '401');
      }
      return ServiceAnswer(answer.status, utf8.encode(jsonEncode(answer.json)));
    } on VikunjaFault catch (fault) {
      throw ServiceException(
        ServiceTrouble.offline,
        fault.message,
        sent: fault.sent,
      );
    }
  }

  Future<VikunjaAnswer> send(
    String method,
    String path, {
    Map<String, String> query = const {},
    Object? body,
  }) async {
    calls.add('$method $path');
    bodies.add(body);
    if (down case final fault?) throw fault;
    if (locked) return const VikunjaAnswer(401);
    if (instead case final answer?) {
      instead = null;
      return answer;
    }
    final sent = body == null
        ? const <String, Object?>{}
        : jsonDecode(jsonEncode(body)) as Map<String, dynamic>;
    final answer = _answer(method, path.split('/'), query, sent);
    if (dropAnswer && method != 'GET') {
      dropAnswer = false;
      throw const VikunjaFault(
        VikunjaTrouble.offline,
        'Zeit abgelaufen',
        sent: true,
      );
    }
    return VikunjaAnswer(
      answer.$1,
      json: answer.$2 == null ? null : jsonDecode(jsonEncode(answer.$2)),
    );
  }

  (int, Object?) _page(Iterable<Object?> all, Map<String, String> query) {
    final asked = int.parse(query['per_page'] ?? '50');
    final size = asked > perPage ? perPage : asked;
    final page = int.parse(query['page'] ?? '1');
    final items = all.skip((page - 1) * size).take(size).toList();
    return (
      200,
      {
        'items': items.isEmpty ? null : items,
        'total': all.length,
        'page': page,
        'per_page': size,
        'total_pages': (all.length / size).ceil(),
      },
    );
  }

  Iterable<Object?> _find(Map<String, String> query, [int? project]) {
    final after = RegExp(r'id > (\d+)').firstMatch(query['filter'] ?? '');
    final since = RegExp('done_at > "(.+?)"').firstMatch(query['filter'] ?? '');
    return tasks.values.where((t) {
      if (project != null && t['project_id'] != project) return false;
      if (after != null && (t['id']! as int) <= int.parse(after[1]!)) {
        return false;
      }
      if (query['q'] case final q? when !'${t['title']}'.contains(q)) {
        return false;
      }
      if (after != null || t['done'] == false) return true;
      return since != null &&
          DateTime.parse('${t['done_at']}').isAfter(DateTime.parse(since[1]!));
    });
  }

  (int, Object?) _answer(
    String method,
    List<String> path,
    Map<String, String> query,
    Map<String, dynamic> body,
  ) {
    const missing = (404, {'title': 'Not Found'});
    final id = path.length > 1 ? int.tryParse(path[1]) : null;
    switch ((method, path.first, path.length > 2 ? path[2] : '')) {
      case ('GET', 'projects', '') when id == null:
        return _page(projects.values, query);
      case ('GET', 'projects', 'tasks'):
        return _page(_find(query, id), query);
      case ('POST', 'projects', 'tasks'):
        if (projects[id]?['max_permission'] == 0) return (403, null);
        return (201, tasks[addTask(id!, '', body)]);
      case ('GET', 'labels', _):
        return _page([
          for (final MapEntry(:key, :value) in labels.entries)
            {'id': key, 'title': value},
        ], query);
      case ('POST', 'labels', _):
        final label = _next++;
        labels[label] = '${body['title']}';
        return (201, {'id': label, 'title': body['title']});
      case ('GET', 'tasks', '') when id == null:
        return _page(_find(query), query);
      case ('POST', 'tasks', 'restore'):
        final old = trash.remove(id);
        if (old == null) return missing;
        return (200, tasks[id!] = old);
    }
    final task = tasks[id];
    if (path.first != 'tasks' || task == null) return missing;
    switch ((method, path.length > 2 ? path[2] : '')) {
      case ('GET', ''):
        return (200, task);
      case ('PATCH', ''):
        if (body['title'] == '') return (422, {'title': 'Unprocessable'});
        _patch(task, body);
        // Wie das Original: ohne Schlagwörter und Verwandte.
        return (200, {...task, 'labels': null, 'related_tasks': null});
      case ('DELETE', ''):
        trash[id!] = tasks.remove(id)!;
        return (204, null);
      case ('POST', 'labels'):
        task['labels'] = [
          ...?task['labels'] as List<Object?>?,
          {'id': body['label_id'], 'title': labels[body['label_id']]},
        ];
        return (201, body);
      case ('DELETE', 'labels'):
        task['labels'] = [
          for (final label in task['labels']! as List<Object?>)
            if ((label! as Map)['id'] != int.parse(path[3])) label,
        ];
        return (204, null);
      case ('POST', 'relations'):
        tasks[body['other_task_id']]!['related_tasks'] = {
          'parenttask': [task],
        };
        return (201, body);
    }
    return missing;
  }

  void _patch(Map<String, Object?> task, Map<String, dynamic> body) {
    task.addAll({
      for (final MapEntry(:key, :value) in body.entries)
        key: value ?? (key.endsWith('_date') ? never : null),
    });
    if (body['done'] == false) task['done_at'] = never;
    if (body['done'] != true) return;
    final now = DateTime.now().toUtc();
    task['done_at'] = now.toIso8601String();
    final (after, mode) = (
      Duration(seconds: task['repeat_after']! as int),
      task['repeat_mode'],
    );
    if (after == Duration.zero && mode != 1) return;
    task['done'] = false;
    DateTime move(DateTime time) {
      if (mode == 2) return now.add(after);
      if (mode == 1) {
        return DateTime.utc(
          time.year,
          time.month + 1,
          time.day,
          time.hour,
          time.minute,
          time.second,
        );
      }
      var next = time.add(after);
      while (!next.isAfter(now)) {
        next = next.add(after);
      }
      return next;
    }

    if (task['due_date'] != never) {
      final old = DateTime.parse('${task['due_date']}');
      final due = move(old);
      task['due_date'] = due.toIso8601String();
      task['reminders'] = [
        for (final r in task['reminders'] as List<Object?>? ?? const [])
          {
            ...r! as Map,
            'reminder': DateTime.parse('${(r as Map)['reminder']}')
                .add(due.difference(old))
                .toIso8601String(),
          },
      ];
    }
  }
}

final realVikunja = Platform.environment['VIKUNJA_TEST'];

/// Der Weg zu einer echten Vikunja auf diesem Rechner.
VikunjaSend realSend() {
  final base = Uri.parse(realVikunja!);
  if (base.host != '127.0.0.1') throw StateError('Nur gegen eine lokale');
  final token = Platform.environment['VIKUNJA_TEST_TOKEN'];
  final client = HttpClient()..findProxy = (_) => 'DIRECT';
  return (method, path, {query = const {}, body}) async {
    final uri = base.replace(
      path: '/api/v2/$path',
      queryParameters: query.isEmpty ? null : query,
    );
    final request = await client.openUrl(method, uri);
    request.headers.set('authorization', 'Bearer $token');
    if (body != null) {
      request.headers.contentType = ContentType(
        'application',
        method == 'PATCH' ? 'merge-patch+json' : 'json',
      );
      request.add(utf8.encode(jsonEncode(body)));
    }
    final answer = await request.close();
    final text = await utf8.decodeStream(answer);
    return VikunjaAnswer(
      answer.statusCode,
      json: text.isEmpty ? null : jsonDecode(text),
    );
  };
}
