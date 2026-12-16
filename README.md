# ohttp_dart

Pure Dart client for Oblivious HTTP (RFC 9458), with HPKE (RFC 9180)
and Binary HTTP (RFC 9292), and no native dependencies.

## Description

Dart and Flutter applications use this package to send HTTP requests
through a relay to a gateway, so the origin cannot tell which client
sent a request. The core is transport-agnostic: plug in any HTTP client
through `OhttpTransport`, or use the optional `package:http` adapter
with its drop-in `http.BaseClient`. Cryptography is pure Dart, so the
package builds on iOS, macOS, Android, and Windows without native code.

## Features

- OHTTP encapsulation and decapsulation (RFC 9458)
- HPKE Base Mode Sender (RFC 9180), built from crypto primitives
- Binary HTTP serialization and parsing (RFC 9292)
- Transport-agnostic core with an injectable `OhttpTransport`
- Drop-in `http.BaseClient` for `package:http` users
- TTL key config cache with single-flight deduplication
- Configurable limits for encrypted and decrypted responses
- gzip support: `accept-encoding: gzip` requests and size-limited gzip
  response decoding, both on by default and configurable through
  `ContentEncodingOptions`

**Cipher suite:** DHKEM(X25519, HKDF-SHA256) + HKDF-SHA256 +
AES-128-GCM

## Quick Start

```dart
import 'package:http/http.dart' as http;
import 'package:ohttp_dart/http.dart';

Future<void> main() async {
  final client = OhttpHttpClient.create(
    client: http.Client(),
    keysUrl: Uri.parse('https://gateway.example.com/ohttp/config'),
    relayUrl: Uri.parse('https://relay.example.com/ohttp/relay'),
  );

  final response = await client.get(
    Uri.https('target.example.com', '/api/data'),
  );
  print(response.statusCode);
  print(response.body);
  client.close();
}
```

## Documentation

- [Reference](docs/reference.md) — API, configuration, errors,
  architecture, dependencies, and testing
- [Example app](example/README.md) — Flutter demo comparing OHTTP with
  direct HTTP
- [Changelog](CHANGELOG.md) — version history
- [Agent rules](AGENTS.md) — conventions for AI-assisted development

## License

See [LICENSE](LICENSE).
