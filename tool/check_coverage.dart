/// Enforces the I9 per-package line-coverage thresholds.
///
/// Expects `packages/<name>/coverage/lcov.info`, produced by
/// `melos run test:coverage`. Exits non-zero when a package is below its
/// threshold or its report is missing.
library;

import 'dart:io';

const _thresholds = {
  'hydraline': 90.0,
  'hydraline_server': 90.0,
  'hydraline_flutter': 80.0,
};

void main() {
  var failed = false;
  for (final entry in _thresholds.entries) {
    final report = File('packages/${entry.key}/coverage/lcov.info');
    if (!report.existsSync()) {
      stderr.writeln('coverage: ${entry.key}: missing ${report.path}');
      failed = true;
      continue;
    }
    final percent = _lineCoverage(report.readAsStringSync());
    final ok = percent >= entry.value;
    final line =
        'coverage: ${entry.key}: ${percent.toStringAsFixed(2)}% '
        '(threshold ${entry.value.toStringAsFixed(0)}%)';
    (ok ? stdout : stderr).writeln(line);
    if (!ok) {
      failed = true;
    }
  }
  if (failed) {
    stderr.writeln('coverage gate failed');
    exitCode = 1;
  }
}

double _lineCoverage(String lcov) {
  var found = 0;
  var hit = 0;
  for (final line in lcov.split('\n')) {
    if (line.startsWith('LF:')) {
      found += int.parse(line.substring(3).trim());
    } else if (line.startsWith('LH:')) {
      hit += int.parse(line.substring(3).trim());
    }
  }
  if (found == 0) {
    throw const FormatException('lcov report contains no LF records');
  }
  return hit / found * 100;
}
