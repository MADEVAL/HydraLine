import 'dart:convert';

import 'package:hydraline/hydraline.dart';
import 'package:test/test.dart';

const _serializer = HtmlSerializer();

class _ListSource implements SitemapSource {
  _ListSource(this._items);
  final List<SitemapEntry> _items;
  @override
  Stream<SitemapEntry> entries() => Stream.fromIterable(_items);
}

void main() {
  group('islandRuntime escaping', () {
    test('engineScript is a data attribute, not an inline script', () {
      final html = _serializer.serialize(
        DocumentRootNode(
          body: islandRuntime(engineScript: "x'});alert(1);//</script>"),
        ),
      );
      expect(html, contains('id="hydraline-config"'));
      expect(html, isNot(contains('<script>window.HYDRALINE_CONFIG')));
      expect(html, isNot(contains('alert(1);//</script>')));
      expect(html, contains('&lt;/script&gt;'));
    });

    test('SRI values are attribute escaped', () {
      final html = _serializer.serialize(
        DocumentRootNode(
          body: islandRuntime(
            islandElementIntegrity: 'sha384-" onload="alert(1)',
            dispatcherIntegrity: 'sha384-x',
          ),
        ),
      );
      expect(html, isNot(contains('onload="alert(1)"')));
      expect(html, contains('&quot;'));
    });
  });

  group('sanitizeHtml baseline', () {
    test('removes script src without a closing tag', () {
      expect(sanitizeHtml('<script src="x.js">'), isEmpty);
    });

    test('removes unquoted event handlers and svg/onload', () {
      expect(sanitizeHtml('<div onclick=alert(1)>x</div>'), '<div>x</div>');
      expect(sanitizeHtml('<svg/onload=alert(1)>x</svg>'), '<svg>x</svg>');
    });

    test('strips javascript: and data:text/html URLs', () {
      expect(sanitizeHtml('<a href="javascript:alert(1)">x</a>'), '<a>x</a>');
      expect(sanitizeHtml('<img src=data:text/html,<script>>'), '<img>');
    });

    test('removes iframe and object elements', () {
      expect(sanitizeHtml('a<iframe src="x"></iframe>b'), 'ab');
      expect(sanitizeHtml('<object data="x">fallback</object>'), '');
    });
  });

  group('collector dedup', () {
    test('identical text without a key is not dropped', () {
      final collector = SsgCollector('/')
        ..addText('Read more')
        ..addText('Read more');
      expect((collector.seal() as DocumentRootNode).body, hasLength(2));
    });

    test('an explicit key still deduplicates', () {
      final collector = SsgCollector('/')
        ..addText('Read more', key: 'cta')
        ..addText('Read more', key: 'cta');
      expect((collector.seal() as DocumentRootNode).body, hasLength(1));
    });
  });

  group('Sitemap', () {
    test('resolves relative loc values against baseUrl', () async {
      final out = await Sitemap.generate(
        _ListSource([SitemapEntry(loc: SafeUrl.parse('/about'))]),
        baseUrl: SafeUrl.parse('https://x.example'),
      );
      expect(
        out.files['sitemap.xml'],
        contains('<loc>https://x.example/about</loc>'),
      );
    });

    test('rejects NaN priorities', () async {
      await expectLater(
        Sitemap.generate(
          _ListSource([
            SitemapEntry(
              loc: SafeUrl.parse('https://x.example/a'),
              priority: double.nan,
            ),
          ]),
          baseUrl: SafeUrl.parse('https://x.example'),
        ),
        throwsArgumentError,
      );
    });

    test('splits by UTF-8 bytes, not UTF-16 units', () async {
      final out = await Sitemap.generate(
        _ListSource([
          for (var i = 0; i < 20; i++)
            SitemapEntry(loc: SafeUrl.parse('https://x.example/😀$i')),
        ]),
        baseUrl: SafeUrl.parse('https://x.example'),
        maxBytesPerFile: 380,
      );
      expect(out.isIndex, isTrue);
      for (final file in out.files.values) {
        expect(utf8.encode(file).length, lessThanOrEqualTo(380));
      }
    });
  });

  group('RouteManifest roundtrip', () {
    test('preserves Open Graph, Twitter, hreflang and extras', () {
      final manifest = RouteManifest.builder()
          .baseUrl('https://x.example')
          .route(
            RouteEntry(
              path: '/',
              mode: RouteMode.document,
              metadata: SeoMeta(
                title: 'Home',
                description: 'Desc',
                charset: 'utf-16',
                viewport: 'width=320',
                openGraph: OpenGraph(
                  title: 'OG',
                  image: SafeUrl.parse('https://x.example/i.png'),
                  imageWidth: 800,
                  siteName: 'Site',
                ),
                twitter: TwitterCard(
                  card: TwitterCardType.summaryLargeImage,
                  title: 'TW',
                  image: SafeUrl.parse('https://x.example/t.png'),
                ),
                hreflang: [
                  HreflangAlternate(
                    hreflang: 'en',
                    href: SafeUrl.parse('https://x.example/en'),
                  ),
                ],
                extraMeta: const [(name: 'theme-color', content: '#000')],
                extraLinks: [
                  (rel: 'preload', href: SafeUrl.parse('/font.woff2')),
                ],
              ),
            ),
          )
          .build();
      final parsed = RouteManifest.parseYaml(manifest.toYaml());
      final meta = parsed.routes.single.metadata!;
      expect(meta.charset, 'utf-16');
      expect(meta.viewport, 'width=320');
      expect(meta.openGraph!.title, 'OG');
      expect(meta.openGraph!.imageWidth, 800);
      expect(meta.openGraph!.siteName, 'Site');
      expect(meta.twitter!.card, TwitterCardType.summaryLargeImage);
      expect(meta.twitter!.title, 'TW');
      expect(meta.hreflang.single.hreflang, 'en');
      expect(meta.extraMeta.single.name, 'theme-color');
      expect(meta.extraLinks.single.rel, 'preload');
    });

    test('round-trips multi-line strings', () {
      const title = 'Line one\nLine two';
      final manifest = RouteManifest.builder()
          .route(
            const RouteEntry(
              path: '/',
              mode: RouteMode.document,
              metadata: SeoMeta(title: title),
            ),
          )
          .build();
      final parsed = RouteManifest.parseYaml(manifest.toYaml());
      expect(parsed.routes.single.metadata!.title, title);
    });

    test('a non-boolean sitemap raises FormatException, not TypeError', () {
      expect(
        () => RouteManifest.parseYaml(
          'routes:\n  - path: /\n    mode: document\n    sitemap: nope\n',
        ),
        throwsFormatException,
      );
    });
  });

  group('island state', () {
    test('rejects cycles instead of overflowing the stack', () {
      final list = <Object?>[];
      list.add(list);
      expect(
        () => IslandStateCodec.encode({'list': list}),
        throwsArgumentError,
      );
    });
  });

  group('CSP helper', () {
    test('rejects CRLF in extra directives', () {
      expect(
        () => Csp.recommendedHeaderValue(
          extraDirectives: ['img-src *\r\nSet-Cookie: x=1'],
        ),
        throwsArgumentError,
      );
    });
  });

  group('vanilla island bootstrap', () {
    test('serializer emits both selectors the runtime watches', () {
      final html = _serializer.serializeFragment(
        const VanillaIslandNode(
          id: 'acc',
          kind: 'accordion',
          children: [TextNode('x')],
        ),
      );
      expect(html, contains('data-island="accordion"'));
      expect(html, contains('data-island-level="vanilla"'));
      expect(vanillaIslandsJs, contains('seen.indexOf'));
    });
  });

  group('island render and style modes', () {
    const fallback = [
      ParagraphNode(children: [TextNode('fallback')]),
    ];

    test('skeletonOnly drops the semantic fallback', () {
      final html = _serializer.serializeFragment(
        const IslandPlaceholderNode(
          id: 'calc',
          renderMode: IslandRenderMode.skeletonOnly,
          fallback: fallback,
        ),
      );
      expect(html, isNot(contains('fallback')));
      expect(html, contains('data-render-mode="skeletonOnly"'));
    });

    test('ssr keeps the fallback in the shadow template', () {
      final html = _serializer.serializeFragment(
        const IslandPlaceholderNode(id: 'calc', fallback: fallback),
      );
      expect(html, contains('fallback'));
      expect(html, contains('<template shadowrootmode="open">'));
    });

    test('scoped style mode emits light-DOM styles instead of a template', () {
      final html = _serializer.serializeFragment(
        const IslandPlaceholderNode(
          id: 'calc',
          styleMode: IslandStyleMode.scoped,
          fallback: fallback,
        ),
      );
      expect(html, isNot(contains('<template shadowrootmode')));
      expect(html, contains('data-style-mode="scoped"'));
      expect(html, contains('hydraline-fallback'));
    });
  });

  group('virtual view segments', () {
    test('serialize as hydraline-island-segment', () {
      expect(
        _serializer.serializeFragment(
          const IslandSegmentNode(id: 'seg-1', children: [TextNode('part')]),
        ),
        '<hydraline-island-segment id="seg-1">part'
        '</hydraline-island-segment>',
      );
    });
  });
}
