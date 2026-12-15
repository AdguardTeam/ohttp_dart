# AGENTS.md

## Table of Contents

- [Project Overview](#project-overview)
- [Technical Context](#technical-context)
- [Project Structure](#project-structure)
- [Build And Test Commands](#build-and-test-commands)
- [Contribution Instructions](#contribution-instructions)
- [Code Guidelines](#code-guidelines)
    - [System Design](#system-design)
    - [Architecture](#architecture)
    - [Code Quality](#code-quality)
    - [Testing](#testing)
    - [Dependency Management](#dependency-management)
    - [Configuration & Documentation](#configuration--documentation)
    - [Other](#other)

## Project Overview

ohttp_dart is a pure Dart client for Oblivious HTTP (RFC 9458), with HPKE
(RFC 9180) and Binary HTTP (RFC 9292) implemented from cryptographic
primitives and without native dependencies. Dart and Flutter applications
use it to send requests through a relay to a gateway without revealing
client identity to the origin, through either a transport-agnostic core
or a drop-in `package:http` client. The repository also contains a
Flutter demo app and a local Go gateway used for manual verification.

## Technical Context

- **Language/Version**: Dart 3.11.1 (`^3.11.1` in `pubspec.yaml`) /
  Flutter 3.41.4 (`.fvmrc`, used by the example app).
- **Primary Dependencies**: `cryptography` 2.9.0 (pure Dart X25519,
  HMAC, AES-GCM), `http` 1.6.0 (adapter), `meta` 1.17.0
  (`@visibleForTesting`). Dev dependencies: `kiri_check`, `test`, and
  `lints` 3.0.0. The example app adds Flutter, `http` 1.6.0, and
  `flutter_lints` 6.0.0 (dev).
- **Storage**: N/A — in-memory TTL cache (`KeyConfigCache`) only; no
  database or persistence.
- **Testing**: `test` 1.25.6, `kiri_check` 1.3.1 (property-based and
  fuzz tests).
- **Target Platform**: Pure Dart library for iOS, macOS, Android, and
  Windows. The example app builds for macOS, iOS, Android, and Windows;
  the local gateway requires Go 1.25+.
- **Project Type**: Library (package).
- **Performance Goals**: N/A — not documented.
- **Constraints**: Pure Dart with no native dependencies; one supported
  cipher suite (DHKEM(X25519, HKDF-SHA256) + HKDF-SHA256 + AES-128-GCM);
  the library is client-side only and ships no relay or gateway server;
  the package is not published (`publish_to: none`).
- **Scale/Scope**: N/A — a single client library;
  `scripts/local_ohttp_gw/` is a development aid, not part of the
  shipped package.

## Project Structure

```text
ohttp_dart/
├── lib/
│   ├── ohttp_dart.dart                    # Core entry point (transport-agnostic exports)
│   ├── http.dart                          # package:http adapter entry point
│   └── src/
│       ├── ohttp.dart                     # OHTTP encap/decap + KeyConfig (RFC 9458)
│       ├── hpke.dart                      # HPKE Base Mode Sender (RFC 9180)
│       ├── bhttp.dart                     # Binary HTTP (RFC 9292)
│       ├── ohttp_session.dart             # Session orchestrator (cache → BHTTP → HPKE → relay)
│       ├── key_config_cache.dart          # TTL cache with single-flight for key configs
│       ├── ohttp_transport.dart           # Transport abstraction interface
│       ├── ohttp_observer.dart            # Observer interface + OhttpRequestStage
│       ├── ohttp_data.dart                # HTTP-client-neutral request / response types
│       ├── ohttp_constants.dart           # Default timeouts and size limits
│       ├── exceptions.dart                # Sealed OhttpException hierarchy
│       ├── bhttp_response_limits.dart     # Decrypted response size limits
│       ├── cipher_suite.dart              # Cipher suite constants
│       ├── erasable_byte_array.dart       # Byte buffer that zeroes on erase()
│       ├── data/                          # KeyConfigFetchResult (key config bytes + max-age)
│       └── adapters/http/                 # HttpClientTransport, OhttpHttpClient, gzip coding
├── test/                                  # Unit, adapter, integration, and fuzz tests
│   ├── adapters/                          # package:http adapter and content-encoding tests
│   ├── integration/                       # Hermetic pipeline + fuzz tests (see its README)
│   ├── stubs/gateway_stub.dart            # In-memory gateway stub with a fixed keypair
│   └── test_utils.dart                    # Shared fixtures (validKeyConfig, malformed configs)
├── example/                               # Flutter demo app: OHTTP vs. direct
│   ├── lib/                               # App entry point, views, and log widgets
│   └── config/dev_local_ohttp.env         # Relay and key config URLs for the local gateway
├── scripts/local_ohttp_gw/                # Local Go OHTTP gateway for manual gzip/proxy checks
├── docs/reference.md                      # API, configuration, errors, architecture, deps, tests
├── .github/PULL_REQUEST_TEMPLATE.md       # Pull request description template
├── Makefile                               # ohttp-gw target
├── analysis_options.yaml                  # Lints, DCM rules, formatter settings
├── dcm_global.yaml                        # Pinned Dart Code Metrics version
├── .fvmrc                                 # Flutter version used by FVM
├── README.md                              # Package overview and quick start
└── CHANGELOG.md                           # Version history
```

## Build And Test Commands

- **Setup**: `fvm dart pub get`
- **Analyze**: `fvm dart analyze --fatal-warnings --fatal-infos`
- **DCM analyze**: `dcm analyze lib` (version pinned in `dcm_global.yaml`)
- **Format check**: `fvm dart format --output=none --set-exit-if-changed`
  with the changed Dart files
- **Format fix**: `fvm dart format <changed Dart files>`
- **Test all**: `fvm dart test`
- **Test one file**: `fvm dart test test/<area>_test.dart`
- **Test integration suite**: `fvm dart test test/integration/`
- **Example app**: `cd example && fvm flutter pub get`, then
  `fvm flutter run -d macos`
- **Local OHTTP gateway**: `make ohttp-gw` (requires Go 1.25+; the target
  runs `scripts/local_ohttp_gw`)
- **Build**: no build step — the package has no code generation;
  `fvm dart pub get` plus analysis is the verification.

## Contribution Instructions

- You MUST verify changed code with the analyzer, DCM, and formatter.

  Use the following commands:
    - `fvm dart analyze --fatal-warnings --fatal-infos` to check for
      type and lint errors
    - `dcm analyze lib` to check the Dart Code Metrics rules
    - `fvm dart format --output=none --set-exit-if-changed <files>`
      to check formatting
    - `fvm dart format <files>` to fix formatting

- You MUST delete files that your change makes dead: if a file is no
  longer referenced anywhere after the change, remove it and every
  leftover reference to it (imports, tests, constants).

- You MUST update the tests for changed code, and add a regression test
  when fixing a bug.

- You MUST run `fvm dart test` and make the full suite pass before
  declaring a task done.

- You MUST record every observable change (new API, behaviour change,
  bug fix) in `CHANGELOG.md`, following its existing version-heading
  format, and bump the version in `pubspec.yaml` only when the task
  calls for a release.

- You MUST update `README.md`, `example/README.md`, and the affected
  pages under `docs/` when a change affects what they describe.

- When the project structure changes, you MUST update the Project
  Structure section of this file.

- If a prompt asks for a refactoring or improvement, capture the
  resulting rule in the relevant Code Guidelines section of this file.

- After completing a task, you MUST verify the written code against the
  Code Guidelines in this file.

- When working in a subdirectory that has its own `AGENTS.md`, you MUST
  read and follow it; local files extend this root file and do not
  replace it.

- If the required workflow is missing or broken, you MUST stop and
  report the problem; do not invent unsupported commands or paths.

## Code Guidelines

### System Design

This package is consumed by other code; design for the consumer, not for
the demo app.

- Never access the filesystem or environment from library code. Network
  access happens only through an injected `OhttpTransport`; the caller
  owns the `http.Client`.
- Keep the public API stable and explicit: `lib/ohttp_dart.dart` exports
  the core, and `lib/http.dart` exports the `package:http` adapter.
  Files under `lib/src/` are internal — never export them directly from
  a new entry point.
- Keep the dependency footprint minimal; prefer `dart:` libraries and
  existing dependencies over adding packages.
- Do not mutate global state. Sessions, caches, observers, and
  decompressors are per-instance; no singleton is shared between
  consumers.
- Provide complete type definitions; the package compiles under
  `strict-casts: true` and `strict-raw-types: true`.
- Document every public class, member, and typedef with a `///` doc
  comment (`public_member_api_docs` is enabled); consumers must not need
  to read source code.
- Handle errors by throwing a specific `OhttpException` subtype and let
  the caller decide how to recover.

### Architecture

- **Separation of Concerns** — protocol encoding, cryptography,
  orchestration, and transport adapters each live in their own module.
- **Single Responsibility Principle** — one protocol concern or one
  adapter per file.
- **Dependency Direction** — dependencies point from adapters and
  orchestration toward the protocol core; the core never imports the
  adapter.
- **Explicit Boundaries** — the public surface is the two entry point
  libraries; `src/` is internal.
- **Data Flow Clarity** — every request follows the same
  cache → BHTTP → HPKE → relay → decapsulation → BHTTP path in
  `OhttpSession`.
- **Minimize Coupling, Maximize Cohesion** — transports are replaced
  through `OhttpTransport`; observers are optional and isolated by
  `notifySafe()`.
- **Make Invalid States Impossible** — sealed exceptions, validated
  constructors, and size limits checked before decoding.
- **Observability Built-in** — `OhttpObserver` reports lifecycle events
  for every stage.
- **Keep It Boring** — follow the RFC text and established patterns
  instead of clever shortcuts.

Layers, from the public surface to the primitives:

| Layer | Responsibility | Examples |
| --- | --- | --- |
| Entry points | Public exports only | `lib/ohttp_dart.dart`, `lib/http.dart` |
| Adapter | http client, transport, content coding | `adapters/http/ohttp_http_client.dart` |
| Orchestration | Session pipeline, cache, observer, transport contract | `ohttp_session.dart`, `key_config_cache.dart` |
| Protocol core | OHTTP, HPKE, BHTTP, constants, exceptions | `ohttp.dart`, `hpke.dart`, `bhttp.dart` |
| Primitives | Pure Dart crypto from `cryptography` | `cipher_suite.dart`, `erasable_byte_array.dart` |

```text
consumer code / example app
     ↓
OhttpHttpClient (adapter) → ContentEncodingOptions, gzip decoding
     ↓
OhttpSession → KeyConfigCache
     ↓                 ↓
OhttpTransport (interface) ← HttpClientTransport
     ↓
OHTTP + HPKE + BHTTP core (pure Dart)
```

The core has no knowledge of `package:http`; only
`lib/src/adapters/http/**` imports it.

### Code Quality

- Formatting is enforced: 120-character page width, preserved trailing
  commas, single quotes, and `const` where possible
  (`analysis_options.yaml`).
- Follow the DCM `member-ordering` and `parameters-ordering` rules; they
  define where static members, constructors, fields, and methods go.
- Documentation: `///` doc comments on every public member, RFC section
  references in protocol code (for example `RFC 9458 §4.6.2`), and
  comments that state contracts rather than restating implementation.
- Static analysis is a gate: keep
  `fvm dart analyze --fatal-warnings --fatal-infos` and
  `dcm analyze lib` at zero issues. Do not weaken or disable rules in
  `analysis_options.yaml` to silence a finding.
- Error handling: throw a specific subclass of the sealed
  `OhttpException`; include useful fields (`statusCode`, `limit`,
  `actualSize`, `cause`) and never swallow errors. Observer callback
  errors are the only exceptions suppressed, via `notifySafe()`.
- Naming: standard Dart conventions, private members prefixed with `_`.
  Use the RFC 9458 terms precisely — the client POSTs to the **relay**,
  while key configuration and decapsulation belong to the **gateway**.
- Imports: keep `directives_ordering`; import library files with
  `package:` URIs (`avoid_relative_lib_imports`); `lib/src/` files must
  not import `lib/http.dart`.

### Testing

- Test files mirror `lib/`: one `<name>_test.dart` per core
  `lib/src/<name>.dart`. Adapter tests live under `test/adapters/`, where
  the `adapters/http/` segment is flattened and
  `http_adapter_test.dart` covers `OhttpHttpClient`, `HttpClientTransport`,
  and `HttpHeaderNames`. End-to-end and fuzz tests live in
  `test/integration/`; shared fixtures live in `test/test_utils.dart` and
  shared stubs in `test/stubs/`.
- Maintain high coverage for cryptographic and protocol logic. HPKE,
  BHTTP, and OHTTP behaviour is checked against RFC test vectors
  (RFC 9180 Appendix A.1, RFC 5869, RFC 9458, RFC 9292) in addition to
  property-based tests.
- Mock at the transport boundary: use `MockClient` from
  `package:http/testing.dart` and the fixed keypair in
  `test/stubs/gateway_stub.dart`.
  `HttpClientTransport.insecureForTesting` exists only for tests and
  MUST NOT be called from production code.
- Tests under `test/integration/` are hermetic pure-Dart VM tests, not
  Flutter `integration_test/` device tests; they use no sockets.
- Keep `kiri_check` seeds fixed (`seed: 42`) so failures reproduce;
  raise `maxExamples` only for exploratory runs.
- Every new public API method needs a test; every bug fix needs a
  regression test.
- Run `fvm dart test` before declaring work complete; a failing
  cryptographic test is a stop signal, not a reason to change the vector.

### Dependency Management

- **Pin all dependency versions explicitly** — write `http: 1.6.0`,
  never `^1.6.0` (enforced by the DCM `prefer-pinned-version-syntax`
  rule).
- Sort dependencies alphabetically, SDK dependencies first, then
  third-party.
- **Prefer vanilla solutions** — use `dart:` libraries when they solve
  the problem; add a package only for significant value.
- **Minimize dependency count** — every transitive dependency burdens
  consumers of this library; justify each addition.
- **Reputable sources only** and **latest stable version** — check the
  registry instead of copying version numbers from memory.
- The example app depends on the library through `path: ../` and uses
  `flutter_lints` 6.0.0.

### Configuration & Documentation

- The library has no config files or environment variables: all
  configuration is passed to constructors (`OhttpSession`,
  `HttpClientTransport`, `KeyConfigCache`, `OhttpHttpClient`,
  `ContentEncodingOptions`).
- Environment variables exist only for the example app and local
  gateway: `example/config/dev_local_ohttp.env` (`OHTTP_RELAY_URL`,
  `OHTTP_KEY_CONFIG_URL`). Do not add library-level environment lookups.
- Defaults live in `OhttpConstants`; add a new default there rather than
  hardcoding a value in a call site.
- Update `README.md` for public API and behaviour changes,
  `docs/reference.md` for API, configuration, errors, architecture,
  dependencies, and tests, `example/README.md` for demo changes, and
  `CHANGELOG.md` for every observable change.
- Never hardcode secrets or credentials. Fixed keys in tests are RFC
  test vectors or stub-only material and must be labelled as such.

### Other

- **Validation order**: choose the narrowest relevant check first, then
  always run the full gate with `fvm dart test`.

    | Change type | Focused action |
    | --- | --- |
    | Any Dart code | `fvm dart analyze --fatal-warnings --fatal-infos` and `dcm analyze lib` |
    | Protocol logic (OHTTP, HPKE, BHTTP) | `fvm dart test` |
    | Cryptographic changes | verify against RFC test vectors, then `fvm dart test` |
    | Observer events | `fvm dart test test/ohttp_observer_test.dart` |
    | Adapter or transport code | `fvm dart test test/adapters/` |
    | Public API | update the doc comment, then run `fvm dart test` |

- **Security**: never change HPKE, OHTTP, or BHTTP implementations
  without RFC test vectors; never use random values without verifying
  them against RFC test vectors; validate all input (keys, nonces,
  lengths) before use; use constant-time operations for sensitive
  comparisons; document security assumptions.
- **Observer safety**: callbacks may receive only lifecycle signals and
  safe metadata (error `Type`, HTTP status code, stage, elapsed
  duration). Never pass keys, nonces, shared secrets, plaintext headers,
  or request/response bodies, and never log them.
- **Observer failures**: an observer must never throw into the pipeline;
  all callbacks go through `notifySafe()`, which suppresses errors. When
  an observer test fails, check that the callback is wrapped in
  `notifySafe()`.
- **Lifecycle events**: `onKeyConfigFetched`, `onKeyConfigCacheHit`,
  `onPostToRelay`, `onDecapsulationError`, `onRelayError`,
  `onCacheInvalidated`, `onEncapsulationError`, `onRelayRetry`,
  `onRoundTripCompleted`, `onRequestAborted` (with `OhttpRequestStage`).
- **Retry policy**: with `retryOnRelayError` (default `true`), an
  `OhttpRelayException` invalidates the cache, fetches a fresh key
  config, and retries once. An aborted request
  (`OhttpRequestAbortedException`) is never retried and does not
  invalidate the cache.
- **Exception hierarchy**: `OhttpConfigException`,
  `OhttpKeyConfigException`, `OhttpUnsupportedSuiteException`,
  `OhttpGatewayException`, `OhttpRelayException`, `OhttpCryptoException`,
  `OhttpDecapsulationException`, `OhttpFormatException`,
  `OhttpContentEncodingException`, `OhttpDecompressorException`,
  `OhttpSizeLimitException`, `OhttpNetworkException`,
  `OhttpTimeoutException`, `OhttpRequestAbortedException`.
- **Commit style**: short conventional prefixes as used in history
  (`feat:`, `fix:`, `refactor:`, `docs:`, `test:`, `chore:`).
- **Feedback loop**: if an agent makes the same type of error twice,
  identify the pattern, formulate a rule that prevents it, and add that
  rule to this file.
- **References**: [RFC 9458](https://www.ietf.org/rfc/rfc9458.html),
  [RFC 9180](https://www.ietf.org/rfc/rfc9180.html),
  [RFC 9292](https://www.ietf.org/rfc/rfc9292.html),
  [cryptography package](https://pub.dev/packages/cryptography).
