/// shelf middleware: route matching and server-rendered HTML delivery from a
/// pure-Dart [DocumentNode] tree.
library;

import 'dart:async';

import 'package:hydraline/hydraline.dart'
    show
        DocumentNode,
        DocumentRootNode,
        HtmlSerializer,
        RouteEntry,
        RouteManifest,
        RouteMode;
import 'package:shelf/shelf.dart';

import 'cache.dart' show HydralineCache;
import 'delivery.dart' show ResponseDelivery;
import 'http_semantics.dart' show Http, RedirectException;

/// The configuration for [hydralineMiddleware].
class HydralineConfig {
  const HydralineConfig({
    required this.manifest,
    this.builders = const {},
    this.cache,
    this.cacheTtl,
    this.botUserAgentPattern,
    this.publicCache = false,
    this.cacheKeyBuilder,
  });

  final RouteManifest manifest;

  /// Pure-Dart [DocumentNode] builders (surface B), keyed by the route path
  /// exactly as it appears in the manifest - including dynamic patterns such
  /// as `/product/:id`. The matched route's pattern selects the builder; the
  /// concrete request path is available on the [Request] passed to it.
  final Map<String, DocumentBuilder> builders;

  /// Optional server-side HTML cache. When set, rendered pages are stored
  /// per canonical path + query string **and the request headers the builder
  /// can observe** (Cookie, Authorization, Accept-Language, ...), responses
  /// carry an `ETag`, and `If-None-Match` revalidation returns
  /// `304 Not Modified`.
  ///
  /// The default cache key is deliberately conservative: it includes every
  /// request header except conditional/range/encoding negotiation headers.
  /// This prevents one user's personalised HTML from being served to another.
  final HydralineCache? cache;

  /// TTL for cached entries; also emitted on cacheable responses. The header
  /// is `private` unless [publicCache] is `true`.
  final Duration? cacheTtl;

  /// When `true`, cacheable responses advertise `Cache-Control: public`.
  /// Only enable this when the builder's output is the same for every user
  /// (no cookies, authorization, locale or other header-derived content).
  final bool publicCache;

  /// Overrides the default cache key. The callback receives the request and
  /// must return a key that captures every input the builder reads. Use this
  /// only when you have reviewed the builder for personalisation.
  final String Function(Request request)? cacheKeyBuilder;

  /// Pattern matching bot user agents. Read only by the transport layer, never
  /// by the builder. When null, chunked delivery is always used.
  final Pattern? botUserAgentPattern;
}

/// A pure-Dart function that builds a [DocumentNode] for a given request and
/// optional application data.
///
/// Anti-cloaking is a **contract**, not a sandbox: the builder receives the
/// full shelf [Request], so it *can* read `User-Agent` (and every other
/// header) if it chooses to. Hydraline's byte-identity test only proves that
/// compliant builders do not branch on it. Treat `User-Agent` as off limits.
///
/// The `data` argument carries the matched [RouteEntry] so builders can read
/// route metadata and the concrete path without re-parsing the request.
typedef DocumentBuilder =
    FutureOr<DocumentNode> Function(Request request, Object? data);

/// shelf middleware. For every request it:
/// 1. matches the path against the configured [RouteManifest];
/// 2. renders `document`/`hybrid` routes via the registered [DocumentBuilder],
///    or an empty page;
/// 3. passes `app` routes through to the inner handler (adding
///    `X-Robots-Tag: noindex` unless overridden);
/// 4. serves from [HydralineConfig.cache] with `ETag`/`304` support when a
///    cache is configured.
Middleware hydralineMiddleware(HydralineConfig config) {
  final delivery = const ResponseDelivery();
  final botPattern = config.botUserAgentPattern;
  final routes = [
    for (final route in config.manifest.routes)
      _CompiledRoute(
        route: route,
        path: Http.canonicalizePath(route.path),
        specificity: _specificity(Http.canonicalizePath(route.path)),
      ),
  ];
  final builders = config.builders;
  final cache = config.cache;
  final cacheTtl = config.cacheTtl;
  final publicCache = config.publicCache;
  final cacheKeyBuilder = config.cacheKeyBuilder;
  final inFlight = <String, Future<String>>{};

  return (Handler inner) {
    return (Request request) async {
      final response = await _dispatch(
        request,
        inner: inner,
        routes: routes,
        builders: builders,
        cache: cache,
        cacheTtl: cacheTtl,
        publicCache: publicCache,
        cacheKeyBuilder: cacheKeyBuilder,
        inFlight: inFlight,
        botPattern: botPattern,
        delivery: delivery,
      );
      if (request.method == 'HEAD') {
        return _headResponse(response);
      }
      return response;
    };
  };
}

/// HEAD mirrors GET's status and headers but has no body. The original
/// `content-length` is preserved (or removed when GET was chunked) instead of
/// being rewritten to `0`.
Response _headResponse(Response response) {
  final length = response.contentLength;
  final headers = Map<String, String>.of(response.headers)
    ..remove('content-length');
  if (length != null) {
    headers['content-length'] = '$length';
  }
  return Response(
    response.statusCode,
    body: const Stream<int>.empty(),
    headers: headers,
    context: response.context,
  );
}

Future<Response> _dispatch(
  Request request, {
  required Handler inner,
  required List<_CompiledRoute> routes,
  required Map<String, DocumentBuilder> builders,
  required HydralineCache? cache,
  required Duration? cacheTtl,
  required bool publicCache,
  required String Function(Request request)? cacheKeyBuilder,
  required Map<String, Future<String>> inFlight,
  required Pattern? botPattern,
  required ResponseDelivery delivery,
}) async {
  final path = Http.canonicalizePath(
    request.url.path.isEmpty ? '/' : '/${request.url.path}',
  );
  final match = _matchRoute(routes, path);

  if (match == null) {
    return Http.notFound();
  }

  switch (match.mode) {
    case RouteMode.app:
      final response = await inner(request);
      // App routes default to noindex unless explicitly overridden, and
      // honour nofollow from route metadata.
      final robots = match.metadata?.robots;
      return Http.withRobots(
        response,
        noindex: match.noindex ?? robots?.noindex ?? true,
        nofollow: robots?.nofollow ?? false,
      );
    case RouteMode.document:
    case RouteMode.hybrid:
      final robotsHeaders = _robotsHeaders(match);
      final builder = builders[match.path];

      if (cache != null) {
        final cacheKey =
            cacheKeyBuilder?.call(request) ?? hydralineCacheKey(request);
        final cached = await cache.get(cacheKey);
        final String html;
        if (cached != null) {
          html = cached;
        } else {
          // Single-flight: concurrent misses for the same key share one
          // render, so a burst cannot stampede the builder.
          final pending = inFlight[cacheKey];
          if (pending != null) {
            try {
              html = await pending;
            } on RedirectException catch (e) {
              return _redirectResponse(e);
            }
          } else {
            final future = _render(builder, request, match);
            inFlight[cacheKey] = future;
            try {
              html = await future;
            } on RedirectException catch (e) {
              return _redirectResponse(e);
            } finally {
              final _ = inFlight.remove(cacheKey);
            }
            await cache.set(cacheKey, html, ttl: cacheTtl);
          }
        }
        return _cachedResponse(
          request,
          html,
          cacheTtl,
          robotsHeaders,
          publicCache: publicCache,
        );
      }

      final DocumentNode root;
      try {
        root = await _buildRoot(builder, request, match);
      } on RedirectException catch (e) {
        return _redirectResponse(e);
      }

      if (_isBotRequest(request, botPattern)) {
        return delivery.buffered(root, headers: robotsHeaders);
      }
      return delivery.chunked(root, headers: robotsHeaders);
  }
}

Future<DocumentNode> _buildRoot(
  DocumentBuilder? builder,
  Request request,
  RouteEntry match,
) async {
  if (builder == null) {
    return const DocumentRootNode(body: []);
  }
  return builder(request, match);
}

Future<String> _render(
  DocumentBuilder? builder,
  Request request,
  RouteEntry match,
) async {
  final root = await _buildRoot(builder, request, match);
  return const HtmlSerializer().serialize(root);
}

/// Maps a [RedirectException] to a shelf [Response], sharing the semantic
/// helpers in [Http] so both redirect code paths behave identically.
Response _redirectResponse(RedirectException e) =>
    e.status == 410 ? Http.gone() : Http.redirect(e.location, status: e.status);

Map<String, String> _robotsHeaders(RouteEntry route) {
  final robots = route.metadata?.robots;
  final noindex = route.noindex ?? robots?.noindex ?? false;
  final nofollow = robots?.nofollow ?? false;
  if (!noindex && !nofollow) {
    return const {};
  }
  final values = [if (noindex) 'noindex', if (nofollow) 'nofollow'].join(', ');
  return {'x-robots-tag': values};
}

Response _cachedResponse(
  Request request,
  String html,
  Duration? cacheTtl,
  Map<String, String> robotsHeaders, {
  required bool publicCache,
}) {
  final etag = _etag(html);
  final headers = <String, String>{
    ...robotsHeaders,
    'etag': etag,
    'vary': _varyHeader(request),
    if (cacheTtl != null)
      'cache-control':
          '${publicCache ? 'public' : 'private'}, '
          'max-age=${cacheTtl.inSeconds}',
  };
  if (_ifNoneMatchContains(request.headers['if-none-match'], etag)) {
    // An empty stream (rather than an empty byte list) keeps shelf from
    // adding `content-length: 0`, which RFC 9110 forbids on 304.
    return Response(304, body: const Stream<int>.empty(), headers: headers);
  }
  return Response(
    200,
    body: html,
    headers: {'content-type': 'text/html; charset=utf-8', ...headers},
  );
}

/// Request headers that never influence the rendered body for caching
/// purposes: revalidation, range selection and transport negotiation.
const _cacheKeyIgnoredHeaders = {
  'if-none-match',
  'if-modified-since',
  'range',
  'accept-encoding',
  'connection',
  'transfer-encoding',
  'content-length',
};

/// The response depends on every request header the builder can read, so the
/// cache key and `Vary` list must include them (minus transport/conditional
/// headers). Without this a cookie or `Accept-Language` variant leaks across
/// users.
String _varyHeader(Request request) {
  final names =
      request.headers.keys
          .where(
            (name) => !_cacheKeyIgnoredHeaders.contains(name.toLowerCase()),
          )
          .toList()
        ..sort()
        ..add('Accept-Encoding');
  return names.join(', ');
}

String _cacheKeyWithHeaders(String pathQuery, Request request) {
  final entries =
      request.headers.entries
          .where(
            (entry) =>
                !_cacheKeyIgnoredHeaders.contains(entry.key.toLowerCase()),
          )
          .map((entry) => '${entry.key.toLowerCase()}:${entry.value}')
          .toList()
        ..sort();
  if (entries.isEmpty) {
    return pathQuery;
  }
  return '$pathQuery|${_etag(entries.join('\n'))}';
}

/// RFC 9110 `If-None-Match`: a comma-separated list of entity tags, each
/// optionally prefixed with the weak validator marker `W/`, or `*`.
bool _ifNoneMatchContains(String? headerValue, String etag) {
  if (headerValue == null) {
    return false;
  }
  var normalizedEtag = etag;
  while (normalizedEtag.startsWith('W/')) {
    normalizedEtag = normalizedEtag.substring(2);
  }
  for (final candidate in headerValue.split(',')) {
    var value = candidate.trim();
    if (value == '*') {
      return true;
    }
    while (value.startsWith('W/')) {
      value = value.substring(2);
    }
    if (value == normalizedEtag) {
      return true;
    }
  }
  return false;
}

/// Builds the default cache key for [request]: the canonical path plus a
/// canonicalised query string (keys and values sorted) so that `?a=1&b=2` and
/// `?b=2&a=1` share one entry, plus a fingerprint of every request header the
/// builder can observe. Exposed so applications can invalidate the exact key
/// the middleware used.
String hydralineCacheKey(Request request) {
  final path = Http.canonicalizePath(
    request.url.path.isEmpty ? '/' : '/${request.url.path}',
  );
  final params = request.url.queryParametersAll;
  final keys = params.keys.toList()..sort();
  final pairs = <String>[];
  for (final key in keys) {
    final values = [...params[key]!]..sort();
    for (final value in values) {
      pairs.add(
        '${Uri.encodeQueryComponent(key)}=${Uri.encodeQueryComponent(value)}',
      );
    }
  }
  final pathQuery = pairs.isEmpty ? path : '$path?${pairs.join('&')}';
  return _cacheKeyWithHeaders(pathQuery, request);
}

/// Deterministic 64-bit FNV-1a hash over the HTML - stable across process
/// restarts, formatted as 16 lowercase hex digits. Emitted as a **weak**
/// validator (`W/"..."`) because a downstream proxy may gzip the body, which
/// changes its bytes; a strong ETag would then validate a different payload.
String _etag(String html) {
  const mask = 0xFFFFFFFFFFFFFFFF;
  var hash = 0xcbf29ce484222325;
  for (final unit in html.codeUnits) {
    hash = (hash ^ unit) & mask;
    hash = (hash * 0x100000001b3) & mask;
  }
  final high = (hash >>> 32).toRadixString(16).padLeft(8, '0');
  final low = (hash & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0');
  return 'W/"$high$low"';
}

bool _isBotRequest(Request request, Pattern? botUserAgentPattern) {
  if (botUserAgentPattern == null) return false;
  final userAgent = request.headers['user-agent'];
  if (userAgent == null) return false;
  // Bound the input before running a caller-supplied pattern: a pathological
  // User-Agent must not turn a backtracking regex into a DoS.
  final bounded = userAgent.length > 512
      ? userAgent.substring(0, 512)
      : userAgent;
  return botUserAgentPattern.allMatches(bounded).isNotEmpty;
}

/// Returns the [RouteEntry] whose path matches [requestPath]. Supports exact
/// and prefix matching so `/blog/post-1` matches `/blog/:slug`. Route patterns
/// are canonicalised, so a trailing slash in the manifest still matches.
RouteEntry? _matchRoute(List<_CompiledRoute> routes, String requestPath) {
  _CompiledRoute? prefixMatch;
  var prefixScore = -1;
  for (final route in routes) {
    if (route.path == requestPath) {
      return route.route;
    }
    if (_isPrefixMatch(route.path, requestPath)) {
      // Prefer the pattern with the most static segments, then the longest
      // literal path, so `/blog/:category/:slug` wins over `/blog/:slug`
      // regardless of manifest order.
      if (route.specificity > prefixScore) {
        prefixScore = route.specificity;
        prefixMatch = route;
      }
    }
  }
  return prefixMatch?.route;
}

class _CompiledRoute {
  const _CompiledRoute({
    required this.route,
    required this.path,
    required this.specificity,
  });

  final RouteEntry route;
  final String path;
  final int specificity;
}

int _specificity(String pattern) {
  var staticChars = 0;
  var staticSegments = 0;
  for (final part in pattern.split('/')) {
    if (part.isEmpty || part.startsWith(':')) {
      continue;
    }
    staticSegments++;
    staticChars += part.length;
  }
  return staticSegments * 1000 + staticChars;
}

bool _isPrefixMatch(String pattern, String requestPath) {
  if (!pattern.contains(':')) {
    return false;
  }
  final parts = pattern.split('/');
  final actualParts = requestPath.split('/');
  if (parts.length != actualParts.length) {
    return false;
  }
  for (var i = 0; i < parts.length; i++) {
    if (parts[i].startsWith(':')) {
      continue;
    }
    if (parts[i] != actualParts[i]) {
      return false;
    }
  }
  return true;
}
