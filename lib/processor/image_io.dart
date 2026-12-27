import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

import '../domain/naming.dart';
import '../domain/params.dart';
import '../domain/quant.dart';

/// Raised when a RAW file cannot be validated or decoded. No output files are
/// produced by any caller before this point.
class ImageDecodeError implements Exception {
  ImageDecodeError(this.message);

  final String message;

  @override
  String toString() => 'IMAGE_DECODE_FAILED: $message';
}

/// Raised by [toGray8] for RAW inputs whose channels are not 8-bit.
class UnsupportedBitDepth implements Exception {
  UnsupportedBitDepth(this.bits);

  final int bits;

  @override
  String toString() => 'UNSUPPORTED_BIT_DEPTH: $bits';
}

/// Validated decoded RAW. [image] is the pure-Dart `image` package buffer;
/// [bytes] are the untouched original file bytes used for SHA-256.
class LoadedRaw {
  LoadedRaw({
    required this.path,
    required this.bytes,
    required this.image,
    required this.sha256,
    required this.width,
    required this.height,
    required this.channels,
    required this.bitsPerChannel,
    required this.parsedName,
  });

  final String path;
  final Uint8List bytes;
  final img.Image image;
  final String sha256;
  final int width;
  final int height;

  /// Channel count of the decoded source: 1 (gray), 3 (colour) or 4 (RGBA).
  final int channels;
  final int bitsPerChannel;
  final ParsedFileName parsedName;

  String get fileName => parsedName.fileName;
  String get project => parsedName.project!;
  String get rawSampleId => parsedName.rawSampleId!;
  String get baseName => parsedName.base;
}

final RegExp _jpegOrPngExtension = RegExp(
  r'\.(?:png|jpe?g)$',
  caseSensitive: false,
);

/// Decode a managed RAW name (`.png` or the fixture `.jpg`/`.jpeg` spelling),
/// compute SHA-256 over the exact file bytes and report dimensions/channels.
///
/// The RAW file is opened read-only. Any naming, IO or decode failure raises
/// [ImageDecodeError]; no output is written here.
Future<LoadedRaw> loadRaw(String rawPath) async {
  final fileName = p.basename(rawPath);
  ParsedFileName parsed;
  try {
    if (!fileName.startsWith('RAW_') || !_jpegOrPngExtension.hasMatch(fileName)) {
      throw const FormatException('RAW file name must be RAW_..._yyyyMMdd_HHmmss.(png|jpg)');
    }
    // FileNaming.parse owns the timestamp / identifier grammar. RAW fixtures
    // are JPEG, so validate the same stem through its canonical .png form.
    final canonicalName = fileName.replaceFirst(_jpegOrPngExtension, '.png');
    parsed = FileNaming.parse(canonicalName);
    if (parsed.kind != ArtifactKind.raw) {
      throw const FormatException('not a RAW name');
    }
  } on FormatException catch (error) {
    throw ImageDecodeError('invalid RAW filename "$fileName": ${error.message}');
  }
  parsed = ParsedFileName(
    fileName: fileName,
    kind: parsed.kind,
    base: parsed.base,
    project: parsed.project,
    rawSampleId: parsed.rawSampleId,
    capturedAt: parsed.capturedAt,
  );

  final Uint8List bytes;
  try {
    bytes = await File(rawPath).readAsBytes();
  } on FileSystemException catch (error) {
    throw ImageDecodeError('cannot read RAW file: ${error.message}');
  }
  if (bytes.isEmpty) {
    throw ImageDecodeError('RAW file is empty');
  }
  final digest = sha256.convert(bytes).toString();

  img.Image? decoded;
  try {
    decoded = img.decodeImage(bytes);
  } catch (error) {
    throw ImageDecodeError('image decoder rejected the bytes: $error');
  }
  if (decoded == null || decoded.width <= 0 || decoded.height <= 0) {
    throw ImageDecodeError('image decoder returned no pixels');
  }
  // PNG stores the per-channel bit depth in the IHDR byte at offset 24.
  // JPEG is always 8-bit in the supported decoder; other formats fall back to
  // the decoded sample format.
  final isPng =
      bytes.length > 24 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47;
  final bits = isPng
      ? bytes[24]
      : (decoded.format == img.Format.uint16 ? 16 : 8);
  return LoadedRaw(
    path: rawPath,
    bytes: bytes,
    image: decoded,
    sha256: digest,
    width: decoded.width,
    height: decoded.height,
    channels: decoded.numChannels,
    bitsPerChannel: bits,
    parsedName: parsed,
  );
}

/// Convert a decoded RAW to 8-bit grayscale.
///
/// * single-channel input is used directly;
/// * 3/4-channel input is weighted by `image.gray8.weights_rgb` and rounded to
///   the nearest 0–255 level (alpha is dropped, never premultiplied);
/// * any non-8-bit channel depth raises [UnsupportedBitDepth].
///
/// The untouched RGB8 samples travel with the [Gray8Image] so geometry can
/// apply the max-channel page deviation before grayscale conversion.
Gray8Image toGray8(LoadedRaw raw, AnalysisParams p) {
  if (raw.bitsPerChannel != 8) {
    throw UnsupportedBitDepth(raw.bitsPerChannel);
  }
  final weights = p.numberList('image.gray8.weights_rgb');
  if (weights.length != 3) {
    throw const FormatException('image.gray8.weights_rgb must have 3 values');
  }
  final w = raw.width;
  final h = raw.height;
  if (raw.image.width != w || raw.image.height != h) {
    throw ImageDecodeError('decoded dimensions changed after loadRaw');
  }
  final singleChannel = raw.channels == 1;
  final rows = <List<int>>[];
  final rgb = Uint8List(w * h * 3);
  for (var y = 0; y < h; y++) {
    final row = List<int>.filled(w, 0);
    for (var x = 0; x < w; x++) {
      final px = raw.image.getPixel(x, y);
      if (singleChannel) {
        final value = px.r.round().clamp(0, 255);
        row[x] = value;
        final offset = (y * w + x) * 3;
        rgb[offset] = value;
        rgb[offset + 1] = value;
        rgb[offset + 2] = value;
      } else {
        final r = px.r.round().clamp(0, 255);
        final g = px.g.round().clamp(0, 255);
        final b = px.b.round().clamp(0, 255);
        final weighted = weights[0] * r + weights[1] * g + weights[2] * b;
        row[x] = weighted.round().clamp(0, 255);
        final offset = (y * w + x) * 3;
        rgb[offset] = r;
        rgb[offset + 1] = g;
        rgb[offset + 2] = b;
      }
    }
    rows.add(row);
  }
  return Gray8Image(
    rows,
    sourceRgb: SourceRgb8(width: w, height: h, bytes: rgb),
  );
}
