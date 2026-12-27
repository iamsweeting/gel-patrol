/// Image-quality metrics produced by the quality stage.
///
/// The fake processor returns fixture values; no real image scoring happens
/// in stage 2.
class QualityReport {
  const QualityReport({
    required this.overexposedFraction,
    required this.blur,
    required this.contrast,
    required this.tiltAngleDeg,
    this.score,
    this.gateStatus,
    this.metrics = const <String, Object?>{},
  });

  /// Fraction of pixels at the high clipping level, 0..1.
  final double overexposedFraction;

  /// Sharpness measure (Laplacian variance in a real implementation).
  final double blur;

  /// Contrast measure, implementation-defined until calibrated.
  final double contrast;

  /// Estimated skew in degrees.
  final double tiltAngleDeg;

  final double? score;
  final String? gateStatus;

  /// Optional diagnostics (e.g. polarity masses). Not serialized so the DATA
  /// schema stays frozen at v0.4.
  final Map<String, Object?> metrics;

  Map<String, Object?> toJson() => <String, Object?>{
    'overexposed_fraction': overexposedFraction,
    'blur': blur,
    'contrast': contrast,
    'tilt_angle_deg': tiltAngleDeg,
    if (score != null) 'score': score,
    if (gateStatus != null) 'gate_status': gateStatus,
  };

  factory QualityReport.fromJson(Map<String, Object?> json) => QualityReport(
    overexposedFraction: (json['overexposed_fraction'] as num).toDouble(),
    blur: (json['blur'] as num).toDouble(),
    contrast: (json['contrast'] as num).toDouble(),
    tiltAngleDeg: (json['tilt_angle_deg'] as num).toDouble(),
    score: (json['score'] as num?)?.toDouble(),
    gateStatus: json['gate_status'] as String?,
  );
}
