import 'dart:math' as math;

import '../domain/models/quality.dart';
import '../domain/params.dart';
import '../domain/quant.dart';
import 'geometry.dart';

/// Polarity chosen for the rectified gel plus the evidence used to choose it.
///
/// [gray8] is the polarity-normalized 8-bit image handed to all later stages:
/// `dark_bands_on_bright` has already applied `255 - G8`.
class PolarityDecision {
  PolarityDecision({
    required this.polarity,
    required this.inverted,
    required this.reason,
    required this.brightMass,
    required this.darkMass,
    required this.medianGray8,
    required this.sigmaGray8,
    required this.gray8,
    this.warnings = const <String>[],
  });

  final String polarity;
  final bool inverted;
  final String reason;
  final double brightMass;
  final double darkMass;
  final double medianGray8;
  final double sigmaGray8;
  final Gray8Image gray8;
  final List<String> warnings;

  /// Diagnostics recorded in `QualityReport.metrics` (never serialized into
  /// the frozen DATA schema).
  Map<String, Object?> get metrics => <String, Object?>{
    'bright_mass': brightMass,
    'dark_mass': darkMass,
    'polarity': polarity,
    'polarity_inverted': inverted,
    'polarity_median_gray8': medianGray8,
    'polarity_sigma_gray8': sigmaGray8,
    'polarity_reason': reason,
    if (warnings.isNotEmpty) 'polarity_warnings': warnings,
  };
}

/// MAD-to-sigma normalization constant for a normal distribution (formula
/// constant, not a tunable threshold).
const double _madToSigma = 1.4826;

double _medianOfSorted(List<int> sorted) {
  final n = sorted.length;
  return n.isOdd
      ? sorted[n ~/ 2].toDouble()
      : (sorted[n ~/ 2 - 1] + sorted[n ~/ 2]) / 2.0;
}

double _medianOfDoubles(List<double> values) {
  if (values.isEmpty) return 0;
  final sorted = List<double>.from(values)..sort();
  final middle = sorted.length ~/ 2;
  return sorted.length.isOdd
      ? sorted[middle]
      : (sorted[middle - 1] + sorted[middle]) / 2.0;
}

class _MassStats {
  _MassStats(this.median, this.sigma, this.brightMass, this.darkMass);
  final double median;
  final double sigma;
  final double brightMass;
  final double darkMass;
}

_MassStats _massStats(List<int> values, AnalysisParams p) {
  final sorted = List<int>.from(values)..sort();
  final b = _medianOfSorted(sorted);
  final deviations = <double>[
    for (final value in values) (value - b).abs().toDouble(),
  ];
  final mad = _medianOfDoubles(deviations);
  final sigma = _madToSigma * mad;
  final k = p.number('polarity.mass_sigma_k');
  final high = b + k * sigma;
  final low = b - k * sigma;
  var brightSum = 0.0;
  var darkSum = 0.0;
  for (final value in values) {
    if (value > high) brightSum += value - high;
    if (value < low) darkSum += low - value;
  }
  final n = values.length;
  return _MassStats(b, sigma, brightSum / n, darkSum / n);
}

/// Rebuild a decision from raw mask values while taking the actual normalized
/// gray image from [r] (255-G when inverted). Used by the ROI-aware path.
PolarityDecision _decideFromMask(
  RectifiedImage r,
  List<int> values,
  AnalysisParams p, {
  required String sourceLabel,
}) {
  final stats = _massStats(values, p);
  final configured = p.textValue('image.polarity');
  final warnings = <String>[];
  final String polarity;
  if (configured == 'auto') {
    polarity = stats.brightMass > stats.darkMass
        ? 'bright_bands_on_dark'
        : 'dark_bands_on_bright';
    final ratioMin = p.number('polarity.ambiguous_ratio_min');
    final ratioMax = p.number('polarity.ambiguous_ratio_max');
    final bothZero = stats.brightMass == 0 && stats.darkMass == 0;
    final ratioAmbiguous =
        stats.darkMass > 0 &&
        stats.brightMass / stats.darkMass >= ratioMin &&
        stats.brightMass / stats.darkMass <= ratioMax;
    if (bothZero || ratioAmbiguous) warnings.add('POLARITY_AMBIGUOUS');
  } else if (configured == 'bright_bands_on_dark' ||
      configured == 'dark_bands_on_bright') {
    polarity = configured;
  } else {
    throw FormatException('invalid image.polarity: $configured');
  }
  final inverted = polarity == 'dark_bands_on_bright';
  final reason =
      'quality_mass configured=$configured source=$sourceLabel '
      'median_gray8=${stats.median} sigma_gray8=${stats.sigma} '
      'sigma_k=${p.number('polarity.mass_sigma_k')} '
      'bright_mass=${stats.brightMass} dark_mass=${stats.darkMass} '
      'ratio=${stats.darkMass > 0 ? stats.brightMass / stats.darkMass : 'inf'}';
  return PolarityDecision(
    polarity: polarity,
    inverted: inverted,
    reason: reason,
    brightMass: stats.brightMass,
    darkMass: stats.darkMass,
    medianGray8: stats.median,
    sigmaGray8: stats.sigma,
    gray8: inverted ? r.gray8.inverted() : r.gray8,
    warnings: warnings,
  );
}

/// Quality-mass polarity decision (task book v3.3 §19 P1 item 4).
///
/// Crop the rectified gel to the central `polarity.crop_height_fraction` of
/// its height and the interior `polarity.crop_width_fraction` of its width.
/// With `B = median` and `sigma = 1.4826 * MAD`:
///   bright_mass = mean(max(0, g - B - k*sigma))
///   dark_mass   = mean(max(0, B - k*sigma - g))
/// `bright_mass > dark_mass` means bright bands on a dark gel (no inversion),
/// otherwise dark bands on a bright gel (`255 - G8`). An automatic decision
/// whose bright/dark mass ratio falls inside the configured ambiguity band is
/// flagged with `POLARITY_AMBIGUOUS`. A non-`auto` `image.polarity` value is
/// obeyed verbatim.
PolarityDecision decidePolarity(RectifiedImage r, AnalysisParams p) {
  final height = r.height;
  final width = r.width;
  final cropHeightFraction = p.number('polarity.crop_height_fraction');
  final cropWidthFraction = p.number('polarity.crop_width_fraction');
  final top = ((height * (1 - cropHeightFraction)) / 2).round();
  final left = ((width * (1 - cropWidthFraction)) / 2).round();
  final bottom = height - top;
  final right = width - left;
  final values = <int>[];
  if (top >= 0 && bottom <= height && left >= 0 && right <= width &&
      bottom > top && right > left) {
    for (var y = top; y < bottom; y++) {
      final row = r.gray8.rows[y];
      for (var x = left; x < right; x++) {
        values.add(row[x]);
      }
    }
  } else {
    for (var y = 0; y < height; y++) {
      values.addAll(r.gray8.rows[y]);
    }
  }
  return _decideFromMask(
    r,
    values,
    p,
    sourceLabel:
        'crop_h=$cropHeightFraction crop_w=$cropWidthFraction',
  );
}

/// Column runs whose non-page pixel fraction reaches the configured column
/// threshold. Used only to repair the polarity of a whole-frame fallback
/// (e.g. a product sheet with two separate dark gel strips on a white page).
List<List<int>> _foregroundColumnRuns(RectifiedImage r, AnalysisParams p) {
  final image = r.gray8;
  final w = image.width;
  final h = image.height;
  // Page colour from the four corner patches (not the full border rows,
  // which may carry printed titles / captions).
  final patch = math.min(
    p.intValue('geometry.page_patch_px'),
    math.min(w ~/ 2, h ~/ 2),
  );
  final corners = <int>[];
  for (var y = 0; y < h; y++) {
    final inYBand = y < patch || y >= h - patch;
    if (!inYBand) continue;
    for (var x = 0; x < w; x++) {
      if (x < patch || x >= w - patch) corners.add(image.rows[y][x]);
    }
  }
  if (corners.isEmpty) return const <List<int>>[];
  final page = _medianOfSorted(corners..sort());
  final deviation = p.number('geometry.page_deviation_gray8');
  final minFraction = p.number('geometry.min_col_fraction');
  final qualifying = List<bool>.filled(w, false);
  for (var x = 0; x < w; x++) {
    var count = 0;
    final column = <int>[];
    for (var y = 0; y < h; y++) {
      final value = image.rows[y][x];
      column.add(value);
      if ((value - page).abs() >= deviation) count++;
    }
    final columnMedian = _medianOfSorted(column..sort());
    // Printed captions can have a moderate foreground fraction but their
    // column median stays at page level; a real gel strip is dark/bright for
    // more than half of its column.
    qualifying[x] =
        count / h >= minFraction &&
        (columnMedian - page).abs() >= deviation;
  }
  final gap = math.max(
    0,
    (w * p.number('geometry.max_gap_fraction')).round(),
  );
  final runs = <List<int>>[];
  int? start;
  for (var x = 0; x < w; x++) {
    if (qualifying[x]) {
      start ??= x;
    } else if (start != null) {
      if (runs.isNotEmpty && start - runs.last[1] - 1 <= gap) {
        runs.last[1] = x - 1;
      } else {
        runs.add(<int>[start, x - 1]);
      }
      start = null;
    }
  }
  if (start != null) {
    if (runs.isNotEmpty && start - runs.last[1] - 1 <= gap) {
      runs.last[1] = w - 1;
    } else {
      runs.add(<int>[start, w - 1]);
    }
  }
  final minWidth = math.max(
    1,
    (w * p.number('lane.min_width_ratio')).round(),
  );
  return <List<int>>[
    for (final run in runs)
      if (run[1] - run[0] + 1 >= minWidth) run,
  ];
}

/// P2 refinement allowed by the task book: a whole-frame fallback may contain
/// a large white page that dominates the P1 rectified-region crop. For such a
/// frame only, re-run the same mass decision over the foreground column runs
/// (the gel strips) instead of the page. Non-fallback and manually configured
/// polarities are never touched.
PolarityDecision decidePolarityWithRoiFallback(
  RectifiedImage r,
  AnalysisParams p,
) {
  final baseline = decidePolarity(r, p);
  if (!r.isFallback || p.textValue('image.polarity') != 'auto') {
    return baseline;
  }
  final runs = _foregroundColumnRuns(r, p);
  if (runs.isEmpty) return baseline;
  final values = <int>[];
  for (final run in runs) {
    for (var y = 0; y < r.height; y++) {
      final row = r.gray8.rows[y];
      for (var x = run[0]; x <= run[1]; x++) {
        values.add(row[x]);
      }
    }
  }
  if (values.isEmpty) return baseline;
  final corrected = _decideFromMask(
    r,
    values,
    p,
    sourceLabel: 'roi_columns=${runs.length}',
  );
  if (corrected.polarity == baseline.polarity) return corrected;
  final warnings = <String>[
    ...corrected.warnings,
    'POLARITY_ROI_CORRECTED',
  ];
  return PolarityDecision(
    polarity: corrected.polarity,
    inverted: corrected.inverted,
    reason: '${corrected.reason} baseline=${baseline.polarity}; '
        'ROI fallback strips override page-dominated mass decision',
    brightMass: corrected.brightMass,
    darkMass: corrected.darkMass,
    medianGray8: corrected.medianGray8,
    sigmaGray8: corrected.sigmaGray8,
    gray8: corrected.gray8,
    warnings: warnings,
  );
}

/// Returns a copy of [r] carrying the polarity-normalized gray raster from
/// [decision], preserving geometry metadata for later stages.
RectifiedImage applyPolarityGray(
  RectifiedImage r,
  PolarityDecision decision,
) => RectifiedImage(
  gray8: decision.gray8,
  method: r.method,
  quad: r.quad,
  roi: r.roi,
  sourceWidth: r.sourceWidth,
  sourceHeight: r.sourceHeight,
  homographyPx: r.homographyPx,
  rectToSourcePx: r.rectToSourcePx,
  confidence: r.confidence,
  warnings: r.warnings,
);

/// Attach polarity diagnostics to a quality report without touching the
/// serialized DATA shape (diagnostics are internal and never serialized).
QualityReport attachPolarityMetrics(
  QualityReport report,
  PolarityDecision decision,
) => QualityReport(
  score: report.score,
  gateStatus: report.gateStatus,
  warningsAcknowledged: report.warningsAcknowledged,
  components: report.components,
  metrics: report.metrics,
  checks: report.checks,
  diagnostics: <String, Object?>{...report.diagnostics, ...decision.metrics},
);
