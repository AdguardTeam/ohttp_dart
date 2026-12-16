import 'dart:io';
import 'dart:typed_data';

import 'package:ohttp_dart/src/exceptions.dart';

import '../limited_byte_sink.dart';

/// Gzip decompressor with a per-call output size limit.
class GzipDecompressor {
  /// Creates a gzip decompressor.
  const GzipDecompressor();

  /// Decompresses [gzipBytes], throwing [OhttpSizeLimitException] when the
  /// output exceeds [maxDecompressedBytes] and [FormatException] for malformed
  /// input.
  Uint8List decompressWithLimit(Uint8List gzipBytes, int maxDecompressedBytes) {
    final sink = LimitedByteSink(maxDecompressedBytes);
    final conversion = gzip.decoder.startChunkedConversion(sink);

    conversion
      ..add(gzipBytes)
      ..close();

    return sink.takeBytes();
  }
}
