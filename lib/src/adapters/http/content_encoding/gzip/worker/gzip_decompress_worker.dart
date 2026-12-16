part of '../isolate_gzip_content_decompressor.dart';

/// The worker-side entrypoint: receives commands and sends decompression results.
abstract final class _GzipDecompressWorker {
  static void run(_GzipDecompressWorkerSetup setup) {
    final commandReceiver = ReceivePort();

    setup.messagePort.send(_WorkerReadyMessage(commandReceiver.sendPort));

    commandReceiver.listen((Object? message) {
      final command = message! as _GzipWorkerCommand;

      switch (command) {
        case _GzipDecompressCommand(:final id, :final input, :final maxDecompressedBytes):
          _decompress(setup, id, input, maxDecompressedBytes);
      }
    });
  }

  static void _decompress(
    _GzipDecompressWorkerSetup setup,
    int id,
    TransferableTypedData input,
    int maxDecompressedBytes,
  ) {
    try {
      final decompressed = setup.decompressor.decompressWithLimit(
        input.materialize().asUint8List(),
        maxDecompressedBytes,
      );

      setup.messagePort.send(
        _BodyDecompressedMessage(id, TransferableTypedData.fromList(<TypedData>[decompressed])),
      );
    } on OhttpSizeLimitException catch (error) {
      setup.messagePort.send(
        _SizeLimitExceededMessage(
          id: id,
          message: error.message,
          limit: error.limit,
          actualSize: error.actualSize,
        ),
      );
    } on FormatException catch (error) {
      setup.messagePort.send(_DecompressionFailedMessage(id: id, message: error.message));
    } catch (error, stackTrace) {
      setup.messagePort.send(
        _UnexpectedDecompressionFailureMessage(
          id: id,
          error: error,
          stackTrace: stackTrace,
        ),
      );
    }
  }
}
