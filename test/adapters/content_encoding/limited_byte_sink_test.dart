// ignore_for_file: close_sinks

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ohttp_dart/src/adapters/http/content_encoding/limited_byte_sink.dart';
import 'package:ohttp_dart/src/exceptions.dart';
import 'package:test/test.dart';

void main() {
  group('LimitedByteSink', () {
    test('passes bytes through unchanged', () {
      final sink = LimitedByteSink(1024)
        ..add(Uint8List.fromList(<int>[1, 2, 3]))
        ..close();

      expect(sink.takeBytes(), <int>[1, 2, 3]);
    });

    test('accepts exactly the limit', () {
      final sink = LimitedByteSink(3)
        ..add(Uint8List.fromList(<int>[1, 2, 3]))
        ..close();

      final bytes = sink.takeBytes();

      expect(bytes, hasLength(3));
      expect(bytes, <int>[1, 2, 3]);
    });

    test('throws at limit plus one', () {
      final sink = LimitedByteSink(3)..add(Uint8List.fromList(<int>[1, 2, 3]));

      expect(
        () => sink.add(Uint8List.fromList(<int>[4])),
        throwsA(
          isA<OhttpSizeLimitException>()
              .having((e) => e.limit, 'limit', 3)
              .having((e) => e.actualSize, 'actualSize', 4),
        ),
      );
    });

    test('throws for a single chunk larger than the limit', () {
      final sink = LimitedByteSink(2);

      expect(
        () => sink.add(Uint8List.fromList(<int>[1, 2, 3])),
        throwsA(isA<OhttpSizeLimitException>().having((e) => e.actualSize, 'actualSize', 3)),
      );
    });

    test('addSlice and add produce the same result', () {
      final viaAdd = LimitedByteSink(16)..add(Uint8List.fromList(<int>[1, 2, 3, 4, 5]));

      final viaSlice = LimitedByteSink(16);
      viaSlice.addSlice(Uint8List.fromList(<int>[9, 1, 2, 3, 4, 5, 8]), 1, 6, true);

      expect(viaSlice.takeBytes(), viaAdd.takeBytes());
    });

    test('keeps the collected bytes after close', () {
      // The gzip decompressor calls close() before the caller reads the result, so
      // close() must seal the sink without discarding what it collected.
      final sink = LimitedByteSink(8)
        ..add(Uint8List.fromList(<int>[1, 2]))
        ..close();

      expect(sink.takeBytes(), <int>[1, 2]);
    });

    test('takeBytes leaves the buffer empty', () {
      final sink = LimitedByteSink(8)..add(Uint8List.fromList(<int>[1, 2]));

      expect(sink.takeBytes(), <int>[1, 2]);
      expect(sink.takeBytes(), isEmpty);
    });

    test('takeBytes returns all chunks in order', () {
      final sink = LimitedByteSink(64)
        ..add(Uint8List.fromList(<int>[1, 2]))
        ..add(Uint8List.fromList(<int>[3]))
        ..add(Uint8List.fromList(<int>[4, 5]));

      expect(sink.takeBytes(), <int>[1, 2, 3, 4, 5]);
    });

    test('counts decompressed bytes as gzip output for a real payload', () {
      final payload = utf8.encode('hello world' * 100);
      final compressed = Uint8List.fromList(gzip.encode(payload));
      final sink = LimitedByteSink(payload.length);
      final conversion = gzip.decoder.startChunkedConversion(sink);
      conversion
        ..add(compressed)
        ..close();

      final decompressed = sink.takeBytes();

      expect(decompressed, hasLength(payload.length));
      expect(decompressed, payload);
    });
  });
}
