import 'package:http/http.dart' as http;
import 'package:ohttp_dart/http.dart';

/// Authority (host) for the httpbin relay.
const httpbinAuthority = 'httpbin.agrd.workers.dev';

/// Production key config URL of the httpbin gateway.
const httpbinKeyConfigUrl = 'https://httpbin.agrd.workers.dev/ohttp/config';

/// Production relay URL of the httpbin gateway.
const httpbinRelayUrl = 'https://httpbin.agrd.workers.dev/ohttp/gateway';

// Injected via --dart-define-from-file=config/dev_local_ohttp.env.
/// Relay URL of the local gateway, empty when the app is built without it.
const localRelayUrl = String.fromEnvironment('OHTTP_RELAY_URL');

/// Key config URL of the local gateway, empty when the app is built without it.
const localKeyConfigUrl = String.fromEnvironment('OHTTP_KEY_CONFIG_URL');

/// True when local relay URLs are provided at compile time.
const localRelayEnabled = localRelayUrl != '' && localKeyConfigUrl != '';

/// Configuration for the httpbin relay.
///
/// Provides key config at `/ohttp/config` and relay at `/ohttp/gateway`.
HttpClientTransport httpbinTransport(http.Client client) {
  return HttpClientTransport(
    client: client,
    keysUrl: Uri.parse(httpbinKeyConfigUrl),
    relayUrl: Uri.parse(httpbinRelayUrl),
  );
}

HttpClientTransport localRelayTransport(http.Client client) =>
    HttpClientTransport(
      client: client,
      keysUrl: Uri.parse(localKeyConfigUrl),
      relayUrl: Uri.parse(localRelayUrl),
    );
