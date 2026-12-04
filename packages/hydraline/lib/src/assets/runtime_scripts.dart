/// Island runtime helpers: the `<script>` nodes that hydrate L2 Flutter
/// islands. Append these to a `DocumentRootNode` body before serializing.
library;

import '../document_node.dart' show DocumentNode, UnsafeHtmlNode;
import '../escaping.dart' show escapeHtmlAttribute;

/// Returns the runtime nodes needed for island hydration: a config node
/// carrying the engine bootstrap location, the custom element, and the
/// dispatcher. [engineScript] points to the Flutter engine bootstrap
/// (defaults to `/flutter_bootstrap.js`).
///
/// The configuration is a data attribute on a hidden element, not an inline
/// `<script>`, so the recommended CSP (`script-src 'self'`) does not block it.
///
/// [islandElementIntegrity] and [dispatcherIntegrity] are optional
/// Subresource Integrity (SRI) hashes (`sha384-...`) for the shipped
/// `hydraline-island.js` and `hydraline-dispatcher.js` assets. When
/// supplied, the `<script>` tags carry `integrity` and
/// `crossorigin="anonymous"` attributes, guaranteeing the browser
/// rejects a tampered runtime even when the CDN or static host is
/// compromised.
///
/// Every interpolated value is escaped for its context: [engineScript] is
/// embedded as a JavaScript string literal (`</script>` cannot break out),
/// and the SRI values are HTML-attribute escaped. Newlines and NUL in
/// [engineScript] are rejected instead of being silently normalised.
List<DocumentNode> islandRuntime({
  String engineScript = '/flutter_bootstrap.js',
  String? islandElementIntegrity,
  String? dispatcherIntegrity,
}) {
  final islandAttrs = islandElementIntegrity != null
      ? ' integrity="${escapeHtmlAttribute(islandElementIntegrity)}"'
            ' crossorigin="anonymous"'
      : '';
  final dispatcherAttrs = dispatcherIntegrity != null
      ? ' integrity="${escapeHtmlAttribute(dispatcherIntegrity)}"'
            ' crossorigin="anonymous"'
      : '';

  return [
    UnsafeHtmlNode.trusted(
      '<div id="hydraline-config" hidden '
      'data-engine-script="${escapeHtmlAttribute(engineScript)}"></div>'
      '<script src="/hydraline-island.js" defer$islandAttrs></script>'
      '<script src="/hydraline-dispatcher.js" defer$dispatcherAttrs></script>',
    ),
  ];
}
