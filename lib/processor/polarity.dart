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
  final brightMass = brightSum / n;
  final darkMass = darkSum / n;

  final configured = p.textValue('image.polarity');
  final warnings = <String>[];
  final String polarity;
  if (configured == 'auto') {
    polarity = brightMass > darkMass
        ? 'bright_bands_on_dark'
        : 'dark_bands_on_bright';
    final ratioMin = p.number('polarity.ambiguous_ratio_min');
    final ratioMax = p.number('polarity.ambiguous_ratio_max');
    final bothZero = brightMass == 0 && darkMass == 0;
    final ratioAmbiguous =
        darkMass > 0 &&
        brightMass / darkMass >= ratioMin &&
        brightMass / darkMass <= ratioMax;
    if (bothZero || ratioAmbiguous) warnings.add('POLARITY_AMBIGUOUS');
  } else if (configured == 'bright_bands_on_dark' ||
      configured == 'dark_bands_on_bright') {
    polarity = configured;
  } else {
    throw FormatException('invalid image.polarity: $configured');
  }
  final inverted = polarity == 'dark_bands_on_bright';
  final reason =
      'quality_mass configured=$configured crop_h=$cropHeightFraction '
      'crop_w=$cropWidthFraction median_gray8=$b sigma_gray8=$sigma '
      'sigma_k=$k bright_mass=$brightMass dark_mass=$darkMass '
      'ratio=${darkMass > 0 ? brightMass / darkMass : 'inf'}';
  return PolarityDecision(
    polarity: polarity,
    inverted: inverted,
    reason: reason,
    brightMass: brightMass,
    darkMass: darkMass,
    medianGray8: b,
    sigmaGray8: sigma,
    gray8: inverted ? r.gray8.inverted() : r.gray8,
    warnings: warnings,
  );
}

/// Attach polarity diagnostics to a quality report without touching the
/// serialized DATA shape.
QualityReport attachPolarityMetrics(
  QualityReport report,
  PolarityDecision decision,
) => QualityReport(
  overexposedFraction: report.overexposedFraction,
  blur: report.blur,
  contrast: report.contrast,
  tiltAngleDeg: report.tiltAngleDeg,
  score: report.score,
  gateStatus: report.gateStatus,
  metrics: <String, Object?>{...report.metrics, ...decision.metrics},
);
