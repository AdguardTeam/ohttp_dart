# OHTTP Flutter Example

Flutter example app demonstrating [Oblivious HTTP (RFC 9458)](https://www.ietf.org/rfc/rfc9458.html) — pure Dart implementation, no native dependencies.

## Architecture

```
Flutter UI ──► OhttpHttpClient ──► OhttpSession ──► HttpClientTransport ──► OHTTP Gateway / Relay
                    │                    │                          │
                    │                    │                          ├─ GET /ohttp/config   (KeyConfig, to gateway)
                    │                    │                          ├─ POST /ohttp/gateway (encrypted request, to relay)
                    │                    │                          │
                    │                    │                   Pure Dart crypto (cryptography)
                    │                    │                    ├─ HPKE (RFC 9180)
                    │                    │                    ├─ BHTTP (RFC 9292)
                    │                    └─ OhttpObserver        └─ OHTTP (RFC 9458)
                    │                         └─ LogObserver (UI logging)
                    └─ gzip content coding (accept-encoding, response decoding)
```

**Flow:**

1. `GET /ohttp/config` — fetch gateway's KeyConfig (public key + HPKE params)
2. Serialize HTTP request to [BHTTP (RFC 9292)](https://www.ietf.org/rfc/rfc9292.html)
3. Encrypt BHTTP message with [HPKE (RFC 9180)](https://www.ietf.org/rfc/rfc9180.html) using gateway's public key
4. `POST /ohttp/gateway` — send encrypted request to the relay
5. Decrypt and deserialize the response

`OhttpHttpClient` adds `accept-encoding: gzip` to the inner request and decodes a gzip response body before it reaches the UI.

## Tech Stack

| Component | Version |
|-----------|---------|
| Flutter | 3.41.4 (via `fvm`) |
| Dart | ^3.11.1 |
| ohttp_dart | 0.3.1 (local, via `package:ohttp_dart`) |
| http | 1.6.0 |
| flutter_lints (dev) | 6.0.0 |

**Cipher suite:** DHKEM(X25519, HKDF-SHA256) + HKDF-SHA256 + AES-128-GCM

## Project Structure

```
lib/
├── main.dart                     # Flutter UI — OHTTP demo screen
├── src/
│   ├── relays.dart               # Relay transport factories
│   ├── log_entry.dart            # Log entry model (level, source, message)
│   ├── log_observer.dart         # OhttpObserver → typed log events
│   ├── log_panel.dart            # Color-coded, auto-scrolling log list
│   ├── json_highlighter.dart     # Dependency-free JSON syntax highlighting
│   ├── path_defaults.dart        # Method → default echo path sync
│   ├── privacy_facts.dart        # Echo-response privacy fact extraction
│   ├── response_view.dart        # Status chip, meta line, highlighted body
│   └── compare_view.dart         # OHTTP vs direct privacy comparison table
```

## Build & Run

```bash
# Prerequisites: fvm

# Get dependencies
fvm flutter pub get

# Run on macOS
fvm flutter run -d macos
```

Verified on macOS, Android, iOS, and Windows — both demo paths (OHTTP and direct) exercised interactively on each.

## Local debug gateway

Replaces the production OHTTP gateway with a local Go service so that Proxyman can intercept decrypted traffic (method, URL, headers, body). Requests appear under the `local-ohttp-gw` client in Proxyman.

**Prerequisites:** Go 1.25+ (`brew install go`)

**Setup (once):** add `*.agrd.workers.dev` to Proxyman → Tools → SSL Proxying List.

**Usage:**

```bash
# 1. Start the gateway
make ohttp-gw
# Ready when: Local OHTTP gateway: https://localhost:8443

# 2. Run the app against the local gateway, then enable the Proxy toggle in the UI
cd example
fvm flutter run -d macos --dart-define-from-file=config/dev_local_ohttp.env
```

The gateway is in `scripts/local_ohttp_gw/`; env overrides are in `config/dev_local_ohttp.env`.

## gzip check screen

The `check gzip` button in the AppBar opens a separate screen that sends one target URL through `OhttpHttpClient` with the options chosen on the screen. Key config URL, relay URL and target URL are editable, so the check runs against the local gateway or against production. `Request gzip` controls whether the inner request carries `accept-encoding: gzip`, and `Auto uncompress` controls whether the adapter decodes the body: with it off the body arrives as the gateway returned it, with it on the adapter decodes gzip.

The verdict describes the run: the origin body is not coded; the origin coded the body although gzip was not requested; the origin used a coding other than gzip, which is passed through; the origin coded the body although decoding was enabled; or no coded body is visible, which means either the origin sent plain bytes or the adapter decoded them. The last case is the reason to run the same request with `Auto uncompress` off.

`httpbin.agrd.workers.dev` echoes `accept-encoding: gzip` from `/get`, which confirms the header is sent, but returns the body uncompressed, so decoding is not exercised there. To exercise decoding, point the screen at the local gateway, which forwards the origin representation untouched.

## Backend

Uses [AdguardTeam/HttpBin](https://github.com/AdguardTeam/HttpBin) deployed at `https://httpbin.agrd.workers.dev/`:

- `GET /ohttp/config` — OHTTP KeyConfig (41 bytes, KEM=X25519, KDF=HKDF-SHA256, AEAD=AES-128-GCM)
- `POST /ohttp/gateway` — OHTTP relay endpoint (accepts `message/ohttp-req`)

## Library Architecture

The app uses the **ohttp_dart** package which provides:

| Component | Description |
|-----------|-------------|
| `OhttpSession` | High-level request-response orchestrator |
| `OhttpTransport` | Transport abstraction interface |
| `HttpClientTransport` | `package:http`-based transport implementation |
| `OhttpRequestData` / `OhttpResponseData` | Request/response data types |
| `KeyConfigCache` | TTL cache with single-flight for KeyConfig fetches |
| `OhttpObserver` | Lifecycle event hooks (logging, monitoring) |
| `OhttpHttpClient` | Drop-in `http.Client` used by the app: adds `accept-encoding: gzip` and decodes gzip responses |

All cryptographic implementations (HPKE RFC 9180, BHTTP RFC 9292, OHTTP RFC 9458) are contained within the **ohttp_dart** package and tested against RFC test vectors.

## Limitations

- **No relay** — client sends directly to the gateway (no privacy relay in between), sufficient for demo purposes
