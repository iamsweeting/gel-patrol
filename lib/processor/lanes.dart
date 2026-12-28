import 'dart:math' as math;

import '../domain/ladders.dart';
import '../domain/models/lane.dart';
import '../domain/params.dart';
import 'geometry.dart';
import 'profile.dart';

/// Final lane ROI in rectified coordinates. [index] is the 1-based
/// left-to-right lane number; bounds are inclusive of both edge columns.
class LaneBounds {
  LaneBounds({
    required this.index,
    required this.xLeft,
    required this.xRight,
    required this.xCenter,
    required this.peakHeight,
    required this.peakWidthPx,
  });

  final int index;
  final double xLeft;
  final double xRight;
  final double xCenter;
  final double peakHeight;
  final double peakWidthPx;

  double get width => xRight - xLeft;
}

/// Integer pixel columns used by band integration and the row profile.
/// [LaneColumns.right] is exclusive and always greater than [LaneColumns.left].
class LaneColumns {
  const LaneColumns(this.left, this.right);
  final int left;
  final int right;
}

LaneColumns laneColumnsFor(LaneBounds lane, int imageWidth) {
  final left = lane.xLeft.round().clamp(0, imageWidth - 1);
  final right = lane.xRight.round().clamp(left + 1, imageWidth);
  return LaneColumns(left, right);
}

/// Result of lane detection. [bandEvidenceByLane] is the row-profile peak list
/// for each final lane (aligned with [bounds]); marker scoring consumes its
/// centres and the band stage reuses the same profile definition.
class LaneDetection {
  LaneDetection({
    required List<LaneBounds> bounds,
    required this.peakCount,
    required List<String> reasons,
    List<List<RowProfilePeak>>? bandEvidenceByLane,
  }) : bounds = List<LaneBounds>.unmodifiable(bounds),
       reasons = List<String>.unmodifiable(reasons),
       bandEvidenceByLane = List<List<RowProfilePeak>>.unmodifiable(
         bandEvidenceByLane ??
             <List<RowProfilePeak>>[
               for (var i = 0; i < bounds.length; i) const <RowProfilePeak>[],
             ],
       );

  final List<LaneBounds> bounds;

  /// Number of real lane peaks after filtering / weak-lane recovery and
  /// before any `lane.count_hint` regrouping.
  final int peakCount;
  final List<String> reasons;
  final List<List<RowProfilePeak>> bandEvidenceByLane;
}

/// Roles for every detected lane plus the ladder evidence behind them.
class LaneRoleDecision {
  LaneRoleDecision({
    required List<LaneRole> roles,
    required List<MarkerMatch?> markerMatches,
    required List<String> reasons,
  }) : roles = List<LaneRole>.unmodifiable(roles),
       markerMatches = List<MarkerMatch?>.unmodifiable(markerMatches),
       reasons = List<String>.unmodifiable(reasons);

  final List<LaneRole> roles;
  final List<MarkerMatch?> markerMatches;
  final List<String> reasons;

  List<int> get markerLaneIndexes => <int>[
    for (var i = 0; i < roles.length; i++)
      if (roles[i] == LaneRole.marker) i + 1,
  ];
}

class _Peak {
  _Peak(this.x, this.height);
  final double x;
  final double height;
}

double _minBetween(List<double> profile, double x1, double x2) {
  var from = x1.floor();
  var to = x2.floor();
  if (from > to) {
    final tmp = from;
    from = to;
    to = tmp;
  }
  from = from.clamp(0, profile.length - 1);
  to = to.clamp(0, profile.length - 1);
  var value = profile[from];
  for (var i = from + 1; i <= to; i++) {
    if (profile[i] < value) value = profile[i];
  }
  return value;
}

int _argMin(List<double> profile, int from, int to) {
  var index = from;
  var value = profile[from];
  for (var i = from + 1; i <= to; i++) {
    if (profile[i] < value) {
      value = profile[i];
      index = i;
    }
  }
  return index;
}

List<_Peak> _localMaxima(List<double> profile) {
  final peaks = <_Peak>[];
  final n = profile.length;
  var i = 0;
  while (i < n) {
    var j = i;
    while (j + 1 < n && profile[j + 1] == profile[i]) {
      j++;
    }
    final left = i > 0 ? profile[i - 1] : double.negativeInfinity;
    final right = j + 1 < n ? profile[j + 1] : double.negativeInfinity;
    if (profile[i] >= left && profile[i] >= right) {
      peaks.add(_Peak((i + j) / 2.0, profile[i]));
    }
    i = j + 1;
  }
  return peaks;
}

/// Repeatedly merge the adjacent peak pair with the shallowest valley
/// (largest valley / lower-peak ratio) while that ratio is at least [ratio].
List<_Peak> _mergePeaks(List<double> profile, List<_Peak> peaks, double ratio) {
  final current = List<_Peak>.from(peaks);
  while (current.length > 1) {
    var bestRatio = double.negativeInfinity;
    var bestIndex = -1;
    for (var a = 0; a < current.length - 1; a++) {
      final valley = _minBetween(profile, current[a].x, current[a + 1].x);
      final lower = math.min(current[a].height, current[a + 1].height);
      final r = lower > 0 ? valley / lower : 1.0;
      if (r >= ratio && r > bestRatio) {
        bestRatio = r;
        bestIndex = a;
      }
    }
    if (bestIndex < 0) break;
    if (current[bestIndex].height >= current[bestIndex + 1].height) {
      current.removeAt(bestIndex + 1);
    } else {
      current.removeAt(bestIndex);
    }
  }
  return current;
}

List<_Peak> _refineCentres(
  List<double> profile,
  List<_Peak> peaks,
  int width,
) {
  final xs = <double>[for (final peak in peaks) peak.x];
  final refined = <_Peak>[];
  for (var i = 0; i < peaks.length; i++) {
    final x = peaks[i].x;
    final xInt = x.floor().clamp(0, width - 1);
    int left;
    if (i == 0) {
      left = 0;
    } else {
      final prev = xs[i - 1].floor().clamp(0, width - 1);
      left = _argMin(profile, prev, xInt);
    }
    int right;
    if (i + 1 == peaks.length) {
      right = width - 1;
    } else {
      final next = xs[i + 1].floor().clamp(0, width - 1);
      right = _argMin(profile, xInt, next);
    }
    var weight = 0.0;
    var weightedIndex = 0.0;
    for (var k = left; k <= right; k++) {
      weight += profile[k];
      weightedIndex += profile[k] * k;
    }
    final cx = weight > 0 ? weightedIndex / weight : x;
    final centerIndex = cx.round().clamp(0, width - 1);
    refined.add(_Peak(cx, profile[centerIndex]));
  }
  return refined;
}

/// Half-prominence extent around peak [index], limited by neighbouring peak
/// centres. When the half-height level never drops below the neighbour centre
/// (a broad weak lane touching a strong lane), use the valley index instead.
List<int> _extent(List<double> profile, List<_Peak> peaks, int index, int width) {
  final x = peaks[index].x;
  final half = peaks[index].height * 0.5;
  final lo = index > 0 ? peaks[index - 1].x : 0.0;
  final hi = index + 1 < peaks.length ? peaks[index + 1].x : (width - 1).toDouble();
  final center = x.round().clamp(0, width - 1);
  var left = center;
  var right = center;
  while (left > lo && profile[left - 1] >= half) {
    left--;
  }
  while (right < hi && profile[right + 1] >= half) {
    right++;
  }
  if (left <= lo.floor() + 1 && index > 0 && profile[left] >= half) {
    final from = lo.floor().clamp(0, center);
    left = _argMin(profile, from, center);
  }
  if (right >= hi.floor() - 1 &&
      index + 1 < peaks.length &&
      profile[right] >= half) {
    final to = hi.floor().clamp(center, width - 1);
    right = _argMin(profile, center, to);
  }
  return <int>[left, right];
}

class _Cluster {
  _Cluster(this.xLeft, this.xRight, this.xCenter, this.peakHeight, this.peakWidth);
  double xLeft;
  double xRight;
  double xCenter;
  double peakHeight;
  double peakWidth;
}

LaneBounds _bounds(
  int index,
  double xLeft,
  double xRight,
  double xCenter,
  double peakHeight,
  double peakWidth,
) => LaneBounds(
  index: index,
  xLeft: xLeft,
  xRight: xRight,
  xCenter: xCenter,
  peakHeight: peakHeight,
  peakWidthPx: peakWidth,
);

/// Detect lanes on the polarity-normalized rectified image (task book v3.3
/// §5).
///
/// 1. vertical band-energy projection `P(x) = sum_y max(0, G8 - B(x))`, where
///    `B(x)` is the median of column x;
/// 2. box-smooth with `lane.profile_smooth_px`;
/// 3. repeatedly merge adjacent local maxima whose connecting valley is not
///    deep enough under `lane.separation_ratio` (valley / lower peak);
/// 4. drop peaks below `lane.min_peak_ratio` of the largest peak, drop peaks
///    narrower than `lane.min_width_ratio * W`, recover a weak trailing lane
///    (e.g. an empty lane visible only by its well energy) when its prominence
///    exceeds `lane.edge_min_prominence_ratio`;
/// 5. take 1-based lanes left to right, boundaries = half-height span expanded
///    by `lane.boundary_expand_ratio`, overlap resolved at the midpoint;
/// 6. `lane.count_hint` forces exactly N lanes (COUNT_HINT_APPLIED, and
///    COUNT_HINT_MISMATCH when the detected peak count differed).
LaneDetection detectLanes(RectifiedImage r, AnalysisParams p) {
  final width = r.width;
  final height = r.height;
  final profile = List<double>.filled(width, 0);
  final histogram = List<int>.filled(256, 0);
  for (var x = 0; x < width; x++) {
    histogram.fillRange(0, 256, 0);
    for (var y = 0; y < height; y++) {
      histogram[r.gray8.rows[y][x]]++;
    }
    // Median of an even-height column is the mean of the two middle values.
    int? lower;
    int? upper;
    final firstRank = (height - 1) ~/ 2;
    final secondRank = height ~/ 2;
    var cumulative = 0;
    for (var level = 0; level < 256; level++) {
      cumulative += histogram[level];
      if (lower == null && cumulative > firstRank) lower = level;
      if (cumulative > secondRank) {
        upper = level;
        break;
      }
    }
    final median = ((lower ?? 0) + (upper ?? 0)) / 2.0;
    var sum = 0.0;
    for (var y = 0; y < height; y++) {
      final excess = r.gray8.rows[y][x] - median;
      if (excess > 0) sum += excess;
    }
    profile[x] = sum;
  }

  final smoothWindow = p.intValue('lane.profile_smooth_px');
  if (smoothWindow < 1 || smoothWindow.isEven) {
    throw const FormatException(
      'CONFIG_INVALID_VALUE: lane.profile_smooth_px must be positive odd',
    );
  }
  final smoothed = List<double>.filled(width, 0);
  final radius = smoothWindow ~/ 2;
  if (smoothWindow == 1) {
    smoothed.setAll(0, profile);
  } else {
    for (var x = 0; x < width; x++) {
      var sum = 0.0;
      for (var d = -radius; d <= radius; d++) {
        sum += profile[(x + d).clamp(0, width - 1)];
      }
      smoothed[x] = sum / smoothWindow;
    }
  }

  final reasons = <String>[];
  var peaks = _mergePeaks(
    smoothed,
    _localMaxima(smoothed),
    p.number('lane.separation_ratio'),
  );
  final mergedCentres = <double>[for (final peak in peaks) peak.x];
  final largestHeight = peaks.isEmpty
      ? 0.0
      : peaks.map((peak) => peak.height).reduce(math.max);
  final minPeakRatio = p.number('lane.min_peak_ratio');
  final beforeWeak = peaks.length;
  peaks = <_Peak>[
    for (final peak in peaks)
      if (peak.height >= minPeakRatio * largestHeight) peak,
  ];
  if (peaks.length != beforeWeak) reasons.add('WEAK_PEAKS_DROPPED');

  peaks = _refineCentres(smoothed, peaks, width);
  final minWidth = p.number('lane.min_width_ratio') * width;
  final beforeWidth = peaks.length;
  peaks = <_Peak>[
    for (var i = 0; i < peaks.length; i++)
      if (_extent(smoothed, peaks, i, width)[1] -
              _extent(smoothed, peaks, i, width)[0] +
              1 >=
          minWidth)
        peaks[i],
  ];
  if (peaks.length != beforeWidth) reasons.add('NARROW_PEAKS_DROPPED');

  // Recover a weak trailing lane (for example an empty lane visible only by
  // its loading-well energy) after the last strong peak.
  final hadTrailingDroppedPeak =
      peaks.isNotEmpty &&
      mergedCentres.any((center) => center > peaks.last.x + 1.0);
  if (peaks.isNotEmpty && !hadTrailingDroppedPeak) {
    final last = peaks.last.x.round().clamp(0, width - 1);
    final valley = _argMin(smoothed, last, width - 1);
    if (valley < width - 1) {
      var peakValue = smoothed[valley + 1];
      for (var i = valley + 2; i < width; i++) {
        if (smoothed[i] > peakValue) peakValue = smoothed[i];
      }
      final prominence = peakValue > 0
          ? (peakValue - smoothed[valley]) / peakValue
          : 0.0;
      if (prominence >= p.number('lane.edge_min_prominence_ratio') &&
          peakValue >= minPeakRatio * largestHeight) {
        var weight = 0.0;
        var weighted = 0.0;
        for (var i = valley + 1; i < width; i++) {
          weight += smoothed[i];
          weighted += smoothed[i] * i;
        }
        if (weight > 0) {
          final center = weighted / weight;
          peaks.add(
            _Peak(center, smoothed[center.round().clamp(0, width - 1)]),
          );
          reasons.add('EDGE_LANE_RECOVERED');
        }
      }
    }
  }

  final actualPeakCount = peaks.length;
  final rawBounds = <List<double>>[];
  for (var i = 0; i < peaks.length; i++) {
    final extent = _extent(smoothed, peaks, i, width);
    final peakWidth = (extent[1] - extent[0] + 1).toDouble();
    final expand = peakWidth * p.number('lane.boundary_expand_ratio');
    rawBounds.add(<double>[
      math.max(0.0, extent[0] - expand),
      math.min(width - 1.0, extent[1] + expand),
      peaks[i].x,
      peaks[i].height,
      peakWidth,
    ]);
  }
  for (var i = 0; i < rawBounds.length - 1; i++) {
    if (rawBounds[i][1] > rawBounds[i + 1][0]) {
      final middle = (rawBounds[i][1] + rawBounds[i + 1][0]) / 2.0;
      rawBounds[i][1] = middle;
      rawBounds[i + 1][0] = middle;
    }
  }

  var clusters = <_Cluster>[
    for (final b in rawBounds)
      _Cluster(b[0], b[1], b[2], b[3], b[4]),
  ];
  final hint = p.nullableInt('lane.count_hint');
  if (hint != null) {
    if (hint < 1) {
      throw const FormatException(
        'CONFIG_INVALID_VALUE: lane.count_hint must be >= 1 or null',
      );
    }
    reasons.add('COUNT_HINT_APPLIED');
    if (actualPeakCount != hint) reasons.add('COUNT_HINT_MISMATCH');
    while (clusters.length > hint) {
      var bestRatio = double.negativeInfinity;
      var bestIndex = -1;
      for (var a = 0; a < clusters.length - 1; a++) {
        final leftCenter = clusters[a].xCenter.round().clamp(0, width - 1);
        final rightCenter = clusters[a + 1].xCenter.round().clamp(0, width - 1);
        final valley = _minBetween(smoothed, leftCenter.toDouble(), rightCenter.toDouble());
        final lower = math.min(
          clusters[a].peakHeight,
          clusters[a + 1].peakHeight,
        );
        final ratio = lower > 0 ? valley / lower : 1.0;
        if (ratio > bestRatio) {
          bestRatio = ratio;
          bestIndex = a;
        }
      }
      if (bestIndex < 0) break;
      final a = clusters[bestIndex];
      final b = clusters[bestIndex + 1];
      final widthA = math.max(1e-9, a.xRight - a.xLeft);
      final widthB = math.max(1e-9, b.xRight - b.xLeft);
      final merged = _Cluster(
        a.xLeft,
        b.xRight,
        (a.xCenter * widthA + b.xCenter * widthB) / (widthA + widthB),
        math.max(a.peakHeight, b.peakHeight),
        a.peakWidth + b.peakWidth,
      );
      clusters = <_Cluster>[
        ...clusters.sublist(0, bestIndex),
        merged,
        ...clusters.sublist(bestIndex + 2),
      ];
    }
    while (clusters.length < hint) {
      var widestIndex = 0;
      var widestWidth = -1.0;
      for (var i = 0; i < clusters.length; i++) {
        final w = clusters[i].xRight - clusters[i].xLeft;
        if (w > widestWidth) {
          widestWidth = w;
          widestIndex = i;
        }
      }
      final parent = clusters[widestIndex];
      final middle = (parent.xLeft + parent.xRight) / 2.0;
      final left = _Cluster(
        parent.xLeft,
        middle,
        parent.xLeft + (middle - parent.xLeft) / 2.0,
        parent.peakHeight,
        parent.peakWidth / 2.0,
      );
      final right = _Cluster(
        middle,
        parent.xRight,
        middle + (parent.xRight - middle) / 2.0,
        parent.peakHeight,
        parent.peakWidth / 2.0,
      );
      clusters = <_Cluster>[
        ...clusters.sublist(0, widestIndex),
        left,
        right,
        ...clusters.sublist(widestIndex + 1),
      ];
    }
  }

  final bounds = <LaneBounds>[];
  for (var i = 0; i < clusters.length; i++) {
    final c = clusters[i];
    bounds.add(
      _bounds(i + 1, c.xLeft, c.xRight, c.xCenter, c.peakHeight, c.peakWidth),
    );
  }
  final evidence = <List<RowProfilePeak>>[];
  for (final lane in bounds) {
    final columns = laneColumnsFor(lane, width);
    final laneProfile = computeRowProfile(
      r,
      laneLeft: columns.left,
      laneRight: columns.right,
      p: p,
    );
    evidence.add(findBandPeaks(laneProfile, p));
  }
  return LaneDetection(
    bounds: bounds,
    peakCount: actualPeakCount,
    reasons: reasons,
    bandEvidenceByLane: evidence,
  );
}

/// Score the first and last lane that have at least `marker.min_band_count`
/// row-profile peaks. A candidate becomes `marker` only when a built-in ladder
/// matches all its band positions monotonically and reaches
/// `calibration.marker_fit_r2_min`; otherwise every lane stays `sample` and
/// `MARKER_NOT_IDENTIFIED` is recorded (never guess by position alone).
///
/// L02 has two ladders (lane 1 and lane 7) and its regression requires both to
/// supply anchors, so every endpoint candidate that independently passes the
/// score is marked. Interior lanes are never candidates.
LaneRoleDecision assignRoles(
  LaneDetection d,
  AnalysisParams p, {
  String assay = 'auto',
}) {
  final n = d.bounds.length;
  final roles = List<LaneRole>.filled(n, LaneRole.sample);
  final matches = List<MarkerMatch?>.filled(n, null);
  final reasons = <String>[];
  final minBands = p.intValue('marker.min_band_count');
  int first = -1;
  int last = -1;
  for (var i = 0; i < n; i++) {
    if (d.bandEvidenceByLane[i].length >= minBands) {
      if (first < 0) first = i;
      last = i;
    }
  }
  final candidates = <int>{};
  if (first >= 0) candidates.add(first);
  if (last >= 0) candidates.add(last);
  for (final laneIndex in candidates) {
    final centers = <double>[
      for (final peak in d.bandEvidenceByLane[laneIndex]) peak.centerY,
    ];
    final match = identifyMarker(centers, p, assay: assay);
    if (match != null) {
      roles[laneIndex] = LaneRole.marker;
      matches[laneIndex] = match;
    }
  }
  if (!roles.contains(LaneRole.marker)) {
    reasons.add('MARKER_NOT_IDENTIFIED');
  }
  return LaneRoleDecision(
    roles: roles,
    markerMatches: matches,
    reasons: reasons,
  );
}
