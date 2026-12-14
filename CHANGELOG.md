## 0.7.0

### Added

- gzip support in the `package:http` adapter. `OhttpHttpClient` and `OhttpHttpClient.create` accept
  `contentEncodingOptions` (default `const ContentEncodingOptions()`), which adds `accept-encoding: gzip` to the
  inner request and decodes gzip response bodies. A decoded response drops its `content-encoding` and
  `content-length` headers.
- `ContentEncodingOptions` with `requestGzip`, `autoUncompress`, and `maxDecompressedBodyBytes`. Both toggles
  default to `true` and the limit defaults to 20 MiB, so gzip handling is on unless a caller turns it off. A
  decoded body over the limit throws `OhttpSizeLimitException`.
- `ContentEncodingDecompressor` and `GzipContentEncodingDecompressor`, for callers that decode responses
  themselves. A sole `gzip` or legacy `x-gzip` coding is decoded; `identity`, a missing header, and any other or
  stacked coding are passed through unchanged.
- `GzipContentDecompressor` and its `IsolateGzipContentDecompressor` implementation: decoding runs on a
  lazily spawned worker isolate so a large body does not block the caller's isolate. The worker is reused
  across requests, restarts after an unexpected exit, and is released by `dispose()`.
- `OhttpContentEncodingException`, thrown when a gzip body is malformed or decoding fails
  (`declaredContentCodings`, `cause`).
- A gzip check screen in the example app. It sends an editable key config, relay and target URL through
  `OhttpHttpClient`, with switches for requesting gzip and decoding the response, then reports how the body
  arrived.

### Changed

- The example app sends requests through `OhttpHttpClient`, so its inner requests carry
  `accept-encoding: gzip` and gzip response bodies are decoded before display.
- The local gateway in `scripts/local_ohttp_gw` forwards the origin representation untouched: it no longer
  requests gzip on the client's behalf and decodes it (`http.Transport.DisableCompression`).
- The detailed reference moved out of `README.md` into `docs/reference.md`, which now covers the API,
  configuration, errors, architecture, dependencies, and testing.

## 0.6.0

### Breaking changes

- Aligned client-side terminology with RFC 9458: the endpoint the client POSTs encapsulated
  requests to is now called the **relay** everywhere. Entities that genuinely belong to the
  gateway (key configuration, decapsulation) keep the term "gateway".
- Renamed `OhttpTransport.postToGateway` to `postToRelay`.
- Renamed `HttpClientTransport` parameter `gatewayUrl` to `relayUrl` and `postToGatewayTimeout`
  to `postToRelayTimeout` (both constructors).
- Renamed `OhttpConstants.defaultPostToGatewayTimeout` to `defaultPostToRelayTimeout`.
- Renamed `OhttpSession` / `OhttpHttpClient.create` parameter `retryOnGatewayError` to `retryOnRelayError`.
- Renamed `OhttpHttpClient.create` parameters `gatewayUrl` → `relayUrl` and
  `postToGatewayTimeout` → `postToRelayTimeout`.
- Renamed `OhttpGatewayException` to `OhttpRelayException`.
- Renamed observer events: `onPostToGateway` → `onPostToRelay`, `onGatewayError` → `onRelayError`,
  `onGatewayRetry` → `onRelayRetry`.
- Renamed `OhttpRequestStage.gatewayPost` to `relayPost`.
- Created `OhttpGatewayException` as a distinct sibling of `OhttpRelayException`:
  `OhttpTransport.fetchKeyConfig` / `HttpClientTransport.fetchKeyConfig()` now throw
  `OhttpGatewayException` (instead of `OhttpRelayException`) when the gateway returns a non-2xx response to a key config request

## 0.5.0

### Breaking changes

- `OhttpTransport.fetchKeyConfig()` now returns `Future<KeyConfigFetchResult>` instead of `Future<Uint8List>`.
  `KeyConfigFetchResult` carries the raw bytes and an optional `Duration? maxAge` from `Cache-Control: max-age`.
  Custom transport implementations must return `KeyConfigFetchResult`; use `KeyConfigFetchResult(bytes: data)`
  when headers are unavailable (`maxAge` defaults to `null`).
- Renamed `OhttpConstants.defaultKeyConfigCacheTtl` to `OhttpConstants.fallbackKeyConfigCacheTtl`. 

### Changed

- `KeyConfigCache.ttl` is now nullable. When `null` (the new default), TTL is derived from the server's
  `Cache-Control: max-age`; falls back to `OhttpConstants.fallbackKeyConfigCacheTtl`(1 hour) if absent. An explicit `ttl` always takes priority.
- `OhttpHttpClient.create` parameter `keyConfigCacheTtl` is now `Duration?` (default `null` = auto).
- `OhttpSession.withTransport` gains an optional `Duration? keyConfigCacheTtl` parameter, passed to `KeyConfigCache`.
- `HttpClientTransport.fetchKeyConfig()` now parses `Cache-Control: max-age=N` and includes it in the result.

### Added

- `KeyConfigFetchResult` data class (`lib/src/data/key_config_fetch_result.dart`).

## 0.4.0

- Added `OhttpRequestAbortedException` to the sealed `OhttpException` hierarchy — a sibling of
  `OhttpNetworkException` that preserves the original error in `cause` and the captured stack trace in `stackTrace`.
- `HttpClientTransport.fetchKeyConfig()` and `postToGateway()` now throw `OhttpRequestAbortedException` instead
  of `OhttpNetworkException` when the underlying request is cancelled client-side
  (`http.RequestAbortedException`), so consumers can distinguish an intentional abort from a real network error
  with a plain `on OhttpRequestAbortedException`.
- Added `onRequestAborted(OhttpRequestStage stage)` observer event and the `OhttpRequestStage` enum — fired by
  `OhttpSession` just before `OhttpRequestAbortedException` propagates to the caller. The stage identifies whether
  the key-config fetch or the gateway POST was in flight.
- Behavior of all other errors is unchanged: timeouts still throw `OhttpTimeoutException`, non-2xx responses
  still throw `OhttpGatewayException`, and other network errors still throw `OhttpNetworkException`.

## 0.3.1

- Raised the `meta` dependency constraint from an exact `1.16.0` pin to `1.17.0`, so the package resolves
  alongside the current Flutter `flutter_test` toolchain used by the example app. Consumers that pin `meta`
  at `1.16.0` will need to allow `1.17.0`.
- Replaced the command-line `example/` with a Flutter demo app that showcases the OHTTP round trip
  (`OhttpSession` over `HttpClientTransport`) against a live gateway, side by side with a direct-HTTP path
  for comparison. The example now depends on the in-repo package via `path: ../`.
- The Flutter example's on-screen log now surfaces the two `0.3.0` observer events — gateway retry
  (`onGatewayRetry`) and round-trip timing (`onRoundTripCompleted`) — so the demo reflects the package's
  auto-retry and round-trip-timing behavior instead of hiding it.

## 0.3.0

- Added automatic retry on gateway errors with key rotation in `OhttpSession` (`retryOnGatewayError`, default `true`).
- Added `OhttpHttpClient.create()` factory.
- Added `onGatewayRetry()` observer event (fired when a gateway error triggers retry).
- Added `onRoundTripCompleted(Duration elapsed)` observer event (fired after a successful round trip only).
- Added `OhttpConstants` — centralized default values replacing scattered private constants.
- Added tests for retry behavior, observer events, `OhttpHttpClient.create()` wiring, and pipeline observers.

## 0.2.0

### Breaking changes

- Removed `OhttpClient`. The OHTTP round trip is now orchestrated by `OhttpSession`, which works over the
  transport-agnostic `OhttpTransport` interface (`fetchKeyConfig()` / `postToGateway()`).
- Moved the `package:http` integration out of the core into a separate entry point
  `package:ohttp_dart/http.dart` — `HttpClientTransport` plus the drop-in `OhttpHttpClient`
  (an `http.BaseClient`). The core no longer depends on any HTTP client.
- BHTTP signatures changed: `serializeRequest` takes headers as an order-preserving
  `List<(String, String)>` instead of `Map<String, String>`, and `parseResponse` requires a
  `BhttpResponseLimits` argument.
- All errors thrown by the package now extend the sealed `OhttpException` instead of generic exceptions.

### Added

- `KeyConfigCache` — TTL cache for the gateway key config (default 1 hour) with single-flight
  deduplication of concurrent fetches; invalidated automatically on `OhttpGatewayException`.
- Typed exception hierarchy: sealed `OhttpException` with 9 subtypes (`OhttpConfigException`,
  `OhttpCryptoException`, `OhttpDecapsulationException`, `OhttpFormatException`, `OhttpGatewayException`,
  `OhttpKeyConfigException`, `OhttpNetworkException`, `OhttpSizeLimitException`,
  `OhttpUnsupportedSuiteException`), each carrying a stack trace.
- Timeouts for the key-config fetch and the gateway POST in `HttpClientTransport`; expiry throws
  `OhttpTimeoutException`.
- Response size limits: a cap on the encrypted gateway response (`maxResponseBytes`) and BHTTP
  header-section/body caps via `BhttpResponseLimits`; violations throw `OhttpSizeLimitException`.
- `OhttpObserver` — optional lifecycle hooks around the round trip. Callbacks receive only safe metadata
  (status codes, error types); observer errors never affect the pipeline.
- Zeroization of sensitive material: `ErasableByteArray` (zeroes on `erase()`, guards post-erase reads);
  HPKE keys, nonces and intermediate secrets are wiped after use (`HpkeSenderContext.dispose()`).
- Input validation: `HttpClientTransport` accepts HTTPS URLs only (an `insecureForTesting` constructor is
  available for tests); `OhttpRequestData` validates the authority.
- Multi-suite key configs: the first supported cipher suite is selected from `OhttpKeyConfig`;
  `OhttpUnsupportedSuiteException` is thrown when none is supported.
- Test suites: unit tests verified against RFC 9180 / RFC 5869 vectors, property-based fuzz tests
  (`kiri_check`) and end-to-end integration tests with an in-memory gateway stub.

### Changed

- Non-2xx responses from the key-config endpoint or the gateway throw `OhttpGatewayException` before
  decapsulation is attempted.
- `OhttpResponseData` normalizes header names to lowercase.
- Documentation reworked for the new architecture (README.md, AGENTS.md).

### Fixed

- HPKE encapsulation aborts when the X25519 DH result is the identity element (low-order recipient
  public key), per RFC 9180 §7.1.4.
- `HpkeSenderContext.export` enforces the RFC 9180 §5.3 length limit (1..255 × Nh).
- `encodeVarint` rejects values outside the QUIC 62-bit range and `decodeVarint` reports truncated input
  as `OhttpFormatException` (RFC 9000 §16).

## 0.1.0

- OHTTP client (RFC 9458) — encapsulate/decapsulate HTTP requests via gateway
- HPKE Base Mode Sender (RFC 9180) — pure Dart, tested against RFC test vectors
- Binary HTTP (RFC 9292) — serialize/parse HTTP messages
- High-level `OhttpClient` with configurable gateway
- Tested on iOS, macOS, Android, Windows
