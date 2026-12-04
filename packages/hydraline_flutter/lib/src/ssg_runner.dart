/// SSG runner: iterates the route manifest, extracts a [DocumentNode] for every
/// route via SSG extraction (flutter_tester), and writes the serialised HTML
/// + sitemap + robots + island assets into an output directory.
library;

import 'dart:io';

import 'package:hydraline/hydraline.dart';

import 'assets/js_custom_element.dart' show jsCustomElement;
import 'assets/js_dispatcher.dart' show jsDispatcher;
import 'assets/js_service_worker.dart' show jsServiceWorker;
import 'assets/js_virtual_views.dart' show jsVirtualViews;

/// Generates the default [SeoMeta] for a route when no explicit metadata is
/// configured in the manifest.
///
/// `app` routes default to `noindex`.
SeoMeta defaultSeoMeta(RouteEntry route) {
  final noindex = route.mode == RouteMode.app;
  return SeoMeta(
    title: _humanTitle(route.path),
    robots: RobotsDirectives(noindex: noindex || (route.noindex ?? false)),
  );
}

String _humanTitle(String path) {
  final parts = path
      .split('/')
      .where((part) => part.isNotEmpty && !part.startsWith(':'))
      .toList();
  if (parts.isEmpty) {
    return 'Home';
  }
  final last = parts.last.replaceAll(RegExp(r'[-_]'), ' ');
  return last
      .split(' ')
      .where((word) => word.isNotEmpty)
      .map((word) => '${word[0].toUpperCase()}${word.substring(1)}')
      .join(' ');
}

/// The result of an SSG run.
class SsgResult {
  const SsgResult({required this.pagesWritten, required this.assetsCopied});

  final int pagesWritten;

  /// `true` when Flutter islands were present and their bundle was copied.
  final bool assetsCopied;
}

/// A pure-Dart page builder (surface B) invoked at build time for each
/// concrete path expanded from the route pattern it is registered under.
typedef SsgPageBuilder = DocumentNode Function(String path);

/// Runs on the plain Dart VM (`dart run hydraline_flutter:build` or a custom
/// `bin/build.dart`). Page content comes from registered pure-Dart
/// [SsgPageBuilder]s (surface B); routes without a builder produce a
/// metadata-only shell from the manifest. Widget-based extraction (surface A)
/// happens separately via `SsgCollector` inside a `flutter test --tags ssg`
/// harness.
abstract interface class SsgRunner {
  factory SsgRunner({
    required RouteManifest routeManifest,
    required Map<String, Object?> islandFactories,
    Map<String, SsgPageBuilder> builders,
  }) = _SsgRunner.create;

  /// The ONLY responsible for writing the island runtime JS into the output
  /// dir (only when islands of type flutter are present).
  /// Deterministic output (stable paths, stable order).
  Future<SsgResult> run({required String outputDir});
}

class _SsgRunner implements SsgRunner {
  _SsgRunner({
    required RouteManifest manifest,
    required Map<String, Object?> islandFactories,
    Map<String, SsgPageBuilder> builders = const {},
  }) : _manifest = manifest,
       _islandFactories = islandFactories,
       _builders = builders;

  factory _SsgRunner.create({
    required RouteManifest routeManifest,
    required Map<String, Object?> islandFactories,
    Map<String, SsgPageBuilder> builders = const {},
  }) => _SsgRunner(
    manifest: routeManifest,
    islandFactories: islandFactories,
    builders: builders,
  );

  final RouteManifest _manifest;
  final Map<String, Object?> _islandFactories;
  final Map<String, SsgPageBuilder> _builders;
  final HtmlSerializer _serializer = const HtmlSerializer();

  bool _hasFlutterIslands() =>
      _islandFactories.values.contains(IslandType.flutter);

  @override
  Future<SsgResult> run({required String outputDir}) async {
    final dir = Directory(outputDir);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    // Sitemap origin: the manifest base_url wins; the localhost fallback
    // keeps output valid for local previews when no base_url is configured.
    final baseUrl = SafeUrl.parse(_origin(_manifest.baseUrl));

    final entries = <SitemapEntry>[];
    var pagesWritten = 0;
    final assetsCopied = _hasFlutterIslands();

    for (final route in _manifest.routes) {
      if (route.mode == RouteMode.app) {
        // App routes never get a static page, but an explicit `sitemap: true`
        // still lists the SPA location for crawlers.
        if (route.includeInSitemap == true && _includeInSitemap(route)) {
          entries.add(
            SitemapEntry(loc: SafeUrl.parse('${baseUrl.value}${route.path}')),
          );
        }
        continue;
      }

      final paths = route.dynamicSegments.isNotEmpty
          ? DynamicSegments.expand({route.path: route.dynamicSegments})
          : <String>[route.path];

      for (final concretePath in paths) {
        final root = _withServiceWorker(
          _buildRoot(route, concretePath),
          enabled: assetsCopied,
        );
        final html = _serializer.serialize(root);

        final filePath = _filePath(outputDir, concretePath);
        final file = File(filePath);
        await file.parent.create(recursive: true);
        await file.writeAsString(html);
        pagesWritten++;

        final canonical = route.metadata?.canonical;
        if (_includeInSitemap(route)) {
          entries.add(
            SitemapEntry(
              loc: canonical ?? SafeUrl.parse('${baseUrl.value}$concretePath'),
            ),
          );
        }
      }
    }

    // Sitemap
    final sitemapOutput = await Sitemap.generate(
      _ListSource(entries),
      baseUrl: baseUrl,
    );
    for (final entry in sitemapOutput.files.entries) {
      await File('$outputDir/${entry.key}').writeAsString(entry.value);
    }

    // Robots: point crawlers at the generated sitemap.
    final robotsTxt = Robots.generate(
      rules: const [RobotsRule(userAgent: '*')],
      sitemaps: [SafeUrl.parse('${baseUrl.value}/sitemap.xml')],
    );
    await File('$outputDir/robots.txt').writeAsString(robotsTxt);

    if (assetsCopied) {
      await _copyAssets(outputDir);
    }

    return SsgResult(pagesWritten: pagesWritten, assetsCopied: assetsCopied);
  }

  bool _includeInSitemap(RouteEntry route) {
    if (route.includeInSitemap != null) {
      return route.includeInSitemap!;
    }
    if (route.noindex ?? false) {
      return false;
    }
    return !(route.metadata?.robots.noindex ?? false);
  }

  DocumentRootNode _buildRoot(RouteEntry route, String concretePath) {
    final builder = _builders[route.path];
    if (builder != null) {
      final built = builder(concretePath);
      if (built is DocumentRootNode) {
        return built;
      }
      return buildDocument(
        route.metadata ?? defaultSeoMeta(route),
        body: [built],
      );
    }
    return buildDocument(route.metadata ?? defaultSeoMeta(route));
  }

  /// Registers the service worker that caches the Flutter engine assets.
  /// The file is generated next to the pages, but without this snippet no
  /// browser ever installs it.
  DocumentRootNode _withServiceWorker(
    DocumentRootNode root, {
    required bool enabled,
  }) {
    if (!enabled) {
      return root;
    }
    return DocumentRootNode(
      head: root.head,
      lang: root.lang,
      body: [
        ...root.body,
        UnsafeHtmlNode.trusted(
          "<script>if('serviceWorker' in navigator){"
          "navigator.serviceWorker.register('/service-worker.js')"
          '}</script>',
        ),
      ],
    );
  }

  /// The first-party runtime files, written from the inline constants that
  /// are byte-identical to this package's `web/` sources (locked by test).
  /// The application's own `web/` host files (`index.html`,
  /// `flutter_bootstrap.js`, ...) are never touched - copying them would
  /// overwrite the generated pages.
  static const Map<String, String> _runtimeAssets = {
    'hydraline-dispatcher.js': jsDispatcher,
    'hydraline-island.js': jsCustomElement,
    'hydraline-virtual-views.js': jsVirtualViews,
    'service-worker.js': jsServiceWorker,
  };

  Future<void> _copyAssets(String outputDir) async {
    for (final asset in _runtimeAssets.entries) {
      await File('$outputDir/${asset.key}').writeAsString(asset.value);
    }
  }

  /// Writes clean URLs: `/product/espresso` becomes
  /// `<output>/product/espresso/index.html`, so a plain static host serves the
  /// same URL that the sitemap and canonical advertise. Rejects `.`/`..`
  /// segments so a hostile manifest cannot escape [outputDir].
  String _filePath(String outputDir, String routePath) {
    if (!routePath.startsWith('/')) {
      throw FormatException('route path must start with "/": $routePath');
    }
    final segments = <String>[];
    for (final raw in routePath.split('/')) {
      if (raw.isEmpty) {
        continue;
      }
      final decoded = Uri.decodeComponent(raw);
      if (decoded == '.' ||
          decoded == '..' ||
          decoded.contains('\\') ||
          decoded.contains('/')) {
        throw FormatException('unsafe route path: $routePath');
      }
      segments.add(decoded);
    }
    if (segments.isEmpty) {
      return '$outputDir/index.html';
    }
    final relative = segments.join('/');
    if (relative.endsWith('.html')) {
      return '$outputDir/$relative';
    }
    return '$outputDir/$relative/index.html';
  }

  /// Strips a trailing slash so `origin + path` never doubles the separator.
  static String _origin(String? baseUrl) {
    final base = baseUrl ?? 'https://localhost';
    return base.endsWith('/') ? base.substring(0, base.length - 1) : base;
  }
}

class _ListSource implements SitemapSource {
  _ListSource(this._entries);
  final List<SitemapEntry> _entries;

  @override
  Stream<SitemapEntry> entries() => Stream.fromIterable(_entries);
}

/// Expands dynamic segment patterns into concrete paths.
abstract final class DynamicSegments {
  /// [segments] maps a route pattern (e.g. `/blog/:category/:slug`) to its
  /// per-segment values. Every named segment is replaced by each of its
  /// values; multiple segments expand as a cartesian product in declaration
  /// order. Throws [ArgumentError] when a named segment has no values.
  static List<String> expand(Map<String, Map<String, List<String>>> segments) {
    final expanded = <String>[];
    for (final entry in segments.entries) {
      expanded.addAll(_expandPattern(entry.key, entry.value));
    }
    return expanded;
  }

  static List<String> _expandPattern(
    String pattern,
    Map<String, List<String>> values,
  ) {
    final parts = pattern.split('/');
    var paths = <List<String>>[parts];
    for (var i = 0; i < parts.length; i++) {
      if (!parts[i].startsWith(':')) {
        continue;
      }
      final name = parts[i].substring(1);
      final segmentValues = values[name];
      if (segmentValues == null || segmentValues.isEmpty) {
        throw ArgumentError.value(
          values,
          'segments',
          'no values for ":$name" in "$pattern"',
        );
      }
      paths = [
        for (final path in paths)
          for (final value in segmentValues) List.of(path)..[i] = value,
      ];
    }
    return [for (final path in paths) path.join('/')];
  }
}
