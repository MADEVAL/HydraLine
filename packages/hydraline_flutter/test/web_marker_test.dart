import 'dart:io';

import 'package:test/test.dart';

void main() {
  group('web-compatible main barrels', () {
    test('hydraline_flutter.dart does not export dart:io build surfaces', () {
      final barrel = File('lib/hydraline_flutter.dart').readAsStringSync();
      expect(barrel, isNot(contains('ssg_runner.dart')));
      expect(barrel, isNot(contains('ssg_cli.dart')));
      expect(barrel, isNot(contains('audit_cli.dart')));
    });

    test('hydraline.dart does not export the audit CLI', () {
      final barrel = File('../hydraline/lib/hydraline.dart').readAsStringSync();
      expect(barrel, isNot(contains('audit_cli.dart')));
    });

    test('the pure-Dart build surface still exposes the SSG runner', () {
      final build = File('lib/build.dart').readAsStringSync();
      expect(build, contains('ssg_runner.dart'));
      expect(build, contains('ssg_cli.dart'));
    });
  });
}
