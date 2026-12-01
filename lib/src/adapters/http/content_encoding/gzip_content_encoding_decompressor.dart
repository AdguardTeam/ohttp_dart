import 'dart:typed_data';

import 'package:ohttp_dart/src/exceptions.dart';
import 'package:ohttp_dart/src/ohttp_data.dart';

import '../http_header_names.dart';
import 'content_encoding_decompressor.dart';
import 'gzip/gzip_content_coding_constants.dart';
import 'gzip/gzip_content_decompressor.dart';
import 'gzip/isolate_gzip_content_decompressor.dart';

/// Gzip-aware [ContentEncodingDecompressor] of the `package:http` adapter.
///
/// Decodes `gzip` and the legacy `x-gzip`; `identity` or a missing header means
/// no transformation, and the decoded response drops `content-encoding` and
/// `content-length`. Other or stacked codings throw
/// [OhttpContentEncodingException], as does malformed gzip input.
class GzipContentEncodingDecompressor implements ContentEncodingDecompressor {
  /// Default limit for a response body after gzip decompression.
  static const defaultMaxDecompressedBodyBytes = 20 * 1024 * 1024; // 20 MiB

  static List<String> _declaredCodings(List<(String, String)> headers) {
    final codings = <String>[];

    for (final (name, value) in headers) {
      if (name.toLowerCase() != HttpHeaderNames.contentEncoding) {
        continue;
      }

      for (final coding in value.split(',')) {
        final normalized = coding.trim().toLowerCase();

        if (normalized.isNotEmpty) {
          codings.add(normalized);
        }
      }
    }

    return codings;
  }

  /// Whether the only declared coding is `identity`, the synonym for "no
  /// encoding" (RFC 9110 §12.5.3).
  static bool _isIdentityOnly(List<String> codings) => codings.length == 1 && codings.single == 'identity';

  static bool _isGzip(String coding) =>
      coding == GzipContentCodingConstants.gzip || coding == GzipContentCodingConstants.xGzip;

  /// Returns [response] with [decodedBody], without the coded-body headers.
  static OhttpResponseData _responseWithDecodedBody(OhttpResponseData response, Uint8List decodedBody) {
    final headers = [
      for (final (name, value) in response.headers)
        if (!_isStaleAfterDecompression(name)) (name, value),
    ];

    return OhttpResponseData(
      statusCode: response.statusCode,
      headers: headers,
      body: decodedBody,
    );
  }

  /// Whether a field describes the coded body and is stale once decoded.
  ///
  /// `content-length` counts the octets of the coded body (RFC 9110 §8.6),
  /// so it no longer describes the decoded output.
  static bool _isStaleAfterDecompression(String name) {
    final normalized = name.toLowerCase();

    return normalized == HttpHeaderNames.contentEncoding || normalized == HttpHeaderNames.contentLength;
  }

  static void _validateMaxDecompressedBodyBytes(int value) {
    if (value <= 0) {
      throw OhttpConfigException(
        'maxDecompressedBodyBytes must be positive, got $value',
        stackTrace: StackTrace.current,
      );
    }
  }

  /// Decodes bodies with gzip, releasing the decompressor on [dispose].
  GzipContentEncodingDecompressor({
    GzipContentDecompressor? gzipDecompressor,
    int maxDecompressedBodyBytes = defaultMaxDecompressedBodyBytes,
  }) {
    _validateMaxDecompressedBodyBytes(maxDecompressedBodyBytes);

    _gzipDecompressor =
        gzipDecompressor ?? IsolateGzipContentDecompressor(maxDecompressedBytes: maxDecompressedBodyBytes);
  }

  late final GzipContentDecompressor _gzipDecompressor;

  /// Disposal started by [dispose], shared by every caller.
  Future<void>? _disposeFuture;

  @override
  bool get isDisposed => _disposeFuture != null;

  @override
  Future<OhttpResponseData> decompress(OhttpResponseData response) async {
    final declaredCodings = _declaredCodings(response.headers);

    if (declaredCodings.isEmpty || _isIdentityOnly(declaredCodings)) {
      return response;
    }

    // Nothing to decode: a coding can still be declared on a bodyless response.
    if (response.body.isEmpty) {
      return _responseWithDecodedBody(response, Uint8List(0));
    }

    if (declaredCodings.length != 1 || !_isGzip(declaredCodings.single)) {
      throw OhttpContentEncodingException(
        'Unsupported response content-encoding',
        declaredContentCodings: declaredCodings,
        stackTrace: StackTrace.current,
      );
    }

    try {
      final decompressedBody = await _gzipDecompressor.decompress(response.body);

      return _responseWithDecodedBody(response, decompressedBody);
    } on FormatException catch (error, stackTrace) {
      throw OhttpContentEncodingException(
        'Failed to decompress response body',
        declaredContentCodings: declaredCodings,
        cause: error,
        stackTrace: stackTrace,
      );
    }
  }

  @override
  Future<void> dispose() => _disposeFuture ??= _gzipDecompressor.dispose();
}
