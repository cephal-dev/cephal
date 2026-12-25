import 'dart:async';

import 'package:http/http.dart' as http;

/// Why a page could not be fetched.
enum FetchFailure {
  /// No answer: offline, a name that does not resolve, a timeout.
  network,

  /// The server answered with an error (403, 404, 500…).
  status,

  /// Not an HTML page (a PDF, an image, a video…).
  notHtml,

  /// Bigger than [PageFetcher.maxBytes].
  tooBig,
}

class FetchException implements Exception {
  FetchException(this.failure, [this.detail]);

  final FetchFailure failure;
  final String? detail;

  @override
  String toString() => 'FetchException(${failure.name}, $detail)';
}

/// The bytes of a page and where they came from.
class FetchedPage {
  FetchedPage(this.url, this.bytes, this.contentType);

  /// The address after redirects.
  final Uri url;
  final List<int> bytes;
  final String? contentType;
}

/// Downloads one web page (FR-9.8). The request goes to the page's own
/// site and nowhere else: no proxy, no reader service.
class PageFetcher {
  PageFetcher({http.Client? client, this.timeout = const Duration(seconds: 20)})
    : _client = client;

  final http.Client? _client;
  final Duration timeout;

  /// Pages above this are not read (5 MB).
  static const maxBytes = 5 * 1024 * 1024;
  static const _maxRedirects = 8;

  /// Says what it is: sites that fight bots answer a fake browser with an
  /// error (402, 403) more often than an honest reader.
  static const userAgent = 'Cephal (+https://github.com/cephal-dev/cephal)';

  Future<FetchedPage> fetch(Uri url) async {
    final client = _client ?? http.Client();
    try {
      return await _fetch(client, url).timeout(timeout);
    } on TimeoutException {
      throw FetchException(FetchFailure.network, 'timeout');
    } on FetchException {
      rethrow;
    } catch (e) {
      throw FetchException(FetchFailure.network, '$e');
    } finally {
      if (_client == null) client.close();
    }
  }

  Future<FetchedPage> _fetch(http.Client client, Uri url) async {
    var current = url;
    for (var hop = 0; hop <= _maxRedirects; hop++) {
      final request =
          http.Request('GET', current)
            ..followRedirects = false
            ..headers.addAll({
              'User-Agent': userAgent,
              'Accept': 'text/html,application/xhtml+xml;q=0.9,*/*;q=0.5',
              'Accept-Language': 'fr,en;q=0.8',
            });
      final response = await client.send(request);
      final status = response.statusCode;
      if (status >= 300 && status < 400) {
        final location = response.headers['location'];
        await response.stream.drain<void>();
        if (location == null) {
          throw FetchException(FetchFailure.status, '$status');
        }
        current = current.resolve(location);
        continue;
      }
      if (status != 200) {
        await response.stream.drain<void>();
        throw FetchException(FetchFailure.status, '$status');
      }
      final type = response.headers['content-type'];
      if (type != null &&
          !type.contains('html') &&
          !type.startsWith('text/plain')) {
        await response.stream.drain<void>();
        throw FetchException(FetchFailure.notHtml, type);
      }
      final length = response.contentLength;
      if (length != null && length > maxBytes) {
        await response.stream.drain<void>();
        throw FetchException(FetchFailure.tooBig, '$length');
      }
      final bytes = <int>[];
      await for (final chunk in response.stream) {
        bytes.addAll(chunk);
        if (bytes.length > maxBytes) {
          throw FetchException(FetchFailure.tooBig, '${bytes.length}');
        }
      }
      return FetchedPage(current, bytes, type);
    }
    throw FetchException(FetchFailure.status, 'too many redirects');
  }
}
