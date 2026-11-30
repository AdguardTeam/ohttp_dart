import 'dart:io';
import 'dart:typed_data';

import '../limited_byte_sink.dart';

/// Decompresses [gzipBytes] while enforcing [maxDecompressedBytes] inside the sink.
Uint8List decompressGzipWithLimit(Uint8List gzipBytes, int maxDecompressedBytes) {
  final sink = LimitedByteSink(maxDecompressedBytes);
  final conversion = gzip.decoder.startChunkedConversion(sink);

  conversion
    ..add(gzipBytes)
    ..close();

  return sink.takeBytes();
}
