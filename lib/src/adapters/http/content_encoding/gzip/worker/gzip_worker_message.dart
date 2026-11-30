part of 'gzip_decompress_isolate.dart';

/// Messages sent by the decompress worker isolate back to [_GzipWorkerConnection].

sealed class _GzipWorkerMessage {}

/// The worker is ready to receive commands via [commandPort].
final class _WorkerReadyMessage implements _GzipWorkerMessage {
  final SendPort commandPort;

  const _WorkerReadyMessage(this.commandPort);
}

/// A successful decompression result for one request.
final class _BodyDecompressedMessage implements _GzipWorkerMessage {
  final int id;
  final TransferableTypedData data;

  const _BodyDecompressedMessage(this.id, this.data);
}

/// Decompressed output exceeded the configured limit.
final class _SizeLimitExceededMessage implements _GzipWorkerMessage {
  final int id;
  final String message;
  final int limit;
  final int actualSize;

  const _SizeLimitExceededMessage({
    required this.id,
    required this.message,
    required this.limit,
    required this.actualSize,
  });
}

/// Decompression failed; [message] is reported as a [FormatException].
final class _DecompressionFailedMessage implements _GzipWorkerMessage {
  final int id;
  final String message;

  const _DecompressionFailedMessage(this.id, this.message);
}
