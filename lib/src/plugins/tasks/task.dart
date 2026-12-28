import '../../plugin/kit/circle/circle.dart' show dayCode, dayFromCode;
import '../../plugin/kit/kit.dart';
import 'rule.dart';

const priorityNames = [
  'Keine',
  'Niedrig',
  'Mittel',
  'Hoch',
  'Dringend',
  'Sofort',
];

/// Die Angaben einer Aufgabe. Eine Änderung nennt nur, was sich ändert, deshalb
/// sind sie einzeln benannt und nicht Teil eines festen Aufbaus.
abstract final class F {
  static const title = 'title';
  static const note = 'note';

  /// Tag und Uhrzeit getrennt: Ein Tag ohne Uhrzeit ist nicht Mitternacht.
  static const day = 'day';
  static const minutes = 'minutes';

  /// Minuten vor der Uhrzeit. Ohne Uhrzeit zählt 9 Uhr.
  static const remind = 'remind';
  static const priority = 'priority';
  static const tags = 'tags';
  static const rule = 'rule';
  static const who = 'who';
  static const parent = 'parent';
  static const list = 'list';
  static const order = 'order';

  /// Zeitpunkt des Erledigens.
  static const done = 'done';

  /// Zeitpunkt des Löschens.
  static const gone = 'gone';
  static const name = 'name';
}

typedef Fields = Map<String, Object?>;

/// Woher eine Liste kommt.
enum Origin { own, shared, vikunja }

class TaskList {
  const TaskList({
    required this.id,
    required this.key,
    required this.name,
    required this.origin,
    this.place = '',
    this.depth = 0,
    this.order = 0,
    this.canWrite = true,
    this.isInbox = false,
  });

  /// Eindeutig über alle Quellen.
  final String id;

  /// Kennung in der Quelle.
  final String key;
  final String name;
  final Origin origin;

  /// Tafel oder Dienst, wo sie liegt.
  final String place;

  /// Wie tief sie unter anderen liegt.
  final int depth;
  final double order;
  final bool canWrite;
  final bool isInbox;

  bool get isRemote => origin == Origin.vikunja;
}

class Task {
  const Task({
    required this.id,
    required this.key,
    required this.list,
    required this.fields,
    this.waiting = false,
    this.assigned = const [],
    this.otherRule,
    this.styledNote = false,
    this.isCut = false,
  });

  static const maxTitle = 250;
  static const maxNote = 4000;

  /// Eindeutig über alle Quellen.
  final String id;

  /// Kennung in der Quelle.
  final String key;
  final TaskList list;
  final Fields fields;

  /// Eine Änderung ist noch nicht beim Dienst.
  final bool waiting;

  /// Namen der Zuständigen in Vikunja, nur zum Lesen.
  final List<String> assigned;

  /// Eine Wiederholung, die Simul nur anzeigen kann.
  final String? otherRule;

  /// Die Notiz ist gestaltet, was beim Ändern verloren ginge.
  final bool styledNote;

  /// Titel oder Notiz sind länger, als Simul sie bearbeitet. Zurückgeschrieben
  /// ginge der Rest verloren.
  final bool isCut;

  bool get canEditText => !isCut && !_tooLong(F.title, maxTitle);
  bool get canEditNote => !isCut && !_tooLong(F.note, maxNote);
  bool _tooLong(String key, int limit) => switch (fields[key]) {
    final String text => text.trim().length > limit,
    _ => false,
  };

  String get title => fields.text(F.title, maxTitle);
  String get note => fields.text(F.note, maxNote);
  DateTime? get day => dayFromCode(fields.text(F.day, 8));
  int? get minutes =>
      day == null ? null : fields.whole(F.minutes, max: 24 * 60 - 1);
  int? get remind =>
      day == null ? null : fields.whole(F.remind, max: 60 * 24 * 60);
  int get priority => fields.whole(F.priority, max: 5) ?? 0;
  List<String> get tags => fields.texts(F.tags, max: 50, length: 40);
  Rule? get rule => Rule.of(fields[F.rule]);
  String get who => fields.text(F.who, 255);
  String get parent => fields.text(F.parent, 40);
  double get order => switch (fields[F.order]) {
    final num n when n.isFinite => n.toDouble(),
    _ => 0,
  };
  DateTime? get done => fields.time(F.done);
  DateTime? get gone => fields.time(F.gone);
  bool get isOpen => done == null && gone == null;

  /// Wann sie fällig ist, ohne Uhrzeit am Ende des Tages.
  DateTime? get due => switch ((day, minutes)) {
    (null, _) => null,
    (final day?, final int m) => timeOn(day, m),
    (final day?, null) => addDays(day, 1),
  };

  DateTime? get remindAt => switch ((day, remind)) {
    (final day?, final int before) => timeOn(
      day,
      minutes ?? 9 * 60,
    ).subtract(Duration(minutes: before)),
    _ => null,
  };

  bool isLate(DateTime now) => isOpen && (due?.isBefore(now) ?? false);
}

/// Eine Aufgabe als Text, zum Mitnehmen und für andere Matrix-Clients.
String describe(Fields fields, DateTime now) {
  final task = Task(
    id: '',
    key: '',
    list: const TaskList(id: '', key: '', name: '', origin: Origin.own),
    fields: fields,
  );
  if (task.gone != null) return 'Gelöschte Aufgabe';
  return [
    '${task.done == null ? '[ ]' : '[x]'} ${task.title}',
    if (task.day case final day?)
      'Bis ${showDay(day, now: now)}'
          '${task.minutes == null ? '' : ', ${showMinutes(task.minutes!)}'}',
    ?task.rule?.label,
    if (task.priority > 0) 'Priorität: ${priorityNames[task.priority]}',
    if (task.tags.isNotEmpty) task.tags.map((t) => '#$t').join(' '),
    if (task.note.isNotEmpty) task.note,
  ].join('\n');
}

/// Tag und Uhrzeit als Angaben.
Fields whenFields(DateTime? day, int? minutes) => {
  F.day: day == null ? null : dayCode(day),
  F.minutes: day == null ? null : minutes,
};
