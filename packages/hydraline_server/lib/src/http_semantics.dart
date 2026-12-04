/// HTTP semantics: status codes, redirects, X-Robots-Tag and path
/// canonicalisation.
library;

import 'dart:convert';

import 'package:hydraline/hydraline.dart' show DocumentNode, HtmlSerializer;
import 'package:shelf/shelf.dart';

final RegExp _lineBreak = RegExp('[\r\n\u0000]');

/// Redirect marker thrown from a `DocumentBuilder` so the middleware can
/// produce a redirect without the builder creating a shelf `Response` directly
/// (keeping the builder pure from HTTP concerns).
class RedirectException implements Exception {
  const RedirectException(this.location, {this.status = 301});

  /// Marks content as permanently removed (HTTP 410 Gone).
  const RedirectException.gone() : this('', status: 410);

  final String location;
  final int status;
}

/// HTTP / status helper.
abstract final class Http {
  /// Redirect with the given status (301/302/303/307/308).
  ///
  /// [location] must be a single line: CR, LF and NUL are rejected so a
  /// crafted value cannot inject additional response headers. [status] must
  /// be a redirect status; anything else throws [ArgumentError].
  static Response redirect(String location, {int status = 301}) {
    if (location.isEmpty) {
      throw ArgumentError.value(location, 'location', 'must not be empty');
    }
    if (location.contains(_lineBreak)) {
      throw ArgumentError.value(
        location,
        'location',
        'must not contain line breaks or NUL',
      );
    }
    if (!_redirectStatuses.contains(status)) {
      throw ArgumentError.value(status, 'status', 'must be a 3xx redirect');
    }
    return switch (status) {
      301 => Response.movedPermanently(location),
      302 => Response.found(location),
      303 => Response.seeOther(location),
      _ => Response(status, headers: {'location': location}),
    };
  }

  static const Set<int> _redirectStatuses = {301, 302, 303, 307, 308};

  /// 404. Custom bodies get an explicit HTML content type (and `noindex`).
  static Response notFound({DocumentNode? body}) {
    if (body != null) {
      return Response(
        404,
        body: utf8.encode(HtmlSerializer().serialize(body)),
        headers: {
          'content-type': 'text/html; charset=utf-8',
          'x-robots-tag': 'noindex',
        },
      );
    }
    return Response.notFound('', headers: {'x-robots-tag': 'noindex'});
  }

  /// 410 Gone.
  static Response gone() =>
      Response(410, body: '', headers: {'x-robots-tag': 'noindex'});

  /// Attaches an `X-Robots-Tag` header to [base].
  static Response withRobots(
    Response base, {
    bool noindex = false,
    bool nofollow = false,
  }) {
    if (!noindex && !nofollow) {
      return base;
    }
    final values = [
      if (noindex) 'noindex',
      if (nofollow) 'nofollow',
    ].join(', ');
    return base.change(headers: {'x-robots-tag': values});
  }

  /// Canonicalises a path: normalises slashes, strips trailing slash, ensures
  /// leading slash.
  static String canonicalizePath(String path) {
    var clean = path.replaceAll(RegExp(r'/+'), '/');
    if (clean.length > 1 && clean.endsWith('/')) {
      clean = clean.substring(0, clean.length - 1);
    }
    if (!clean.startsWith('/')) {
      clean = '/$clean';
    }
    return clean;
  }
}
