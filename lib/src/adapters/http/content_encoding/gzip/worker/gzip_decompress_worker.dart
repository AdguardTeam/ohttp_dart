part of 'gzip_decompress_isolate.dart';

/// The worker-side entrypoint: receives commands and sends decompression results.
abstract final class _GzipDecompressWorker {
  static void run(SendPort receivePort) {
    final commandReceiver = ReceivePort();

    receivePort.send(_WorkerReadyMessage(commandReceiver.sendPort));

    commandReceiver.listen((Object? message) {
      final command = message! as _GzipWorkerCommand;

      switch (command) {
        case _GzipDecompressCommand(:final id, :final input, :final maxDecompressedBytes):
          _decompress(receivePort, id, input, maxDecompressedBytes);
      }
    });
  }

  static void _decompress(SendPort receivePort, int id, TransferableTypedData input, int maxDecompressedBytes) {
    try {
      final decompressed = decompressGzipWithLimit(input.materialize().asUint8List(), maxDecompressedBytes);

      receivePort.send(
        _BodyDecompressedMessage(id, TransferableTypedData.fromList(<TypedData>[decompressed])),
      );
    } on OhttpSizeLimitException catch (error) {
      receivePort.send(
        _SizeLimitExceededMessage(
          id: id,
          message: error.message,
          limit: error.limit,
          actualSize: error.actualSize,
        ),
      );
    } on FormatException catch (error) {
      receivePort.send(_DecompressionFailedMessage(id, error.message));
    } catch (error) {
      receivePort.send(_DecompressionFailedMessage(id, error.toString()));
    }
  }
}
