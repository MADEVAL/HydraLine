/// Deletes stale coverage output before a fresh collection.
///
/// `dart test --coverage` does not remove reports from deleted or renamed
/// tests; merging those old line maps with the current source corrupts the
/// package coverage numbers.
library;

import 'dart:io';

void main() {
  for (final package in [
    'hydraline',
    'hydraline_server',
    'hydraline_flutter',
  ]) {
    final dir = Directory('packages/$package/coverage');
    if (dir.existsSync()) {
      dir.deleteSync(recursive: true);
      stdout.writeln('coverage: cleaned ${dir.path}');
    }
  }
}
