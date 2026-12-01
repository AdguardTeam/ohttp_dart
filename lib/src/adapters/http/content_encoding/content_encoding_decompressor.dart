import 'package:ohttp_dart/src/ohttp_data.dart';

/// Decodes the body of an [OhttpResponseData] according to its
/// `content-encoding` field.

abstract interface class ContentEncodingDecompressor {
  /// Whether [dispose] has already run.
  bool get isDisposed;

  /// Returns [response] with its body decoded, or unchanged when no decoding is
  /// needed.
  Future<OhttpResponseData> decompress(OhttpResponseData response);

  /// Releases held resources. Idempotent; [decompress] must not follow it.
  Future<void> dispose();
}
