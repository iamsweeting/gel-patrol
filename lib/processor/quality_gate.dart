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

double _clamp100(double value) => value.clamp(0.0, 100.0).toDouble();

/// Contrast component veto threshold (P5-2d T4).
const double kContrastVetoThreshold = 70.0;

/// Gate from score thresholds, then the front-detectability cap, then the
/// contrast veto.
///
/// A missing/faint/unknown front can never yield `pass`: temporary/manual front
/// confirmation is required before a pass is allowed. Contrast below 70 also
/// raises the floor to `warn`, without upgrading an existing `reject`.
String qualityGateStatus({
  required double score,
  required double passScore,
  required double warnScore,
  required String frontDetectability,
  double? contrast,
}) {
  if (frontDetectability != 'clear' &&
      frontDetectability != 'faint' &&
      frontDetectability != 'absent' &&
      frontDetectability != 'unknown') {
    throw ArgumentError.value(
      frontDetectability,
      'frontDetectability',
      'must be clear, faint, absent or unknown',
    );
  }
  var gate = score >= passScore
      ? 'pass'
      : (score >= warnScore ? 'warn' : 'reject');
  if ((frontDetectability == 'absent' ||
          frontDetectability == 'faint' ||
          frontDetectability == 'unknown') &&
      gate == 'pass') {
    gate = 'warn';
  }
  if (contrast != null &&
      contrast < kContrastVetoThreshold &&
      gate == 'pass') {
    gate = 'warn';
  }
  return gate;
}

QualityCheck _componentCheck(String code, double value, String label) =>
    QualityCheck(
      code: code,
      severity: value > 0 ? 'info' : 'warning',
      passed: value > 0,
      valueNumber: value,
      thresholdNumber: 0.0,
      message: '$label component score ${value.toStringAsFixed(6)}/100; '
          'must be > 0 to contribute',
    );

/// GelArea = polygon area of the source-coordinate quad divided by the raw
/// image area. Quad not found (fallback) -> 0.
double _gelAreaFraction(RectifiedImage r) {
  final quad = r.quad;
  if (quad == null || r.sourceWidth <= 0 || r.sourceHeight <= 0) return 0.0;
  final points = quad.points;
  var twiceArea = 0.0;
  for (var i = 0; i < points.length; i++) {
    final current = points[i];
    final next = points[(i + 1) % points.length];
    twiceArea += current.x * next.y - next.x * current.y;
  }
  final area = twiceArea.abs() / 2.0;
  return (area / (r.sourceWidth * r.sourceHeight)).clamp(0.0, 1.0).toDouble();
}

/// v0.4 5.4 quality scoring.
///
/// Metrics (all on the polarity-normalized rectified gel image unless noted):
///   clipped_high_fraction = pixels with gray >= 250 / total pixels
///   clipped_low_fraction  = pixels with gray <= 5 / total pixels
///   glare_fraction        = pixels with gray >= 245 / total pixels
///   snr_db                = 20*log10(gel_mean / gel_std), population std;
///                           0 dB sentinel only when mean<=0 or std<=0
///   gel_area_fraction     = quad polygon area / original RAW image area;
///                           0 when no quad (fallback)
///   gel_short_side_px     = min(rectified gel width, rectified gel height)
///   laplacian_variance    = 4-neighbour Laplacian variance
///   front_detectability   = always `unknown` until P5-3
///
/// Component formulas (each clamped to 0..100):
///   sharpness  = (lv - lv_zero) / (lv_full - lv_zero) * 100
///   exposure   = 100 * (1 - clipped_high_fraction - clipped_low_fraction)
///   glare      = 100 * (1 - glare_fraction / glare_zero_fraction)
///   geometry   = 0 on fallback; otherwise gel_area_fraction / area_ref * 100
///   contrast   = (cv_zero - cv) / (cv_zero - cv_full) * 100
///   resolution = (short_side - res_zero) / (res_full - res_zero) * 100
///
/// score = sum(weight_i * component_i), weights must sum to 1.0.
/// Gate: score >= pass_score -> pass, else >= warn_score -> warn, else reject;
/// absent/faint front caps a pass at warn.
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

  var clippedHighPixels = 0;
  var clippedLowPixels = 0;
  var glarePixels = 0;
  for (var level = 0; level < 256; level++) {
    if (level >= 250) clippedHighPixels += histogram[level];
    if (level <= 5) clippedLowPixels += histogram[level];
    if (level >= 245) glarePixels += histogram[level];
  }
  final clippedHighFraction = totalPixels == 0
      ? 0.0
      : clippedHighPixels / totalPixels;
  final clippedLowFraction = totalPixels == 0
      ? 0.0
      : clippedLowPixels / totalPixels;
  final glareFraction = totalPixels == 0 ? 0.0 : glarePixels / totalPixels;

  var gelMean = 0.0;
  for (var level = 0; level < 256; level++) {
    gelMean += histogram[level] * level;
  }
  gelMean = totalPixels == 0 ? 0.0 : gelMean / totalPixels;
  var gelVariance = 0.0;
  for (var level = 0; level < 256; level++) {
    final delta = level - gelMean;
    gelVariance += histogram[level] * delta * delta;
  }
  final gelStd = totalPixels == 0
      ? 0.0
      : math.sqrt(gelVariance / totalPixels);
  final snrDb = gelMean > 0 && gelStd > 0
      ? 20.0 * math.log(gelMean / gelStd) / math.ln10
      : 0.0;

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

  final gelAreaFraction = _gelAreaFraction(r);
  final gelShortSidePx = math.min(width, height);

  final lvZero = p.number('quality.blur_laplacian_min');
  final lvFull = p.number('quality.blur_laplacian_full');
  if (lvFull <= lvZero) {
    throw const FormatException(
      'CONFIG_INVALID_VALUE: quality.blur_laplacian_full must exceed min',
    );
  }
  final sharpness = _clamp100(
    (lapVariance - lvZero) / (lvFull - lvZero) * 100.0,
  );
  final exposure = _clamp100(
    100.0 * (1.0 - clippedHighFraction - clippedLowFraction),
  );
  final glareZeroFraction = p.number('quality.glare_zero_fraction');
  if (glareZeroFraction <= 0) {
    throw const FormatException(
      'CONFIG_INVALID_VALUE: quality.glare_zero_fraction must be > 0',
    );
  }
  final glare = _clamp100(
    100.0 * (1.0 - glareFraction / glareZeroFraction),
  );
  final areaRef = p.number('geometry.min_area_ratio');
  if (areaRef <= 0) {
    throw const FormatException(
      'CONFIG_INVALID_VALUE: geometry.min_area_ratio must be > 0',
    );
  }
  final geometry = (r.isFallback || r.quad == null)
      ? 0.0
      : _clamp100(100.0 * gelAreaFraction / areaRef);
  final cvFull = p.number('quality.background_cv_full');
  final cvZero = p.number('quality.background_cv_zero');
  if (cvZero <= cvFull) {
    throw const FormatException(
      'CONFIG_INVALID_VALUE: quality.background_cv_zero must exceed full',
    );
  }
  final contrast = _clamp100(
    (cvZero - backgroundCv) / (cvZero - cvFull) * 100.0,
  );
  final resZero = p.number('quality.resolution_zero_px');
  final resFull = p.number('quality.resolution_full_px');
  if (resFull <= resZero) {
    throw const FormatException(
      'CONFIG_INVALID_VALUE: quality.resolution_full_px must exceed zero',
    );
  }
  final isGeometryFallback = r.isFallback || r.quad == null;
  final resolution = isGeometryFallback
      ? 0.0
      : _clamp100((gelShortSidePx - resZero) / (resFull - resZero) * 100.0);

  final weights = <String, double>{
    'sharpness': p.number('quality.weights.sharpness'),
    'exposure': p.number('quality.weights.exposure'),
    'glare': p.number('quality.weights.glare'),
    'geometry': p.number('quality.weights.geometry'),
    'contrast': p.number('quality.weights.contrast'),
    'resolution': p.number('quality.weights.resolution'),
  };
  final weightSum = weights.values.fold<double>(0.0, (sum, value) => sum + value);
  if ((weightSum - 1.0).abs() > 1e-9) {
    throw const FormatException(
      'CONFIG_INVALID_VALUE: quality weights must sum to 1.0',
    );
  }
  final components = <String, double>{
    'sharpness': sharpness,
    'exposure': exposure,
    'glare': glare,
    'geometry': geometry,
    'contrast': contrast,
    'resolution': resolution,
  };
  final rawScore = <String>[
    'sharpness',
    'exposure',
    'glare',
    'geometry',
    'contrast',
    'resolution',
  ].fold<double>(0.0, (sum, key) => sum + weights[key]! * components[key]!);
  final score = _clamp100(rawScore);

  const frontDetectability = 'unknown';
  final passScore = p.number('quality.pass_score');
  final warnScore = p.number('quality.warn_score');
  if (passScore < warnScore) {
    throw const FormatException(
      'CONFIG_INVALID_VALUE: quality.pass_score must be >= warn_score',
    );
  }
  final gateStatus = qualityGateStatus(
    score: score,
    passScore: passScore,
    warnScore: warnScore,
    frontDetectability: frontDetectability,
    contrast: contrast,
  );

  final checks = <QualityCheck>[
    _componentCheck('SHARPNESS', sharpness, 'sharpness'),
    _componentCheck('EXPOSURE', exposure, 'exposure'),
    _componentCheck('GLARE', glare, 'glare'),
    _componentCheck('GEOMETRY', geometry, 'geometry'),
    _componentCheck('CONTRAST', contrast, 'contrast'),
    _componentCheck('RESOLUTION', resolution, 'resolution'),
    QualityCheck(
      code: 'FRONT_ABSENT',
      severity: 'warning',
      passed: true,
      valueNumber: null,
      thresholdNumber: null,
      message: 'front_detectability=unknown; gate capped at warn '
          '(front detection is not implemented)',
    ),
  ];
  if (contrast < kContrastVetoThreshold) {
    checks.add(
      QualityCheck(
        code: 'CONTRAST_VETO',
        severity: 'warning',
        passed: false,
        valueNumber: contrast,
        thresholdNumber: kContrastVetoThreshold,
        message: 'contrast ${contrast.toStringAsFixed(2)} is below 70; '
            'gate is at least warn',
      ),
    );
  }
  if (isGeometryFallback) {
    checks.add(
      QualityCheck(
        code: 'RESOLUTION_UNMEASURABLE',
        severity: 'warning',
        passed: false,
        valueNumber: 0,
        thresholdNumber: 0,
        message: 'geometry fallback (gel_area_fraction=0); '
            'resolution is unmeasurable and scored 0',
      ),
    );
  }

  return QualityReport(
    score: score,
    gateStatus: gateStatus,
    warningsAcknowledged: gateStatus == 'warn',
    components: components,
    metrics: <String, Object?>{
      'laplacian_variance': lapVariance,
      'clipped_high_fraction': clippedHighFraction,
      'clipped_low_fraction': clippedLowFraction,
      'glare_fraction': glareFraction,
      'snr_db': snrDb,
      'gel_area_fraction': gelAreaFraction,
      'gel_short_side_px': gelShortSidePx,
      'front_detectability': frontDetectability,
    },
    checks: checks,
    diagnostics: <String, Object?>{
      'background_cv': backgroundCv,
      'weight_sum': weightSum,
    },
  );
}
