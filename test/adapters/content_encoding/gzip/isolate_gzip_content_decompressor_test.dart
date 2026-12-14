import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ohttp_dart/src/adapters/http/content_encoding/gzip/gzip_content_encoding_decompressor.dart';
import 'package:ohttp_dart/src/adapters/http/content_encoding/gzip/gzip_decompressor.dart';
import 'package:ohttp_dart/src/adapters/http/content_encoding/gzip/isolate_gzip_content_decompressor.dart';
import 'package:ohttp_dart/src/exceptions.dart';
import 'package:test/test.dart';

void main() {
  group('IsolateGzipContentDecompressor', () {
    test('does not spawn an isolate before the first decompress', () {
      final decompressor = _newDecompressor();

      addTearDown(decompressor.dispose);

      expect(decompressor.isSpawned, isFalse);
    });

    test('decompresses a gzip payload and spawns the worker', () async {
      final decompressor = _newDecompressor();

      addTearDown(decompressor.dispose);

      final body = _gzip('hello isolate' * 100);
      final decompressed = await decompressor.decompress(body);

      expect(decompressed, gzip.decode(body));
      expect(decompressor.isSpawned, isTrue);
    });

    test('enforces the decompressed limit', () async {
      final decompressor = _newDecompressor(maxDecompressedBytes: 32);

      addTearDown(decompressor.dispose);

      await expectLater(
        decompressor.decompress(_gzip('x' * 1000)),
        throwsA(isA<OhttpSizeLimitException>().having((e) => e.limit, 'limit', 32)),
      );
    });

    test('aborts a decompression bomb at the limit', () async {
      final decompressor = _newDecompressor(maxDecompressedBytes: 1024 * 1024);

      addTearDown(decompressor.dispose);

      await expectLater(
        decompressor.decompress(_bomb()),
        throwsA(isA<OhttpSizeLimitException>().having((e) => e.actualSize, 'actualSize', greaterThan(1024 * 1024))),
      );
    });

    test('runs decompression on the worker isolate', () async {
      final decompressor = IsolateGzipContentDecompressor(
        maxDecompressedBytes: GzipContentEncodingDecompressor.defaultMaxDecompressedBodyBytes,
        decompressor: const _IsolateNameDecompressor(),
      );

      addTearDown(decompressor.dispose);

      expect(
        utf8.decode(await decompressor.decompress(_gzip('x'))),
        IsolateGzipContentDecompressor.workerDebugName,
      );
    });

    test('reuses one worker for sequential requests', () async {
      final decompressor = _CountingSpawnDecompressor();

      addTearDown(decompressor.dispose);

      await decompressor.decompress(_gzip('first'));
      await decompressor.decompress(_gzip('second'));

      expect(decompressor.spawnCount, 1);
    });

    test('completes concurrent requests in call order', () async {
      final decompressor = _newDecompressor();

      addTearDown(decompressor.dispose);

      final completionOrder = <String>[];
      final first = decompressor.decompress(_gzip('a' * 500000)).then((bytes) {
        completionOrder.add('first');

        return bytes;
      });
      final second = decompressor.decompress(_gzip('b' * 500000)).then((bytes) {
        completionOrder.add('second');

        return bytes;
      });

      await Future.wait(<Future<Uint8List>>[first, second]);

      expect(completionOrder, ['first', 'second']);
    });

    test('restarts the isolate after it dies', () async {
      final decompressor = _newDecompressor();

      addTearDown(decompressor.dispose);

      await decompressor.decompress(_gzip('first'));

      await decompressor.debugKillWorker();

      expect(decompressor.isSpawned, isFalse);

      final second = await decompressor.decompress(_gzip('second'));

      expect(utf8.decode(second), 'second');
      expect(decompressor.isSpawned, isTrue);
    });

    test('completes worker teardown when a replacement changed the exit port', () async {
      final decompressor = _ManualExitDecompressor();

      addTearDown(() async {
        final disposeFuture = decompressor.dispose();
        // The diverted exit never arrives, so report the one dispose() caused.
        if (decompressor.exitPorts.isNotEmpty) {
          decompressor.exitPorts.last.send(null);
        }

        await disposeFuture;
        decompressor.closeDivertedExitPorts();
      });

      await decompressor.decompress(_gzip('warmup'));

      final pendingError = decompressor
          .decompress(_gzip('x' * 1000))
          .then<Object?>(
            (_) => null,
            onError: (Object error) => error,
          );

      // Sent in the same turn, so the abort wins over the worker's reply.
      decompressor.messagePorts.first.send('unexpected message');
      await pumpEventQueue();

      expect(utf8.decode(await decompressor.decompress(_gzip('replacement'))), 'replacement');
      expect(decompressor.spawnCount, 2);

      // The aborted request reports its error only after the stale teardown
      // completes.
      decompressor.exitPorts.first.send(null);

      await expectLater(
        pendingError.timeout(const Duration(seconds: 2)),
        completion(isA<OhttpContentEncodingException>()),
      );

      expect(utf8.decode(await decompressor.decompress(_gzip('still alive'))), 'still alive');
      expect(decompressor.spawnCount, 2);
    });

    test('fails in-flight requests when disposed', () async {
      final decompressor = _newDecompressor();

      final pending = decompressor.decompress(_gzip('z' * 4000000));
      // Attach the expectation first: dispose completes the request while it
      // waits for the isolate, and an unobserved error fails the test.
      final expectation = expectLater(pending, throwsA(isA<OhttpContentEncodingException>()));

      await decompressor.dispose();
      await expectation;
    });

    test('rejects decompress after dispose', () async {
      final decompressor = _newDecompressor();

      await decompressor.dispose();

      await expectLater(decompressor.decompress(_gzip('x')), throwsA(isA<OhttpContentEncodingException>()));
    });

    test('concurrent dispose calls all complete', () async {
      final decompressor = _newDecompressor();

      await decompressor.decompress(_gzip('payload'));

      await Future.wait(<Future<void>>[decompressor.dispose(), decompressor.dispose(), decompressor.dispose()]);
      expect(decompressor.isSpawned, isFalse);
    });

    test('dispose is idempotent', () async {
      final decompressor = _newDecompressor();

      await decompressor.decompress(_gzip('x'));
      await decompressor.dispose();

      await expectLater(decompressor.dispose(), completes);
    });

    test('reports a worker spawn failure and recovers on retry', () async {
      final decompressor = _SpawnFailingDecompressor(
        maxDecompressedBytes: GzipContentEncodingDecompressor.defaultMaxDecompressedBodyBytes,
      );

      addTearDown(decompressor.dispose);

      await expectLater(
        decompressor.decompress(_gzip('unreachable')),
        throwsA(
          isA<OhttpContentEncodingException>().having((e) => e.cause, 'cause', isA<IsolateSpawnException>()).having(
            (e) => e.declaredContentCodings,
            'declaredContentCodings',
            <String>['gzip'],
          ),
        ),
      );
      expect(decompressor.isSpawned, isFalse);

      decompressor.shouldFailSpawn = false;

      const retriedPayload = 'after failed spawn';
      final decompressed = utf8.decode(await decompressor.decompress(_gzip(retriedPayload)));

      expect(decompressed, retriedPayload);
      expect(decompressor.isSpawned, isTrue);
    });

    test('reports a malformed payload as a FormatException', () async {
      final decompressor = _newDecompressor();

      addTearDown(decompressor.dispose);

      await expectLater(
        decompressor.decompress(Uint8List.fromList(<int>[1, 2, 3])),
        throwsA(isA<FormatException>()),
      );
    });

    test('keeps the worker alive after a malformed payload', () async {
      final decompressor = _CountingSpawnDecompressor();

      addTearDown(decompressor.dispose);

      await expectLater(
        decompressor.decompress(Uint8List.fromList(<int>[1, 2, 3])),
        throwsA(isA<FormatException>()),
      );

      expect(utf8.decode(await decompressor.decompress(_gzip('after error'))), 'after error');
      expect(decompressor.spawnCount, 1);
    });

    test('reports an unexpected decompressor error with its original cause', () async {
      final decompressor = IsolateGzipContentDecompressor(
        maxDecompressedBytes: GzipContentEncodingDecompressor.defaultMaxDecompressedBodyBytes,
        decompressor: const _ThrowingGzipDecompressor(),
      );

      addTearDown(decompressor.dispose);

      await expectLater(
        decompressor.decompress(_gzip('payload')),
        throwsA(
          isA<OhttpContentEncodingException>()
              .having((e) => e.declaredContentCodings, 'declaredContentCodings', <String>['gzip'])
              .having((e) => e.cause, 'cause', isA<StateError>()),
        ),
      );
    });
  });

  group('IsolateGzipContentDecompressor configuration', () {
    test('rejects a zero maxDecompressedBytes', () {
      expect(
        () => IsolateGzipContentDecompressor(maxDecompressedBytes: 0),
        throwsA(isA<OhttpConfigException>()),
      );
    });

    test('rejects a negative maxDecompressedBytes', () {
      expect(
        () => IsolateGzipContentDecompressor(maxDecompressedBytes: -1),
        throwsA(isA<OhttpConfigException>()),
      );
    });

    test('accepts a positive limit', () {
      final decompressor = IsolateGzipContentDecompressor(maxDecompressedBytes: 1);

      addTearDown(decompressor.dispose);

      expect(decompressor.maxDecompressedBytes, 1);
      expect(decompressor.isSpawned, isFalse);
    });
  });
}

Uint8List _gzip(String text) => Uint8List.fromList(gzip.encode(utf8.encode(text)));

IsolateGzipContentDecompressor _newDecompressor({
  int maxDecompressedBytes = GzipContentEncodingDecompressor.defaultMaxDecompressedBodyBytes,
}) => IsolateGzipContentDecompressor(maxDecompressedBytes: maxDecompressedBytes);

/// 16 MiB of zeros compresses to a few KiB and must be stopped by the limit.
Uint8List _bomb() => Uint8List.fromList(gzip.encode(Uint8List(16 * 1024 * 1024)));

/// Fails the first spawn the way the VM does when it cannot create an isolate,
/// then delegates to the real spawn so a retry can be observed.
class _SpawnFailingDecompressor extends IsolateGzipContentDecompressor {
  _SpawnFailingDecompressor({required super.maxDecompressedBytes});

  bool shouldFailSpawn = true;

  @override
  Future<Isolate> spawnWorkerIsolate({required SendPort messagePort, required SendPort exitPort}) {
    if (shouldFailSpawn) {
      return Future<Isolate>.error(IsolateSpawnException('simulated spawn failure'));
    }

    return super.spawnWorkerIsolate(messagePort: messagePort, exitPort: exitPort);
  }
}

/// Counts worker spawns so reuse across requests can be observed.
class _CountingSpawnDecompressor extends IsolateGzipContentDecompressor {
  _CountingSpawnDecompressor()
    : super(maxDecompressedBytes: GzipContentEncodingDecompressor.defaultMaxDecompressedBodyBytes);

  int spawnCount = 0;

  @override
  Future<Isolate> spawnWorkerIsolate({required SendPort messagePort, required SendPort exitPort}) {
    spawnCount++;

    return super.spawnWorkerIsolate(messagePort: messagePort, exitPort: exitPort);
  }
}

/// Records the ports of every spawned worker and diverts its exit notification,
/// so a test decides when a worker's exit is observed.
class _ManualExitDecompressor extends IsolateGzipContentDecompressor {
  _ManualExitDecompressor()
    : super(maxDecompressedBytes: GzipContentEncodingDecompressor.defaultMaxDecompressedBodyBytes);

  final messagePorts = <SendPort>[];
  final exitPorts = <SendPort>[];

  final _divertedExitPorts = <ReceivePort>[];

  int spawnCount = 0;

  void closeDivertedExitPorts() {
    for (final port in _divertedExitPorts) {
      port.close();
    }
  }

  @override
  Future<Isolate> spawnWorkerIsolate({required SendPort messagePort, required SendPort exitPort}) {
    spawnCount++;
    messagePorts.add(messagePort);
    exitPorts.add(exitPort);

    final divertedExitPort = ReceivePort();
    _divertedExitPorts.add(divertedExitPort);

    return super.spawnWorkerIsolate(messagePort: messagePort, exitPort: divertedExitPort.sendPort);
  }
}

/// Reports the name of the isolate it runs on, proving where decoding happened.
class _IsolateNameDecompressor extends GzipDecompressor {
  const _IsolateNameDecompressor();

  @override
  Uint8List decompressWithLimit(Uint8List gzipBytes, int maxDecompressedBytes) =>
      Uint8List.fromList(utf8.encode(Isolate.current.debugName ?? '<null>'));
}

/// Stands in for a decompressor bug: an [Error], not a malformed payload.
class _ThrowingGzipDecompressor extends GzipDecompressor {
  const _ThrowingGzipDecompressor();

  @override
  Uint8List decompressWithLimit(Uint8List gzipBytes, int maxDecompressedBytes) =>
      throw StateError('simulated decompressor bug');
}
