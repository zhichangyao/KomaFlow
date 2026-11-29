// Guards the layering rule: lib/core/ is pure Dart and must not depend on
// Flutter (or on lib/ui/). Only the packages listed below may be imported.
import 'dart:io';

import 'package:test/test.dart';

const _allowedPackages = {'archive', 'path', 'charset', 'image_viewer'};

void main() {
  test('lib/core imports no Flutter code', () {
    final coreDir = Directory('lib/core');
    expect(coreDir.existsSync(), isTrue, reason: 'run from the project root');

    final directive = RegExp(
      r'''^\s*(?:import|export|part)\s+['"]([^'"]+)['"]''',
      multiLine: true,
    );
    final violations = <String>[];

    for (final file
        in coreDir
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'))) {
      for (final m in directive.allMatches(file.readAsStringSync())) {
        final uri = m.group(1)!;
        final bool bad;
        if (uri.startsWith('dart:')) {
          bad = uri == 'dart:ui';
        } else if (uri.startsWith('package:')) {
          bad = !_isAllowedPackage(uri);
        } else {
          // Relative import: must resolve to a file inside lib/core.
          final target = file.parent.uri.resolve(uri).toFilePath();
          bad = !File(target).absolute.path
              .startsWith('${coreDir.absolute.path}${Platform.pathSeparator}');
        }
        if (bad) violations.add('${file.path}: $uri');
      }
    }

    expect(
      violations,
      isEmpty,
      reason: 'lib/core must stay pure Dart:\n${violations.join('\n')}',
    );
  });
}

bool _isAllowedPackage(String uri) {
  final name = uri.substring('package:'.length).split('/').first;
  if (!_allowedPackages.contains(name)) return false;
  // Inside our own package, core may only import core.
  return name != 'image_viewer' || uri.startsWith('package:image_viewer/core/');
}
