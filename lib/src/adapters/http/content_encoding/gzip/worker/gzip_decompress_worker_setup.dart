part of '../isolate_gzip_content_decompressor.dart';

/// Parameters passed to the gzip decompress worker isolate on spawn.
final class _GzipDecompressWorkerSetup {
  /// Port the worker sends its readiness and results to.
  final SendPort messagePort;

  /// Decompression the worker runs for every command.
  final GzipDecompressor decompressor;

  const _GzipDecompressWorkerSetup({
    required this.messagePort,
    required this.decompressor,
  });
}
