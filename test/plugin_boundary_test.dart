import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Pakete, die ein Plugin benutzen darf.
const _packages = ['package:material_ui/', 'package:flutter/'];
const _libraries = [
  'dart:async',
  'dart:collection',
  'dart:convert',
  'dart:math',
  'dart:typed_data',
  'dart:ui',
];

/// Gemeinsame Bausteine für Plugins. Sie sehen selbst nicht mehr als ein Plugin.
const _kit = 'lib/src/plugin/kit';

/// Was die Datei [path] einbindet, aber nicht dürfte.
List<String> forbidden(String path, String source) {
  final root = Directory('lib/src/plugins').absolute.uri;
  final file = File(path).absolute.uri;
  final kit = Directory(_kit).absolute.uri;
  final own = file.path.startsWith(kit.path)
      ? kit
      : root.resolve(
          '${file.path.substring(root.path.length).split('/').first}/',
        );
  final api = Directory('lib/src').absolute.uri.resolve('plugin/api.dart');
  final targets = RegExp(
    r'''^\s*(?:import|export|part)\s+(?:of\s+)?['"]([^'"]+)['"]''',
    multiLine: true,
  ).allMatches(source).map((m) => m[1]!);
  return [
    for (final target in targets)
      if (!_libraries.contains(target) && !_packages.any(target.startsWith))
        if (target.contains(':'))
          target
        else if (file.resolve(target) case final uri
            when uri != api &&
                !uri.path.startsWith(own.path) &&
                !uri.path.startsWith(kit.path))
          target,
  ];
}

void main() {
  test('Plugins sehen nur die Schnittstelle', () {
    final files = [
      for (final path in ['lib/src/plugins', _kit])
        if (Directory(path) case final dir when dir.existsSync())
          for (final file in dir.listSync(recursive: true))
            if (file is File && file.path.endsWith('.dart')) file,
    ];
    for (final file in files) {
      expect(
        forbidden(file.path, file.readAsStringSync()),
        isEmpty,
        reason: '${file.path} darf nur api.dart und eigene Dateien einbinden',
      );
    }
  });

  test('Bausteine für alle stehen Plugins offen, sehen aber nicht mehr', () {
    expect(
      forbidden(
        'lib/src/plugins/a/b.dart',
        "import '../../plugin/kit/place.dart';",
      ),
      isEmpty,
    );
    expect(
      forbidden('$_kit/place.dart', '''
import '../api.dart';
import 'other.dart';
import '../host.dart';
import '../../plugins/a/b.dart';
'''),
      ['../host.dart', '../../plugins/a/b.dart'],
    );
  });

  test('Die Prüfung erkennt verbotene Importe', () {
    const path = 'lib/src/plugins/a/pages/b.dart';
    expect(
      forbidden(path, '''
import 'dart:io';
import 'dart:math';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:messenger/src/core/messenger_core.dart';
import '../../../plugin/api.dart';
import '../../../plugin/registry.dart';
import '../../../core/messenger_core.dart';
import '../../other/x.dart';
import '../c.dart';
'''),
      [
        'dart:io',
        'package:flutter_riverpod/flutter_riverpod.dart',
        'package:messenger/src/core/messenger_core.dart',
        '../../../plugin/registry.dart',
        '../../../core/messenger_core.dart',
        '../../other/x.dart',
      ],
    );
  });
}
