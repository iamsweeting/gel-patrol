import 'dart:math' as math;

import '../domain/models/gel_image.dart';
import '../domain/params.dart';
import '../domain/quant.dart';

/// Raised when a supplied gel quadrilateral is degenerate / outside the image
/// or the perspective system cannot be solved. Maps to `GEOMETRY_FAILED`.
class GeometryFailed implements Exception {
  GeometryFailed(this.message);

  final String message;

  @override
  String toString() => 'GEOMETRY_FAILED: $message';
}

/// Source-image gel corners in clockwise order: top-left, top-right,
/// bottom-right, bottom-left.
class GelQuad {
  GelQuad(this.topLeft, this.topRight, this.bottomRight, this.bottomLeft);

  final math.Point<double> topLeft;
  final math.Point<double> topRight;
  final math.Point<double> bottomRight;
  final math.Point<double> bottomLeft;

  List<math.Point<double>> get points => <math.Point<double>>[
    topLeft,
    topRight,
    bottomRight,
    bottomLeft,
  ];
}

/// Result of geometry correction. All pixel coordinates of [gray8] live in
/// the rectified coordinate system. [homographyPx] is the row-major 3x3
/// matrix mapping RAW homogeneous coordinates to rectified coordinates;
/// [rectToSourcePx] is its inverse used for resampling.
class RectifiedImage {
  RectifiedImage({
    required this.gray8,
    required this.method,
    required this.quad,
    required this.roi,
    required this.sourceWidth,
    required this.sourceHeight,
    required this.homographyPx,
    required this.rectToSourcePx,
    this.confidence = 0,
    this.warnings = const <String>[],
  });

  final Gray8Image gray8;

  /// `auto` for a detected gel quad, `fallback_full_frame` for the whole image.
  final String method;

  /// Source-pixel gel quad; null for `fallback_full_frame`.
  final GelQuad? quad;

  /// Bounding rectangle of the gel in source coordinates (full frame fallback).
  final Rect roi;
  final int sourceWidth;
  final int sourceHeight;
  final List<double> homographyPx;
  final List<double> rectToSourcePx;
  final double confidence;
  final List<String> warnings;

  int get width => gray8.width;
  int get height => gray8.height;
  bool get isFallback => method == 'fallback_full_frame';
}

double _medianOf(List<int> values) {
  final sorted = List<int>.from(values)..sort();
  final middle = sorted.length ~/ 2;
  if (sorted.length.isOdd) return sorted[middle].toDouble();
  return (sorted[middle - 1] + sorted[middle]) / 2.0;
}

/// Longest contiguous run of indices whose fraction is >= [minimum]. Runs
/// separated by a gap no wider than [maxGap] indices are bridged first, so a
/// gel broken by hairline page seams is still treated as one rectangle.
List<int> _longestBridgedRun(
  List<double> fractions,
  double minimum,
  int maxGap,
) {
  final runs = <List<int>>[];
  int? start;
  for (var i = 0; i < fractions.length; i++) {
    if (fractions[i] >= minimum) {
      start ??= i;
    } else if (start != null) {
      runs.add(<int>[start, i - 1]);
      start = null;
    }
  }
  if (start != null) runs.add(<int>[start, fractions.length - 1]);
  if (runs.isEmpty) return <int>[-1, -1];
  final merged = <List<int>>[];
  for (final run in runs) {
    if (merged.isNotEmpty && run[0] - merged.last[1] - 1 <= maxGap) {
      merged.last[1] = run[1];
    } else {
      merged.add(<int>[run[0], run[1]]);
    }
  }
  var best = merged.first;
  for (final run in merged.skip(1)) {
    if (run[1] - run[0] > best[1] - best[0]) best = run;
  }
  return best;
}

/// Page-main-colour deviation method (task book v3.3 §19 P1):
/// estimate the page colour from four corner patches, mark pixels whose
/// max-channel deviation reaches `geometry.page_deviation_gray8`, project the
/// non-page fractions onto rows and columns, take the longest qualifying
/// (narrow-gap bridged) intervals, and accept only when the resulting
/// rectangle covers at least `geometry.min_area_ratio` of the image.
GelQuad? detectGelQuad(Gray8Image g, AnalysisParams p) {
  final w = g.width;
  final h = g.height;
  final patch = math.min(
    p.intValue('geometry.page_patch_px'),
    math.min(w ~/ 2, h ~/ 2),
  );
  if (patch < 1) return null;

  final source = g.sourceRgb;
  final cornerR = <int>[];
  final cornerG = <int>[];
  final cornerB = <int>[];
  for (var y = 0; y < h; y++) {
    final inYBand = y < patch || y >= h - patch;
    if (!inYBand) continue;
    for (var x = 0; x < w; x++) {
      final inXBand = x < patch || x >= w - patch;
      if (!inXBand) continue;
      if (source != null) {
        cornerR.add(source.r(x, y));
        cornerG.add(source.g(x, y));
        cornerB.add(source.b(x, y));
      } else {
        final v = g.rows[y][x];
        cornerR.add(v);
        cornerG.add(v);
        cornerB.add(v);
      }
    }
  }
  if (cornerR.isEmpty) return null;
  final pageR = _medianOf(cornerR);
  final pageG = _medianOf(cornerG);
  final pageB = _medianOf(cornerB);
  final deviation = p.number('geometry.page_deviation_gray8');

  final rowCount = List<int>.filled(h, 0);
  final colCount = List<int>.filled(w, 0);
  if (source != null) {
    for (var y = 0; y < h; y++) {
      final rowOffset = y * w;
      for (var x = 0; x < w; x++) {
        final offset = (rowOffset + x) * 3;
        final dr = (source.bytes[offset] - pageR).abs();
        final dg = (source.bytes[offset + 1] - pageG).abs();
        final db = (source.bytes[offset + 2] - pageB).abs();
        final d = math.max(dr, math.max(dg, db));
        if (d >= deviation) {
          rowCount[y]++;
          colCount[x]++;
        }
      }
    }
  } else {
    // Grayscale-only callers: max-channel deviation of an achromatic pixel is
    // its absolute gray-level difference from the corner-median page gray.
    final pageGray = _medianOf(cornerR);
    for (var y = 0; y < h; y++) {
      final row = g.rows[y];
      for (var x = 0; x < w; x++) {
        if ((row[x] - pageGray).abs() >= deviation) {
          rowCount[y]++;
          colCount[x]++;
        }
      }
    }
  }

  final rowFraction = List<double>.filled(h, 0);
  final colFraction = List<double>.filled(w, 0);
  for (var y = 0; y < h; y++) {
    rowFraction[y] = rowCount[y] / w;
  }
  for (var x = 0; x < w; x++) {
    colFraction[x] = colCount[x] / h;
  }
  final gapFraction = p.number('geometry.max_gap_fraction');
  final rows = _longestBridgedRun(
    rowFraction,
    p.number('geometry.min_row_fraction'),
    math.max(0, (h * gapFraction).round()),
  );
  final cols = _longestBridgedRun(
    colFraction,
    p.number('geometry.min_col_fraction'),
    math.max(0, (w * gapFraction).round()),
  );
  if (rows[0] < 0 || cols[0] < 0) return null;
  final rectWidth = cols[1] - cols[0] + 1;
  final rectHeight = rows[1] - rows[0] + 1;
  final areaRatio = (rectWidth * rectHeight) / (w * h);
  if (areaRatio < p.number('geometry.min_area_ratio')) return null;
  final left = cols[0].toDouble();
  final right = cols[1].toDouble();
  final top = rows[0].toDouble();
  final bottom = rows[1].toDouble();
  return GelQuad(
    math.Point<double>(left, top),
    math.Point<double>(right, top),
    math.Point<double>(right, bottom),
    math.Point<double>(left, bottom),
  );
}

/// Solve a square linear system with Gaussian elimination and partial pivoting.
List<double> _solve(List<List<double>> a, List<double> b) {
  final n = b.length;
  for (var col = 0; col < n; col++) {
    var pivot = col;
    for (var r = col + 1; r < n; r++) {
      if (a[r][col].abs() > a[pivot][col].abs()) pivot = r;
    }
    if (!a[pivot][col].isFinite || a[pivot][col].abs() < 1e-12) {
      throw GeometryFailed('singular perspective system');
    }
    final tempRow = a[col];
    a[col] = a[pivot];
    a[pivot] = tempRow;
    final tempB = b[col];
    b[col] = b[pivot];
    b[pivot] = tempB;
    final diagonal = a[col][col];
    for (var c = col; c < n; c++) {
      a[col][c] /= diagonal;
    }
    b[col] /= diagonal;
    for (var r = 0; r < n; r++) {
      if (r == col) continue;
      final factor = a[r][col];
      if (factor == 0) continue;
      for (var c = col; c < n; c++) {
        a[r][c] -= factor * a[col][c];
      }
      b[r] -= factor * b[col];
    }
  }
  return b;
}

/// Returns the row-major 3x3 homography mapping rectified pixel coordinates
/// (destination) to source pixel coordinates.
List<double> _rectToSource(
  GelQuad quad,
  int outWidth,
  int outHeight,
) {
  final destination = <List<double>>[
    <double>[0, 0],
    <double>[outWidth - 1, 0],
    <double>[outWidth - 1, outHeight - 1],
    <double>[0, outHeight - 1],
  ];
  final matrix = <List<double>>[];
  final rhs = <double>[];
  final sourcePoints = quad.points;
  for (var i = 0; i < 4; i++) {
    final x = destination[i][0];
    final y = destination[i][1];
    final u = sourcePoints[i].x;
    final v = sourcePoints[i].y;
    matrix.add(<double>[x, y, 1, 0, 0, 0, -u * x, -u * y]);
    rhs.add(u);
    matrix.add(<double>[0, 0, 0, x, y, 1, -v * x, -v * y]);
    rhs.add(v);
  }
  final solution = _solve(matrix, rhs);
  return <double>[...solution, 1];
}

/// Invert a row-major 3x3 matrix. The result is scaled to have a unit bottom
/// right element when that element is non-zero so the stored homography is a
/// proper projective matrix.
List<double> _invert3x3(List<double> m) {
  final a = m[0], b = m[1], c = m[2];
  final d = m[3], e = m[4], f = m[5];
  final g = m[6], h = m[7], i = m[8];
  final det = a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g);
  if (!det.isFinite || det.abs() < 1e-18) {
    throw GeometryFailed('homography is not invertible');
  }
  final inv = <double>[
    (e * i - f * h) / det,
    (c * h - b * i) / det,
    (b * f - c * e) / det,
    (f * g - d * i) / det,
    (a * i - c * g) / det,
    (c * d - a * f) / det,
    (d * h - e * g) / det,
    (b * g - a * h) / det,
    (a * e - b * d) / det,
  ];
  if (inv[8].abs() > 1e-12) {
    final scale = inv[8];
    for (var k = 0; k < 9; k++) {
      inv[k] /= scale;
    }
  }
  if (inv.any((value) => !value.isFinite)) {
    throw GeometryFailed('non-finite inverse homography');
  }
  return inv;
}

int _sampleBilinear(Gray8Image g, double x, double y) {
  final maxX = (g.width - 1).toDouble();
  final maxY = (g.height - 1).toDouble();
  final cx = x.clamp(0.0, maxX);
  final cy = y.clamp(0.0, maxY);
  final x0 = cx.floor();
  final y0 = cy.floor();
  final x1 = math.min(x0 + 1, g.width - 1);
  final y1 = math.min(y0 + 1, g.height - 1);
  final fx = cx - x0;
  final fy = cy - y0;
  final value =
      g.rows[y0][x0] * (1 - fx) * (1 - fy) +
      g.rows[y0][x1] * fx * (1 - fy) +
      g.rows[y1][x0] * (1 - fx) * fy +
      g.rows[y1][x1] * fx * fy;
  return value.round().clamp(0, 255);
}

void _validateQuad(GelQuad quad, int sourceWidth, int sourceHeight) {
  final points = quad.points;
  for (final point in points) {
    if (!point.x.isFinite || !point.y.isFinite) {
      throw GeometryFailed('non-finite gel quad point');
    }
    if (point.x < 0 ||
        point.y < 0 ||
        point.x > sourceWidth - 1 ||
        point.y > sourceHeight - 1) {
      throw GeometryFailed('gel quad point is outside the source image');
    }
  }
  // Clockwise, non-self-intersecting convex quadrilateral: every edge turn
  // must have the same strict sign and the enclosed area must be positive.
  var sign = 0;
  var twiceArea = 0.0;
  for (var i = 0; i < 4; i++) {
    final a = points[i];
    final b = points[(i + 1) % 4];
    final c = points[(i + 2) % 4];
    final cross =
        (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x);
    if (cross.abs() < 1e-12) {
      throw GeometryFailed('degenerate gel quad corner');
    }
    final currentSign = cross > 0 ? 1 : -1;
    if (sign == 0) {
      sign = currentSign;
    } else if (sign != currentSign) {
      throw GeometryFailed('gel quad is self-intersecting or concave');
    }
    twiceArea += a.x * b.y - b.x * a.y;
  }
  if (twiceArea <= 1e-9) {
    throw GeometryFailed('gel quad has zero or negative area');
  }
}

/// Rectify the gel to a width of `min(source width, rectified_max_width_px)`
/// with height preserving the quad's average aspect ratio. A null [q] means
/// detection failed: use the whole frame, confidence 0, method
/// `fallback_full_frame`.
RectifiedImage rectify(Gray8Image g, GelQuad? q, AnalysisParams p) {
  final maxWidth = p.intValue('image.rectified_max_width_px');
  if (maxWidth < 1) {
    throw const FormatException('CONFIG_INVALID_VALUE: rectified_max_width_px');
  }
  final outWidth = math.min(g.width, maxWidth);
  if (q == null) {
    final outHeight = math.max(1, (outWidth * g.height / g.width).round());
    final rows = <List<int>>[];
    if (outWidth == g.width && outHeight == g.height) {
      for (final row in g.rows) {
        rows.add(List<int>.from(row));
      }
    } else {
      for (var y = 0; y < outHeight; y++) {
        final row = List<int>.filled(outWidth, 0);
        final sy = outHeight == 1 ? 0.0 : y * (g.height - 1) / (outHeight - 1);
        for (var x = 0; x < outWidth; x++) {
          final sx = outWidth == 1 ? 0.0 : x * (g.width - 1) / (outWidth - 1);
          row[x] = _sampleBilinear(g, sx, sy);
        }
        rows.add(row);
      }
    }
    final sx = outWidth == 1 ? 0.0 : (g.width - 1) / (outWidth - 1);
    final sy = outHeight == 1 ? 0.0 : (g.height - 1) / (outHeight - 1);
    return RectifiedImage(
      gray8: Gray8Image(rows),
      method: 'fallback_full_frame',
      quad: null,
      roi: Rect(
        left: 0,
        top: 0,
        width: g.width.toDouble(),
        height: g.height.toDouble(),
      ),
      sourceWidth: g.width,
      sourceHeight: g.height,
      homographyPx: <double>[sx, 0, 0, 0, sy, 0, 0, 0, 1],
      rectToSourcePx: <double>[
        outWidth == 1 ? 0 : 1 / sx,
        0,
        0,
        0,
        outHeight == 1 ? 0 : 1 / sy,
        0,
        0,
        0,
        1,
      ],
      confidence: 0,
      warnings: const <String>['GEOMETRY_FALLBACK'],
    );
  }

  _validateQuad(q, g.width, g.height);
  final topWidth = q.topLeft.distanceTo(q.topRight);
  final bottomWidth = q.bottomLeft.distanceTo(q.bottomRight);
  final leftHeight = q.topLeft.distanceTo(q.bottomLeft);
  final rightHeight = q.topRight.distanceTo(q.bottomRight);
  final sourceWidthAvg = math.max(1.0, (topWidth + bottomWidth) / 2);
  final sourceHeightAvg = math.max(1.0, (leftHeight + rightHeight) / 2);
  final outHeight = math.max(
    1,
    (outWidth * sourceHeightAvg / sourceWidthAvg).round(),
  );
  final rectToSource = _rectToSource(q, outWidth, outHeight);
  final sourceToRect = _invert3x3(rectToSource);
  final rows = <List<int>>[];
  for (var y = 0; y < outHeight; y++) {
    final row = List<int>.filled(outWidth, 0);
    for (var x = 0; x < outWidth; x++) {
      final denominator =
          rectToSource[6] * x + rectToSource[7] * y + rectToSource[8];
      if (!denominator.isFinite || denominator.abs() < 1e-12) {
        throw GeometryFailed('homography mapped a rectified pixel to infinity');
      }
      final sx =
          (rectToSource[0] * x + rectToSource[1] * y + rectToSource[2]) /
          denominator;
      final sy =
          (rectToSource[3] * x + rectToSource[4] * y + rectToSource[5]) /
          denominator;
      if (!sx.isFinite || !sy.isFinite) {
        throw GeometryFailed('non-finite resampling coordinate');
      }
      row[x] = _sampleBilinear(g, sx, sy);
    }
    rows.add(row);
  }
  final xs = q.points.map((point) => point.x).toList();
  final ys = q.points.map((point) => point.y).toList();
  final left = xs.reduce(math.min);
  final right = xs.reduce(math.max);
  final top = ys.reduce(math.min);
  final bottom = ys.reduce(math.max);
  return RectifiedImage(
    gray8: Gray8Image(rows),
    method: 'auto',
    quad: q,
    roi: Rect(left: left, top: top, width: right - left, height: bottom - top),
    sourceWidth: g.width,
    sourceHeight: g.height,
    homographyPx: sourceToRect,
    rectToSourcePx: rectToSource,
    confidence: 1.0,
  );
}
