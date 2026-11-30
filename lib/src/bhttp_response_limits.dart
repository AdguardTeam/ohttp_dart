import 'ohttp_constants.dart';

/// Configuration for BHTTP response size limits to prevent resource exhaustion
/// from large messages (RFC 9292 §8).
/// Controls maximum allowed sizes for response headers and body.
class BhttpResponseLimits {
  /// Maximum total size of all response header fields in bytes.
  final int maxHeaderBytes;

  /// Maximum size of the response Content section in bytes.
  final int maxBodyBytes;

  /// Creates response limits with specified or default values.
  const BhttpResponseLimits({
    this.maxHeaderBytes = OhttpConstants.defaultMaxResponseHeaderBytes,
    this.maxBodyBytes = OhttpConstants.defaultMaxResponseBodyBytes,
  });
}
