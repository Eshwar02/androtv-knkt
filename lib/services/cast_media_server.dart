import 'dart:async';
import 'dart:io';
import 'dart:math';

/// Infers a media MIME type from a URL path or file name.
String inferMediaContentType(String nameOrUrl) {
  var value = nameOrUrl;
  try {
    final uri = Uri.parse(nameOrUrl);
    if (uri.pathSegments.isNotEmpty) value = uri.pathSegments.last;
  } catch (_) {
    // Not a URL; treat as a plain path/name.
  }
  final dot = value.lastIndexOf('.');
  final extension = dot < 0 ? '' : value.substring(dot + 1).toLowerCase();
  return _contentTypes[extension] ?? 'video/mp4';
}

const _contentTypes = <String, String>{
  'mp4': 'video/mp4',
  'm4v': 'video/mp4',
  'webm': 'video/webm',
  'mkv': 'video/x-matroska',
  'mov': 'video/quicktime',
  'avi': 'video/x-msvideo',
  'm3u8': 'application/x-mpegURL',
  'mp3': 'audio/mpeg',
  'm4a': 'audio/mp4',
  'aac': 'audio/aac',
  'wav': 'audio/wav',
  'ogg': 'audio/ogg',
  'oga': 'audio/ogg',
  'flac': 'audio/flac',
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'png': 'image/png',
  'gif': 'image/gif',
  'webp': 'image/webp',
  'bmp': 'image/bmp',
};

/// Finds this phone's LAN IPv4 address that is most likely reachable by [targetHost].
Future<String> localAddressForHost(String targetHost) async {
  final interfaces = await NetworkInterface.list(
    type: InternetAddressType.IPv4,
    includeLoopback: false,
  );
  final addresses = <String>[];
  for (final interface in interfaces) {
    for (final address in interface.addresses) {
      if (!address.isLoopback && !address.isLinkLocal) {
        addresses.add(address.address);
      }
    }
  }
  if (addresses.isEmpty) return '127.0.0.1';

  final target = targetHost.split('.');
  if (target.length == 4) {
    for (final address in addresses) {
      final parts = address.split('.');
      if (parts.length == 4 &&
          parts[0] == target[0] &&
          parts[1] == target[1] &&
          parts[2] == target[2]) {
        return address;
      }
    }
  }
  return addresses.first;
}

/// Minimal HTTP server that exposes one phone media file to the Cast receiver.
///
/// Supports byte-range requests required by Chromecast media playback and
/// serves only the currently selected file.
class CastMediaServer {
  HttpServer? _server;
  File? _file;
  String? _name;
  String? _contentType;
  String? _token;
  int? _length;
  final _random = Random.secure();

  bool get isRunning => _server != null;
  int? get port => _server?.port;
  String? get fileName => _name;

  Future<String> serve({
    required File file,
    required String name,
    required String contentType,
    required String host,
  }) async {
    await stop();
    if (!await file.exists()) {
      throw const FileSystemException('Selected media file is no longer available.');
    }
    _file = file;
    _name = name.isEmpty ? file.uri.pathSegments.last : name;
    _contentType = contentType;
    _length = await file.length();
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    _token = bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

    final server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    _server = server;
    server.listen(_handleRequest, onError: (_) {});
    return urlFor(host);
  }

  String urlFor(String host) {
    final server = _server;
    if (server == null) throw StateError('Media server is not running.');
    return 'http://$host:${server.port}/media/$_token/'
        '${Uri.encodeComponent(_name ?? 'media')}';
  }

  Future<void> stop() async {
    final server = _server;
    _server = null;
    _file = null;
    _name = null;
    _contentType = null;
    _token = null;
    _length = null;
    if (server != null) await server.close(force: true);
  }

  Future<void> _handleRequest(HttpRequest request) async {
    final response = request.response;
    try {
      response.headers.set(HttpHeaders.accessControlAllowOriginHeader, '*');
      response.headers.set(
        HttpHeaders.accessControlAllowMethodsHeader,
        'GET, HEAD, OPTIONS',
      );
      response.headers.set(
        HttpHeaders.accessControlAllowHeadersHeader,
        'Range, Content-Type',
      );
      response.headers.set(
        HttpHeaders.accessControlExposeHeadersHeader,
        'Content-Range, Accept-Ranges, Content-Length',
      );
      if (request.method == 'OPTIONS') {
        response.statusCode = HttpStatus.noContent;
        await response.close();
        return;
      }
      final segments = request.uri.pathSegments;
      final file = _file;
      final length = _length;
      final token = _token;
      if (file == null ||
          length == null ||
          token == null ||
          segments.length != 3 ||
          segments[0] != 'media' ||
          segments[1] != token) {
        response.statusCode = HttpStatus.notFound;
        await response.close();
        return;
      }
      if (request.method != 'GET' && request.method != 'HEAD') {
        response.statusCode = HttpStatus.methodNotAllowed;
        response.headers.set(HttpHeaders.allowHeader, 'GET, HEAD');
        await response.close();
        return;
      }

      var start = 0;
      var end = length - 1;
      var partial = false;
      final rangeHeader = request.headers.value(HttpHeaders.rangeHeader);
      if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
        final range = rangeHeader.substring(6).split(',').first.trim();
        final dash = range.indexOf('-');
        if (dash < 0) {
          _sendRangeNotSatisfiable(response, length);
          await response.close();
          return;
        }
        final startText = range.substring(0, dash).trim();
        final endText = range.substring(dash + 1).trim();
        if (startText.isEmpty) {
          final suffix = int.tryParse(endText);
          if (suffix == null || suffix <= 0) {
            _sendRangeNotSatisfiable(response, length);
            await response.close();
            return;
          }
          start = max(0, length - suffix);
          end = length - 1;
        } else {
          final parsedStart = int.tryParse(startText);
          if (parsedStart == null || parsedStart < 0 || parsedStart >= length) {
            _sendRangeNotSatisfiable(response, length);
            await response.close();
            return;
          }
          start = parsedStart;
          if (endText.isNotEmpty) {
            final parsedEnd = int.tryParse(endText);
            if (parsedEnd == null || parsedEnd < start) {
              _sendRangeNotSatisfiable(response, length);
              await response.close();
              return;
            }
            end = min(parsedEnd, length - 1);
          }
        }
        partial = true;
      }

      final contentLength = length == 0 ? 0 : end - start + 1;
      response.statusCode = partial
          ? HttpStatus.partialContent
          : HttpStatus.ok;
      response.headers.set(HttpHeaders.contentTypeHeader, _contentType!);
      response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      response.headers.set(HttpHeaders.contentLengthHeader, contentLength);
      response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
      if (partial) {
        response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-$end/$length',
        );
      }
      if (request.method == 'HEAD' || contentLength == 0) {
        await response.close();
        return;
      }
      await response.addStream(file.openRead(start, end + 1));
      await response.close();
    } catch (_) {
      try {
        await response.close();
      } catch (_) {
        // Client already disconnected.
      }
    }
  }

  void _sendRangeNotSatisfiable(HttpResponse response, int length) {
    response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
    response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$length');
    response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
  }
}
