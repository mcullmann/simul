import 'dart:convert';

import '../api.dart';
import 'data.dart';

/// Antwort einer Vikunja auf eine Anfrage.
class VikunjaAnswer {
  const VikunjaAnswer(this.status, {this.json, this.retryAfter});

  final int status;
  final Object? json;
  final Duration? retryAfter;
}

/// Sendet eine Anfrage an `/api/v2/`[path]. Adresse und Token kennt nur Simul.
/// `PATCH` geht als `application/merge-patch+json`. Ohne Antwort endet der Aufruf
/// mit [VikunjaFault].
typedef VikunjaSend = Future<VikunjaAnswer> Function(
  String method,
  String path, {
  Map<String, String> query,
  Object? body,
});

/// Der Weg über einen Dienst, den der Nutzer freigegeben hat.
VikunjaSend vikunjaOver(PluginHost host, String serviceId) =>
    (method, path, {query = const {}, body}) async {
      try {
        final answer = await host.request(
          serviceId,
          body == null
              ? ServiceRequest(path, method: method, query: query)
              : ServiceRequest.json(
                  method,
                  path,
                  body,
                  query: query,
                  headers: {
                    if (method == 'PATCH')
                      'content-type': 'application/merge-patch+json',
                  },
                ),
        );
        final wait = int.tryParse(answer.headers['retry-after'] ?? '');
        return VikunjaAnswer(
          answer.status,
          json: answer.json,
          retryAfter: wait == null ? null : Duration(seconds: wait),
        );
      } on ServiceException catch (error) {
        if (error.reason == ServiceTrouble.unauthorized) {
          return const VikunjaAnswer(401);
        }
        throw VikunjaFault(
          switch (error.reason) {
            ServiceTrouble.offline => VikunjaTrouble.offline,
            ServiceTrouble.tooLarge => VikunjaTrouble.invalid,
            _ => VikunjaTrouble.refused,
          },
          error.message,
          sent: error.sent,
        );
      }
    };

enum VikunjaTrouble {
  offline,
  signedOut,
  forbidden,
  missing,
  busy,
  invalid,
  server,
  refused,

  /// Es sind mehr Aufgaben, als Simul lädt.
  partial;

  /// Ob es später von selbst klappen kann.
  bool get passes => this == offline || this == busy || this == server;
}

class VikunjaFault extends PluginException {
  const VikunjaFault(
    this.trouble,
    super.message, {
    this.sent = false,
    this.retryAfter,
  });

  final VikunjaTrouble trouble;

  /// Die Anfrage war schon unterwegs. Ob sie ankam, ist offen.
  final bool sent;
  final Duration? retryAfter;
}

/// Die Vikunja-Zeit für „nicht angegeben“ liegt im Jahr 1.
DateTime? _date(Object? value) {
  if (value is! String || value.length > 40) return null;
  final time = DateTime.tryParse(value);
  return time == null || time.year < 1900 || time.year > 2200
      ? null
      : time.toLocal();
}

String? _iso(DateTime? time) => time?.toUtc().toIso8601String();

/// Vikunja kennt nur Zeitpunkte. Ein Tag ohne Uhrzeit wird zu 12:00:01: Mittag
/// bleibt auch bei Zeitumstellung und auf Reisen derselbe Tag, die eine Sekunde
/// unterscheidet ihn von „um zwölf“.
DateTime vikunjaDue(DateTime day, int? minutes) => minutes == null
    ? DateTime(day.year, day.month, day.day, 12, 0, 1)
    : DateTime(day.year, day.month, day.day, minutes ~/ 60, minutes % 60);

/// Tag und Uhrzeit einer Fälligkeit. Mitternacht und 23:59 meinen auch bei
/// anderen Clients den ganzen Tag.
(DateTime, int?) readVikunjaDue(DateTime due) {
  final minutes = due.hour * 60 + due.minute;
  final whole = due.second == 1 || minutes == 0 || minutes == 24 * 60 - 1;
  return (dayOf(due), whole ? null : minutes);
}

class VikunjaProject {
  const VikunjaProject({
    required this.id,
    required this.title,
    this.parent,
    this.position = 0,
    this.archived = false,
    this.canWrite = true,
  });

  static VikunjaProject? of(Object? json) {
    if (json is! Map<dynamic, dynamic>) return null;
    final id = json.whole('id', min: 1);
    if (id == null) return null;
    return VikunjaProject(
      id: id,
      title: json.text('title', 250),
      parent: json.whole('parent_project_id', min: 1),
      position: switch (json['position']) {
        final num n when n.isFinite => n.toDouble(),
        _ => 0,
      },
      archived: json.flag('is_archived'),
      canWrite: json.whole('max_permission') != 0,
    );
  }

  final int id;
  final String title;
  final int? parent;
  final double position;
  final bool archived;

  /// `false`: nur zum Lesen geteilt.
  final bool canWrite;

  /// So, dass [of] es wieder liest, etwa aus der Ablage.
  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'parent_project_id': ?parent,
    'position': position,
    if (!canWrite) 'max_permission': 0,
  };
}

class VikunjaTask {
  const VikunjaTask({
    required this.id,
    required this.project,
    required this.title,
    this.html = '',
    this.isCut = false,
    this.done = false,
    this.doneAt,
    this.due,
    this.reminders = const [],
    this.repeatAfter = 0,
    this.repeatMode = 0,
    this.priority = 0,
    this.labels = const {},
    this.assignees = const [],
    this.parent,
    this.updated,
  });

  static const _maxTitle = 250;
  static const _maxHtml = 60000;

  static VikunjaTask? of(Object? json) {
    if (json is! Map<dynamic, dynamic>) return null;
    final id = json.whole('id', min: 1);
    final project = json.whole('project_id', min: 1);
    if (id == null || project == null) return null;
    return VikunjaTask(
      id: id,
      project: project,
      title: json.text('title', _maxTitle),
      html: json.text('description', _maxHtml),
      isCut:
          json.flag('cut') ||
          switch ((json['title'], json['description'])) {
            (final String title, _) when title.length > _maxTitle => true,
            (_, final String html) => html.length > _maxHtml,
            _ => false,
          },
      done: json.flag('done'),
      doneAt: _date(json['done_at']),
      due: _date(json['due_date']),
      reminders: json.maps('reminders'),
      repeatAfter: json.whole('repeat_after') ?? 0,
      repeatMode: json.whole('repeat_mode') ?? 0,
      priority: json.whole('priority', max: 5) ?? 0,
      labels: {
        for (final label in json.maps('labels', max: 50))
          ?label.whole('id', min: 1): label.text('title'),
      },
      assignees: [
        for (final user in json.maps('assignees', max: 50))
          user.text('name', 100).isEmpty
              ? user.text('username', 100)
              : user.text('name', 100),
      ],
      parent: json
          .child('related_tasks')
          .maps('parenttask', max: 1)
          .firstOrNull
          ?.whole('id', min: 1),
      updated: _date(json['updated']),
    );
  }

  final int id;
  final int project;
  final String title;

  /// Die Beschreibung, fremdes HTML. Nur über [htmlToText] anzeigen.
  final String html;

  /// Titel oder Beschreibung waren zu lang und sind hier nicht vollständig. Dann
  /// darf niemand sie zurückschreiben.
  final bool isCut;
  final bool done;
  final DateTime? doneAt;
  final DateTime? due;
  final List<Map<dynamic, dynamic>> reminders;

  /// Sekunden.
  final int repeatAfter;

  /// 0 nach [repeatAfter], 1 jeden Monat, 2 [repeatAfter] ab dem Erledigen.
  final int repeatMode;
  final int priority;
  final Map<int, String> labels;
  final List<String> assignees;
  final int? parent;
  final DateTime? updated;

  /// So, dass [of] es wieder liest, etwa aus der Ablage.
  Map<String, Object?> toJson() => {
    'id': id,
    'project_id': project,
    'title': title,
    if (html.isNotEmpty) 'description': html,
    if (isCut) 'cut': true,
    if (done) 'done': true,
    'done_at': ?_iso(doneAt),
    'due_date': ?_iso(due),
    if (reminders.isNotEmpty) 'reminders': reminders,
    if (repeatAfter != 0) 'repeat_after': repeatAfter,
    if (repeatMode != 0) 'repeat_mode': repeatMode,
    if (priority != 0) 'priority': priority,
    if (labels.isNotEmpty)
      'labels': [
        for (final MapEntry(:key, :value) in labels.entries)
          {'id': key, 'title': value},
      ],
    if (assignees.isNotEmpty)
      'assignees': [
        for (final name in assignees) {'name': name},
      ],
    if (parent case final parent?)
      'related_tasks': {
        'parenttask': [
          {'id': parent},
        ],
      },
    'updated': ?_iso(updated),
  };
}

/// Zugang zu einer Vikunja ab 2.4 über ihre API v2. Er ändert nur, was genannt
/// ist, und löscht nie endgültig.
class Vikunja {
  Vikunja(this._send);

  final VikunjaSend _send;

  static const _perPage = 50;

  /// Mehr Seiten holt [_all] nicht.
  static const maxPages = 60;

  /// Ob beim letzten [tasks] welche fehlten, weil es zu viele sind.
  bool isPartial = false;

  Future<Object?> _call(
    String method,
    String path, {
    Map<String, String> query = const {},
    Object? body,
  }) async {
    final answer = await _send(method, path, query: query, body: body);
    final status = answer.status;
    if (status >= 200 && status < 300) return answer.json;
    Never fail(VikunjaTrouble trouble, String text) =>
        throw VikunjaFault(trouble, text, retryAfter: answer.retryAfter);
    switch (status) {
      case 401:
        // So antwortet Vikunja auch, wenn nur das Recht für diese eine Anfrage
        // fehlt. Dann gehen andere noch.
        if (path != 'projects' && await _mayRead()) {
          fail(VikunjaTrouble.forbidden, _noRight);
        }
        fail(
          VikunjaTrouble.signedOut,
          'Vikunja nimmt den Zugang nicht mehr an. Vielleicht ist das Token '
          'abgelaufen.',
        );
      case 403:
        fail(VikunjaTrouble.forbidden, _noRight);
      case 404 || 410:
        fail(VikunjaTrouble.missing, 'Das gibt es in Vikunja nicht mehr');
      case 429:
        fail(
          VikunjaTrouble.busy,
          'Vikunja bittet um eine Pause. Simul versucht es später wieder.',
        );
      case >= 500:
        fail(
          VikunjaTrouble.server,
          'Vikunja meldet einen Fehler. Simul versucht es später wieder.',
        );
      case _:
        fail(VikunjaTrouble.invalid, 'Vikunja hat die Angaben abgelehnt');
    }
  }

  static const _noRight =
      'Dafür fehlt dir in Vikunja das Recht oder dem API-Token die Freigabe';

  Future<bool> _mayRead() async {
    final answer = await _send(
      'GET',
      'projects',
      query: const {'per_page': '1'},
    );
    return answer.status == 200;
  }

  /// Alle Seiten. Die Antwort nennt, wie viele es gibt, denn der Server kürzt
  /// `per_page` stillschweigend.
  Future<List<Object?>> _all(
    String path, [
    Map<String, String> query = const {},
    void Function(int pages)? onPages,
  ]) async {
    final found = <Object?>[];
    var pages = 1;
    for (var page = 1; page <= maxPages; page++) {
      final json = await _call(
        'GET',
        path,
        query: {...query, 'page': '$page', 'per_page': '$_perPage'},
      );
      if (json is! Map<dynamic, dynamic> || json['items'] is! List<dynamic>?) {
        throw const VikunjaFault(
          VikunjaTrouble.refused,
          'Unter dieser Adresse antwortet keine Vikunja ab Version 2.4',
        );
      }
      found.addAll(json['items'] as List<dynamic>? ?? const []);
      pages = json.whole('total_pages') ?? 1;
      if (page >= pages) break;
    }
    onPages?.call(pages);
    return found;
  }

  Future<List<VikunjaProject>> projects() async => [
    for (final json in await _all('projects'))
      if (VikunjaProject.of(json) case final project? when !project.archived)
        project,
  ];

  /// Offene Aufgaben und, was seit [doneSince] erledigt wurde. Sind es zu viele,
  /// fehlen die ältesten.
  Future<List<VikunjaTask>> tasks({int? project, DateTime? doneSince}) async {
    final path = project == null ? 'tasks' : 'projects/$project/tasks';
    final since = doneSince == null ? '' : ' || done_at > "${_iso(doneSince)}"';
    final found = await _all(path, {
      'filter': 'done = false$since',
      'sort_by': 'id',
      'order_by': 'desc',
    }, (pages) => isPartial = pages > maxPages);
    return [for (final json in found) ?VikunjaTask.of(json)];
  }

  Future<VikunjaTask> task(int id) async =>
      _task(await _call('GET', 'tasks/$id'));

  VikunjaTask _task(Object? json) =>
      VikunjaTask.of(json) ??
      (throw const VikunjaFault(
        VikunjaTrouble.refused,
        'Die Antwort von Vikunja ist nicht lesbar',
      ));

  /// Legt eine Aufgabe an. Wiederholt nie von selbst.
  Future<VikunjaTask> create(int project, Map<String, Object?> fields) async =>
      _task(await _call('POST', 'projects/$project/tasks', body: fields));

  /// Aufgaben mit genau diesem Titel, die jünger sind als [after]. Damit lässt
  /// sich nach einer verlorenen Antwort nachsehen, ob [create] ankam.
  Future<VikunjaTask?> created(int project, String title, int after) async {
    final found = await _all('projects/$project/tasks', {
      'q': title,
      'filter': 'id > $after',
    });
    return found
        .map(VikunjaTask.of)
        .nonNulls
        .where((t) => t.title == title && t.id > after)
        .firstOrNull;
  }

  /// Ändert nur die genannten Felder.
  Future<VikunjaTask> change(int id, Map<String, Object?> fields) async =>
      _task(await _call('PATCH', 'tasks/$id', body: fields));

  /// Bei Wiederkehrendem öffnet der Server die Aufgabe wieder und verschiebt sie.
  Future<VikunjaTask> setDone(int id, bool done) => change(id, {'done': done});

  /// Verschiebt in den Papierkorb von Vikunja.
  Future<void> trash(int id) => _call('DELETE', 'tasks/$id');
  Future<void> restore(int id) => _call('POST', 'tasks/$id/restore');

  Future<Map<int, String>> labels() async => {
    for (final json in await _all('labels'))
      if (json is Map<dynamic, dynamic>)
        ?json.whole('id', min: 1): json.text('title'),
  };

  Future<int> createLabel(String title) async {
    final json = await _call('POST', 'labels', body: {'title': title});
    return (json is Map<dynamic, dynamic> ? json.whole('id', min: 1) : null) ??
        (throw const VikunjaFault(
          VikunjaTrouble.refused,
          'Die Antwort von Vikunja ist nicht lesbar',
        ));
  }

  Future<void> addLabel(int task, int label) =>
      _call('POST', 'tasks/$task/labels', body: {'label_id': label});
  Future<void> removeLabel(int task, int label) =>
      _call('DELETE', 'tasks/$task/labels/$label');

  /// Macht [child] zum Teilschritt von [parent].
  Future<void> addStep(int parent, int child) => _call(
    'POST',
    'tasks/$parent/relations',
    body: {'other_task_id': child, 'relation_kind': 'subtask'},
  );
}

/// Zeitpunkt für Vikunja. `null` entfernt ihn.
String? vikunjaTime(DateTime? time) => _iso(time);

final _tag = RegExp(r'^\s*(/?)\s*([a-z][a-z0-9]*)', caseSensitive: false);
final _target = RegExp(
  r"""\bhref\s*=\s*(?:"([^"]*)"|'([^']*)')""",
  caseSensitive: false,
);
final _closing = {
  for (final name in const ['script', 'style'])
    name: RegExp('<\\s*/\\s*$name\\s*>', caseSensitive: false),
};
const _lines = {
  'div',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'li',
  'tr',
  'blockquote',
  'pre',
};
final _entities = RegExp(
  r'&(#x[0-9a-f]{1,6}|#[0-9]{1,7}|[a-z]{2,8});',
  caseSensitive: false,
);
const _names = {
  'amp': '&',
  'lt': '<',
  'gt': '>',
  'quot': '"',
  'apos': "'",
  'nbsp': ' ',
  'auml': 'ä',
  'ouml': 'ö',
  'uuml': 'ü',
  'Auml': 'Ä',
  'Ouml': 'Ö',
  'Uuml': 'Ü',
  'szlig': 'ß',
  'euro': '€',
  'ndash': '–',
  'mdash': '—',
  'hellip': '…',
};

/// Fremdes HTML als bloßer Text. Bilder und alles Aktive entfallen, bei Links
/// steht das Ziel dabei. Es geht in einem Durchgang von vorn nach hinten, damit
/// eine böswillige Beschreibung Simul nicht anhält.
String htmlToText(String html) {
  final source = html.replaceAll(RegExp(r'\s+'), ' ');
  final out = StringBuffer();
  // Text und Ziel des offenen Links.
  StringBuffer? link;
  var to = '';
  void endLink() {
    final text = link.toString().trim();
    link = null;
    out.write(text.isEmpty || text == to ? to : '$text ($to)');
  }

  var at = 0;
  while (at < source.length) {
    final start = source.indexOf('<', at);
    (link ?? out).write(source.substring(at, start < 0 ? null : start));
    if (start < 0) break;
    if (source.startsWith('<!--', start)) {
      final end = source.indexOf('-->', start + 4);
      if (end < 0) break;
      at = end + 3;
      continue;
    }
    final end = source.indexOf('>', start + 1);
    if (end < 0) {
      // Ab hier kommt kein Element mehr.
      (link ?? out).write(source.substring(start));
      break;
    }
    at = end + 1;
    final inside = source.substring(start + 1, end);
    final tag = _tag.firstMatch(inside);
    if (tag == null) continue;
    final (closes, name) = (tag[1]!.isNotEmpty, tag[2]!.toLowerCase());
    if (!closes && _closing[name] != null) {
      final rest = _closing[name]!.allMatches(source, at).firstOrNull;
      if (rest == null) break;
      at = rest.end;
    } else if (name == 'a') {
      if (link != null) endLink();
      if (closes) continue;
      final target = _target.firstMatch(inside);
      to = (target?[1] ?? target?[2] ?? '').trim();
      if (to.startsWith(RegExp('https?://'))) link = StringBuffer();
    } else {
      (link ?? out).write(switch ((name, closes)) {
        ('br', _) => '\n',
        ('li', false) => '- ',
        ('p', true) => '\n\n',
        (_, true) when _lines.contains(name) => '\n',
        _ => '',
      });
    }
  }
  if (link != null) endLink();
  return out
      .toString()
      .replaceAllMapped(_entities, (m) {
        final name = m[1]!;
        if (!name.startsWith('#')) return _names[name] ?? m[0]!;
        final code = name[1].toLowerCase() == 'x'
            ? int.parse(name.substring(2), radix: 16)
            : int.parse(name.substring(1));
        final valid =
            code == 10 ||
            code >= 32 && code < 0xD800 ||
            code > 0xDFFF && code <= 0x10FFFF;
        return valid ? String.fromCharCode(code) : '';
      })
      .split('\n')
      .map((line) => line.trim())
      .join('\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
}

/// Ob [htmlToText] beim Zurückschreiben Gestaltung verlöre.
bool isStyledHtml(String html) {
  final rest = html.replaceAll(RegExp(r'</?(?:p|br)\s*/?>'), '');
  final first = rest.indexOf('<');
  return first >= 0 && first < rest.lastIndexOf('>');
}

String textToHtml(String text) {
  const escape = HtmlEscape(HtmlEscapeMode.element);
  return [
    for (final part in text.trim().split(RegExp(r'\n{2,}')))
      if (part.isNotEmpty)
        '<p>${escape.convert(part).replaceAll('\n', '<br>')}</p>',
  ].join();
}
