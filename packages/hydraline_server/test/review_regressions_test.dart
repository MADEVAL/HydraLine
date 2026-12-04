import 'dart:async';

import 'package:hydraline/hydraline.dart';
import 'package:hydraline_server/hydraline_server.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

import '../tool/test_utils.dart';

const _manifest = '''
routes:
  - path: /
    mode: document
''';

Handler _handler({
  required Map<String, DocumentBuilder> builders,
  HydralineCache? cache,
  Duration? cacheTtl,
  bool publicCache = false,
  String manifest = _manifest,
}) => hydralineMiddleware(
  HydralineConfig(
    manifest: RouteManifest.parseYaml(manifest),
    builders: builders,
    cache: cache,
    cacheTtl: cacheTtl,
    publicCache: publicCache,
  ),
)((_) async => Response.notFound(''));

void main() {
  group('cache isolation', () {
    test('different cookies never share a cached page', () async {
      var builds = 0;
      final cache = HydralineCache.inMemory();
      final handler = _handler(
        cache: cache,
        builders: {
          '/': (request, _) {
            builds++;
            return DocumentRootNode(
              body: [
                ParagraphNode(
                  children: [
                    TextNode('user=${request.headers['cookie'] ?? 'anon'}'),
                  ],
                ),
              ],
            );
          },
        },
      );

      final a = await httpGet(handler, '/', headers: {'cookie': 'id=A'});
      final b = await httpGet(handler, '/', headers: {'cookie': 'id=B'});
      expect(await bodyOf(a), contains('user=id=A'));
      expect(await bodyOf(b), contains('user=id=B'));
      expect(builds, 2);
      expect(a.headers['cache-control'], isNull);
      expect(a.headers['vary'], contains('cookie'));
      expect(a.headers['vary'], contains('Accept-Encoding'));
    });

    test('Accept-Language is part of the key and Vary', () async {
      final handler = _handler(
        cache: HydralineCache.inMemory(),
        builders: {
          '/': (request, _) => DocumentRootNode(
            body: [
              ParagraphNode(
                children: [
                  TextNode('lang=${request.headers['accept-language']}'),
                ],
              ),
            ],
          ),
        },
      );

      final en = await httpGet(
        handler,
        '/',
        headers: {'accept-language': 'en'},
      );
      final ru = await httpGet(
        handler,
        '/',
        headers: {'accept-language': 'ru'},
      );
      expect(await bodyOf(en), contains('lang=en'));
      expect(await bodyOf(ru), contains('lang=ru'));
      expect(ru.headers['vary'], contains('accept-language'));
    });

    test('concurrent misses are single-flighted', () async {
      var builds = 0;
      final handler = _handler(
        cache: HydralineCache.inMemory(),
        builders: {
          '/': (_, _) async {
            builds++;
            await Future<void>.delayed(const Duration(milliseconds: 20));
            return const DocumentRootNode(body: []);
          },
        },
      );

      await Future.wait([
        httpGet(handler, '/'),
        httpGet(handler, '/'),
        httpGet(handler, '/'),
      ]);
      expect(builds, 1);
    });

    test('hydralineCacheKey invalidates the exact middleware entry', () async {
      var builds = 0;
      final cache = HydralineCache.inMemory();
      final handler = _handler(
        cache: cache,
        builders: {
          '/': (_, _) {
            builds++;
            return const DocumentRootNode(body: []);
          },
        },
      );
      final request = Request('GET', Uri.parse('http://localhost/?a=1'));
      await handler(request);
      await handler(request);
      expect(builds, 1);

      await cache.invalidate(hydralineCacheKey(request));
      await handler(request);
      expect(builds, 2);
    });
  });

  group('HTTP semantics', () {
    test('304 has no content-length and keeps the ETag', () async {
      final handler = _handler(
        cache: HydralineCache.inMemory(),
        builders: {'/': (_, _) => const DocumentRootNode(body: [])},
      );
      final first = await httpGet(handler, '/');
      final reval = await httpGet(
        handler,
        '/',
        headers: {'if-none-match': first.headers['etag']!},
      );
      expect(reval.statusCode, 304);
      expect(reval.headers['etag'], first.headers['etag']);
      expect(reval.contentLength, isNull);
    });

    test('If-None-Match * in a list revalidates', () async {
      final handler = _handler(
        cache: HydralineCache.inMemory(),
        builders: {'/': (_, _) => const DocumentRootNode(body: [])},
      );
      final response = await httpGet(
        handler,
        '/',
        headers: {'if-none-match': '*, "other"'},
      );
      expect(response.statusCode, 304);
    });

    test('HEAD keeps the GET content-length', () async {
      final handler = _handler(
        builders: {'/': (_, _) => const DocumentRootNode(body: [])},
      );
      final get = await httpGet(handler, '/');
      final head = await httpGet(handler, '/', method: 'HEAD');
      expect(head.statusCode, get.statusCode);
      expect(head.headers['content-length'], get.headers['content-length']);
    });

    test('Http.redirect rejects CRLF and non-3xx statuses', () {
      expect(
        () => Http.redirect('/x\r\nSet-Cookie: evil=1'),
        throwsArgumentError,
      );
      expect(() => Http.redirect(''), throwsArgumentError);
      expect(() => Http.redirect('/x', status: 200), throwsArgumentError);
      for (final status in [301, 302, 303, 307, 308]) {
        expect(Http.redirect('/x', status: status).statusCode, status);
      }
    });

    test('RedirectException getters expose location and status', () {
      const gone = RedirectException.gone();
      expect(gone.status, 410);
      expect(gone.location, '');
      const redirect = RedirectException('/moved', status: 302);
      expect(redirect.location, '/moved');
      expect(redirect.status, 302);
    });

    test('Http.gone carries noindex', () {
      final response = Http.gone();
      expect(response.statusCode, 410);
      expect(response.headers['x-robots-tag'], 'noindex');
    });

    test('plain notFound carries noindex', () {
      expect(Http.notFound().headers['x-robots-tag'], 'noindex');
    });

    test('custom 404 carries an HTML content type and noindex', () {
      final response = Http.notFound(
        body: const DocumentRootNode(body: [ParagraphNode(children: [])]),
      );
      expect(response.statusCode, 404);
      expect(response.headers['content-type'], contains('text/html'));
      expect(response.headers['x-robots-tag'], 'noindex');
    });

    test('default document route has no X-Robots-Tag', () async {
      final handler = _handler(
        builders: {'/': (_, _) => const DocumentRootNode(body: [])},
      );
      final response = await httpGet(handler, '/');
      expect(response.headers.containsKey('x-robots-tag'), isFalse);
    });
  });

  group('middleware configuration branches', () {
    test('custom cacheKeyBuilder controls the key', () async {
      var builds = 0;
      final handler = hydralineMiddleware(
        HydralineConfig(
          manifest: RouteManifest.parseYaml(_manifest),
          builders: {
            '/': (_, _) {
              builds++;
              return const DocumentRootNode(body: []);
            },
          },
          cache: HydralineCache.inMemory(),
          cacheKeyBuilder: (_) => 'fixed',
        ),
      )((_) async => Response.notFound(''));
      await handler(Request('GET', Uri.parse('http://localhost/?a=1')));
      await handler(Request('GET', Uri.parse('http://localhost/?b=2')));
      expect(builds, 1);
    });

    test(
      'bot matching handles a missing and an oversized User-Agent',
      () async {
        final handler = hydralineMiddleware(
          HydralineConfig(
            manifest: RouteManifest.parseYaml(_manifest),
            builders: {'/': (_, _) => const DocumentRootNode(body: [])},
            botUserAgentPattern: RegExp('Googlebot'),
          ),
        )((_) async => Response.notFound(''));
        expect((await httpGet(handler, '/')).statusCode, 200);
        final longUa = 'x' * 2000;
        expect(
          (await httpGet(
            handler,
            '/',
            headers: {'user-agent': longUa},
          )).statusCode,
          200,
        );
        expect(
          (await httpGet(
            handler,
            '/',
            headers: {'user-agent': 'Googlebot/2.1'},
          )).statusCode,
          200,
        );
      },
    );

    test(
      'a redirect thrown on a cached miss is returned, not cached',
      () async {
        final cache = HydralineCache.inMemory();
        final handler = hydralineMiddleware(
          HydralineConfig(
            manifest: RouteManifest.parseYaml(_manifest),
            builders: {
              '/': (_, _) =>
                  throw const RedirectException('/moved', status: 302),
            },
            cache: cache,
          ),
        )((_) async => Response.notFound(''));
        final response = await httpGet(handler, '/');
        expect(response.statusCode, 302);
        expect(response.headers['location'], '/moved');
      },
    );
  });

  group('route matching', () {
    test(
      'the most specific dynamic pattern wins, not manifest order',
      () async {
        const manifest = '''
routes:
  - path: /blog/:slug
    mode: document
  - path: /blog/:category/:slug
    mode: document
''';
        final handler = _handler(
          manifest: manifest,
          builders: {
            '/blog/:slug': (_, _) => const DocumentRootNode(
              body: [
                ParagraphNode(children: [TextNode('short')]),
              ],
            ),
            '/blog/:category/:slug': (_, _) => const DocumentRootNode(
              body: [
                ParagraphNode(children: [TextNode('specific')]),
              ],
            ),
          },
        );
        final response = await httpGet(handler, '/blog/tech/a');
        final body = await bodyOf(response);
        expect(body, contains('specific'));
        expect(body, isNot(contains('short')));
      },
    );
  });

  group('cache implementation', () {
    test('LRU evicts the least recently used entry', () async {
      final cache = InMemoryCache(maxSize: 2);
      await cache.set('a', '1');
      await cache.set('b', '2');
      expect(await cache.get('a'), '1');
      await cache.set('c', '3');
      expect(await cache.get('a'), '1');
      expect(await cache.get('b'), isNull);
      expect(await cache.get('c'), '3');
    });

    test('maxSize <= 0 disables storage instead of crashing', () async {
      final cache = InMemoryCache(maxSize: 0);
      await cache.set('k', 'v');
      expect(await cache.get('k'), isNull);
    });

    test('clear removes every entry', () async {
      final cache = HydralineCache.inMemory();
      await cache.set('a', '1');
      await cache.set('b', '2');
      await cache.clear();
      expect(await cache.get('a'), isNull);
      expect(await cache.get('b'), isNull);
    });

    test('maxEntryBytes counts UTF-8 bytes, not UTF-16 units', () async {
      final cache = InMemoryCache(maxEntryBytes: 4);
      // Four emoji = 4 UTF-16 units but 16 UTF-8 bytes.
      await cache.set('k', '😀😀😀😀');
      expect(await cache.get('k'), isNull);
    });

    test('the factory forwards maxEntryBytes', () async {
      final cache = HydralineCache.inMemory(maxEntryBytes: 2);
      await cache.set('k', 'abc');
      expect(await cache.get('k'), isNull);
    });
  });

  group('core asset handler', () {
    test('HEAD returns headers without a body', () async {
      final handler = Assets.serveCoreAssets(robotsTxt: 'User-agent: *\n');
      final response = await httpGet(handler, '/robots.txt', method: 'HEAD');
      expect(response.statusCode, 200);
      expect(response.headers['etag'], isNotNull);
      expect(response.headers['cache-control'], contains('max-age'));
      expect(await bodyOf(response), isEmpty);
    });

    test('POST is rejected with 405 and Allow', () async {
      final handler = Assets.serveCoreAssets();
      final response = await httpGet(handler, '/robots.txt', method: 'POST');
      expect(response.statusCode, 405);
      expect(response.headers['allow'], 'GET, HEAD');
    });

    test('assets expose an ETag and Cache-Control', () async {
      final handler = Assets.serveCoreAssets();
      final response = await httpGet(handler, '/vanilla-islands.js');
      expect(response.headers['etag'], matches(r'^"[0-9a-f]{16}"$'));
      expect(response.headers['cache-control'], 'public, max-age=3600');
    });
  });

  group('default metadata', () {
    test('humanises a dynamic route title', () {
      final meta = defaultMetadataForRoute(
        const RouteEntry(path: '/product/:id', mode: RouteMode.document),
      );
      expect(meta.title, 'Product');
      expect(meta.title, isNot(contains(':')));
    });
  });
}
