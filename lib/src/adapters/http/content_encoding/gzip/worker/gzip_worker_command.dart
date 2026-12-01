part of '../isolate_gzip_content_decompressor.dart';

/// Commands sent from the main isolate to the gzip worker isolate.
sealed class _GzipWorkerCommand {
  const _GzipWorkerCommand();
}

/// A command to decompress one gzip body.
final class _GzipDecompressCommand extends _GzipWorkerCommand {
  final int id;
  final TransferableTypedData input;
  final int maxDecompressedBytes;

  const _GzipDecompressCommand({
    required this.id,
    required this.input,
    required this.maxDecompressedBytes,
  });
}
