import 'gzip/gzip_content_encoding_decompressor.dart';

/// Options for requesting and decoding supported content codings.
final class ContentEncodingOptions {
  /// Whether the adapter adds `accept-encoding: gzip` to the inner request.
  final bool requestGzip;

  /// Whether to decode gzip response bodies
  /// and remove their `content-encoding` and `content-length` headers.
  final bool autoUncompress;

  /// Limit for a response body after gzip decoding.
  final int maxDecompressedBodyBytes;

  /// Creates options to request and decode gzip.
  const ContentEncodingOptions({
    this.requestGzip = true,
    this.autoUncompress = true,
    this.maxDecompressedBodyBytes = GzipContentEncodingDecompressor.defaultMaxDecompressedBodyBytes,
  });
}
