import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:ohttp_dart/src/exceptions.dart';

import 'gzip_content_coding_constants.dart';
import 'gzip_content_decompressor.dart';
import 'gzip_decompressor.dart';

part 'worker/gzip_decompress_worker.dart';
part 'worker/gzip_decompress_worker_setup.dart';
part 'worker/gzip_worker_command.dart';
part 'worker/gzip_worker_message.dart';

/// Default [GzipContentDecompressor] that inflates gzip on a lazily spawned
/// worker isolate.
///
/// The isolate processes one body at a time. [dispose] is idempotent and
/// releases it; a later [decompress] call throws
/// [OhttpContentEncodingException]. Unexpected worker failures are reported the
/// same way, with the original error as `cause`; a malformed payload throws
/// [FormatException]. If the isolate exits, the next [decompress] starts a new
/// isolate.
class IsolateGzipContentDecompressor implements GzipContentDecompressor {
  /// Debug name of the worker isolate that inflates gzip bodies.
  static const String workerDebugName = 'ohttp-gzip-decompress';

  static const Duration _handshakeTimeout = Duration(seconds: 3);

  static int _validateMaxDecompressedBytes(int value) {
    if (value <= 0) {
      throw OhttpConfigException(
        'maxDecompressedBytes must be positive, got $value',
        stackTrace: StackTrace.current,
      );
    }

    return value;
  }

  /// Maximum decompressed body size, in bytes.
  final int maxDecompressedBytes;

  /// Runs inside the worker isolate.
  final GzipDecompressor _decompressor;

  /// Creates an isolate-backed decompressor with the given size limit.
  IsolateGzipContentDecompressor({
    required int maxDecompressedBytes,
    @visibleForTesting GzipDecompressor decompressor = const GzipDecompressor(),
  }) : maxDecompressedBytes = _validateMaxDecompressedBytes(maxDecompressedBytes),
       _decompressor = decompressor;

  final _pendingRequests = <int, Completer<Uint8List>>{};

  int _nextRequestId = 0;
  Future<void>? _disposeFuture;

  Future<SendPort>? _spawnFuture;
  Isolate? _isolate;

  ReceivePort? _receivePort;
  ReceivePort? _exitPort;
  SendPort? _workerSendPort;
  Completer<SendPort>? _handshakeCompleter;

  Completer<void>? _workerExitCompleter;

  /// Whether a worker isolate is currently alive.
  @visibleForTesting
  bool get isSpawned => _isolate != null;

  @override
  Future<Uint8List> decompress(Uint8List gzipBytes) async {
    if (_disposeFuture != null) {
      throw _exception('Gzip decompress isolate is disposed');
    }

    try {
      final workerSendPort = await _ensureWorkerStarted();

      return await _sendDecompressCommand(workerSendPort, gzipBytes);
    } on _GzipWorkerUnusableException catch (error, stackTrace) {
      await _shutdownWorker();
      throw _exception('Gzip decompress worker exited', cause: error, stackTrace: stackTrace);
    }
  }

  /// Spawns the worker isolate. Overridable so tests can simulate a spawn failure
  @visibleForTesting
  Future<Isolate> spawnWorkerIsolate({required SendPort messagePort, required SendPort exitPort}) => Isolate.spawn(
    _GzipDecompressWorker.run,
    _GzipDecompressWorkerSetup(
      messagePort: messagePort,
      decompressor: _decompressor,
    ),
    debugName: workerDebugName,
    onExit: exitPort,
  );

  /// For testing only: kills the current worker isolate without disposing the decompressor itself.
  @visibleForTesting
  Future<void> debugKillWorker() async {
    final workerIsolate = _isolate;

    if (workerIsolate == null) {
      return;
    }

    final workerExitFuture = _workerExitCompleter?.future;
    workerIsolate.kill(priority: Isolate.immediate);

    if (workerExitFuture != null) {
      await workerExitFuture;
    }

    if (identical(_isolate, workerIsolate)) {
      _isolate = null;
    }
  }

  /// Stops the worker isolate and releases its resources, storing the teardown
  /// future so concurrent `dispose` calls cannot start a second shutdown.
  @override
  Future<void> dispose() {
    final disposeFuture = _disposeFuture;

    if (disposeFuture != null) {
      return disposeFuture;
    }

    return _disposeFuture = _dispose();
  }

  /// Returns the live worker send port, starting the worker at most once so
  /// concurrent callers never spawn duplicate isolates.
  Future<SendPort> _ensureWorkerStarted() {
    final existingWorkerSendPort = _workerSendPort;

    if (existingWorkerSendPort != null) {
      return Future<SendPort>.value(existingWorkerSendPort);
    }

    final spawnFuture = _spawnFuture;

    if (spawnFuture != null) {
      return spawnFuture;
    }

    final startFuture = _startWorker();
    _spawnFuture = startFuture;

    return startFuture.whenComplete(() {
      if (identical(_spawnFuture, startFuture)) {
        _spawnFuture = null;
      }
    });
  }

  Future<SendPort> _startWorker() async {
    final receivePort = ReceivePort();
    final exitPort = ReceivePort();

    final Isolate workerIsolate;

    try {
      workerIsolate = await spawnWorkerIsolate(messagePort: receivePort.sendPort, exitPort: exitPort.sendPort);
    } catch (error, stackTrace) {
      receivePort.close();
      exitPort.close();

      throw _exception(
        'Gzip decompress worker failed to start',
        cause: error,
        stackTrace: stackTrace,
      );
    }

    _isolate = workerIsolate;
    _receivePort = receivePort;
    _exitPort = exitPort;

    final handshakeCompleter = Completer<SendPort>();
    _handshakeCompleter = handshakeCompleter;
    _workerExitCompleter = Completer<void>();
    _workerSendPort = null;

    receivePort.listen((message) => _onMessage(receivePort, message));
    exitPort.listen((_) => _onExit(exitPort));

    try {
      final workerSendPort = await handshakeCompleter.future.timeout(_handshakeTimeout);

      if (_disposeFuture != null) {
        await _shutdownWorker();
        throw _exception('Gzip decompress isolate is disposed');
      }

      _workerSendPort = workerSendPort;

      return workerSendPort;
    } on TimeoutException catch (error, stackTrace) {
      await _shutdownWorker();
      throw _exception('Gzip decompress worker handshake timed out', cause: error, stackTrace: stackTrace);
    } catch (_) {
      await _shutdownWorker();
      rethrow;
    }
  }

  Future<Uint8List> _sendDecompressCommand(SendPort workerSendPort, Uint8List gzipBytes) {
    final id = _nextRequestId++;
    final completer = Completer<Uint8List>();
    _pendingRequests[id] = completer;

    workerSendPort.send(
      _GzipDecompressCommand(
        id: id,
        input: TransferableTypedData.fromList(<TypedData>[gzipBytes]),
        maxDecompressedBytes: maxDecompressedBytes,
      ),
    );

    return completer.future;
  }

  void _onMessage(ReceivePort receivePort, Object? message) {
    if (!identical(_receivePort, receivePort)) {
      return;
    }

    if (message is! _GzipWorkerMessage) {
      // Only this library sends on the receive port, so a foreign message means
      // the connection is unusable; tear the worker down so the next request
      // spawns a fresh isolate instead of hanging without a deadline.
      _abortPendingHandshake();
      _abortPendingRequests();
      unawaited(_shutdownWorker());

      return;
    }

    switch (message) {
      case _WorkerReadyMessage(commandPort: final workerSendPort):
        final handshakeCompleter = _handshakeCompleter;
        if (handshakeCompleter != null && !handshakeCompleter.isCompleted) {
          handshakeCompleter.complete(workerSendPort);
        }

      case _BodyDecompressedMessage(:final id, :final data):
        final decompressedBody = data.materialize().asUint8List();
        _pendingRequests.remove(id)?.complete(decompressedBody);

      case _SizeLimitExceededMessage(:final id, :final message, :final limit, :final actualSize):
        _pendingRequests
            .remove(id)
            ?.completeError(
              OhttpSizeLimitException(message, limit: limit, actualSize: actualSize),
              StackTrace.current,
            );

      case _DecompressionFailedMessage(:final id, :final message):
        _pendingRequests
            .remove(id)
            ?.completeError(
              FormatException(message),
              StackTrace.current,
            );

      case _UnexpectedDecompressionFailureMessage(:final id, :final error, :final stackTrace):
        _pendingRequests
            .remove(id)
            ?.completeError(
              _exception('Gzip decompression failed unexpectedly', cause: error, stackTrace: stackTrace),
              stackTrace,
            );
    }
  }

  /// Handles the isolate exit signal, whether expected or a crash.
  void _onExit(ReceivePort exitPort) {
    if (!identical(_exitPort, exitPort)) {
      return;
    }

    _abortPendingHandshake();
    _abortPendingRequests();
    _workerExitCompleter?.complete();
    _closePorts();

    _isolate = null;
    _workerSendPort = null;
    _handshakeCompleter = null;
    _workerExitCompleter = null;
  }

  void _abortPendingHandshake() {
    final handshakeCompleter = _handshakeCompleter;
    if (handshakeCompleter != null && !handshakeCompleter.isCompleted) {
      handshakeCompleter.completeError(
        const _GzipWorkerUnusableException(),
        StackTrace.current,
      );
    }
  }

  void _abortPendingRequests() {
    for (final completer in _pendingRequests.values) {
      if (!completer.isCompleted) {
        completer.completeError(
          const _GzipWorkerUnusableException(),
          StackTrace.current,
        );
      }
    }

    _pendingRequests.clear();
  }

  Future<void> _dispose() async {
    final spawnFuture = _spawnFuture;
    _spawnFuture = null;

    if (spawnFuture != null) {
      // An in-flight spawn tears down its own isolate when it observes disposal;
      // awaiting it keeps dispose from returning during that teardown.
      try {
        await spawnFuture;
      } catch (_) {
        // Either the spawn failed or it refused a disposed isolate; the isolate
        // is already released on both paths.
      }
    }

    await _shutdownWorker();
  }

  Future<void> _shutdownWorker() async {
    final workerIsolate = _isolate;
    final workerExitFuture = _workerExitCompleter?.future;

    _workerSendPort = null;
    _abortPendingRequests();

    if (workerIsolate != null) {
      workerIsolate.kill(priority: Isolate.immediate);
    }

    if (workerExitFuture != null) {
      await workerExitFuture;
    }

    _closePorts();
    _isolate = null;
    _handshakeCompleter = null;
    _workerExitCompleter = null;
  }

  /// Closes both ports, whether the worker was disposed or died.
  void _closePorts() {
    _receivePort?.close();
    _exitPort?.close();
    _receivePort = null;
    _exitPort = null;
  }

  OhttpContentEncodingException _exception(String message, {Object? cause, StackTrace? stackTrace}) =>
      OhttpContentEncodingException(
        message,
        declaredContentCodings: const <String>[GzipContentCodingConstants.gzip],
        cause: cause,
        stackTrace: stackTrace,
      );
}

/// Signals that the worker connection cannot serve requests: the isolate exited
/// or never became ready, the decompressor was disposed, or a message violated
/// the worker protocol.
class _GzipWorkerUnusableException implements Exception {
  const _GzipWorkerUnusableException();
}
