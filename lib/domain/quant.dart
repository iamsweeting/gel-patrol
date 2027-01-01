import 'dart:math' as math;
import 'dart:typed_data';

import 'models/band.dart';
import 'models/lane.dart';

/// 8-bit grayscale pixels, stored row-major as `rows[y][x]`.
class Gray8Image {
  Gray8Image(List<List<int>> rows, {this.sourceRgb})
    : rows = List<List<int>>.unmodifiable(
        rows.map((row) => List<int>.unmodifiable(row)).toList(growable: false),
      ) {
    if (rows.isEmpty || rows.first.isEmpty) {
      throw ArgumentError('Gray8Image must not be empty');
    }
    final width = rows.first.length;
    for (final row in rows) {
      if (row.length != width) {
        throw ArgumentError('Gray8Image rows must have equal width');
      }
      for (final value in row) {
        if (value < 0 || value > 255) {
          throw RangeError.range(value, 0, 255, 'gray8');
        }
      }
    }
  }

  final List<List<int>> rows;

  /// Optional original RGB samples (interleaved r,g,b uint8, row-major). The
  /// page-deviation geometry method uses the coloured pixels before grey
  /// conversion; it is never serialized and never changes the quantitative
  /// 8-bit grayscale values.
  final SourceRgb8? sourceRgb;

  int get height => rows.length;
  int get width => rows.first.length;

  int valueAt(int x, int y) => rows[y][x];

  Gray8Image inverted() => copyWithGray((value) => 255 - value);

  Gray8Image copyWithGray(int Function(int value) transform) => Gray8Image(
    <List<int>>[
      for (final row in rows) <int>[for (final value in row) transform(value)],
    ],
  );

  /// Full-scale linear mapping from 16-bit to 0..255; no auto gain.
  factory Gray8Image.from16Bit(List<List<int>> values) {
    final converted = <List<int>>[];
    for (final row in values) {
      final out = <int>[];
      for (final value in row) {
        out.add(map16To8(value));
      }
      converted.add(out);
    }
    return Gray8Image(converted);
  }
}

/// Immutable interleaved RGB8 pixel buffer used only by geometry detection.
class SourceRgb8 {
  SourceRgb8({required this.width, required this.height, required this.bytes})
    : assert(bytes.length == width * height * 3);

  final int width;
  final int height;
  final Uint8List bytes;

  int r(int x, int y) => bytes[(y * width + x) * 3];
  int g(int x, int y) => bytes[(y * width + x) * 3 + 1];
  int b(int x, int y) => bytes[(y * width + x) * 3 + 2];
}

/// `I8 = round(I16 / 65535 * 255)`, clamped only at the 16-bit input bounds.
int map16To8(int value) {
  if (value < 0 || value > 65535) {
    throw RangeError.range(value, 0, 65535, 'value');
  }
  return (value / 65535 * 255).round();
}

/// Applies the explicit protein-gel polarity normalization.
///
/// `inverted == true` computes `255 - gray`; otherwise the image is unchanged.
Gray8Image applyPolarity(Gray8Image image, {required bool inverted}) =>
    inverted ? image.inverted() : image;

double _median(List<int> values) {
  if (values.isEmpty) {
    throw ArgumentError('Cannot take median of an empty background window');
  }
  final sorted = List<int>.from(values)..sort();
  final middle = sorted.length ~/ 2;
  if (sorted.length.isOdd) return sorted[middle].toDouble();
  return (sorted[middle - 1] + sorted[middle]) / 2.0;
}

/// `B_lane(y)`: median of the pixels in up to
/// `background_window_px` columns immediately to the left and right of the
/// lane at row `y`. Columns outside the image are skipped.
double laneBackgroundAt(
  Gray8Image image, {
  required int y,
  required int laneLeft,
  required int laneRight,
  required int backgroundWindowPx,
}) {
  if (backgroundWindowPx < 1) {
    throw ArgumentError.value(
      backgroundWindowPx,
      'backgroundWindowPx',
      'must be >= 1',
    );
  }
  if (y < 0 || y >= image.height) {
    throw RangeError.range(y, 0, image.height - 1, 'y');
  }
  if (laneLeft < 0 || laneRight > image.width || laneRight <= laneLeft) {
    throw ArgumentError('Invalid lane column bounds');
  }
  final values = <int>[];
  final leftStart = math.max(0, laneLeft - backgroundWindowPx);
  for (var x = leftStart; x < laneLeft; x++) {
    values.add(image.rows[y][x]);
  }
  final rightEnd = math.min(image.width, laneRight + backgroundWindowPx);
  for (var x = laneRight; x < rightEnd; x++) {
    values.add(image.rows[y][x]);
  }
  if (values.isEmpty) {
    throw ArgumentError('No background columns available around the lane');
  }
  return _median(values);
}

/// Arithmetic-mean counterpart of [laneBackgroundAt] with identical column
/// selection, bounds checks and empty-window behavior.
double laneBackgroundMeanAt(
  Gray8Image image, {
  required int y,
  required int laneLeft,
  required int laneRight,
  required int backgroundWindowPx,
}) {
  if (backgroundWindowPx < 1) {
    throw ArgumentError.value(
      backgroundWindowPx,
      'backgroundWindowPx',
      'must be >= 1',
    );
  }
  if (y < 0 || y >= image.height) {
    throw RangeError.range(y, 0, image.height - 1, 'y');
  }
  if (laneLeft < 0 || laneRight > image.width || laneRight <= laneLeft) {
    throw ArgumentError('Invalid lane column bounds');
  }
  var sum = 0.0;
  var count = 0;
  final leftStart = math.max(0, laneLeft - backgroundWindowPx);
  for (var x = leftStart; x < laneLeft; x++) {
    sum += image.rows[y][x];
    count++;
  }
  final rightEnd = math.min(image.width, laneRight + backgroundWindowPx);
  for (var x = laneRight; x < rightEnd; x++) {
    sum += image.rows[y][x];
    count++;
  }
  if (count == 0) {
    throw ArgumentError('No background columns available around the lane');
  }
  return sum / count;
}

/// The fixed `area_au` definition:
///
/// `max(0, Σ over band pixels of (I(x,y) - B_lane(y)))`
///
/// The clamp is applied once after the whole sum. Negative deviations
/// therefore offset positive signal; the returned area is never negative.
/// `laneRight` and `bandBottom` are exclusive. [image] is already 8-bit and
/// polarity-normalized.
double areaAu({
  required Gray8Image image,
  required int laneLeft,
  required int laneRight,
  required int bandTop,
  required int bandBottom,
  required int backgroundWindowPx,
}) {
  if (backgroundWindowPx < 1) {
    throw ArgumentError.value(
      backgroundWindowPx,
      'backgroundWindowPx',
      'must be >= 1',
    );
  }
  if (laneLeft < 0 ||
      laneRight > image.width ||
      laneRight <= laneLeft ||
      bandTop < 0 ||
      bandBottom > image.height ||
      bandBottom <= bandTop) {
    throw ArgumentError('Invalid lane or band bounds');
  }
  var total = 0.0;
  for (var y = bandTop; y < bandBottom; y++) {
    final background = laneBackgroundAt(
      image,
      y: y,
      laneLeft: laneLeft,
      laneRight: laneRight,
      backgroundWindowPx: backgroundWindowPx,
    );
    for (var x = laneLeft; x < laneRight; x++) {
      total += image.rows[y][x] - background;
    }
  }
  return total > 0 ? total : 0;
}

/// Relative percentages for one sample lane. Marker/empty lanes return null
/// for every band. The denominator is the sum of `areaAu` over **all** bands
/// in this sample lane (below_loq and saturated included).
List<double?> relativePercentagesForLane({
  required Lane lane,
  required List<Band> laneBands,
}) {
  if (lane.role != LaneRole.sample) {
    return List<double?>.filled(laneBands.length, null);
  }
  final total = laneBands.fold<double>(
    0,
    (sum, band) => sum + (band.areaAu ?? 0),
  );
  if (laneBands.isEmpty || total <= 0) {
    return List<double?>.filled(laneBands.length, null);
  }
  return <double?>[
    for (final band in laneBands)
      band.areaAu == null ? null : band.areaAu! / total * 100.0,
  ];
}

/// Recomputes `relativePercent` for every band from its lane's full set.
List<Band> assignRelativePercentages({
  required List<Lane> lanes,
  required List<Band> bands,
}) {
  final byLane = <int, List<Band>>{};
  for (final band in bands) {
    byLane.putIfAbsent(band.laneIndex, () => <Band>[]).add(band);
  }
  final result = <Band>[];
  for (final lane in lanes) {
    final laneBands = byLane[lane.index] ?? const <Band>[];
    final percentages = relativePercentagesForLane(
      lane: lane,
      laneBands: laneBands,
    );
    for (var i = 0; i < laneBands.length; i++) {
      result.add(laneBands[i].copyWith(relativePercent: percentages[i]));
    }
  }
  // Preserve bands whose lane was not listed (defensive; valid input has none).
  final handled = lanes.map((e) => e.index).toSet();
  for (final band in bands) {
    if (!handled.contains(band.laneIndex)) result.add(band);
  }
  return result;
}

/// Negative means [a] ranks ahead of [b] as the main-band candidate.
///
/// Order: larger area, larger peak height, lower y center (larger y),
/// lexicographically smaller sample id. The sample-id key is included for
/// callers comparing candidates from different lanes; within one lane it is
/// necessarily equal.
int compareMainBandCandidates(
  Band a,
  Band b, {
  String? sampleIdA,
  String? sampleIdB,
}) {
  final aArea = a.areaAu;
  final bArea = b.areaAu;
  if (aArea == null && bArea != null) return 1;
  if (aArea != null && bArea == null) return -1;
  final area = aArea == null || bArea == null ? 0 : bArea.compareTo(aArea);
  if (area != 0) return area;
  final aHeight = a.peakHeight;
  final bHeight = b.peakHeight;
  if (aHeight != null && bHeight != null) {
    final height = bHeight.compareTo(aHeight);
    if (height != 0) return height;
  }
  final upper = a.centerSPx.compareTo(b.centerSPx);
  if (upper != 0) return upper;
  final id = a.bandId.compareTo(b.bandId);
  if (id != 0) return id;
  return 0;
}

/// Zero-based index of the main band among [laneBands], or null for no bands.
int? mainBandIndex(List<Band> laneBands, {String? sampleId}) {
  if (laneBands.isEmpty) return null;
  int? best;
  for (var i = 0; i < laneBands.length; i++) {
    if (laneBands[i].areaAu == null) continue;
    if (best == null) {
      best = i;
      continue;
    }
    final cmp = compareMainBandCandidates(
      laneBands[i],
      laneBands[best],
      sampleIdA: sampleId,
      sampleIdB: sampleId,
    );
    if (cmp < 0) best = i;
  }
  return best;
}

/// Resolve the authoritative lane main-band id without recomputing the rule.
/// A non-null id that does not identify exactly one band in the lane is data
/// inconsistency and must fail rather than fall back to recomputation.
Band? mainBandForLane(Lane lane, Iterable<Band> laneBands) {
  if (lane.role != LaneRole.sample) return null;
  final id = lane.mainBandId;
  if (id == null) return null;
  final matches = laneBands
      .where((band) => band.laneIndex == lane.index && band.bandId == id)
      .toList(growable: false);
  if (matches.length != 1) {
    throw FormatException(
      'Main band id $id not found uniquely in lane ${lane.laneId}',
    );
  }
  return matches.single;
}
