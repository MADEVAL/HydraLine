/// Route manifest: parses/emits the canonical `hydraline.routes.yaml` and
/// provides a Dart builder for the same model.
library;

import 'package:yaml/yaml.dart';

import 'escaping.dart' show SafeUrl;
import 'metadata.dart';

/// Render mode of a route (WebRouteRenderMode).
enum RouteMode { app, document, hybrid }

/// Content owner: Flutter widgets (surface A) or a pure-Dart builder (surface B).
sealed class ContentSource {
  const ContentSource();
}

/// Surface A: content extracted from route widgets at build time (SSG).
final class WidgetContent extends ContentSource {
  const WidgetContent([this.pageBuilderId]);

  final String? pageBuilderId;
}

/// Surface B: a pure-Dart `DocumentNode` builder (e.g. `BlogPostBuilder.new`).
final class DartBuilderContent extends ContentSource {
  const DartBuilderContent(this.builderId);

  final String builderId;
}

/// A single route entry.
class RouteEntry {
  const RouteEntry({
    required this.path,
    required this.mode,
    this.metadata,
    this.contentSource,
    this.dynamicSegments = const {},
    this.noindex,
    this.includeInSitemap,
  });

  final String path;
  final RouteMode mode;
  final SeoMeta? metadata;
  final ContentSource? contentSource;
  final Map<String, List<String>> dynamicSegments;

  /// Explicit `noindex` override; when null, `mode == app` implies noindex.
  final bool? noindex;

  /// Explicit sitemap inclusion; when null, `mode != app` is included.
  final bool? includeInSitemap;
}

/// The route manifest. YAML is primary; the Dart builder emits the same YAML.
abstract interface class RouteManifest {
  List<RouteEntry> get routes;

  /// Absolute site origin from `base_url`, used for generated absolute URLs
  /// (e.g. sitemap `loc` values). `null` when the YAML omits it.
  String? get baseUrl;

  /// Parses the canonical YAML.
  static RouteManifest parseYaml(String yaml) => _parseYaml(yaml);

  /// Programmatic construction (round-trips to YAML).
  static RouteManifestBuilder builder() => _RouteManifestBuilder();

  String toYaml();
}

/// Builder for a [RouteManifest].
abstract interface class RouteManifestBuilder {
  /// Sets the `version` field emitted by [RouteManifest.toYaml].
  RouteManifestBuilder version(String version);

  /// Sets the `base_url` exposed as [RouteManifest.baseUrl].
  RouteManifestBuilder baseUrl(String baseUrl);

  RouteManifestBuilder route(RouteEntry entry);
  RouteManifest build();
}

class _RouteManifestBuilder implements RouteManifestBuilder {
  final List<RouteEntry> _routes = [];
  String? _version;
  String? _baseUrl;

  @override
  RouteManifestBuilder version(String version) {
    _version = version;
    return this;
  }

  @override
  RouteManifestBuilder baseUrl(String baseUrl) {
    _baseUrl = baseUrl;
    return this;
  }

  @override
  RouteManifestBuilder route(RouteEntry entry) {
    _routes.add(entry);
    return this;
  }

  @override
  RouteManifest build() => _RouteManifest(
    List.unmodifiable(_routes),
    version: _version,
    baseUrl: _baseUrl,
  );
}

class _RouteManifest implements RouteManifest {
  const _RouteManifest(this.routes, {this.version, this.baseUrl});

  @override
  final List<RouteEntry> routes;

  final String? version;

  @override
  final String? baseUrl;

  @override
  String toYaml() {
    final out = StringBuffer();
    if (version != null) {
      out.writeln('version: ${_scalar(version!)}');
    }
    if (baseUrl != null) {
      out.writeln('base_url: ${_scalar(baseUrl!)}');
    }
    out.writeln('routes:');
    for (final route in routes) {
      out
        ..writeln('  - path: ${_scalar(route.path)}')
        ..writeln('    mode: ${_scalar(route.mode.name)}');
      final source = route.contentSource;
      if (source != null) {
        out.writeln('    content_source: ${_scalar(_encodeSource(source))}');
      }
      final metadata = route.metadata;
      if (metadata != null) {
        _writeMetadata(metadata, out);
      }
      if (route.dynamicSegments.isNotEmpty) {
        out.writeln('    dynamic_segments:');
        for (final entry in route.dynamicSegments.entries) {
          final values = entry.value.map(_scalar).join(', ');
          out.writeln('      ${entry.key}: [$values]');
        }
      }
      if (route.noindex != null) {
        out.writeln('    noindex: ${route.noindex}');
      }
      if (route.includeInSitemap != null) {
        out.writeln('    sitemap: ${route.includeInSitemap}');
      }
    }
    return out.toString();
  }

  void _writeMetadata(SeoMeta meta, StringSink out) {
    out
      ..writeln('    metadata:')
      ..writeln('      title: ${_scalar(meta.title)}');
    if (meta.description != null) {
      out.writeln('      description: ${_scalar(meta.description!)}');
    }
    if (meta.canonical != null) {
      out.writeln('      canonical: ${_scalar(meta.canonical!.value)}');
    }
    if (meta.lang != null) {
      out.writeln('      lang: ${_scalar(meta.lang!)}');
    }
    if (meta.charset != 'utf-8') {
      out.writeln('      charset: ${_scalar(meta.charset)}');
    }
    if (meta.viewport != 'width=device-width, initial-scale=1') {
      out.writeln('      viewport: ${_scalar(meta.viewport)}');
    }
    if (meta.robots.noindex || meta.robots.nofollow) {
      out
        ..writeln('      robots:')
        ..writeln('        noindex: ${meta.robots.noindex}')
        ..writeln('        nofollow: ${meta.robots.nofollow}');
    }
    final openGraph = meta.openGraph;
    if (openGraph != null) {
      out.writeln('      open_graph:');
      _writeString(out, 'title', openGraph.title);
      _writeString(out, 'description', openGraph.description);
      _writeString(out, 'type', openGraph.type);
      _writeString(out, 'url', openGraph.url?.value);
      _writeString(out, 'image', openGraph.image?.value);
      _writeString(out, 'image_alt', openGraph.imageAlt);
      if (openGraph.imageWidth != null) {
        out.writeln('        image_width: ${openGraph.imageWidth}');
      }
      if (openGraph.imageHeight != null) {
        out.writeln('        image_height: ${openGraph.imageHeight}');
      }
      _writeString(out, 'image_secure_url', openGraph.imageSecureUrl?.value);
      _writeString(out, 'locale', openGraph.locale);
      _writeString(out, 'site_name', openGraph.siteName);
    }
    final twitter = meta.twitter;
    if (twitter != null) {
      out
        ..writeln('      twitter:')
        ..writeln('        card: ${_scalar(twitter.card.name)}');
      _writeString(out, 'title', twitter.title);
      _writeString(out, 'description', twitter.description);
      _writeString(out, 'image', twitter.image?.value);
      _writeString(out, 'site', twitter.site);
      _writeString(out, 'creator', twitter.creator);
    }
    if (meta.hreflang.isNotEmpty) {
      out.writeln('      hreflang:');
      for (final alternate in meta.hreflang) {
        out
          ..writeln('        - hreflang: ${_scalar(alternate.hreflang)}')
          ..writeln('          href: ${_scalar(alternate.href.value)}');
      }
    }
    if (meta.extraMeta.isNotEmpty) {
      out.writeln('      extra_meta:');
      for (final extra in meta.extraMeta) {
        out
          ..writeln('        - name: ${_scalar(extra.name)}')
          ..writeln('          content: ${_scalar(extra.content)}');
      }
    }
    if (meta.extraLinks.isNotEmpty) {
      out.writeln('      extra_links:');
      for (final extra in meta.extraLinks) {
        out
          ..writeln('        - rel: ${_scalar(extra.rel)}')
          ..writeln('          href: ${_scalar(extra.href.value)}');
      }
    }
  }

  void _writeString(StringSink out, String key, String? value) {
    if (value != null) {
      out.writeln('        $key: ${_scalar(value)}');
    }
  }
}

String _encodeSource(ContentSource source) => switch (source) {
  WidgetContent(:final pageBuilderId) =>
    pageBuilderId == null ? 'widget' : 'widget:$pageBuilderId',
  DartBuilderContent(:final builderId) => 'dart_builder:$builderId',
};

String _scalar(String value) {
  final escaped = value
      .replaceAll(r'\', r'\\')
      .replaceAll('"', r'\"')
      .replaceAll('\r', r'\r')
      .replaceAll('\n', r'\n')
      .replaceAll('\t', r'\t');
  return '"$escaped"';
}

bool? _asBool(Object? value, String field) {
  if (value == null) {
    return null;
  }
  if (value is bool) {
    return value;
  }
  throw FormatException('`$field` must be a boolean');
}

String? _asString(Object? value, String field) {
  if (value == null) {
    return null;
  }
  if (value is String) {
    return value;
  }
  throw FormatException('`$field` must be a string');
}

int? _asInt(Object? value, String field) {
  if (value == null) {
    return null;
  }
  if (value is int) {
    return value;
  }
  throw FormatException('`$field` must be an integer');
}

RouteManifest _parseYaml(String yaml) {
  final doc = loadYaml(yaml);
  if (doc is! YamlMap) {
    throw const FormatException('route manifest must be a YAML map');
  }
  final rawRoutes = doc['routes'];
  if (rawRoutes is! YamlList) {
    throw const FormatException('route manifest requires a `routes` list');
  }
  final routes = <RouteEntry>[];
  for (final raw in rawRoutes) {
    if (raw is! YamlMap) {
      throw const FormatException('each route must be a map');
    }
    routes.add(_parseRoute(raw));
  }
  return _RouteManifest(
    List.unmodifiable(routes),
    version: _asString(doc['version'], 'version'),
    baseUrl: _asString(doc['base_url'], 'base_url'),
  );
}

RouteEntry _parseRoute(YamlMap raw) {
  final path = raw['path'];
  if (path is! String) {
    throw const FormatException('route is missing a `path`');
  }
  final modeName = raw['mode'];
  if (modeName is! String) {
    throw const FormatException('route is missing a `mode`');
  }
  final mode = RouteMode.values.firstWhere(
    (m) => m.name == modeName,
    orElse: () => throw FormatException('unknown route mode: $modeName'),
  );

  final rawSegments = raw['dynamic_segments'];
  final dynamicSegments = <String, List<String>>{};
  if (rawSegments is YamlMap) {
    for (final entry in rawSegments.entries) {
      final values = entry.value;
      if (values is YamlList) {
        dynamicSegments[entry.key as String] = [
          for (final v in values) v.toString(),
        ];
      }
    }
  }

  return RouteEntry(
    path: path,
    mode: mode,
    contentSource: _parseSource(
      _asString(raw['content_source'], 'content_source'),
    ),
    metadata: _parseMetadata(raw['metadata']),
    dynamicSegments: dynamicSegments,
    noindex: _asBool(raw['noindex'], 'noindex'),
    includeInSitemap: _asBool(raw['sitemap'], 'sitemap'),
  );
}

ContentSource? _parseSource(String? value) {
  if (value == null) {
    return null;
  }
  if (value == 'widget') {
    return const WidgetContent();
  }
  if (value.startsWith('widget:')) {
    return WidgetContent(value.substring('widget:'.length));
  }
  if (value.startsWith('dart_builder:')) {
    return DartBuilderContent(value.substring('dart_builder:'.length));
  }
  throw FormatException('invalid content_source: $value');
}

SeoMeta? _parseMetadata(Object? raw) {
  if (raw == null) {
    return null;
  }
  if (raw is! YamlMap) {
    throw const FormatException('`metadata` must be a map');
  }
  final canonical = _asString(raw['canonical'], 'metadata.canonical');
  final robots = raw['robots'];
  return SeoMeta(
    title: _asString(raw['title'], 'metadata.title') ?? '',
    description: _asString(raw['description'], 'metadata.description'),
    canonical: canonical == null ? null : SafeUrl.parse(canonical),
    lang: _asString(raw['lang'], 'metadata.lang'),
    charset: _asString(raw['charset'], 'metadata.charset') ?? 'utf-8',
    viewport:
        _asString(raw['viewport'], 'metadata.viewport') ??
        'width=device-width, initial-scale=1',
    robots: robots is YamlMap
        ? RobotsDirectives(
            noindex:
                _asBool(robots['noindex'], 'metadata.robots.noindex') ?? false,
            nofollow:
                _asBool(robots['nofollow'], 'metadata.robots.nofollow') ??
                false,
          )
        : const RobotsDirectives(),
    openGraph: _parseOpenGraph(raw['open_graph']),
    twitter: _parseTwitterMap(raw['twitter']),
    hreflang: _parseHreflang(raw['hreflang']),
    extraMeta: _parseExtraMeta(raw['extra_meta']),
    extraLinks: _parseExtraLinks(raw['extra_links']),
  );
}

OpenGraph? _parseOpenGraph(Object? raw) {
  if (raw == null) {
    return null;
  }
  if (raw is! YamlMap) {
    throw const FormatException('`metadata.open_graph` must be a map');
  }
  SafeUrl? url(Object? value, String field) {
    final text = _asString(value, field);
    return text == null ? null : SafeUrl.parse(text);
  }

  return OpenGraph(
    title: _asString(raw['title'], 'open_graph.title'),
    description: _asString(raw['description'], 'open_graph.description'),
    type: _asString(raw['type'], 'open_graph.type'),
    url: url(raw['url'], 'open_graph.url'),
    image: url(raw['image'], 'open_graph.image'),
    imageAlt: _asString(raw['image_alt'], 'open_graph.image_alt'),
    imageWidth: _asInt(raw['image_width'], 'open_graph.image_width'),
    imageHeight: _asInt(raw['image_height'], 'open_graph.image_height'),
    imageSecureUrl: url(raw['image_secure_url'], 'open_graph.image_secure_url'),
    locale: _asString(raw['locale'], 'open_graph.locale'),
    siteName: _asString(raw['site_name'], 'open_graph.site_name'),
  );
}

TwitterCard? _parseTwitterMap(Object? raw) {
  if (raw == null) {
    return null;
  }
  if (raw is! YamlMap) {
    throw const FormatException('`metadata.twitter` must be a map');
  }
  final cardName = _asString(raw['card'], 'twitter.card');
  final card = TwitterCardType.values.firstWhere(
    (value) => value.name == cardName,
    orElse: () => throw FormatException('unknown twitter.card: $cardName'),
  );
  final image = _asString(raw['image'], 'twitter.image');
  return TwitterCard(
    card: card,
    title: _asString(raw['title'], 'twitter.title'),
    description: _asString(raw['description'], 'twitter.description'),
    image: image == null ? null : SafeUrl.parse(image),
    site: _asString(raw['site'], 'twitter.site'),
    creator: _asString(raw['creator'], 'twitter.creator'),
  );
}

List<HreflangAlternate> _parseHreflang(Object? raw) {
  if (raw == null) {
    return const [];
  }
  if (raw is! YamlList) {
    throw const FormatException('`metadata.hreflang` must be a list');
  }
  return [
    for (final item in raw)
      if (item is YamlMap)
        HreflangAlternate(
          hreflang:
              _asString(item['hreflang'], 'hreflang.hreflang') ??
              (throw const FormatException(
                '`hreflang` entries require a `hreflang` value',
              )),
          href: SafeUrl.parse(
            _asString(item['href'], 'hreflang.href') ??
                (throw const FormatException(
                  '`hreflang` entries require an `href` value',
                )),
          ),
        )
      else
        throw const FormatException('`hreflang` entries must be maps'),
  ];
}

List<({String name, String content})> _parseExtraMeta(Object? raw) {
  if (raw == null) {
    return const [];
  }
  if (raw is! YamlList) {
    throw const FormatException('`metadata.extra_meta` must be a list');
  }
  return [
    for (final item in raw)
      if (item is YamlMap)
        (
          name:
              _asString(item['name'], 'extra_meta.name') ??
              (throw const FormatException(
                '`extra_meta` entries require a `name` value',
              )),
          content:
              _asString(item['content'], 'extra_meta.content') ??
              (throw const FormatException(
                '`extra_meta` entries require a `content` value',
              )),
        )
      else
        throw const FormatException('`extra_meta` entries must be maps'),
  ];
}

List<({String rel, SafeUrl href})> _parseExtraLinks(Object? raw) {
  if (raw == null) {
    return const [];
  }
  if (raw is! YamlList) {
    throw const FormatException('`metadata.extra_links` must be a list');
  }
  return [
    for (final item in raw)
      if (item is YamlMap)
        (
          rel:
              _asString(item['rel'], 'extra_links.rel') ??
              (throw const FormatException(
                '`extra_links` entries require a `rel` value',
              )),
          href: SafeUrl.parse(
            _asString(item['href'], 'extra_links.href') ??
                (throw const FormatException(
                  '`extra_links` entries require an `href` value',
                )),
          ),
        )
      else
        throw const FormatException('`extra_links` entries must be maps'),
  ];
}
