import 'dart:math' as math;

import '../domain/models/quality.dart';
import '../domain/params.dart';
import '../domain/quant.dart';
import 'geometry.dart';

/// Variance of the 4-neighbour Laplacian over interior pixels of the
/// polarity-normalized rectified grayscale image.
double laplacianVariance(Gray8Image gray) {
  final w = gray.width;
  final h = gray.height;
  if (w < 3 || h < 3) return 0;
  var sum = 0;
  var sumSquares = 0;
  var count = 0;
  for (var y = 1; y < h - 1; y++) {
    final above = gray.rows[y - 1];
    final row = gray.rows[y];
    final below = gray.rows[y + 1];
    for (var x = 1; x < w - 1; x++) {
      final lap = 4 * row[x] - above[x] - below[x] - row[x - 1] - row[x + 1];
      sum += lap;
      sumSquares += lap * lap;
      count++;
    }
  }
  if (count == 0) return 0;
  final mean = sum / count;
  final variance = sumSquares / count - mean * mean;
  return variance < 0 ? 0 : variance;
}

/// Quality gate (task book v3.3 §9). Four components with yaml weights:
/// sharpness (Laplacian variance, 0 below `quality.blur_laplacian_min`, linear
/// to 1 at `quality.blur_laplacian_full`), background uniformity (CV of the
/// darkest `quality.background_quantile` share of pixels, 0 at
/// `quality.background_cv_max`), front detectability (stage 3 has no reliable
/// dye-front detector, all five fixtures are `absent` -> 0) and saturation
/// (0 fraction -> 1, `quality.saturation_fraction_max` or more -> 0).
///
/// `score < quality.min_score` -> reject; `< quality.warn_score` -> warn;
/// otherwise pass. Raw component metrics are kept in [QualityReport.metrics].
QualityReport scoreQuality(RectifiedImage r, AnalysisParams p) {
  final gray = r.gray8;
  final width = gray.width;
  final height = gray.height;
  final totalPixels = width * height;
  final lapVariance = laplacianVariance(gray);

  final histogram = List<int>.filled(256, 0);
  for (final row in gray.rows) {
    for (final value in row) {
      histogram[value]++;
    }
  }
  final backgroundQuantile = p.number('quality.background_quantile');
  if (backgroundQuantile <= 0 || backgroundQuantile > 1) {
    throw const FormatException(
      'CONFIG_INVALID_VALUE: quality.background_quantile must be in (0,1]',
    );
  }
  final target = (totalPixels * backgroundQuantile).ceil();
  var cumulative = 0;
  var selectedCount = 0;
  var selectedSum = 0.0;
  var selectedSquareSum = 0.0;
  for (var level = 0; level < 256; level++) {
    final count = histogram[level];
    if (count == 0) continue;
    cumulative += count;
    selectedCount += count;
    selectedSum += level * count;
    selectedSquareSum += level * level * count;
    if (cumulative >= target) break;
  }
  final backgroundMean = selectedCount == 0 ? 0.0 : selectedSum / selectedCount;
  final backgroundVariance = selectedCount == 0
      ? 0.0
      : math.max(
          0.0,
          selectedSquareSum / selectedCount - backgroundMean * backgroundMean,
        );
  final backgroundCv = backgroundMean > 0
      ? math.sqrt(backgroundVariance) / backgroundMean
      : 0.0;

  final saturationGray8 = p.intValue('band.saturation_gray8');
  var saturatedPixels = 0;
  for (var level = saturationGray8.clamp(0, 255); level < 256; level++) {
    saturatedPixels += histogram[level];
  }
  final saturatedFraction = saturatedPixels / totalPixels;

  final blurMin = p.number('quality.blur_laplacian_min');
  final blurFull = p.number('quality.blur_laplacian_full');
  if (blurFull <= blurMin) {
    throw const FormatException(
      'CONFIG_INVALID_VALUE: quality.blur_laplacian_full must exceed min',
    );
  }
  final sharpnessScore = lapVariance < blurMin
      ? 0.0
      : ((lapVariance - blurMin) / (blurFull - blurMin)).clamp(0.0, 1.0);
  final backgroundCvMax = p.number('quality.background_cv_max');
  if (backgroundCvMax <= 0) {
    throw const FormatException(
      'CONFIG_INVALID_VALUE: quality.background_cv_max must be > 0',
    );
  }
  final backgroundScore = (1.0 - backgroundCv / backgroundCvMax).clamp(0.0, 1.0);
  final saturationFractionMax = p.number('quality.saturation_fraction_max');
  if (saturationFractionMax <= 0) {
    throw const FormatException(
      'CONFIG_INVALID_VALUE: quality.saturation_fraction_max must be > 0',
    );
  }
  final saturationScore = (1.0 - saturatedFraction / saturationFractionMax)
      .clamp(0.0, 1.0);
  const frontDetectability = 'absent';
  const frontScore = 0.0;

  final weightSharpness = p.number('quality.weights.sharpness');
  final weightBackground = p.number('quality.weights.background');
  final weightFront = p.number('quality.weights.front');
  final weightSaturation = p.number('quality.weights.saturation');
  final weightSum =
      weightSharpness + weightBackground + weightFront + weightSaturation;
  if (weightSum <= 0) {
    throw const FormatException('CONFIG_INVALID_VALUE: quality weights sum');
  }
  final score =
      (weightSharpness * sharpnessScore +
          weightBackground * backgroundScore +
          weightFront * frontScore +
          weightSaturation * saturationScore) /
      weightSum;
  final minScore = p.number('quality.min_score');
  final warnScore = p.number('quality.warn_score');
  final gateStatus = score < minScore
      ? 'reject'
      : (score < warnScore ? 'warn' : 'pass');

  var tilt = 0.0;
  final quad = r.quad;
  if (quad != null) {
    final dx = quad.topRight.x - quad.topLeft.x;
    final dy = quad.topRight.y - quad.topLeft.y;
    tilt = math.atan2(dy, dx) * 180 / math.pi;
  }
  // Overall grayscale contrast diagnostic (population std / 255).
  var globalMean = 0.0;
  for (var level = 0; level < 256; level++) {
    globalMean += histogram[level] * level;
  }
  globalMean /= totalPixels;
  var globalVariance = 0.0;
  for (var level = 0; level < 256; level++) {
    final d = level - globalMean;
    globalVariance += histogram[level] * d * d;
  }
  final contrast = math.sqrt(globalVariance / totalPixels) / 255.0;

  return QualityReport(
    overexposedFraction: saturatedFraction,
    blur: lapVariance,
    contrast: contrast,
    tiltAngleDeg: tilt,
    score: score,
    gateStatus: gateStatus,
    metrics: <String, Object?>{
      'laplacian_variance': lapVariance,
      'background_cv': backgroundCv,
      'saturated_fraction': saturatedFraction,
      'front_detectability': frontDetectability,
      'score_sharpness': sharpnessScore,
      'score_background': backgroundScore,
      'score_front': frontScore,
      'score_saturation': saturationScore,
      'weight_sum': weightSum,
      'gate_status_input_min': minScore,
      'gate_status_input_warn': warnScore,
    },
  );
}
