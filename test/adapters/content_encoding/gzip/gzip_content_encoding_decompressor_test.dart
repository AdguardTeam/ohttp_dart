import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ohttp_dart/src/adapters/http/content_encoding/gzip/gzip_content_coding_constants.dart';
import 'package:ohttp_dart/src/adapters/http/content_encoding/gzip/gzip_content_decompressor.dart';
import 'package:ohttp_dart/src/adapters/http/content_encoding/gzip/gzip_content_encoding_decompressor.dart';
import 'package:ohttp_dart/src/adapters/http/content_encoding/gzip/gzip_decompressor.dart';
import 'package:ohttp_dart/src/adapters/http/content_encoding/gzip/isolate_gzip_content_decompressor.dart';
import 'package:ohttp_dart/src/adapters/http/http_header_names.dart';
import 'package:ohttp_dart/src/exceptions.dart';
import 'package:ohttp_dart/src/ohttp_data.dart';
import 'package:test/test.dart';

/// Decompressor stub that records calls and returns a canned result.
class _RecordingDecompressor implements GzipContentDecompressor {
  final Uint8List? result;
  final Object? error;

  _RecordingDecompressor({this.result, this.error});

  final List<Uint8List> calls = <Uint8List>[];
  int disposeCalls = 0;

  @override
  Future<Uint8List> decompress(Uint8List gzipBytes) async {
    calls.add(gzipBytes);

    if (error != null) {
      throw error!;
    }

    return result ?? Uint8List(0);
  }

  @override
  Future<void> dispose() async {
    disposeCalls++;
  }
}

OhttpResponseData _response({
  required List<(String, String)> headers,
  Uint8List? body,
  int statusCode = 200,
}) => OhttpResponseData(
  statusCode: statusCode,
  headers: headers,
  body: body ?? Uint8List(0),
);

/// Stands in for a decompressor bug: an [Error], not a malformed payload.
class _ThrowingGzipDecompressor extends GzipDecompressor {
  const _ThrowingGzipDecompressor();

  @override
  Uint8List decompressWithLimit(Uint8List gzipBytes, int maxDecompressedBytes) =>
      throw StateError('simulated decompressor bug');
}

void main() {
  group('GzipContentEncodingDecompressor', () {
    test('returns the response unchanged when content-encoding is absent', () async {
      final contentDecompressor = _RecordingDecompressor();
      final decompressor = GzipContentEncodingDecompressor(gzipDecompressor: contentDecompressor);
      final response = _response(
        headers: const [(HttpHeaderNames.contentType, 'application/json')],
        body: Uint8List(3),
      );

      expect(await decompressor.decompress(response), same(response));
      expect(contentDecompressor.calls, isEmpty);
    });

    test('returns the response unchanged for identity', () async {
      final contentDecompressor = _RecordingDecompressor();
      final decompressor = GzipContentEncodingDecompressor(gzipDecompressor: contentDecompressor);
      final response = _response(headers: const [(HttpHeaderNames.contentEncoding, 'identity')]);

      expect(await decompressor.decompress(response), same(response));
      expect(contentDecompressor.calls, isEmpty);
    });

    test('treats an empty content-encoding value as absent', () async {
      final contentDecompressor = _RecordingDecompressor();
      final decompressor = GzipContentEncodingDecompressor(gzipDecompressor: contentDecompressor);
      final response = _response(headers: const [(HttpHeaderNames.contentEncoding, '')]);

      expect(await decompressor.decompress(response), same(response));
      expect(contentDecompressor.calls, isEmpty);
    });

    test('decompresses gzip and drops representation-specific headers', () async {
      final contentDecompressor = _RecordingDecompressor(result: Uint8List.fromList(<int>[1, 2, 3]));
      final decompressor = GzipContentEncodingDecompressor(gzipDecompressor: contentDecompressor);
      final response = _response(
        headers: const [
          (HttpHeaderNames.contentEncoding, GzipContentCodingConstants.gzip),
          (HttpHeaderNames.contentLength, '42'),
          (HttpHeaderNames.contentType, 'application/json'),
        ],
        body: Uint8List.fromList(<int>[9, 9]),
      );

      final decompressed = await decompressor.decompress(response);

      expect(decompressed.body, <int>[1, 2, 3]);
      expect(decompressed.statusCode, 200);
      expect(decompressed.headers, const [(HttpHeaderNames.contentType, 'application/json')]);
      expect(contentDecompressor.calls.single, <int>[9, 9]);
    });

    test('matches the coding name case-insensitively', () async {
      final contentDecompressor = _RecordingDecompressor(result: Uint8List.fromList(<int>[7]));
      final decompressor = GzipContentEncodingDecompressor(gzipDecompressor: contentDecompressor);
      final response = _response(headers: const [('Content-Encoding', 'GZip')], body: Uint8List(1));

      expect((await decompressor.decompress(response)).body, <int>[7]);
    });

    test('drops representation headers written in title case', () async {
      final contentDecompressor = _RecordingDecompressor(result: Uint8List.fromList(<int>[1, 2]));
      final decompressor = GzipContentEncodingDecompressor(gzipDecompressor: contentDecompressor);
      final response = _response(
        headers: const [
          ('Content-Encoding', GzipContentCodingConstants.gzip),
          ('Content-Length', '42'),
          ('Content-Type', 'application/json'),
        ],
        body: Uint8List(1),
      );

      final decompressed = await decompressor.decompress(response);

      expect(decompressed.headers, const [(HttpHeaderNames.contentType, 'application/json')]);
    });

    test('supports the legacy x-gzip alias', () async {
      final contentDecompressor = _RecordingDecompressor(result: Uint8List.fromList(<int>[8]));
      final decompressor = GzipContentEncodingDecompressor(gzipDecompressor: contentDecompressor);
      final response = _response(
        headers: const [(HttpHeaderNames.contentEncoding, GzipContentCodingConstants.xGzip)],
        body: Uint8List(1),
      );

      expect((await decompressor.decompress(response)).body, <int>[8]);
    });

    test('returns empty body without calling the decompressor when gzip body is empty', () async {
      final contentDecompressor = _RecordingDecompressor(result: Uint8List.fromList(<int>[1]));
      final decompressor = GzipContentEncodingDecompressor(gzipDecompressor: contentDecompressor);
      final response = _response(headers: const [(HttpHeaderNames.contentEncoding, GzipContentCodingConstants.gzip)]);

      final decompressed = await decompressor.decompress(response);

      expect(decompressed.body, isEmpty);
      expect(decompressed.headers, isEmpty);
      expect(contentDecompressor.calls, isEmpty);
    });

    test('passes an empty body with an unsupported coding through unchanged', () async {
      final contentDecompressor = _RecordingDecompressor();
      final decompressor = GzipContentEncodingDecompressor(gzipDecompressor: contentDecompressor);
      final response = _response(
        statusCode: 204,
        headers: const [
          (HttpHeaderNames.contentEncoding, 'br'),
          (HttpHeaderNames.contentLength, '0'),
        ],
      );

      expect(await decompressor.decompress(response), same(response));
      expect(contentDecompressor.calls, isEmpty);
    });

    test('passes an unsupported coding through unchanged', () async {
      final contentDecompressor = _RecordingDecompressor();
      final decompressor = GzipContentEncodingDecompressor(gzipDecompressor: contentDecompressor);
      final body = Uint8List.fromList(<int>[1, 2, 3]);
      final response = _response(
        headers: const [
          (HttpHeaderNames.contentEncoding, 'br'),
          (HttpHeaderNames.contentLength, '3'),
          (HttpHeaderNames.contentType, 'application/octet-stream'),
        ],
        body: body,
      );

      final decompressed = await decompressor.decompress(response);

      expect(decompressed.body, body);
      expect(decompressed.headers, const [
        (HttpHeaderNames.contentEncoding, 'br'),
        (HttpHeaderNames.contentLength, '3'),
        (HttpHeaderNames.contentType, 'application/octet-stream'),
      ]);
      expect(contentDecompressor.calls, isEmpty);
    });

    test('passes stacked codings through unchanged', () async {
      final contentDecompressor = _RecordingDecompressor();
      final decompressor = GzipContentEncodingDecompressor(gzipDecompressor: contentDecompressor);
      final response = _response(
        headers: const [(HttpHeaderNames.contentEncoding, 'gzip, identity')],
        body: Uint8List(1),
      );

      expect(await decompressor.decompress(response), same(response));
      expect(contentDecompressor.calls, isEmpty);
    });

    test('wraps decompressor FormatException into OhttpContentEncodingException', () async {
      final contentDecompressor = _RecordingDecompressor(error: const FormatException('bad stream'));
      final decompressor = GzipContentEncodingDecompressor(gzipDecompressor: contentDecompressor);
      final response = _response(
        headers: const [(HttpHeaderNames.contentEncoding, GzipContentCodingConstants.gzip)],
        body: Uint8List(2),
      );

      await expectLater(
        decompressor.decompress(response),
        throwsA(
          isA<OhttpContentEncodingException>()
              .having((e) => e.declaredContentCodings, 'codings', [GzipContentCodingConstants.gzip])
              .having((e) => e.cause, 'cause', isA<FormatException>()),
        ),
      );
    });

    test('does not report an internal decompressor bug as a malformed payload', () async {
      final contentDecompressor = IsolateGzipContentDecompressor(
        maxDecompressedBytes: GzipContentEncodingDecompressor.defaultMaxDecompressedBodyBytes,
        decompressor: const _ThrowingGzipDecompressor(),
      );
      addTearDown(contentDecompressor.dispose);

      final decompressor = GzipContentEncodingDecompressor(gzipDecompressor: contentDecompressor);
      final response = _response(
        headers: const [(HttpHeaderNames.contentEncoding, GzipContentCodingConstants.gzip)],
        body: Uint8List(2),
      );

      await expectLater(
        decompressor.decompress(response),
        throwsA(
          isA<OhttpContentEncodingException>()
              .having((e) => e.declaredContentCodings, 'declaredContentCodings', [GzipContentCodingConstants.gzip])
              .having((e) => e.cause, 'cause', isA<StateError>()),
        ),
      );
    });

    test('propagates OhttpSizeLimitException from the decompressor', () async {
      final contentDecompressor = _RecordingDecompressor(
        error: const OhttpSizeLimitException('too big', limit: 10, actualSize: 11),
      );
      final decompressor = GzipContentEncodingDecompressor(gzipDecompressor: contentDecompressor);
      final response = _response(
        headers: const [(HttpHeaderNames.contentEncoding, GzipContentCodingConstants.gzip)],
        body: Uint8List(2),
      );

      await expectLater(
        decompressor.decompress(response),
        throwsA(isA<OhttpSizeLimitException>().having((e) => e.limit, 'limit', 10)),
      );
    });

    test('propagates worker lifecycle errors unchanged', () async {
      final contentDecompressor = _RecordingDecompressor(
        error: OhttpContentEncodingException('worker died', declaredContentCodings: const []),
      );
      final decompressor = GzipContentEncodingDecompressor(gzipDecompressor: contentDecompressor);
      final response = _response(
        headers: const [(HttpHeaderNames.contentEncoding, GzipContentCodingConstants.gzip)],
        body: Uint8List(2),
      );

      await expectLater(
        decompressor.decompress(response),
        throwsA(
          isA<OhttpContentEncodingException>().having(
            (e) => e.declaredContentCodings,
            'declaredContentCodings',
            isEmpty,
          ),
        ),
      );
    });

    test('decompresses a real gzip payload end to end', () async {
      final plain = utf8.encode('{"items":[]}');
      final decompressor = GzipContentEncodingDecompressor();
      addTearDown(decompressor.dispose);

      final response = _response(
        headers: const [
          (HttpHeaderNames.contentEncoding, GzipContentCodingConstants.gzip),
          (HttpHeaderNames.contentLength, '30'),
        ],
        body: Uint8List.fromList(gzip.encode(plain)),
      );

      expect((await decompressor.decompress(response)).body, plain);
    });

    test('concurrent dispose calls all complete', () async {
      final decompressor = GzipContentEncodingDecompressor();

      expect(decompressor.isDisposed, isFalse);

      await Future.wait(<Future<void>>[decompressor.dispose(), decompressor.dispose()]);
      expect(decompressor.isDisposed, isTrue);
    });

    test('rejects decompression after disposal', () async {
      final decompressor = GzipContentEncodingDecompressor();
      await decompressor.dispose();

      final response = _response(
        headers: const [(HttpHeaderNames.contentEncoding, GzipContentCodingConstants.gzip)],
        body: Uint8List(2),
      );

      await expectLater(
        decompressor.decompress(response),
        throwsA(isA<OhttpContentEncodingException>()),
      );
    });

    test('disposes an injected body decompressor exactly once', () async {
      final injected = _RecordingDecompressor();
      final decompressor = GzipContentEncodingDecompressor(gzipDecompressor: injected);

      await decompressor.dispose();
      await decompressor.dispose();

      expect(injected.disposeCalls, 1);
    });
  });

  group('GzipContentEncodingDecompressor configuration', () {
    test('rejects a zero maxDecompressedBodyBytes', () {
      expect(
        () => GzipContentEncodingDecompressor(maxDecompressedBodyBytes: 0),
        throwsA(isA<OhttpConfigException>()),
      );
    });

    test('rejects a negative maxDecompressedBodyBytes', () {
      expect(
        () => GzipContentEncodingDecompressor(maxDecompressedBodyBytes: -1),
        throwsA(isA<OhttpConfigException>()),
      );
    });

    test('rejects a non-positive maxDecompressedBodyBytes even with an injected decompressor', () {
      expect(
        () => GzipContentEncodingDecompressor(
          gzipDecompressor: _RecordingDecompressor(),
          maxDecompressedBodyBytes: 0,
        ),
        throwsA(isA<OhttpConfigException>()),
      );
    });
  });
}
