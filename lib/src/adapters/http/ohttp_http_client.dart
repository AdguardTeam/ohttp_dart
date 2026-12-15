import 'dart:async';

import 'package:http/http.dart';
import 'package:meta/meta.dart';

import 'package:ohttp_dart/src/bhttp_response_limits.dart';
import 'package:ohttp_dart/src/key_config_cache.dart';
import 'package:ohttp_dart/src/ohttp_constants.dart';
import 'package:ohttp_dart/src/ohttp_data.dart';
import 'package:ohttp_dart/src/ohttp_observer.dart';
import 'package:ohttp_dart/src/ohttp_session.dart';

import 'content_encoding/content_encoding_decompressor.dart';
import 'content_encoding/content_encoding_options.dart';
import 'content_encoding/gzip/gzip_content_coding_constants.dart';
import 'content_encoding/gzip/gzip_content_encoding_decompressor.dart';
import 'http_client_transport.dart';
import 'http_header_names.dart';

/// An [Client] that tunnels requests through an OHTTP relay.
///
/// Translates each [BaseRequest] into an [OhttpRequestData] and passes it
/// to [OhttpSession.send]. The response is converted back to a
/// [StreamedResponse] so that existing code written against the
/// [Client] interface can use OHTTP without modification.
///
/// The method, scheme, authority, and path are taken from [BaseRequest.url].
/// If the caller omits the `host` header it is synthesized from the URL;
/// an explicit `host` is passed through unchanged. Default ports (80 for
/// http, 443 for https) are omitted from the authority.
class OhttpHttpClient extends BaseClient {
  static const _defaultHttpPort = 80;
  static const _defaultHttpsPort = 443;

  static ClientException _closedException(Uri url) =>
      ClientException('HTTP request failed. Client is already closed.', url);

  final OhttpSession _session;
  final Client? _closeWith;
  final ContentEncodingOptions _contentEncodingOptions;
  final ContentEncodingDecompressor? _decompressor;

  /// Creates an OHTTP-aware HTTP client backed by [session].
  ///
  /// [close] is idempotent: the first call disposes the gzip decoder and closes
  /// [closeWith] when one is supplied, later calls do nothing. A [send] after
  /// [close] throws a [ClientException] instead of reaching [session].
  ///
  /// [contentEncodingOptions] defines the `accept-encoding` of the inner
  /// request and the gzip decoder created by this client for `content-encoding`
  /// response bodies.
  OhttpHttpClient({
    required OhttpSession session,
    Client? closeWith,
    ContentEncodingOptions contentEncodingOptions = const ContentEncodingOptions(),
  }) : _session = session,
       _closeWith = closeWith,
       _contentEncodingOptions = contentEncodingOptions,
       _decompressor = contentEncodingOptions.autoUncompress
           ? GzipContentEncodingDecompressor(
               maxDecompressedBodyBytes: contentEncodingOptions.maxDecompressedBodyBytes,
             )
           : null;

  /// Creates a fully wired [OhttpHttpClient] from raw parameters.
  ///
  /// The factory owns [client] — [close] closes it. For shared ownership,
  /// use the manual constructor instead.
  factory OhttpHttpClient.create({
    required Client client,
    required Uri keysUrl,
    required Uri relayUrl,
    OhttpObserver? observer,
    Duration? keyConfigCacheTtl,
    Duration fetchKeyConfigTimeout = OhttpConstants.defaultFetchKeyConfigTimeout,
    Duration postToRelayTimeout = OhttpConstants.defaultPostToRelayTimeout,
    bool retryOnRelayError = true,
    int maxEncryptedResponseBytes = OhttpConstants.defaultMaxEncryptedResponseBytes,
    BhttpResponseLimits decryptedResponseLimits = const BhttpResponseLimits(),
    ContentEncodingOptions contentEncodingOptions = const ContentEncodingOptions(),
  }) {
    final transport = HttpClientTransport(
      client: client,
      keysUrl: keysUrl,
      relayUrl: relayUrl,
      fetchKeyConfigTimeout: fetchKeyConfigTimeout,
      postToRelayTimeout: postToRelayTimeout,
    );
    final cache = KeyConfigCache(
      transport: transport,
      observer: observer,
      ttl: keyConfigCacheTtl,
    );
    final session = OhttpSession(
      transport: transport,
      cache: cache,
      observer: observer,
      retryOnRelayError: retryOnRelayError,
      maxEncryptedResponseBytes: maxEncryptedResponseBytes,
      decryptedResponseLimits: decryptedResponseLimits,
    );

    return OhttpHttpClient(
      session: session,
      closeWith: client,
      contentEncodingOptions: contentEncodingOptions,
    );
  }

  bool _closed = false;

  /// Whether the gzip decoder is disposed, or `null` when this client has none
  /// because [ContentEncodingOptions.autoUncompress] is `false`.
  @visibleForTesting
  bool? get isDecompressorDisposed => _decompressor?.isDisposed;

  @override
  Future<StreamedResponse> send(BaseRequest request) async {
    if (_closed) {
      throw _closedException(request.url);
    }

    final url = request.url;

    final headers = <(String, String)>[];
    final host = _buildHost(url);

    request.headers.forEach((name, value) => headers.add((name, value)));

    // `dart:io` injects `host` at the transport layer, which the encrypted
    // inner request never reaches. Fall back to the URL when it is missing.

    if (!request.headers.containsKey(HttpHeaderNames.host)) {
      headers.add((HttpHeaderNames.host, host));
    }

    if (_contentEncodingOptions.requestGzip && !request.headers.containsKey(HttpHeaderNames.acceptEncoding)) {
      headers.add((HttpHeaderNames.acceptEncoding, GzipContentCodingConstants.gzip));
    }

    final body = await request.finalize().toBytes();

    final requestData = OhttpRequestData(
      method: request.method,
      scheme: url.scheme,
      authority: host,
      path: _buildPath(url),
      headers: headers,
      body: body,
    );

    final responseData = await _session.send(requestData);

    if (_closed) {
      throw _closedException(url);
    }

    // Decompress the body per its content-encoding; a null decompressor leaves the response unchanged.
    final decompressedResponse = await _decompressor?.decompress(responseData) ?? responseData;

    return StreamedResponse(
      ByteStream.fromBytes(decompressedResponse.body),
      decompressedResponse.statusCode,
      contentLength: decompressedResponse.body.length,
      headers: {
        for (final (name, value) in decompressedResponse.headers) name: value,
      },
    );
  }

  @override
  void close() {
    if (_closed) {
      return;
    }

    _closed = true;
    _decompressor?.dispose();
    _closeWith?.close();
  }

  String _buildHost(Uri url) {
    if (url.hasPort && !_isDefaultPort(url.scheme, url.port)) {
      return '${url.host}:${url.port}';
    }

    return url.host;
  }

  bool _isDefaultPort(String scheme, int port) =>
      (scheme == 'http' && port == _defaultHttpPort) || (scheme == 'https' && port == _defaultHttpsPort);

  String _buildPath(Uri url) {
    final path = url.path.isEmpty ? '/' : url.path;
    if (url.hasQuery) {
      return '$path?${url.query}';
    }

    return path;
  }
}
