/// Command-line audit entry point. Kept out of the main barrel because it
/// imports `dart:io` and must not mark the core package as non-web.
library;

export 'src/audit_cli.dart' show HtmlFetcher, defaultHtmlFetcher, runAuditCli;
