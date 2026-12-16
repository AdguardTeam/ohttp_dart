import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ohttp_dart/src/adapters/http/content_encoding/gzip/gzip_decompressor.dart';
import 'package:ohttp_dart/src/exceptions.dart';
import 'package:test/test.dart';

Uint8List _gzip(String text) => Uint8List.fromList(gzip.encode(utf8.encode(text)));

void main() {
  group('GzipDecompressor', () {
    const decompressor = GzipDecompressor();

    test('matches gzip.decode', () {
      final body = _gzip('payload' * 1000);

      expect(decompressor.decompressWithLimit(body, 10 * 1024 * 1024), gzip.decode(body));
    });

    test('enforces the limit', () {
      final body = _gzip('payload' * 1000);

      expect(
        () => decompressor.decompressWithLimit(body, 16),
        throwsA(isA<OhttpSizeLimitException>().having((e) => e.limit, 'limit', 16)),
      );
    });

    test('accepts output exactly at the limit', () {
      final body = _gzip('payload');
      final decoded = gzip.decode(body);

      expect(decompressor.decompressWithLimit(body, decoded.length), decoded);
    });

    test('throws FormatException for malformed input', () {
      expect(
        () => decompressor.decompressWithLimit(Uint8List.fromList(<int>[1, 2, 3]), 1024),
        throwsFormatException,
      );
    });
  });
}
