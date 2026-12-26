import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../api.dart';

/// Ein Element aus einer WebDAV-Antwort. Namen stehen ohne Präfix und klein.
class DavNode {
  DavNode(this.name, [this._attributes = '']);

  final String name;
  final String _attributes;
  final children = <DavNode>[];
  final _text = StringBuffer();

  String get text => _text.toString().trim();

  String attribute(String name) =>
      RegExp('(?:^|\\s)$name\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\')')
          .firstMatch(_attributes)
          ?.let((m) => _plain(m[1] ?? m[2] ?? '')) ??
      '';

  /// Alle Nachfahren mit diesem Namen, in der Reihenfolge der Antwort.
  Iterable<DavNode> all(String name) sync* {
    for (final child in children) {
      if (child.name == name) yield child;
      yield* child.all(name);
    }
  }

  DavNode? first(String name) => all(name).firstOrNull;

  /// Liest nur, was WebDAV braucht. Eigene Definitionen (`<!DOCTYPE`) lehnt es
  /// ab, weil sich damit aus wenig Text beliebig viel machen lässt. Wirft eine
  /// [FormatException].
  static DavNode parse(String xml) {
    const broken = FormatException('Die Antwort des Servers ist nicht lesbar.');
    final root = DavNode('');
    final open = [root];
    var at = 0;
    while (at < xml.length) {
      final tag = xml.indexOf('<', at);
      final text = xml.substring(at, tag < 0 ? xml.length : tag);
      if (text.isNotEmpty) open.last._text.write(_plain(text));
      if (tag < 0) break;
      int after(String end) {
        final found = xml.indexOf(end, tag);
        if (found < 0) throw broken;
        return found + end.length;
      }

      if (xml.startsWith('<?', tag)) {
        at = after('?>');
      } else if (xml.startsWith('<!--', tag)) {
        at = after('-->');
      } else if (xml.startsWith('<![CDATA[', tag)) {
        at = after(']]>');
        open.last._text.write(xml.substring(tag + 9, at - 3));
      } else if (xml.startsWith('<!', tag)) {
        throw broken;
      } else {
        // In Anführungszeichen darf ein „>“ stehen.
        var end = tag + 1;
        String? quote;
        while (end < xml.length && (quote != null || xml[end] != '>')) {
          final char = xml[end];
          if (quote == null && (char == '"' || char == "'")) {
            quote = char;
          } else if (char == quote) {
            quote = null;
          }
          end++;
        }
        if (end >= xml.length) throw broken;
        at = end + 1;
        var inner = xml.substring(tag + 1, end);
        if (inner.startsWith('/')) {
          if (open.length < 2 || open.last.name != _local(inner.substring(1))) {
            throw broken;
          }
          open.removeLast();
          continue;
        }
        final closed = inner.endsWith('/');
        if (closed) inner = inner.substring(0, inner.length - 1);
        final space = inner.indexOf(RegExp(r'\s'));
        final node = DavNode(
          _local(space < 0 ? inner : inner.substring(0, space)),
          space < 0 ? '' : inner.substring(space),
        );
        open.last.children.add(node);
        if (!closed) open.add(node);
        if (open.length > 60) throw broken;
      }
    }
    if (open.length != 1) throw broken;
    return root;
  }

  static String _local(String name) =>
      name.trim().split(':').last.toLowerCase();

  static final _entity = RegExp(r'&(#x[0-9a-fA-F]{1,6}|#\d{1,7}|\w{1,8});');

  static String _plain(String text) => !text.contains('&')
      ? text
      : text.replaceAllMapped(_entity, (match) {
          final name = match[1]!;
          const known = {
            'amp': '&',
            'lt': '<',
            'gt': '>',
            'quot': '"',
            'apos': "'",
          };
          if (known[name] case final char?) return char;
          if (!name.startsWith('#')) return match[0]!;
          final code = name.startsWith('#x')
              ? int.parse(name.substring(2), radix: 16)
              : int.parse(name.substring(1));
          return code == 0 || code > 0x10FFFF || code >= 0xD800 && code < 0xE000
              ? ''
              : String.fromCharCode(code);
        });
}

extension<T> on T {
  R let<R>(R Function(T it) action) => action(this);
}

/// Ein Kalender auf einem CalDAV-Server.
class DavCalendar {
  const DavCalendar(this.path, this.name);

  /// Pfad ab dem Server. Er kann den Benutzernamen enthalten und bleibt auf dem
  /// Gerät.
  final String path;
  final String name;
}

/// Liest Kalender über CalDAV (RFC 4791). Geändert wird nichts.
class CalDav {
  const CalDav(this.host, this.serviceId);

  final PluginHost host;
  final String serviceId;

  static const _maxCalendars = 100;

  /// Größere Antworten liest Simul nicht, auch zusammen nicht.
  static const maxBytes = 8 * 1024 * 1024;

  Future<DavNode> _ask(
    String method,
    String path,
    String depth,
    String body,
  ) async {
    final answer = await host.request(
      serviceId,
      ServiceRequest(
        path,
        method: method,
        headers: {
          'depth': depth,
          'content-type': 'application/xml; charset=utf-8',
        },
        body: utf8.encode('<?xml version="1.0" encoding="utf-8"?>$body'),
      ),
    );
    if (!answer.ok) {
      throw PluginException(
        answer.status == 403 || answer.status == 404
            ? 'Der Kalender ist nicht (mehr) freigegeben.'
            : 'Der Kalender antwortet mit Fehler ${answer.status}.',
      );
    }
    final size = answer.bytes.length;
    if (size > maxBytes) throw const PluginException(tooLarge);
    try {
      // Große Antworten nebenher, damit die Oberfläche nicht stockt.
      return size > 100 * 1024
          ? await compute(_read, answer.bytes)
          : _read(answer.bytes);
    } on FormatException catch (e) {
      throw PluginException(e.message);
    }
  }

  static const tooLarge =
      'Der Kalender ist zu groß. Wähle weniger Kalender aus.';

  static DavNode _read(Uint8List bytes) =>
      DavNode.parse(utf8.decode(bytes, allowMalformed: true));

  static String _find(String property) =>
      '<d:propfind xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">'
      '<d:prop>$property</d:prop></d:propfind>';

  /// Nur der Pfad. Zu einem anderen Server stellt Simul keine Anfragen.
  static String _path(String href) {
    final uri = Uri.tryParse(href);
    return uri == null || !uri.hasScheme ? href : uri.path;
  }

  Future<String?> _link(String path, String property) async {
    final prefix = property == 'calendar-home-set' ? 'c' : 'd';
    final root = await _ask(
      'PROPFIND',
      path,
      '0',
      _find('<$prefix:$property/>'),
    );
    final href = root.first(property)?.first('href')?.text ?? '';
    return href.isEmpty ? null : _path(href);
  }

  /// Alle Kalender mit Terminen, zu denen der Zugang gehört.
  Future<List<DavCalendar>> calendars() async {
    final principal = await _link('', 'current-user-principal');
    final home = principal == null
        ? null
        : await _link(principal, 'calendar-home-set');
    final root = await _ask(
      'PROPFIND',
      home ?? '',
      '1',
      _find(
        '<d:displayname/><d:resourcetype/>'
        '<c:supported-calendar-component-set/>',
      ),
    );
    final found = <String, DavCalendar>{};
    for (final response in root.all('response')) {
      final path = _path(response.first('href')?.text ?? '');
      final kinds = [
        for (final comp in response.all('comp'))
          comp.attribute('name').toUpperCase(),
      ];
      if (path.isEmpty ||
          response.first('resourcetype')?.first('calendar') == null ||
          kinds.isNotEmpty && !kinds.contains('VEVENT')) {
        continue;
      }
      final name = response.first('displayname')?.text ?? '';
      found[path] = DavCalendar(
        path,
        name.isEmpty ? 'Ohne Namen' : String.fromCharCodes(name.runes.take(60)),
      );
      if (found.length >= _maxCalendars) break;
    }
    return found.values.toList();
  }

  /// Die Kalenderdateien aller Termine, die diesen Zeitraum berühren.
  Future<List<String>> events(String path, DateTime from, DateTime to) async {
    String time(DateTime t) {
      final u = t.toUtc();
      String two(int n) => '$n'.padLeft(2, '0');
      return '${u.year}${two(u.month)}${two(u.day)}T'
          '${two(u.hour)}${two(u.minute)}00Z';
    }

    final root = await _ask(
      'REPORT',
      path,
      '1',
      '<c:calendar-query xmlns:d="DAV:" '
          'xmlns:c="urn:ietf:params:xml:ns:caldav">'
          '<d:prop><c:calendar-data/></d:prop>'
          '<c:filter><c:comp-filter name="VCALENDAR">'
          '<c:comp-filter name="VEVENT">'
          '<c:time-range start="${time(from)}" end="${time(to)}"/>'
          '</c:comp-filter></c:comp-filter></c:filter>'
          '</c:calendar-query>',
    );
    return [for (final data in root.all('calendar-data')) data.text];
  }
}
