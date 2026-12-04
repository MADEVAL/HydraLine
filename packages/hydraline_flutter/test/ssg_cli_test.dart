import 'dart:io';

import 'package:hydraline_flutter/build.dart';
import 'package:test/test.dart';

void main() {
  group('SSG CLI', () {
    late Directory tmpDir;
    late Directory tmpOutDir;
    late File manifestFile;

    setUp(() {
      tmpDir = Directory.systemTemp.createTempSync('hydraline_cli_');
      tmpOutDir = Directory('${tmpDir.path}/dist');
      manifestFile = File('${tmpDir.path}/routes.yaml');
    });

    tearDown(() {
      tmpDir.deleteSync(recursive: true);
    });

    test(
      'produces exit code 0 and writes output when config is valid',
      () async {
        const manifestYaml = 'routes:\n  - path: /\n    mode: document\n';
        await manifestFile.writeAsString(manifestYaml);

        final exitCode = await runSsgCli(
          manifestPath: manifestFile.path,
          outputDir: tmpOutDir.path,
          islandFactories: {},
        );

        expect(exitCode, 0);
        final indexFile = File('${tmpOutDir.path}/index.html');
        expect(await indexFile.exists(), isTrue);
      },
    );

    test('returns non-zero exit code for missing manifest file', () async {
      final exitCode = await runSsgCli(
        manifestPath: '${tmpDir.path}/nonexistent.yaml',
        outputDir: tmpOutDir.path,
        islandFactories: {},
      );

      expect(exitCode, isNot(0));
    });

    test('returns non-zero exit code for invalid manifest YAML', () async {
      await manifestFile.writeAsString('invalid: [');

      final exitCode = await runSsgCli(
        manifestPath: manifestFile.path,
        outputDir: tmpOutDir.path,
        islandFactories: {},
      );

      expect(exitCode, isNot(0));
    });

    test('generic catch block handles non-FormatException errors', () async {
      await manifestFile.writeAsString(
        'routes:\n  - path: /\n    mode: document\n',
      );
      final fileBlocker = File('${tmpDir.path}/blocker.txt');
      await fileBlocker.create();

      final exitCode = await runSsgCli(
        manifestPath: manifestFile.path,
        outputDir: fileBlocker.path,
        islandFactories: {},
      );

      expect(exitCode, isNot(0));
    });
  });
}
