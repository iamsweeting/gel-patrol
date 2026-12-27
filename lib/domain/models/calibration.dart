import 'dart:math' as math;

enum FitStatus { valid, rejected }

extension FitStatusInfo on FitStatus {
  String get wireName => name;
}

FitStatus fitStatusFromWire(String value) => switch (value) {
  'valid' => FitStatus.valid,
  'rejected' => FitStatus.rejected,
  _ => throw FormatException('Unknown fit_status: $value'),
};

/// A marker anchor: a known size at a measured Rf.
class CalibrationPoint {
  const CalibrationPoint({
    required this.rf,
    required this.sizeValue,
    this.laneIndex,
    this.bandIndex,
  });

  final double rf;
  final double sizeValue;
  final int? laneIndex;

  /// Zero-based index inside the lane's band list, when known.
  final int? bandIndex;
}

/// `log10(size) = a * Rf + b`.
class CalibrationCurve {
  const CalibrationCurve({
    required this.a,
    required this.b,
    required this.r2,
    required this.nPoints,
    required this.unit,
    required this.rfMin,
    required this.rfMax,
    this.fitStatus = FitStatus.valid,
  });

  final double a;
  final double b;
  final double r2;
  final int nPoints;
  final String unit;
  final double rfMin;
  final double rfMax;
  final FitStatus fitStatus;

  double sizeAt(double rf) => math.pow(10, a * rf + b).toDouble();

  bool isExtrapolated(double rf) => rf < rfMin || rf > rfMax;

  CalibrationCurve copyWith({FitStatus? fitStatus}) => CalibrationCurve(
    a: a,
    b: b,
    r2: r2,
    nPoints: nPoints,
    unit: unit,
    rfMin: rfMin,
    rfMax: rfMax,
    fitStatus: fitStatus ?? this.fitStatus,
  );

  /// Ordinary least-squares fit. Returns null below two usable markers, for
  /// non-finite/non-positive sizes, or when Rf has no variance.
  static CalibrationCurve? fit(
    List<CalibrationPoint> points, {
    required String unit,
  }) {
    if (points.length < 2) return null;
    final xs = <double>[];
    final ys = <double>[];
    for (final point in points) {
      if (!point.rf.isFinite ||
          !point.sizeValue.isFinite ||
          point.sizeValue <= 0) {
        return null;
      }
      xs.add(point.rf);
      ys.add(math.log(point.sizeValue) / math.ln10);
    }
    final n = xs.length;
    final meanX = xs.reduce((a, b) => a + b) / n;
    final meanY = ys.reduce((a, b) => a + b) / n;
    var sxx = 0.0;
    var sxy = 0.0;
    for (var i = 0; i < n; i++) {
      final dx = xs[i] - meanX;
      final dy = ys[i] - meanY;
      sxx += dx * dx;
      sxy += dx * dy;
    }
    if (sxx <= 1e-18) return null;
    final a = sxy / sxx;
    final b = meanY - a * meanX;
    var ssRes = 0.0;
    var ssTot = 0.0;
    for (var i = 0; i < n; i++) {
      final predicted = a * xs[i] + b;
      ssRes += math.pow(ys[i] - predicted, 2).toDouble();
      ssTot += math.pow(ys[i] - meanY, 2).toDouble();
    }
    final r2 = ssTot <= 1e-18 ? 0.0 : 1.0 - ssRes / ssTot;
    var rfMin = xs.first;
    var rfMax = xs.first;
    for (final x in xs.skip(1)) {
      if (x < rfMin) rfMin = x;
      if (x > rfMax) rfMax = x;
    }
    return CalibrationCurve(
      a: a,
      b: b,
      r2: r2.clamp(0.0, 1.0).toDouble(),
      nPoints: n,
      unit: unit,
      rfMin: rfMin,
      rfMax: rfMax,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'a': a,
    'b': b,
    'r2': r2,
    'n_points': nPoints,
    'unit': unit,
    'rf_min': rfMin,
    'rf_max': rfMax,
    'fit_status': fitStatus.wireName,
  };

  factory CalibrationCurve.fromJson(Map<String, Object?> json) =>
      CalibrationCurve(
        a: (json['a'] as num).toDouble(),
        b: (json['b'] as num).toDouble(),
        r2: (json['r2'] as num).toDouble(),
        nPoints: json['n_points'] as int,
        unit: json['unit'] as String,
        rfMin: (json['rf_min'] as num).toDouble(),
        rfMax: (json['rf_max'] as num).toDouble(),
        fitStatus: fitStatusFromWire(
          (json['fit_status'] as String?) ?? 'valid',
        ),
      );
}
