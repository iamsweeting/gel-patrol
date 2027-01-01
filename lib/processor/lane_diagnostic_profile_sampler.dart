import '../domain/models/lane.dart';
import '../domain/models/lane_profile.dart';
import '../domain/quant.dart';

double _yAtArcLength(List<List<double>> points, List<double> cumulative, double s) {
  if (points.isEmpty) throw ArgumentError('centerlinePx must not be empty');
  if (s <= 0) return points.first[1];
  for (var i = 1; i < points.length; i++) {
    if (s <= cumulative[i]) {
      final span = cumulative[i] - cumulative[i - 1];
      if (span <= 0) return points[i][1];
      final t = (s - cumulative[i - 1]) / span;
      return points[i - 1][1] + t * (points[i][1] - points[i - 1][1]);
    }
  }
  return points.last[1];
}

/// Sample the five diagnostic profile fields along the centerline arc length.
///
/// Rows are nearest-neighbour (no bilinear interpolation); columns use the
/// same rounded [left,right) bounds as laneColumnsFor/computeRowProfile.
LaneDiagnosticProfile sampleLaneDiagnosticProfile(
  Gray8Image gray, {
  required double xLeft,
  required double xRight,
  required List<List<double>> centerlinePx,
  required double stepPx,
  required double coreWidthFraction,
  required int backgroundWindowPx,
  double s0Px = 0.0,
}) {
  if (!stepPx.isFinite || stepPx <= 0) {
    throw ArgumentError.value(stepPx, 'stepPx', 'must be finite and > 0');
  }
  if (!coreWidthFraction.isFinite ||
      coreWidthFraction <= 0 ||
      coreWidthFraction > 1) {
    throw ArgumentError.value(
      coreWidthFraction,
      'coreWidthFraction',
      'must be finite and in (0, 1]',
    );
  }
  if (!s0Px.isFinite || s0Px < 0) {
    throw ArgumentError.value(s0Px, 's0Px', 'must be finite and >= 0');
  }
  if (centerlinePx.isEmpty) {
    throw ArgumentError('centerlinePx must not be empty');
  }
  final cumulative = cumulativeArcLengths(centerlinePx);
  final total = cumulative.last;
  if (!total.isFinite || total <= 0) {
    throw ArgumentError('centerline arc length must be > 0');
  }
  if (s0Px > total) {
    throw ArgumentError('s0Px exceeds total centerline arc length');
  }
  final left = xLeft.round().clamp(0, gray.width - 1);
  final right = xRight.round().clamp(left + 1, gray.width);
  int coreLeft;
  int coreRight;
  if (coreWidthFraction == 1.0) {
    coreLeft = left;
    coreRight = right;
  } else {
    final center = (xLeft + xRight) / 2.0;
    final coreWidth = coreWidthFraction * (right - left);
    coreLeft = (center - coreWidth / 2.0).round().clamp(left, right - 1);
    coreRight = (center + coreWidth / 2.0).round().clamp(coreLeft + 1, right);
  }
  final tolerance = 1e-9 * (total.abs() > 1 ? total.abs() : 1.0);
  var count = 0;
  while (true) {
    final candidate = s0Px + count * stepPx;
    if (candidate > total + tolerance) break;
    count++;
  }
  if (count < 1) {
    throw ArgumentError('profile must contain at least one sample');
  }
  final grayMeans = <double>[];
  final backgroundMeans = <double>[];
  final netMeans = <double>[];
  for (var i = 0; i < count; i++) {
    final rawS = s0Px + i * stepPx;
    final s = rawS > total ? total : rawS;
    final y = _yAtArcLength(centerlinePx, cumulative, s)
        .round()
        .clamp(0, gray.height - 1);
    var sum = 0.0;
    for (var x = coreLeft; x < coreRight; x++) {
      sum += gray.rows[y][x];
    }
    final grayMean = sum / (coreRight - coreLeft);
    double backgroundMean;
    try {
      backgroundMean = laneBackgroundMeanAt(
        gray,
        y: y,
        laneLeft: left,
        laneRight: right,
        backgroundWindowPx: backgroundWindowPx,
      );
    } on ArgumentError {
      backgroundMean = grayMean;
    }
    grayMeans.add(grayMean);
    backgroundMeans.add(backgroundMean);
    netMeans.add(grayMean - backgroundMean);
  }
  return LaneDiagnosticProfile(
    s0Px: s0Px,
    stepPx: stepPx,
    gray8Mean: grayMeans,
    backgroundGray8Mean: backgroundMeans,
    netGray8Mean: netMeans,
  );
}
