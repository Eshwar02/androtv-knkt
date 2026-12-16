import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tvremote/services/cast_media_server.dart';

void main() {
  test('infers content types for common media names and URLs', () {
    expect(inferMediaContentType('movie.mp4'), 'video/mp4');
    expect(
      inferMediaContentType('https://example.com/stream/index.m3u8?token=1'),
      'application/x-mpegURL',
    );
    expect(inferMediaContentType('/tmp/photo.JPEG'), 'image/jpeg');
    expect(inferMediaContentType('song.flac'), 'audio/flac');
    expect(inferMediaContentType('unknown'), 'video/mp4');
  });

  test('serves a file with range requests and rejects wrong paths', () async {
    final directory = await Directory.systemTemp.createTemp('cast_media_test');
    final bytes = List<int>.generate(100, (index) => index);
    final file = File('${directory.path}/clip.mp4');
    await file.writeAsBytes(bytes);
    final server = CastMediaServer();
    final client = HttpClient();

    try {
      final url = await server.serve(
        file: file,
        name: 'clip.mp4',
        contentType: 'video/mp4',
        host: '127.0.0.1',
      );

      final rangeRequest = await client.getUrl(Uri.parse(url));
      rangeRequest.headers.set(HttpHeaders.rangeHeader, 'bytes=10-19');
      final rangeResponse = await rangeRequest.close();
      expect(rangeResponse.statusCode, HttpStatus.partialContent);
      expect(
        rangeResponse.headers.value(HttpHeaders.contentRangeHeader),
        'bytes 10-19/100',
      );
      expect(
        rangeResponse.headers.contentType?.mimeType,
        'video/mp4',
      );
      final body = await rangeResponse.fold<List<int>>(
        [],
        (result, chunk) => result..addAll(chunk),
      );
      expect(body, bytes.sublist(10, 20));

      final headRequest = await client.headUrl(Uri.parse(url));
      final headResponse = await headRequest.close();
      expect(headResponse.statusCode, HttpStatus.ok);
      expect(headResponse.contentLength, 100);
      await headResponse.drain<void>();

      final invalidRange = await client.getUrl(Uri.parse(url));
      invalidRange.headers.set(HttpHeaders.rangeHeader, 'bytes=200-300');
      final invalidResponse = await invalidRange.close();
      expect(invalidResponse.statusCode, HttpStatus.requestedRangeNotSatisfiable);
      await invalidResponse.drain<void>();

      final notFound = await client.getUrl(
        Uri.parse('http://127.0.0.1:${server.port}/media/wrong/clip.mp4'),
      );
      final notFoundResponse = await notFound.close();
      expect(notFoundResponse.statusCode, HttpStatus.notFound);
      await notFoundResponse.drain<void>();
    } finally {
      client.close(force: true);
      await server.stop();
      await directory.delete(recursive: true);
    }
  });
}
