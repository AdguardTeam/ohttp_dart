import 'dart:convert';
import 'dart:typed_data';

import 'package:ohttp_dart/src/exceptions.dart';

/// Collects bytes up to [limit] and throws [OhttpSizeLimitException] beyond it.
class LimitedByteSink extends ByteConversionSink {
  /// Maximum number of bytes to accept.
  final int limit;

  /// Creates a sink that accepts at most [limit] bytes.
  LimitedByteSink(this.limit);

  final BytesBuilder _out = BytesBuilder(copy: false);
  int _byteLength = 0;

  @override
  void add(List<int> chunk) {
    _byteLength += chunk.length;

    if (_byteLength > limit) {
      throw OhttpSizeLimitException(
        'Decompressed response body size exceeds limit',
        limit: limit,
        actualSize: _byteLength,
      );
    }

    _out.add(chunk);
  }

  @override
  void addSlice(List<int> chunk, int start, int end, bool isLast) {
    add(chunk.sublist(start, end));

    if (isLast) {
      close();
    }
  }

  /// Returns the collected bytes and leaves the buffer empty.
  Uint8List takeBytes() => _out.takeBytes();

  @override
  void close() {}
}
