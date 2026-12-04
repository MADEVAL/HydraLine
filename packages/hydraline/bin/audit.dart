import 'dart:io';

import 'package:hydraline/audit_cli.dart';

Future<void> main(List<String> args) async {
  exitCode = await runAuditCli(args);
}
