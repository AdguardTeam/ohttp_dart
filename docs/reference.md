# Reference

Reference for the public API, configuration, errors, and the
repository's dependency and test setup. See
[`README.md`](../README.md) for an overview and quick start.

## Session

`OhttpSession.send` takes an `OhttpRequestData` and returns
`OhttpResponseData`:

```dart
final session = OhttpSession.withTransport(transport: transport);
final request = OhttpRequestData(
  method: 'GET',
  scheme: 'https',
  authority: 'target.example.com',
  path: '/api/data',
  headers: [('accept', 'application/json')],
);
final response = await session.send(request);
```

`authority` is the inner target host, not the relay URL; an invalid
authority throws `OhttpConfigException`.

## Client ownership

`OhttpHttpClient.create` takes an `http.Client` and owns it: `close()`
closes that client.

To keep ownership, build the client from a session and pass
`closeWith`:

```dart
final raw = http.Client();
final transport = HttpClientTransport(
  client: raw,
  keysUrl: Uri.parse('https://gateway.example.com/ohttp/config'),
  relayUrl: Uri.parse('https://relay.example.com/ohttp/relay'),
);
final session = OhttpSession.withTransport(transport: transport);
final client = OhttpHttpClient(session: session, closeWith: raw);
```

`close()` is idempotent. The first call disposes the client's gzip decoder
and closes `closeWith` when one was supplied; later calls do nothing. A
`send` after `close()` throws a `ClientException` instead of reaching the
session.

## Session configuration

```dart
final session = OhttpSession.withTransport(
  transport: transport,
  maxEncryptedResponseBytes: 32 * 1024 * 1024, // 32 MiB (default 16 MiB)
  keyConfigCacheTtl: Duration(minutes: 30),    // optional TTL override
  decryptedResponseLimits: BhttpResponseLimits(
    maxHeaderBytes: 32 * 1024,       // 32 KiB (default 16 KiB)
    maxBodyBytes: 20 * 1024 * 1024,  // 20 MiB (default 10 MiB)
  ),
);
```

`maxEncryptedResponseBytes` caps the encrypted body received from the
relay before decryption. `BhttpResponseLimits` caps the decrypted
headers and body. A body over either limit throws
`OhttpSizeLimitException`.

`retryOnRelayError` (default `true`) retries a request once after
`OhttpRelayException`: the cache is invalidated, a fresh key config is
fetched, and the request is re-sent.

### Key config cache TTL

`KeyConfigCache` resolves its TTL in this order, highest priority first:

1. Explicit `keyConfigCacheTtl` passed to `withTransport` (or `ttl` on
   `KeyConfigCache`).
2. Server `max-age` from the `Cache-Control` header.
3. `OhttpConstants.fallbackKeyConfigCacheTtl` (1 hour).

`no-cache` or `no-store` in the server response disables caching
(TTL = 0).

For full control over the cache, use the primary constructor:

```dart
final cache = KeyConfigCache(
  transport: transport,
  ttl: Duration(hours: 2),
);
final session = OhttpSession(
  transport: transport,
  cache: cache,
  maxEncryptedResponseBytes: 32 * 1024 * 1024,
);
```

## Transport configuration

`HttpClientTransport` enforces HTTPS per RFC 9458 §1 and accepts
timeouts for both requests:

```dart
final transport = HttpClientTransport(
  client: httpClient,
  keysUrl: Uri.parse('https://gateway.example.com/ohttp/config'),
  relayUrl: Uri.parse('https://relay.example.com/ohttp/relay'),
  fetchKeyConfigTimeout: Duration(seconds: 10), // default 30s
  postToRelayTimeout: Duration(seconds: 15),    // default 30s
);
```

The transport sends the key config request to `keysUrl` and the
encapsulated request to `relayUrl`. The caller keeps ownership of the
`http.Client`.

For tests against non-HTTPS endpoints, such as `MockClient` with
`http://localhost`, use
`HttpClientTransport.insecureForTesting(...)`. It is marked
`@visibleForTesting` and must not be called from production code.

### Custom transport

Implement `OhttpTransport` to use any HTTP client, for example Dio:

```dart
class DioTransport implements OhttpTransport {
  @override
  Future<KeyConfigFetchResult> fetchKeyConfig() async {
    // GET the key config URL, throw OhttpGatewayException on non-2xx.
    // Return KeyConfigFetchResult(bytes: body, maxAge: parsedMaxAge).
  }

  @override
  Future<Uint8List> postToRelay(Uint8List body) async {
    // POST to the relay with Content-Type: message/ohttp-req.
    // Throw OhttpRelayException on non-2xx.
  }
}
```

### Content coding

`ContentEncodingOptions` controls the `package:http` adapter. It has no
effect on `OhttpSession` or on a custom transport.

```dart
final client = OhttpHttpClient.create(
  client: httpClient,
  keysUrl: Uri.parse('https://gateway.example.com/ohttp/config'),
  relayUrl: Uri.parse('https://relay.example.com/ohttp/relay'),
  contentEncodingOptions: const ContentEncodingOptions(
    requestGzip: true,                          // default
    autoUncompress: true,                       // default
    maxDecompressedBodyBytes: 8 * 1024 * 1024,  // 8 MiB (default 20 MiB)
  ),
);
```

- `requestGzip` adds `accept-encoding: gzip` to the inner request.
- `autoUncompress` decodes a gzip response body and drops its
  `content-encoding` and `content-length` headers.
- `maxDecompressedBodyBytes` caps the decoded body; exceeding it throws
  `OhttpSizeLimitException`.

The decoder accepts `gzip` and the legacy `x-gzip`; `identity` or a
missing header means no transformation. Any other or stacked coding is
returned unchanged, including its `content-encoding` and `content-length`.
A response without a body (`HEAD`, `204`, `304`, or a `200` with an empty
body) is returned unchanged too: nothing was decoded, so it keeps its
`content-encoding` and `content-length` headers.
Malformed gzip input throws `OhttpContentEncodingException`.

With `autoUncompress: false` the body arrives as the gateway sent it and
keeps its `content-encoding` and `content-length` headers.

## Errors

Every exception thrown by the library extends the sealed
`OhttpException`, so a single handler catches all library errors:

```dart
try {
  final response = await session.send(request);
} on OhttpException catch (e) {
  // All library errors land here
  print('OHTTP error: $e');
}
```

| Type | When |
| --- | --- |
| `OhttpConfigException` | Invalid request or URL configuration: non-HTTPS scheme, bad authority, or a negative limit |
| `OhttpKeyConfigException` | Structurally malformed KeyConfig binary data (too short, wrong lengths, trailing data) |
| `OhttpUnsupportedSuiteException` | The KeyConfig advertises only unsupported KEM, KDF, or AEAD identifiers |
| `OhttpGatewayException` | The gateway returned a non-2xx response to a key config request (`statusCode`; no cache invalidation, no retry) |
| `OhttpRelayException` | The relay returned a non-2xx response (`statusCode`; triggers cache invalidation and, by default, one retry) |
| `OhttpCryptoException` | AES-GCM or HPKE failure (`cause`) |
| `OhttpDecapsulationException` | OHTTP response decapsulation failed: response too short, or ciphertext too short for the GCM tag |
| `OhttpFormatException` | Malformed BHTTP data: wrong framing indicator, truncated fields, or invalid varint |
| `OhttpContentEncodingException` | A gzip body is malformed (`declaredContentCodings`, `cause`) |
| `OhttpDecompressorException` | The gzip decompressor could not run: its worker failed to start or exited, or it was disposed (`cause`) |
| `OhttpSizeLimitException` | Response or request exceeds a configured limit (`limit`, `actualSize`) |
| `OhttpNetworkException` | Network-level error: DNS failure, connection refused, and similar (`cause`) |
| `OhttpTimeoutException` | The HTTP request exceeded a configured timeout (`timeout`, optional `url`); a subclass of `OhttpNetworkException` |
| `OhttpRequestAbortedException` | Intentional client-side cancellation, such as `http.RequestAbortedException` (`cause`); a sibling of `OhttpNetworkException`, not a subtype, so an aborted request stays distinguishable from a network error |

## Architecture

The package exposes two entry points:

```text
package:ohttp_dart/ohttp_dart.dart   ← core (transport-agnostic)
package:ohttp_dart/http.dart         ← package:http adapter
```

The core defines the abstractions (`OhttpTransport`, `OhttpSession`,
`KeyConfigCache`) that any HTTP client can plug into. The `http.dart`
adapter provides `HttpClientTransport` and `OhttpHttpClient` for
consumers using `package:http`.

`OhttpSession` orchestrates the full pipeline: cache lookup → BHTTP
serialization → OHTTP encapsulation → transport call → decapsulation →
BHTTP parsing. Cache invalidation happens automatically on relay errors.
When `retryOnRelayError` is enabled (the default), a single automatic
retry is performed with a freshly fetched key config.

### Observer pattern

Sessions accept an optional `OhttpObserver` to receive lifecycle event
notifications:

```dart
class MyObserver extends OhttpObserver {
  @override
  void onKeyConfigFetched() => print('Key config fetched');

  @override
  void onKeyConfigCacheHit() => print('Using cached key config');

  @override
  void onPostToRelay() => print('Posting to relay');

  @override
  void onDecapsulationError(Type errorType) =>
      print('Decapsulation failed: $errorType');

  @override
  void onRelayError(int statusCode) => print('Relay error: $statusCode');

  @override
  void onCacheInvalidated() => print('Cache invalidated');

  @override
  void onEncapsulationError(Type errorType) =>
      print('Encapsulation failed: $errorType');

  @override
  void onRelayRetry() => print('Retrying after relay error');

  @override
  void onRoundTripCompleted(Duration elapsed) =>
      print('Round trip completed in $elapsed');

  @override
  void onRequestAborted(OhttpRequestStage stage) =>
      print('Request aborted during $stage');
}

final session = OhttpSession.withTransport(
  transport: transport,
  observer: MyObserver(),
);
```

Observer methods have no-op defaults, so you override only the events
you need. Observer errors are suppressed via `notifySafe()` and never
affect the OHTTP pipeline. Callbacks receive only safe metadata: an
error `Type`, an HTTP status code, a stage, or an elapsed duration.

### Layers

| Layer | Responsibility |
| --- | --- |
| Entry points | Public exports only |
| Adapter | `package:http` client, transport, content coding |
| Orchestration | Session pipeline, cache, observer, transport contract |
| Protocol core | OHTTP, HPKE, BHTTP, constants, exceptions |
| Primitives | Pure Dart crypto from `cryptography` |

Dependencies point toward the protocol core. The core has no knowledge
of `package:http`; only `lib/src/adapters/http/**` imports it.

## Dependencies

Runtime dependencies are pinned to exact versions, without caret
ranges.

| Package | Version | Purpose |
| --- | --- | --- |
| `cryptography` | 2.9.0 | Pure Dart crypto primitives: X25519, HMAC, AES-GCM |
| `http` | 1.6.0 | HTTP client used by the `package:http` adapter |
| `meta` | 1.17.0 | Annotations, such as `@visibleForTesting` |

Development dependencies: `test` 1.25.6, `kiri_check` 1.3.1
(property-based testing), `lints` 3.0.0.

The example app adds the Flutter SDK, `http` 1.6.0, and `flutter_lints`
6.0.0 (dev), and depends on this package through `path: ../`.

## Testing

Run the full suite:

```bash
fvm dart test
```

Unit tests mirror `lib/`: `test/hpke_test.dart` covers
`lib/src/hpke.dart`, adapter tests live under `test/adapters/`, and
end-to-end plus fuzz tests live in `test/integration/`.

The suite covers:

- RFC test vectors for HPKE (RFC 9180 Appendix A.1) and HKDF
  (RFC 5869);
- OHTTP encapsulation and decapsulation (RFC 9458);
- BHTTP encoding and decoding (RFC 9292);
- the key config TTL cache with single-flight deduplication;
- observer lifecycle events and error suppression;
- session orchestration and pipeline integration;
- `package:http` adapter integration, including content coding options,
  size-limited gzip decoding, and the isolate-backed decoder;
- `ErasableByteArray` zeroing and the post-erase guard.

HPKE and BHTTP also have property-based tests via `kiri_check`
alongside the fixed RFC vectors. An integration fuzz suite
(`test/integration/fuzz_test.dart`, also `kiri_check`) checks that
varint decoding, BHTTP response parsing, and OHTTP KeyConfig parsing
raise only typed `OhttpException` subtypes on arbitrary bytes.

`test/integration/` contains hermetic pure-Dart VM tests, not Flutter
device tests. They run without sockets, using `MockClient` and the
gateway stub in `test/stubs/gateway_stub.dart`.
