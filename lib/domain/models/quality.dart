/// One v0.4 5.4 quality check entry.
class QualityCheck {
  const QualityCheck({
    required this.code,
    required this.severity,
    required this.passed,
    required this.valueNumber,
    required this.thresholdNumber,
    required this.message,
  });

  final String code;
  final String severity;
  final bool passed;
  final double? valueNumber;
  final double? thresholdNumber;
  final String message;

  Map<String, Object?> toJson() => <String, Object?>{
    'code': code,
    'severity': severity,
    'passed': passed,
    'value_number': valueNumber,
    'threshold_number': thresholdNumber,
    'message': message,
  };

  factory QualityCheck.fromJson(Map<String, Object?> json) => QualityCheck(
    code: json['code'] as String,
    severity: json['severity'] as String,
    passed: json['passed'] as bool,
    valueNumber: (json['value_number'] as num?)?.toDouble(),
    thresholdNumber: (json['threshold_number'] as num?)?.toDouble(),
    message: json['message'] as String,
  );
}

/// v0.4 5.4 quality object.
///
/// `components` has exactly six 0..100 component scores:
/// sharpness / exposure / glare / geometry / contrast / resolution.
/// `metrics` has exactly the eight v0.4 quality metrics; polarity diagnostics
/// live in the non-serialized [diagnostics] map.
class QualityReport {
  const QualityReport({
    required this.score,
    required this.gateStatus,
    required this.warningsAcknowledged,
    required this.components,
    required this.metrics,
    this.checks = const <QualityCheck>[],
    this.diagnostics = const <String, Object?>{},
  });

  /// Weighted total, 0..100.
  final double score;

  /// pass / warn / reject after the front_detectability cap.
  final String gateStatus;

  /// pass -> false, warn -> true, reject -> false (reject is not submitted).
  final bool warningsAcknowledged;

  /// Exactly six component scores, each 0..100.
  final Map<String, double> components;

  /// Exactly the eight v0.4 metrics keys.
  final Map<String, Object?> metrics;

  final List<QualityCheck> checks;

  /// Internal diagnostics (e.g. polarity masses), never serialized in DATA.
  final Map<String, Object?> diagnostics;

  Map<String, Object?> toJson() => <String, Object?>{
    'score': score,
    'gate_status': gateStatus,
    'warnings_acknowledged': warningsAcknowledged,
    'components': <String, Object?>{
      for (final key in const <String>[
        'sharpness',
        'exposure',
        'glare',
        'geometry',
        'contrast',
        'resolution',
      ])
        key: components[key],
    },
    'metrics': <String, Object?>{
      for (final key in const <String>[
        'laplacian_variance',
        'clipped_high_fraction',
        'clipped_low_fraction',
        'glare_fraction',
        'snr_db',
        'gel_area_fraction',
        'gel_short_side_px',
        'front_detectability',
      ])
        key: metrics[key],
    },
    'checks': <Map<String, Object?>>[
      for (final check in checks) check.toJson(),
    ],
  };

  factory QualityReport.fromJson(Map<String, Object?> json) {
    final componentsRaw = (json['components'] as Map<Object?, Object?>)
        .cast<String, Object?>();
    final metricsRaw = (json['metrics'] as Map<Object?, Object?>)
        .cast<String, Object?>();
    final checksRaw =
        (json['checks'] as List<Object?>?) ?? const <Object?>[];
    return QualityReport(
      score: (json['score'] as num).toDouble(),
      gateStatus: json['gate_status'] as String,
      warningsAcknowledged: json['warnings_acknowledged'] as bool,
      components: <String, double>{
        for (final key in const <String>[
          'sharpness',
          'exposure',
          'glare',
          'geometry',
          'contrast',
          'resolution',
        ])
          key: (componentsRaw[key] as num).toDouble(),
      },
      metrics: <String, Object?>{
        for (final key in const <String>[
          'laplacian_variance',
          'clipped_high_fraction',
          'clipped_low_fraction',
          'glare_fraction',
          'snr_db',
          'gel_area_fraction',
          'gel_short_side_px',
          'front_detectability',
        ])
          key: metricsRaw[key],
      },
      checks: <QualityCheck>[
        for (final raw in checksRaw)
          QualityCheck.fromJson(
            (raw as Map<Object?, Object?>).cast<String, Object?>(),
          ),
      ],
    );
  }
}
