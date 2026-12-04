/// Service Worker (pretty, branded).
///
/// Stale-while-revalidate for `main.dart.js` and `canvaskit.*` - warm visits
/// hydrate from cache in about one second while a background fetch refreshes
/// the cache for the next visit.
///
/// Kept byte-identical to `web/service-worker.js` (verified by test).
library;

const jsServiceWorker =
    r'''/*! ==========================================================================
 *  HYDRALINE - Service Worker
 *
 *  Caches the heavy Flutter engine assets (main.dart.js, canvaskit.*) with a
 *  stale-while-revalidate strategy: warm visits hydrate in about one second
 *  from cache, while a background fetch refreshes the cache so the next visit
 *  picks up a redeployed engine. Bump CACHE_NAME to force a full purge.
 *
 *  Part of the Hydraline project - MIT License
 *  https://github.com/MADEVAL/HydraLine
 * ========================================================================== */
var CACHE_NAME = 'hydraline-v1';

/* URL substrings identifying cacheable engine assets. */
var ENGINE_ASSETS = ['main.dart.js', 'canvaskit'];

self.addEventListener('install', function () {
  self.skipWaiting();
});

self.addEventListener('activate', function (event) {
  event.waitUntil(
    caches.keys().then(function (names) {
      return Promise.all(
        names.map(function (name) {
          /* Only purge caches owned by Hydraline; other apps on the same
           * origin may rely on their own caches. */
          return name.indexOf('hydraline-') === 0 && name !== CACHE_NAME
            ? caches.delete(name)
            : null;
        })
      );
    }).then(function () {
      return self.clients.claim();
    })
  );
});

self.addEventListener('fetch', function (event) {
  var url = event.request.url;
  var isEngineAsset = ENGINE_ASSETS.some(function (asset) {
    return url.indexOf(asset) > -1;
  });
  if (!isEngineAsset || event.request.method !== 'GET') {
    return;
  }
  event.respondWith(
    caches.open(CACHE_NAME).then(function (cache) {
      return cache.match(event.request).then(function (cached) {
        var network = fetch(event.request)
          .then(function (response) {
            /* Only complete 200 responses are cacheable; a 206 partial
             * response would poison later full reads. */
            if (response.status === 200) {
              var stored = cache.put(event.request, response.clone());
              return stored.catch(function () {}).then(function () {
                return response;
              });
            }
            return response;
          })
          .catch(function () {
            return cached || Response.error();
          });
        return cached || network;
      });
    })
  );
});
''';
