import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/io_client.dart';
import 'package:ohttp_dart/http.dart';
import 'package:ohttp_dart/ohttp_dart.dart';

import 'relays.dart';

/// One request sent through `OhttpHttpClient`, as reported on the gzip check
/// screen.
class GzipProbeResult {
  /// Whether the inner request carried `accept-encoding: gzip`.
  final bool requestGzip;

  /// Whether the adapter was allowed to decode the response body.
  final bool autoUncompress;

  /// HTTP status returned by the origin.
  final int statusCode;

  /// Wall time of the round trip.
  final Duration elapsed;

  /// Response headers as returned by the adapter.
  final Map<String, String> headers;

  /// Response body as returned by the adapter.
  final Uint8List body;

  /// Creates a probe result.
  const GzipProbeResult({
    required this.requestGzip,
    required this.autoUncompress,
    required this.statusCode,
    required this.elapsed,
    required this.headers,
    required this.body,
  });

  /// `content-encoding` value the adapter returned, or `null` when the header
  /// is absent.
  String? get contentEncoding {
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == 'content-encoding') {
        return entry.value;
      }
    }

    return null;
  }

  /// Whether the body starts with the gzip magic bytes.
  bool get hasGzipMagic =>
      body.length > 2 && body[0] == 0x1f && body[1] == 0x8b;

  /// Whether the response still carries a coded body.
  bool get isCoded => contentEncoding != null || hasGzipMagic;
}

/// Sends one request through `OhttpHttpClient` and reports how the response body
/// arrived, for the gzip and decoding options chosen on the screen.
class GzipCheckPage extends StatefulWidget {
  /// Creates the gzip check screen.
  const GzipCheckPage({super.key});

  @override
  State<GzipCheckPage> createState() => _GzipCheckPageState();
}

class _GzipCheckPageState extends State<GzipCheckPage> {
  static const _defaultTargetUrl = 'https://httpbin.agrd.workers.dev/get';

  final _keysUrlController = TextEditingController(
    text: localRelayEnabled ? localKeyConfigUrl : httpbinKeyConfigUrl,
  );
  final _relayUrlController = TextEditingController(
    text: localRelayEnabled ? localRelayUrl : httpbinRelayUrl,
  );
  final _targetUrlController = TextEditingController(text: _defaultTargetUrl);

  bool _requestGzip = true;
  bool _autoUncompress = true;
  bool _loading = false;
  String? _error;
  GzipProbeResult? _result;

  @override
  void dispose() {
    _keysUrlController.dispose();
    _relayUrlController.dispose();
    _targetUrlController.dispose();
    super.dispose();
  }

  static bool _isGzipCoding(String? coding) {
    final value = coding?.toLowerCase();

    return value == 'gzip' || value == 'x-gzip';
  }

  /// What the last run proves, or `null` while there is no result.
  String? get _verdict {
    final result = _result;

    if (result == null) {
      return null;
    }

    final coding = result.contentEncoding;

    if (!result.autoUncompress) {
      if (!result.isCoded) {
        return 'Origin body is not coded (content-encoding absent)';
      }

      if (coding != null && !_isGzipCoding(coding)) {
        return 'Origin coded the body with $coding: only gzip is decoded';
      }

      if (!result.requestGzip) {
        return 'Origin coded the body although gzip was not requested';
      }

      return 'Origin coded the body: enable auto uncompress to decode it';
    }

    if (result.isCoded) {
      return 'Origin coded the body, but the adapter did not decode it';
    }

    return 'No coded body: either the origin sent plain bytes or the adapter '
        'decoded them. Run with auto uncompress off to tell which';
  }

  Future<void> _run() async {
    final keysUrl = Uri.tryParse(_keysUrlController.text.trim());
    final relayUrl = Uri.tryParse(_relayUrlController.text.trim());
    final targetUrl = Uri.tryParse(_targetUrlController.text.trim());

    if (keysUrl == null || relayUrl == null || targetUrl == null) {
      setState(() => _error = 'Enter valid key config, relay and target URLs');
      return;
    }

    final requestGzip = _requestGzip;
    final autoUncompress = _autoUncompress;

    setState(() {
      _loading = true;
      _error = null;
      _result = null;
    });

    final ioClient = IOClient(
      HttpClient()
        ..badCertificateCallback = (cert, host, port) =>
            host == 'localhost' || host == '127.0.0.1',
    );
    final transport = HttpClientTransport(
      client: ioClient,
      keysUrl: keysUrl,
      relayUrl: relayUrl,
    );
    final session = OhttpSession(
      transport: transport,
      cache: KeyConfigCache(transport: transport),
    );
    final client = OhttpHttpClient(
      session: session,
      contentEncodingOptions: ContentEncodingOptions(
        requestGzip: requestGzip,
        autoUncompress: autoUncompress,
      ),
    );

    try {
      final result = await _probe(
        client,
        targetUrl,
        requestGzip: requestGzip,
        autoUncompress: autoUncompress,
      );

      if (mounted) {
        setState(() => _result = result);
      }
    } on OhttpException catch (error) {
      if (mounted) {
        setState(() => _error = error.toString());
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = error.toString());
      }
    } finally {
      client.close();
      ioClient.close();

      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<GzipProbeResult> _probe(
    OhttpHttpClient client,
    Uri targetUrl, {
    required bool requestGzip,
    required bool autoUncompress,
  }) async {
    final stopwatch = Stopwatch()..start();
    final response = await client.get(
      targetUrl,
      headers: const {'accept': 'application/json'},
    );
    stopwatch.stop();

    return GzipProbeResult(
      requestGzip: requestGzip,
      autoUncompress: autoUncompress,
      statusCode: response.statusCode,
      elapsed: stopwatch.elapsed,
      headers: response.headers,
      body: response.bodyBytes,
    );
  }

  Widget _urlField(TextEditingController controller, String label) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: controller,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
        keyboardType: TextInputType.url,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    final verdict = _verdict;

    return Scaffold(
      appBar: AppBar(
        title: const Text('gzip check'),
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'The target URL is sent once through OhttpHttpClient with the '
            'options below. With auto uncompress off the body arrives as the '
            'gateway returned it; with it on the adapter decodes gzip.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          _urlField(_keysUrlController, 'Key config URL'),
          _urlField(_relayUrlController, 'Relay URL'),
          _urlField(_targetUrlController, 'Target URL'),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Request gzip'),
            subtitle: const Text('Adds accept-encoding: gzip to the request'),
            value: _requestGzip,
            onChanged: _loading
                ? null
                : (value) => setState(() => _requestGzip = value),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Auto uncompress'),
            subtitle: const Text('Decodes a gzip response body'),
            value: _autoUncompress,
            onChanged: _loading
                ? null
                : (value) => setState(() => _autoUncompress = value),
          ),
          FilledButton.icon(
            onPressed: _loading ? null : _run,
            icon: const Icon(Icons.compress),
            label: const Text('Run check'),
          ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: LinearProgressIndicator(),
            ),
          if (_error case final error?)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (verdict != null)
            Card(
              margin: const EdgeInsets.only(top: 12),
              color: Theme.of(context).colorScheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(verdict),
              ),
            ),
          const SizedBox(height: 12),
          if (result != null) _ResultCard(result: result),
        ],
      ),
    );
  }
}

/// Shows one [GzipProbeResult]: status, `content-encoding`, size and body.
class _ResultCard extends StatelessWidget {
  final GzipProbeResult result;

  const _ResultCard({required this.result});

  /// Body text shown for a decoded response, truncated to keep the card small.
  String get _bodyPreview {
    if (result.hasGzipMagic) {
      return '(gzip bytes)';
    }

    final text = utf8.decode(result.body, allowMalformed: true);

    return text.length > 800 ? '${text.substring(0, 800)}…' : text;
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'autoUncompress: ${result.autoUncompress}'
              ' · requestGzip: ${result.requestGzip}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(
              'HTTP ${result.statusCode} · ${result.elapsed.inMilliseconds} ms'
              ' · ${result.body.length} bytes',
            ),
            Text('content-encoding: ${result.contentEncoding ?? 'absent'}'),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              constraints: const BoxConstraints(maxHeight: 180),
              padding: const EdgeInsets.all(8),
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: SingleChildScrollView(
                child: SelectableText(
                  _bodyPreview,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
