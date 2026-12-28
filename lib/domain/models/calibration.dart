import 'dart:math' as math;

import 'band.dart' show normalizeSizeUnit;
import 'lane.dart' show RfStatus, RfStatusInfo, rfStatusFromWire;
import '../naming.dart';

enum FitStatus { valid, rejected }

extension FitStatusInfo on FitStatus {
  String get wireName => name;
}

FitStatus fitStatusFromWire(String value) => switch (value) {
  'valid' => FitStatus.valid,
  'rejected' => FitStatus.rejected,
  _ => throw FormatException('Unknown fit_status: $value'),
};

/// Root `status_reasons` code when a fitted slope violates the required
/// negative-slope rule (v0.4 5.8 + requirement specification error table).
const String kReasonCurveNonMonotonic = 'CURVE_NON_MONOTONIC';

/// Calibration gate warning codes (P5-2d T3).
const String kLadderTopBandsMissing = 'LADDER_TOP_BANDS_MISSING';
const String kCalibrationRfSpanTooNarrow =
    'CALIBRATION_RF_SPAN_TOO_NARROW';

/// Leading known ladder rungs above the highest matched rung may be at most
/// this many; otherwise the curve is rejected.
const int kMaxLeadingMissingLadderBands = 1;

/// Minimum accepted anchor Rf span (rf_max_anchor - rf_min_anchor).
const double kMinCalibrationRfSpan = 0.40;

/// Migration warning code attached to a curve read from pre-P5-2a DATA where
/// `a` was the slope and `b` the intercept.
const String kCalibrationLegacyAbSwapped = 'CALIBRATION_LEGACY_AB_SWAPPED';
const String kCalibrationLegacyAbSwappedMessage =
    'CalibrationCurve migration: pre-P5-2a a/b semantics detected; '
    'swapped a and b on read';

/// Reason codes a processor must add to the run's `status_reasons` for a
/// non-negative calibrated slope, even though the curve is already marked
/// `rejected`.
List<String> calibrationFitReasons(CalibrationCurve? curve) =>
    curve != null && !(curve.b < 0)
        ? const <String>[kReasonCurveNonMonotonic]
        : const <String>[];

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

/// v0.4 5.8 `calibration.anchors[]` element.
class CalibrationAnchor {
  const CalibrationAnchor({
    required this.bandId,
    required this.laneId,
    required this.assignedSizeBp,
    required this.assignedSizeKda,
    required this.rf,
    required this.rfStatus,
    required this.log10Size,
    required this.residualLog10Size,
  }) : assert(
         rfStatus == RfStatus.valid || rfStatus == RfStatus.provisional,
         'anchor rf_status must be valid or provisional',
       );

  final String bandId;
  final String laneId;
  final double? assignedSizeBp;
  final double? assignedSizeKda;
  final double rf;
  final RfStatus rfStatus;
  final double log10Size;
  final double residualLog10Size;

  Map<String, Object?> toJson() => <String, Object?>{
    'band_id': bandId,
    'lane_id': laneId,
    'assigned_size_bp': assignedSizeBp,
    'assigned_size_kda': assignedSizeKda,
    'rf': rf,
    'rf_status': rfStatus.wireName,
    'log10_size': log10Size,
    'residual_log10_size': residualLog10Size,
  };

  factory CalibrationAnchor.fromJson(Map<String, Object?> json) =>
      CalibrationAnchor(
        bandId: json['band_id'] as String,
        laneId: json['lane_id'] as String,
        assignedSizeBp: (json['assigned_size_bp'] as num?)?.toDouble(),
        assignedSizeKda: (json['assigned_size_kda'] as num?)?.toDouble(),
        rf: (json['rf'] as num).toDouble(),
        rfStatus: rfStatusFromWire(json['rf_status'] as String),
        log10Size: (json['log10_size'] as num).toDouble(),
        residualLog10Size: (json['residual_log10_size'] as num).toDouble(),
      );
}

/// v0.4 5.8 complete calibration object.
///
/// Ordinary least-squares calibration `log10(size) = a + b * Rf`.
/// [a] is the intercept, [b] is the negative slope. The JSON names follow
/// v0.4 5.8 verbatim; `unit` is retained temporarily only for P5-2c cleanup.
class CalibrationCurve {
  CalibrationCurve({
    required this.a,
    required this.b,
    required this.r2,
    required this.nPoints,
    required String unit,
    required this.rfMin,
    required this.rfMax,
    FitStatus fitStatus = FitStatus.valid,
    List<String> markerLaneIds = const <String>[],
    List<String> migrationWarnings = const <String>[],
    this.fitMethod = 'ols',
    this.ladderId = '',
    this.ladderName = '',
    this.ladderDefinitionSha256 = '',
    this.rfBasisStatus = 'provisional',
    this.rmseLog10Size,
    this.extrapolationMarginRf = 0.05,
    List<CalibrationAnchor> anchors = const <CalibrationAnchor>[],
  }) : unit = normalizeSizeUnit(unit),
       markerLaneIds = List<String>.unmodifiable(markerLaneIds),
       migrationWarnings = List<String>.unmodifiable(migrationWarnings),
       anchors = List<CalibrationAnchor>.unmodifiable(anchors),
       fitStatus = (fitStatus == FitStatus.valid && !(b < 0))
           ? FitStatus.rejected
           : fitStatus {
    if (!a.isFinite || !b.isFinite || !r2.isFinite) {
      throw ArgumentError('Calibration curve values must be finite');
    }
    if (rfBasisStatus != 'valid' && rfBasisStatus != 'provisional') {
      throw ArgumentError.value(
        rfBasisStatus,
        'rfBasisStatus',
        'must be valid or provisional',
      );
    }
  }

  /// Intercept a in `log10(size) = a + b * Rf`.
  final double a;

  /// Negative slope b in `log10(size) = a + b * Rf` for a valid curve.
  final double b;
  final double r2;
  final int nPoints;

  /// Canonical lowercase online unit: `bp` or `kda`; retained until 2c.
  final String unit;
  final double rfMin;
  final double rfMax;
  final FitStatus fitStatus;
  final List<String> markerLaneIds;

  /// Transient read-side audit; never serialized into `calibration{}`.
  final List<String> migrationWarnings;

  /// v0.4 5.8 fields.
  final String fitMethod;
  final String ladderId;
  final String ladderName;
  final String ladderDefinitionSha256;
  final String rfBasisStatus;
  final double? rmseLog10Size;
  final double extrapolationMarginRf;
  final List<CalibrationAnchor> anchors;

  int get nAnchors => anchors.length;

  double sizeAt(double rf) => math.pow(10, a + b * rf).toDouble();

  bool isExtrapolated(double rf) => rf < rfMin || rf > rfMax;

  CalibrationCurve copyWith({
    FitStatus? fitStatus,
    List<String>? markerLaneIds,
    List<String>? migrationWarnings,
    String? fitMethod,
    String? ladderId,
    String? ladderName,
    String? ladderDefinitionSha256,
    String? rfBasisStatus,
    double? rmseLog10Size,
    double? extrapolationMarginRf,
    List<CalibrationAnchor>? anchors,
    int? nPoints,
  }) => CalibrationCurve(
    a: a,
    b: b,
    r2: r2,
    nPoints: nPoints ?? this.nPoints,
    unit: unit,
    rfMin: rfMin,
    rfMax: rfMax,
    fitStatus: fitStatus ?? this.fitStatus,
    markerLaneIds: markerLaneIds ?? this.markerLaneIds,
    migrationWarnings: migrationWarnings ?? this.migrationWarnings,
    fitMethod: fitMethod ?? this.fitMethod,
    ladderId: ladderId ?? this.ladderId,
    ladderName: ladderName ?? this.ladderName,
    ladderDefinitionSha256:
        ladderDefinitionSha256 ?? this.ladderDefinitionSha256,
    rfBasisStatus: rfBasisStatus ?? this.rfBasisStatus,
    rmseLog10Size: rmseLog10Size ?? this.rmseLog10Size,
    extrapolationMarginRf:
        extrapolationMarginRf ?? this.extrapolationMarginRf,
    anchors: anchors ?? this.anchors,
  );

  /// Ordinary least-squares fit. Returns null below two usable markers, for
  /// non-finite/non-positive sizes, or when Rf has no variance. A non-negative
  /// slope still returns a curve whose `fitStatus` is `rejected` so callers can
  /// report `CURVE_NON_MONOTONIC` in `status_reasons`.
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
    final slope = sxy / sxx;
    final intercept = meanY - slope * meanX;
    var ssRes = 0.0;
    var ssTot = 0.0;
    for (var i = 0; i < n; i++) {
      final predicted = intercept + slope * xs[i];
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
    final markerLanes = <int>{
      for (final point in points)
        if (point.laneIndex != null) point.laneIndex!,
    }.toList()..sort();
    return CalibrationCurve(
      a: intercept,
      b: slope,
      r2: r2.clamp(0.0, 1.0).toDouble(),
      nPoints: n,
      unit: unit,
      rfMin: rfMin,
      rfMax: rfMax,
      fitStatus: slope < 0 ? FitStatus.valid : FitStatus.rejected,
      markerLaneIds: <String>[
        for (final laneIndex in markerLanes)
          FileNaming.laneId(laneIndex),
      ],
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'fit_status': fitStatus.wireName,
    'fit_method': fitMethod,
    'ladder_id': ladderId,
    'ladder_name': ladderName,
    'ladder_definition_sha256': ladderDefinitionSha256,
    'marker_lane_ids': markerLaneIds,
    'curve_a_log10_size': a,
    'curve_b_log10_size_per_rf': b,
    'curve_r2': r2,
    'n_anchors': anchors.length,
    'rf_basis_status': rfBasisStatus,
    'rf_min_anchor': rfMin,
    'rf_max_anchor': rfMax,
    'rmse_log10_size': rmseLog10Size,
    'extrapolation_margin_rf': extrapolationMarginRf,
    'anchors': <Map<String, Object?>>[
      for (final anchor in anchors) anchor.toJson(),
    ],
    // Not in v0.4 5.8; retained temporarily for P5-2c cleanup.
    'unit': unit,
  };

  factory CalibrationCurve.fromJson(Map<String, Object?> json) {
    final rawA =
        ((json['curve_a_log10_size'] ?? json['a']) as num).toDouble();
    final rawB =
        ((json['curve_b_log10_size_per_rf'] ?? json['b']) as num).toDouble();
    // P5-2a以前：a=斜率（负）、b=截距（正）。交换后再交给构造器，因此
    // 新语义的 b<0 归一逻辑不会把旧有效曲线静默降成 rejected。
    final isLegacy = rawA < 0 && rawB > 0;
    final rawAnchors =
        (json['anchors'] as List<Object?>?) ?? const <Object?>[];
    final anchors = <CalibrationAnchor>[
      for (final raw in rawAnchors)
        CalibrationAnchor.fromJson(
          (raw as Map<Object?, Object?>).cast<String, Object?>(),
        ),
    ];
    final rawUnit = json['unit'] as String?;
    final unit = rawUnit ??
        (anchors.any((anchor) => anchor.assignedSizeKda != null)
            ? 'kda'
            : 'bp');
    final rfBasis = json['rf_basis_status'] as String? ??
        (anchors.isNotEmpty &&
                anchors.every((anchor) => anchor.rfStatus == RfStatus.valid)
            ? 'valid'
            : 'provisional');
    return CalibrationCurve(
      a: isLegacy ? rawB : rawA,
      b: isLegacy ? rawA : rawB,
      r2: ((json['curve_r2'] ?? json['r2']) as num).toDouble(),
      nPoints: (json['n_anchors'] as int?) ??
          (json['n_points'] as int?) ??
          anchors.length,
      unit: unit,
      rfMin: (((json['rf_min_anchor'] ?? json['rf_min']) as num?) ?? 0)
          .toDouble(),
      rfMax: (((json['rf_max_anchor'] ?? json['rf_max']) as num?) ?? 0)
          .toDouble(),
      fitStatus: fitStatusFromWire(
        (json['fit_status'] as String?) ?? 'valid',
      ),
      markerLaneIds:
          ((json['marker_lane_ids'] as List<Object?>?) ?? const <Object?>[])
              .cast<String>(),
      migrationWarnings: isLegacy
          ? const <String>[kCalibrationLegacyAbSwapped]
          : const <String>[],
      fitMethod: (json['fit_method'] as String?) ?? 'ols',
      ladderId: (json['ladder_id'] as String?) ?? '',
      ladderName: (json['ladder_name'] as String?) ?? '',
      ladderDefinitionSha256:
          (json['ladder_definition_sha256'] as String?) ?? '',
      rfBasisStatus: rfBasis,
      rmseLog10Size: (json['rmse_log10_size'] as num?)?.toDouble(),
      extrapolationMarginRf:
          ((json['extrapolation_margin_rf'] as num?) ?? 0.05).toDouble(),
      anchors: anchors,
    );
  }
}
