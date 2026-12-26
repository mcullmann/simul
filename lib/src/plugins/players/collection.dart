import 'dart:convert';

import '../../plugin/api.dart';
import 'shelf.dart';

/// Liest eine Sammlung, wie BoardGameGeek sie als Datei ausgibt. Es zählt nur,
/// was dort als eigenes Spiel steht. Alles andere aus der Datei, etwa
/// Bewertungen und Kommentare, bleibt ungelesen.
List<OwnGame> readCollection(List<int> bytes) {
  if (bytes.length > 8 << 20) {
    throw const PluginException('Die Datei ist zu groß');
  }
  final rows = readCsv(
    utf8.decode(bytes, allowMalformed: true).replaceFirst('\uFEFF', ''),
  );
  final head = [
    for (final name in rows.firstOrNull ?? const <String>[])
      name.trim().toLowerCase(),
  ];
  final name = head.indexOf('objectname');
  if (name < 0) {
    throw const PluginException(
      'Das ist keine Sammlung aus BoardGameGeek. Es fehlt die Spalte '
      '„objectname“.',
    );
  }
  String cell(List<String> row, int at) =>
      at >= 0 && at < row.length ? row[at].trim() : '';
  int? number(List<String> row, String column) =>
      int.tryParse(cell(row, head.indexOf(column)));
  final own = head.indexOf('own');
  return Shelf.sorted([
    for (final row in rows.skip(1))
      if (own < 0 || cell(row, own) == '1')
        ?OwnGame.of({
          'name': cell(row, name),
          'min': number(row, 'minplayers'),
          'max': number(row, 'maxplayers'),
          'minutes': number(row, 'playingtime'),
        }),
  ]);
}

/// Zerlegt CSV nach RFC 4180: Felder in Anführungszeichen dürfen Kommas und
/// Zeilenumbrüche enthalten.
List<List<String>> readCsv(String text) {
  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var quoted = false;
  void endField() {
    row.add('$field');
    field.clear();
  }

  void endRow() {
    endField();
    if (row.length > 1 || row.single.isNotEmpty) rows.add(row);
    row = [];
  }

  for (var i = 0; i < text.length; i++) {
    final char = text[i];
    if (quoted) {
      if (char != '"') {
        field.write(char);
      } else if (i + 1 < text.length && text[i + 1] == '"') {
        field.write('"');
        i++;
      } else {
        quoted = false;
      }
    } else if (char == '"' && field.isEmpty) {
      quoted = true;
    } else if (char == ',') {
      endField();
    } else if (char == '\n') {
      endRow();
    } else if (char != '\r') {
      field.write(char);
    }
  }
  if (field.isNotEmpty || row.isNotEmpty) endRow();
  return rows;
}
