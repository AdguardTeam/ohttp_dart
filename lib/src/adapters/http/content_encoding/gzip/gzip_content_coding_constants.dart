/// Content coding names handled by the gzip decompressor.
abstract final class GzipContentCodingConstants {
  /// The `gzip` content coding.
  static const gzip = 'gzip';

  /// The legacy `x-gzip` alias for [gzip] (RFC 9110 §8.4.1.3).
  static const xGzip = 'x-gzip';
}
