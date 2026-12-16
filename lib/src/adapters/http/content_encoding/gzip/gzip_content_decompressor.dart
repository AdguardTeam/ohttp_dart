import 'dart:typed_data';

import 'package:ohttp_dart/src/exceptions.dart';

/// Decodes gzip-encoded HTTP response bodies.
abstract interface class GzipContentDecompressor {
  /// Inflates [gzipBytes] and returns the decompressed body.
  ///
  /// Implementations may enforce a size limit configured when they are
  /// created; throws [OhttpSizeLimitException] when that limit is exceeded.
  /// Malformed input that the decoder rejects throws [FormatException];
  /// truncated input may be returned partially inflated.
  Future<Uint8List> decompress(Uint8List gzipBytes);

  /// Releases held resources. Idempotent; [decompress] must not follow it.
  Future<void> dispose();
}
