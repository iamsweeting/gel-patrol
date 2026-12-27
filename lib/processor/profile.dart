import 'dart:math' as math;

import '../domain/params.dart';
import '../domain/quant.dart';
import 'geometry.dart';

/// One lane's 1-D band profile: for each row y, the configured high quantile
/// of the lane's transverse gray values minus the per-row lane-background
/// median (from `quant.laneBackgroundAt`). All values live in rectified
/// coordinates and on the polarity-normalized 8-bit image.
class RowProfile {
  RowProfile({
    required this.laneLeft,
    required this.laneRight,
    required List<double> signal,
    required List<double> smoothed,
    required this.sigma,
    required this.baseline,
  }) : signal = List<double>.unmodifiable(signal),
       smoothed = List<double>.unmodifiable(smoothed);

  final int laneLeft;
  final int laneRight;

  /// `P90(lane row) - per-row background median`, before smoothing.
  final List<double> signal;

  /// Box-smoothed signal used for peak finding.
  final List<double> smoothed;

  /// Robust noise sigma from high-pass residuals of the smoothed signal.
  final double sigma;

  /// Median of the smoothed signal (diagnostic baseline only).
  final double baseline;
}

class RowProfilePeak {
  const RowProfilePeak({
    required this.centerY,
    required this.prominence,
    required this.fwhmPx,
    this.merged = false,
  });

  final double centerY;

  /// Topographic prominence above the key col (peak height above its local
  /// baseline), in 8-bit gray levels.
  final double prominence;
  final double fwhmPx;

  /// True when two proposal peaks closer than `band.merge_gap_px` were merged
  /// (records `MERGED_PEAK` on the resulting band).
  final bool merged;

  double get snr => prominence;
}

double _medianDoubles(List<double> values) {
  if (values.isEmpty) return 0;
  final sorted = List<double>.from(values)..sort();
  final middle = sorted.length ~/ 2;
  return sorted.length.isOdd
      ? sorted[middle]
      : (sorted[middle - 1] + sorted[middle]) / 2.0;
}

double _medianInts(List<int> values) {
  final sorted = List<int>.from(values)..sort();
  final middle = sorted.length ~/ 2;
  return sorted.length.isOdd
      ? sorted[middle].toDouble()
      : (sorted[middle - 1] + sorted[middle]) / 2.0;
}

List<double> _boxSmooth(List<double> values, int window) {
  if (window < 1 || window.isEven) {
    throw const FormatException(
      'CONFIG_INVALID_VALUE: smoothing window must be a positive odd integer',
    );
  }
  if (window == 1) return List<double>.from(values);
  final radius = window ~/ 2;
  final n = values.length;
  final out = List<double>.filled(n, 0);
  for (var i = 0; i < n; i++) {
    var sum = 0.0;
    for (var j = -radius; j <= radius; j++) {
      final index = (i + j).clamp(0, n - 1);
      sum += values[index];
    }
    out[i] = sum / window;
  }
  return out;
}

/// Compute the transverse-quantile row profile for one lane.
RowProfile computeRowProfile(
  RectifiedImage r, {
  required int laneLeft,
  required int laneRight,
  required AnalysisParams p,
}) {
  final image = r.gray8;
  final height = image.height;
  final width = image.width;
  if (laneLeft < 0 || laneRight > width || laneRight - laneLeft < 2) {
    throw ArgumentError('Invalid lane column bounds [$laneLeft,$laneRight)');
  }
  final quantile = p.number('band.profile_quantile');
  final backgroundWindow = p.backgroundWindowPx;
  final signal = List<double>.filled(height, 0);
  for (var y = 0; y < height; y++) {
    final row = image.rows[y];
    final values = <int>[
      for (var x = laneLeft; x < laneRight; x++) row[x],
    ]..sort();
    final index = ((values.length - 1) * quantile).round().clamp(
      0,
      values.length - 1,
    );
    final transverse = values[index].toDouble();
    double background;
    try {
      background = laneBackgroundAt(
        image,
        y: y,
        laneLeft: laneLeft,
        laneRight: laneRight,
        backgroundWindowPx: backgroundWindow,
      );
    } on ArgumentError {
      // Lane touches both image borders: fall back to the lane row median.
      background = _medianInts(values);
    }
    signal[y] = transverse - background;
  }
  final smoothWindow = p.intValue('band.profile_smooth_px');
  final smoothed = _boxSmooth(signal, smoothWindow);
  final noiseWindow = p.intValue('band.noise_window_px');
  final trend = _boxSmooth(smoothed, noiseWindow);
  final residuals = <double>[
    for (var i = 0; i < height; i++) smoothed[i] - trend[i],
  ];
  final residualMedian = _medianDoubles(residuals);
  final absoluteDeviations = <double>[
    for (final value in residuals) (value - residualMedian).abs(),
  ];
  final sigma = 1.4826 * _medianDoubles(absoluteDeviations);
  return RowProfile(
    laneLeft: laneLeft,
    laneRight: laneRight,
    signal: signal,
    smoothed: smoothed,
    sigma: sigma,
    baseline: _medianDoubles(smoothed),
  );
}

double _prominence(List<double> s, int index, double value) {
  var leftMin = value;
  for (var i = index - 1; i >= 0 && s[i] <= value; i--) {
    if (s[i] < leftMin) leftMin = s[i];
  }
  var rightMin = value;
  for (var i = index + 1; i < s.length && s[i] <= value; i++) {
    if (s[i] < rightMin) rightMin = s[i];
  }
  return value - math.max(leftMin, rightMin);
}

/// Find band peaks on a lane row profile.
///
/// * a peak's height is its topographic prominence (height above the key col);
/// * it must reach `max(band.threshold_sigma * sigma,
///   band.min_prominence_gray8)`;
/// * FWHM at half prominence must be at least `band.min_height_px`;
/// * peaks closer than `band.merge_gap_px` are merged and flagged.
List<RowProfilePeak> findBandPeaks(RowProfile profile, AnalysisParams p) {
  final s = profile.smoothed;
  final n = s.length;
  final thresholdSigma = p.number('band.threshold_sigma');
  final minProminence = p.number('band.min_prominence_gray8');
  final minFwhm = p.number('band.min_height_px');
  final mergeGap = p.number('band.merge_gap_px');
  final heightFloor = math.max(thresholdSigma * profile.sigma, minProminence);
  final kept = <RowProfilePeak>[];
  var i = 0;
  while (i < n) {
    var j = i;
    while (j + 1 < n && s[j + 1] == s[i]) {
      j++;
    }
    final left = i > 0 ? s[i - 1] : double.negativeInfinity;
    final right = j + 1 < n ? s[j + 1] : double.negativeInfinity;
    final isMax = s[i] > left && s[i] >= right;
    if (isMax) {
      final center = (i + j) / 2.0;
      final value = s[i];
      final prominence = _prominence(s, (i + j) ~/ 2, value);
      if (prominence >= heightFloor) {
        final level = value - prominence / 2.0;
        var l = (i + j) ~/ 2;
        var rr = l;
        while (l > 0 && s[l - 1] >= level) {
          l--;
        }
        while (rr < n - 1 && s[rr + 1] >= level) {
          rr++;
        }
        final fwhm = (rr - l + 1).toDouble();
        if (fwhm >= minFwhm) {
          kept.add(
            RowProfilePeak(
              centerY: center,
              prominence: prominence,
              fwhmPx: fwhm,
            ),
          );
        }
      }
    }
    i = j + 1;
  }

  final merged = <RowProfilePeak>[];
  for (final peak in kept) {
    if (merged.isNotEmpty &&
        peak.centerY - merged.last.centerY < mergeGap) {
      final previous = merged.removeLast();
      final weightA = previous.prominence * previous.fwhmPx;
      final weightB = peak.prominence * peak.fwhmPx;
      final total = weightA + weightB;
      final center = total > 0
          ? (previous.centerY * weightA + peak.centerY * weightB) / total
          : (previous.centerY + peak.centerY) / 2.0;
      merged.add(
        RowProfilePeak(
          centerY: center,
          prominence: math.max(previous.prominence, peak.prominence),
          fwhmPx: math.max(previous.fwhmPx, peak.fwhmPx),
          merged: true,
        ),
      );
    } else {
      merged.add(peak);
    }
  }
  return merged;
}
