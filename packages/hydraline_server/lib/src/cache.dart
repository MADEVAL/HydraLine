/// Pluggable server-side HTML cache.
library;

import 'dart:convert';

/// Cache interface for server-rendered HTML.
abstract interface class HydralineCache {
  /// Creates the built-in [InMemoryCache]. [maxSize] bounds the number of
  /// entries (LRU eviction); [maxEntryBytes] rejects oversized pages.
  factory HydralineCache.inMemory({int maxSize, int? maxEntryBytes}) =
      InMemoryCache;

  Future<String?> get(String key);
  Future<void> set(String key, String html, {Duration? ttl});

  /// Removes a cached entry (no-op when absent). Use `hydralineCacheKey` to
  /// derive the key the middleware used for a request.
  Future<void> invalidate(String key);

  /// Removes every cached entry.
  Future<void> clear();
}

/// Simple in-memory LRU cache for development and low-traffic scenarios.
class InMemoryCache implements HydralineCache {
  InMemoryCache({this.maxSize = 500, this.maxEntryBytes});

  /// Maximum number of entries; the least recently used entry is evicted
  /// past this. A value `<= 0` disables storage.
  final int maxSize;

  /// Optional per-entry size cap in UTF-8 bytes. Entries that exceed it are
  /// not stored, bounding worst-case memory against a single oversized page.
  /// `null` disables the cap.
  final int? maxEntryBytes;

  final Map<String, _Entry> _store = {};

  @override
  Future<String?> get(String key) async {
    final entry = _store.remove(key);
    if (entry == null) {
      return null;
    }
    if (entry.expiresAt != null && DateTime.now().isAfter(entry.expiresAt!)) {
      return null;
    }
    // Re-insert to mark as most recently used.
    _store[key] = entry;
    return entry.html;
  }

  @override
  Future<void> set(String key, String html, {Duration? ttl}) async {
    if (maxSize <= 0) {
      return;
    }
    if (maxEntryBytes != null && utf8.encode(html).length > maxEntryBytes!) {
      _store.remove(key);
      return;
    }
    _store.remove(key);
    _store[key] = _Entry(html, ttl != null ? DateTime.now().add(ttl) : null);
    while (_store.length > maxSize) {
      _store.remove(_store.keys.first);
    }
  }

  @override
  Future<void> invalidate(String key) async {
    _store.remove(key);
  }

  @override
  Future<void> clear() async {
    _store.clear();
  }
}

class _Entry {
  const _Entry(this.html, this.expiresAt);

  final String html;
  final DateTime? expiresAt;
}
