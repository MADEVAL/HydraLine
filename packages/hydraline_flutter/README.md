# hydraline_flutter

> Part of [**Hydraline**](https://github.com/MADEVAL/HydraLine) - real crawlable
> HTML for Flutter Web. Three packages, one toolkit.
>
> [`hydraline`](https://pub.dev/packages/hydraline)
> (core) ·
> [`hydraline_server`](https://pub.dev/packages/hydraline_server)
> (SSR) ·
> [`hydraline_flutter`](https://pub.dev/packages/hydraline_flutter)
> (widgets, you are here)

**Flutter package - Seo.* widgets, Island, IslandHost, SSG runner,
and the L2 web runtime.** Re-exports the web-safe `hydraline` core; SSG lives in
the separate `build.dart` library so the widget package stays web-compatible.

Add SEO to any existing Flutter Web app without touching your `main()` or
`MaterialApp`. `Seo.*` widgets render visually AND register semantic HTML.
Islands hydrate on scroll, click, idle - engine loads only when triggered.

[![pub](https://img.shields.io/pub/v/hydraline_flutter)](https://pub.dev/packages/hydraline_flutter)
[![e2e](https://img.shields.io/badge/e2e-Chrome%2026%20passed-brightgreen)](#)
[![CLS](https://img.shields.io/badge/CLS-%3C%200.01-blue)](#)
[![license](https://img.shields.io/badge/license-MIT-blue)](https://github.com/MADEVAL/HydraLine/blob/main/LICENSE)

## Why

Your Flutter Web app already works. You just need it to be **visible in Google**.
This package adds that without touching `main()` or `MaterialApp`.

- **Seo.* widgets - dual nature.** `Seo.heading`, `Seo.text`, `Seo.image`,
  `Seo.link`, `Seo.section` (emits `<main>`/`<nav>`/`<article>`), `Seo.list`
  (emits `<ol>`/`<ul>` + `<li>`) - each renders visually AND registers the
  corresponding semantic `DocumentNode`. One widget tree, real HTML output.
- **Islands - interactive Flutter, zero overhead.** `Island` zones with
  hydration directives (`onVisible`, `onIdle`, `onInteraction`, `onMedia`,
  `manual`). Props cross as JSON in `data-state`. One engine hosts N islands in
  N views. Pages without islands **never load** the Flutter engine - verified
  by the real-Chrome e2e suite.
- **Zero layout shift.** Islands reserve pixel dimensions via Declarative
  Shadow DOM. CLS < 0.01 - verified by the real-engine e2e suite.
- **SSG runner.** `dart run hydraline_flutter:build` - routes to static HTML +
  sitemap + robots + runtime JS in one command. Pure-Dart build surface for
  your own `bin/build.dart`.
- **Proven in real Chrome.** 21 Playwright runtime tests and 5 real-engine
  tests: CanvasKit boot, IslandHost mounting, semantics-tree interaction,
  service worker caching and CLS.
- **A11y.** Accessibility tree driven through the Flutter engine semantics
  placeholder, auto-activated for screen readers and test assertions.

## Scope

Use this package when an existing Flutter Web app needs semantic content,
islands or a static build. It does not replace `MaterialApp` or routing, and it
does not turn arbitrary widgets into HTML; use `Seo.*` on the routes that need
crawlable markup. SSG is available through `package:hydraline_flutter/build.dart`.

## What's inside

| Module | Description |
|---|---|
| `Seo.*` widgets | Self-registering: `Seo.head`, `Seo.heading`, `Seo.text`, `Seo.image`, `Seo.link`, `Seo.section` (emits `<main>`/`<nav>`/`<article>`/...), `Seo.list` (emits `<ol>`/`<ul>` + `<li>`) |
| `Island` | Declarative island zones: Flutter (`IslandType.flutter`), vanilla (`.vanilla`), HTMX (`.htmx`). Hydration directives: `onLoad`, `onIdle`, `onVisible`, `onInteraction`, `onMedia`, `manual` |
| `HydraApp` / `HydraScope` | InheritedWidget for `SsgCollector` access - widgets self-register during SSG extraction |
| `IslandMultiViewApp` / `IslandHost` | Multi-view runtime: one Flutter engine, one `FlutterView` per island. Deferred island factories (`loadLibrary()`) |
| `IslandViewRegistry` | View → island binding registry, populated from `addView()` `initialData` |
| `SsgRunner` / `runSsgCli()` | Build-time SSG: routes -> HTML + sitemap + robots + runtime JS -> `dist/`. Import from `build.dart` |
| `dart run hydraline_flutter:build` | CLI for metadata-only shells; use `runSsgCli` from your own `bin/build.dart` for full pages |
| `package:hydraline_flutter/build.dart` | Pure-Dart build surface - safe for VM executables |
| `RouteAdapter` / `GoRouterAdapter` / `Navigator2Adapter` | Router integration for widget extraction: `navigateToForExtraction()` drives `go_router.go()` per route; `Navigator2Adapter` records the current route |
| `SsgSandbox` | Build-time stubs (`MediaQuery`, `Directionality`, `Localizations`, `DefaultTextStyle`) for headless extraction |
| `SsgDevTools` | Island diagnostics: props size warnings, anti-CLS checks |
| `SsgDomDiff` | SSG-HTML vs hydrated DOM text-node divergence comparator |
| Web runtime (L2) | Pretty, branded JS kept byte-identical to `web/*.js` (locked by test): |
| | `<hydraline-island>` - Custom Element with Declarative Shadow DOM, `data-size` anti-CLS sizing, `ResizeObserver` for multi-view constraints |
| | `hydraline-dispatcher.js` - directive wiring (IntersectionObserver, idle callback, matchMedia), engine loading (once, on first trigger), `addView()` per island, `dehydrate()`, bootstrap rejection parking |
| | `hydraline-virtual-views.js` - tall-island segment observer: `segment-enter` / `segment-leave` events |
| | `service-worker.js` - stale-while-revalidate for warm visits, purges only old `hydraline-*` caches on `activate`, registered by the SSG output when Flutter islands are present |

## Zero-overhead guarantee

Pages without Flutter islands **never load the engine**. The L2 runtime
(CanvasKit, `main.dart.js`, `canvaskit/*`) is fetched only when an island
actually triggers. Document pages request zero engine bytes. Verified by the
real-engine e2e suite in Chrome.

## Quick start

```dart
import 'package:flutter/material.dart';
import 'package:hydraline_flutter/hydraline_flutter.dart';

class ProductPage extends StatelessWidget {
  const ProductPage({super.key});

  @override
  Widget build(BuildContext context) => HydraApp(
    child: Column(children: [
      Seo.head(SeoMeta(
        title: 'Espresso Machine',
        description: 'Compact 15-bar espresso machine.',
        openGraph: OpenGraph(
          type: 'product',
          image: SafeUrl.parse('https://shop.example/og.jpg'),
        ),
      )),
      Seo.heading('Espresso Machine', level: 1),
      Seo.section(role: SectionRole.main, children: [
        Seo.text('Real HTML. Real rankings.'),
        Seo.image('/img/espresso.jpg', alt: 'Espresso machine', width: 800, height: 600),
        Seo.list(ordered: false, items: [
          Seo.text('Feature one'),
          Seo.text('Feature two'),
        ]),
      ]),
      // Level 2: Flutter island - engine loads on scroll. Reserved size prevents CLS.
      Island(
        id: 'calculator',
        type: IslandType.flutter,
        directive: HydrationDirective.onVisible,
        props: const {'price': 249},
        width: 640, height: 320,
      ),
      // Level 1: vanilla accordion - no Flutter engine at all.
      Island(id: 'faq', type: IslandType.vanilla, kind: 'accordion'),
    ]),
  );
}
```

```bash
# Generate static HTML (SSG):
dart run hydraline_flutter:build hydraline.routes.yaml dist

# Full pages: import package:hydraline_flutter/build.dart and call runSsgCli
# from your bin/build.dart with builders - see ../../example/bin/build.dart.
```

## Proven

- **Flutter test suite** - widget extraction, SSG runner, island host, route adapter, zero-overhead
- **26 Playwright e2e tests** in real Chrome: all hydration directives, vanilla islands (accordion/tabs/carousel/theme/lazy/copy), failure paths, re-wire guard, dehydrate
- **5 real-engine e2e tests** (`melos run e2e:engine`): `flutter build web` + SSG overlay → Chrome verifies genuine CanvasKit boot, `IslandHost` mounting, calculator interaction via semantics tree, service worker caching, CLS < 0.01
- **Multi-view runtime**: one engine, N islands, N `FlutterView`s - each receives `{ islandId, state }` as `initialData`
- **Edge project** available in Playwright (`npx playwright test --project=edge`); the default suite runs Chrome

Runnable example:
[`example/lib/main.dart`](https://github.com/MADEVAL/HydraLine/blob/main/packages/hydraline_flutter/example/lib/main.dart)
- a product page with `Seo.*` widgets, `Seo.section`/`Seo.list`, L1/L2 islands,
and an `IslandHost` entry-point.

## Documentation

- [Flutter Widgets Guide](https://github.com/MADEVAL/HydraLine/blob/main/docs/flutter-widgets.md)
- [Architecture](https://github.com/MADEVAL/HydraLine/blob/main/docs/architecture.md) - islands, SSG pipeline, client runtime
- [Configuration](https://github.com/MADEVAL/HydraLine/blob/main/docs/configuration.md) - route manifest, island manifest
- [Security](https://github.com/MADEVAL/HydraLine/blob/main/docs/security.md) - SRI, sanitizer, CSP
- [Getting Started](https://github.com/MADEVAL/HydraLine/blob/main/docs/getting-started.md)

## License

MIT - [Yevhen Leonidov](https://leonidov.dev)
