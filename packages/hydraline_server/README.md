# hydraline_server

> Part of [**Hydraline**](https://github.com/MADEVAL/HydraLine) - real crawlable
> HTML for Flutter Web. Three packages, one toolkit.
>
> [`hydraline`](https://pub.dev/packages/hydraline)
> (core) ·
> [`hydraline_server`](https://pub.dev/packages/hydraline_server)
> (SSR, you are here) ·
> [`hydraline_flutter`](https://pub.dev/packages/hydraline_flutter)
> (widgets)

**Pure-Dart SSR - streaming, caching, and HTMX helpers for
shelf and Dart Frog.** No Flutter dependency. Works on any Dart server.

Turn a `DocumentNode` tree into an HTTP response: real HTML in `view-source`
for crawlers, chunked streaming for humans, byte-identical bodies (anti-cloaking
by architecture). Add SEO to one route, keep the rest on your existing server.

[![pub](https://img.shields.io/pub/v/hydraline_server)](https://pub.dev/packages/hydraline_server)
[![tests](https://img.shields.io/badge/tests-107%20passed-brightgreen)](#)

## Why

SEO without a server is SSG-only - you ship static files. Add this package and
you get **server-side rendering**: the same `DocumentNode` tree streams from a
shelf/Dart Frog handler, with real HTTP semantics.

- **Anti-cloaking, verified.** Builders receive the request but must not
  branch on `User-Agent`; invariant tests prove bots and humans get
  byte-identical HTML bodies for compliant builders.
- **ETag, 304, cache-control.** Deterministic FNV-1a hash over rendered HTML,
  `If-None-Match` revalidation, configurable TTL, cache-key query normalisation.
- **Bot-aware transport.** Without a cache, buffered (Content-Length) for
  crawlers and chunked streaming for humans. With a cache, both get the cached
  buffered response. HEAD semantics, redirects (301/302/303/307/308/410),
  X-Robots-Tag per route type.
- **HTMX helpers.** First-class `HtmxResponse` with trigger/retarget/reswap
  headers, CRLF validation, fragment rendering, client-side redirect support.
- **Zero Flutter dependency.** Works on any Dart server, not just behind a
  Flutter Web app. Use it for API doc sites, landing pages, micro-frontends.

## What's inside

| Module | Description |
|---|---|
| `hydralineMiddleware()` | Route-matching shelf middleware - `document` / `hybrid` / `app` modes, builder dispatch, redirect handling |
| `HydralineConfig` | Configuration: manifest, builders, cache, TTL, bot UA pattern |
| `DocumentBuilder` | Builder typedef - receives `Request` + matched `RouteEntry` as `data`; must not branch on `User-Agent` |
| `ResponseDelivery` | Buffered (bots) and chunked streaming (users) from a `DocumentNode` tree |
| `HydralineCache` | Pluggable cache interface + `InMemoryCache` with configurable `maxSize` and `maxEntryBytes` byte cap |
| `Http` | Status helpers: `redirect()` (301/302/303/307/308), `notFound()`, `gone()`, `withRobots()`, path canonicalization |
| `RedirectException` | Redirect from inside a builder - `.gone()` (410) and custom status |
| `Htmx` / `HtmxResponse` | Fragment rendering, `HX-Trigger`, `HX-Retarget`, `HX-Reswap`, `HX-Redirect` with CRLF validation |
| `HtmxTrigger` | Trigger helper: bare event name or `{event: detail}` JSON |
| `Assets` | `robots.txt`, `sitemap.xml`, L0-L1 JS serving, Flutter asset injection with escaped `baseHref` |
| `DartFrogAdapter` | Drop-in adapter for Dart Frog servers |

## Automatic behaviours

- **HEAD handling** - same status + headers as GET, empty body
- **ETag / 304** - deterministic 64-bit FNV-1a hash over the rendered HTML, `If-None-Match` revalidation (RFC 9110)
- **Cache-Control / Vary** - `private, max-age` from TTL (opt into `public` with `publicCache: true`), `Vary` lists the request headers the builder can read plus `Accept-Encoding`
- **X-Robots-Tag** - `noindex` for `app` routes, `nofollow` from route metadata
- **Cache-key normalisation** - `?a=1&b=2` and `?b=2&a=1` share one entry
- **Bot-aware transport** - without a cache: buffered for a bot UA, chunked for humans; with a cache both use the cached buffered body
- **Anti-cloaking** - builders must not branch on `User-Agent`; byte-identical bodies are verified by invariant tests
- **HTMX header safety** - CRLF rejected at construction (response-splitting prevention)

## Quick start

```dart
import 'package:hydraline/hydraline.dart';
import 'package:hydraline_server/hydraline_server.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as io;

DocumentNode home(Request req, Object? data) => DocumentRootNode(
  head: buildHead(const SeoMeta(title: 'Home')),
  body: const [
    HeadingNode(level: 1, children: [TextNode('Home')]),
  ],
);

Future<void> main() async {
  final handler = const Pipeline()
      .addMiddleware(hydralineMiddleware(HydralineConfig(
        manifest: RouteManifest.builder()
            .route(const RouteEntry(path: '/', mode: RouteMode.document))
            .build(),
        builders: {'/': home},
        botUserAgentPattern: RegExp(r'Googlebot|bingbot'),
        cache: HydralineCache.inMemory(maxSize: 500),
        cacheTtl: const Duration(minutes: 5),
      )))
      .addHandler((req) => Response.ok('app shell'));

  // Asset endpoints: robots.txt, sitemap.xml, vanilla/htmx JS
  final assets = Assets.serveCoreAssets();

  await io.serve((req) {
    final path = req.url.path;
    if (path == 'robots.txt' || path == 'sitemap.xml' || path.endsWith('.js')) {
      return assets(req);
    }
    return handler(req);
  }, 'localhost', 8080);
}
```

```bash
curl -N http://localhost:8080/              # chunked streaming (humans)
curl -A Googlebot http://localhost:8080/    # buffered (bots) - same bytes
curl -I http://localhost:8080/              # HEAD → 200, etag, content-type
curl -H "If-None-Match: \"...\"" ...       # 304 Not Modified
```

## Proven

- **Server test suite** - route matching, cache lifecycle, ETag/304, HEAD, redirects, SSR invariants (anti-cloaking byte-identity), HTMX headers
- **SSR invariant suite**: bot vs human bodies are byte-identical - proven by test
- **Cache-key normalisation**: query-parameter ordering doesn't fragment the cache
- **HEAD semantics**: same status and headers as GET, empty body

Runnable example: [`example/main.dart`](example/main.dart) - SSR, streaming,
bot-aware delivery, caching and HTMX endpoint in one file.

## Documentation

- [Server Guide](../../docs/server.md) - full setup, streaming, HTMX, caching
- [Configuration](../../docs/configuration.md) - route manifest, SEO
- [Architecture](../../docs/architecture.md) - SSR flow, bot-aware delivery
- [Security](../../docs/security.md) - cloaking prevention, CSP, header injection
- [Getting Started](../../docs/getting-started.md)

## License

MIT - [Yevhen Leonidov](https://leonidov.dev)
