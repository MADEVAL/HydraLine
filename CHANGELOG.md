# Changelog

All notable changes to the Hydraline monorepo. Per-package details live in
each package's own changelog:
[hydraline](packages/hydraline/CHANGELOG.md) ·
[hydraline_server](packages/hydraline_server/CHANGELOG.md) ·
[hydraline_flutter](packages/hydraline_flutter/CHANGELOG.md).

## 0.0.15

- Repository-wide audit fixes: cache isolation (`private` default, header-aware
  keys, `Vary`, single-flight, LRU), header-injection rejection, double-init
  guard for L1 islands, correct SSG URLs and sitemap flags, sealed `SafeUrl`,
  hardened `sanitizeHtml`, island runtime escaping, SEO dedup, CI slimmed to a
  local-first smoke check, coverage gate in `melos run test:coverage`.

## 0.0.8

- Cross-link banner at top of every package README: shows all three packages
  in the Hydraline toolkit with links to each other and the main GitHub repo.

## 0.0.7

- Updated CHANGELOGs referencing current version; better package descriptions
  with cross-links between hydraline / hydraline_server / hydraline_flutter.

## 0.0.6

- Publisher verification: homepage switched to verified domain `leonidov.dev`.

## 0.0.5

- Documentation overhaul: polished per-package READMEs, marketing-forward root
  README with comparison table and proof badges, updated getting-started and
  security docs, visual example README, Seo.section/Seo.list showcased in the
  example app.
- Install section with decision table, pub.dev links on all package badges.
- E2E expansion: directive coverage (`onVisible`/`onIdle`/`onMedia` +
  multi-island), a vanilla-islands (L1) suite in real Chrome, and a
  real-engine project (`melos run e2e:engine`) that builds the example with
  `flutter build web`, overlays the SSG output and verifies actual island
  hydration, interactivity (via the engine semantics tree), CLS measurement
  and the zero-overhead guarantee for document pages.
- SSR invariants test suite (anti-cloaking byte-identical bodies, ETag/304,
  HEAD, cache-key normalisation).
- Widget-extraction pipeline: adapter navigation + widget pump + seal + audit
  per route, making surface A (Seo.* widgets) symmetric with surface B
  (pure-Dart builders). Edge channel added to Playwright; coverage step in
  precommit.
- `hydraline` - `web/` mirrors for `vanilla-islands.js`/`htmx-glue.js`
  (byte-identity locked by test); accordion guards a `details` without a
  `summary`; `islandRuntime()` helper for injecting runtime script nodes.
- `hydraline_server` - SSR invariants: bot-vs-human body equality, etag
  revalidation, HEAD, cache-key normalisation all proven by tests.
- Example - hybrid pages wire the island runtime via `islandRuntime()`;
  `<base href="/">` anchors nested SSG paths for the Flutter loader.

## 0.0.4

Pre-production review follow-up: every confirmed finding from `REVIEW.md`
fixed and regression-tested (see per-package changelogs).

- `hydraline` - nested semantic sectioning in `SsgCollector`; `SafeUrl` rejects
  empty input; sitemap `lastmod` in UTC; hardened vanilla island runtime.
- `hydraline_server` - HEAD support; `DocumentBuilder` receives the matched
  route; cache byte cap; HTMX CRLF header validation; escaped Flutter-asset
  injection; unified redirects.
- `hydraline_flutter` - `Seo.section`/`Seo.list` emit real structure;
  `RouteAdapter.navigateToForExtraction` implemented; `IslandHost` error
  fallback; stale-while-revalidate service worker; dispatcher parks the
  bootstrap promise so engine failures never surface as unhandled rejections.
- Tooling - Playwright e2e harness in `e2e/` (`melos run e2e`, CI job): the
  shipped island runtime JS is exercised in real Chrome with a mocked Flutter
  engine (hydration directives, failure path, dehydrate, DSD, anti-CLS sizing,
  virtual views).

## 0.0.3

Second-pass review polish - every remaining finding from the follow-up review
fixed and regression-tested.

- `hydraline` - `RouteManifestBuilder.version/baseUrl` setters; island
  `data-state` validated via `IslandStateCodec`; `VanillaIslandNode.config`
  serialized as `data-config`; sitemap `'` escaped as `&#39;`; `issue_tracker`
  metadata.
- `hydraline_server` - trailing-slash route patterns match; `Http.redirect`
  preserves 303/307/308; app routes emit `nofollow`; cache key normalises
  query order; explicit 64-bit ETag mask; dead `delivery` parameter removed.
- `hydraline_flutter` - `Seo.image` skips the network fetch during SSG
  extraction; `SsgRunner`/`runSsgCli` adapter is optional; island runtime JS
  written only for actual flutter islands; `dehydrate` simplified.

## 0.0.2

- `hydraline_server` - dynamic-route builders are now invoked (pattern-keyed
  lookup), cache keys include the query string, request paths are
  canonicalised, 64-bit ETag with RFC 9110 `If-None-Match` handling,
  `Vary` header, cache API cleanup.
- `hydraline` - strict island spec validation, XML attribute escaping in
  sitemaps, robots.txt line-break validation, `data-size` island attribute,
  `RouteManifest.baseUrl`, audit CLI timeouts + non-2xx failures,
  dead `SerializerOptions` removed.
- `hydraline_flutter` - `Island` gained `kind`/`endpoint`, `Seo.link`
  navigates and exposes link semantics, `Seo.image` renders an image,
  multi-segment dynamic route expansion, sitemap uses the manifest
  `base_url`, runtime JS fixes (DSD fallback adoption, `:host` sizing,
  dehydrate race guard, re-wire guard), new pure-Dart
  `package:hydraline_flutter/build.dart` surface.
- Example - shared pure-Dart content builders feed both SSR and SSG;
  `dart run hydraline_example:build` emits full, audit-clean pages.
- Tooling - boundary scanner catches conditional import URIs; `melos run
  precommit` now includes the end-to-end SSG audit.

## 0.0.1

- Initial release
- `hydraline` - pure-Dart core: DocumentNode model, HTML serializer,
  SafeUrl escaping, SEO metadata, JSON-LD, sitemap, robots,
  route/island manifests, audit CLI, L0-L1 web assets
- `hydraline_server` - pure-Dart server: shelf/Dart Frog middleware,
  SSR streaming, bot-aware delivery, caching with ETag/304, automatic
  X-Robots-Tag, HTMX helpers, asset serving
- `hydraline_flutter` - Flutter package: Seo.* widgets, Island,
  HydraApp, IslandHost + IslandViewRegistry, SSG runner + CLI,
  DevTools, web runtime assets
