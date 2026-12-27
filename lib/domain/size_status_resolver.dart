import 'models/band.dart';
import 'models/calibration.dart';
import 'models/lane.dart';

/// Result of the size-status decision, including traceable reasons.
class SizeStatusDecision {
  SizeStatusDecision(
    this.status,
    List<String> reasons, {
    this.sizeExtrapolated = false,
  }) : reasons = List<String>.unmodifiable(reasons);

  final SizeStatus status;
  final List<String> reasons;

  /// True only when a numeric size comes from outside the anchor Rf range.
  final bool sizeExtrapolated;
}

/// Result of the separate quantitation-reliability decision.
class QuantStatusDecision {
  QuantStatusDecision(this.status, List<String> reasons)
    : reasons = List<String>.unmodifiable(reasons);

  final QuantStatus status;
  final List<String> reasons;
}

/// Single source of truth for status propagation.
///
/// v0.4 splits the former mixed status into:
///   * [SizeStatus]: interpolation / extrapolation / provisional / range /
///     calculability. Parameter calibration coverage plays no part here.
///   * [QuantStatus]: area reliability (valid / below LOQ / saturated /
///     invalid / marker not-applicable).
///   * lane / run aggregate only combines provisional-Rf and unassigned-lane
///     flags.
class SizeStatusResolver {
  SizeStatusResolver._();

  static const String reasonFitInvalid = 'fit_status_invalid';
  static const String reasonRfOutsideCurve = 'rf_outside_curve';
  static const String reasonRfOutOfRange = 'rf_out_of_range';
  static const String reasonRfInvalid = 'rf_invalid';
  static const String reasonSizeMissing = 'size_missing';
  static const String reasonFrontProvisional = 'front_provisional';
  static const String reasonRfBasisProvisional = 'rf_basis_provisional';
  static const String reasonBelowLoq = 'below_loq';
  static const String reasonSaturated = 'saturated';
  static const String reasonAreaUnavailable = 'area_unavailable';
  static const String reasonUnassigned = 'id_unassigned';
  static const String reasonIdConflict = 'id_conflict';

  /// Size status for one band.
  ///
  /// `r2Threshold` and [CalibrationCurve.fitStatus] decide fit validity;
  /// parameter calibration status is deliberately not a parameter here.
  /// [extrapolationMarginRf] is required and comes from
  /// `rf.extrapolation_margin` in config/algorithm.yaml.
  static SizeStatusDecision resolveSizeStatusDetailed({
    required bool isMarker,
    required double? rf,
    required double? sizeValue,
    required CalibrationCurve? curve,
    required FrontSource frontSource,
    required bool rfBasisProvisional,
    required double r2Threshold,
    required double extrapolationMarginRf,
  }) {
    if (isMarker) {
      return SizeStatusDecision(SizeStatus.markerAssigned, const <String>[]);
    }
    if (rf == null || !rf.isFinite || rf < 0 || rf > 1) {
      return SizeStatusDecision(SizeStatus.notCalculable, const <String>[
        reasonRfInvalid,
      ]);
    }
    if (curve == null ||
        curve.fitStatus != FitStatus.valid ||
        !curve.r2.isFinite ||
        curve.r2 < r2Threshold) {
      return SizeStatusDecision(SizeStatus.notCalculable, const <String>[
        reasonFitInvalid,
      ]);
    }
    if (frontSource == FrontSource.none) {
      return SizeStatusDecision(SizeStatus.notCalculable, const <String>[
        reasonRfInvalid,
      ]);
    }
    final extrapolated = curve.isExtrapolated(rf);
    if (extrapolated &&
        (rf < curve.rfMin - extrapolationMarginRf ||
            rf > curve.rfMax + extrapolationMarginRf)) {
      return SizeStatusDecision(SizeStatus.outOfRange, const <String>[
        reasonRfOutOfRange,
      ]);
    }
    if (sizeValue == null || !sizeValue.isFinite || sizeValue <= 0) {
      return SizeStatusDecision(SizeStatus.notCalculable, const <String>[
        reasonSizeMissing,
      ]);
    }
    final provisionalReasons = <String>[
      if (frontSource.isProvisional) reasonFrontProvisional,
      if (rfBasisProvisional) reasonRfBasisProvisional,
    ];
    if (provisionalReasons.isNotEmpty) {
      return SizeStatusDecision(
        SizeStatus.provisional,
        provisionalReasons,
        sizeExtrapolated: extrapolated,
      );
    }
    if (extrapolated) {
      return SizeStatusDecision(SizeStatus.extrapolated, const <String>[
        reasonRfOutsideCurve,
      ], sizeExtrapolated: true);
    }
    return SizeStatusDecision(SizeStatus.interpolated, const <String>[]);
  }

  static SizeStatus resolveSizeStatus({
    required bool isMarker,
    required double? rf,
    required double? sizeValue,
    required CalibrationCurve? curve,
    required FrontSource frontSource,
    required bool rfBasisProvisional,
    required double r2Threshold,
    required double extrapolationMarginRf,
  }) => resolveSizeStatusDetailed(
    isMarker: isMarker,
    rf: rf,
    sizeValue: sizeValue,
    curve: curve,
    frontSource: frontSource,
    rfBasisProvisional: rfBasisProvisional,
    r2Threshold: r2Threshold,
    extrapolationMarginRf: extrapolationMarginRf,
  ).status;

  /// Quantitation reliability for one band (independent of size status).
  static QuantStatusDecision resolveQuantStatusDetailed({
    required bool isMarker,
    required double? areaAu,
    bool belowLoq = false,
    bool saturated = false,
    bool integrationValid = true,
  }) {
    if (isMarker) {
      return QuantStatusDecision(QuantStatus.notApplicable, const <String>[]);
    }
    if (!integrationValid || areaAu == null || !areaAu.isFinite || areaAu < 0) {
      return QuantStatusDecision(QuantStatus.invalid, const <String>[
        reasonAreaUnavailable,
      ]);
    }
    if (saturated) {
      return QuantStatusDecision(QuantStatus.saturated, const <String>[
        reasonSaturated,
      ]);
    }
    if (belowLoq) {
      return QuantStatusDecision(QuantStatus.belowLoq, const <String>[
        reasonBelowLoq,
      ]);
    }
    return QuantStatusDecision(QuantStatus.valid, const <String>[]);
  }

  static QuantStatus resolveQuantStatus({
    required bool isMarker,
    required double? areaAu,
    bool belowLoq = false,
    bool saturated = false,
    bool integrationValid = true,
  }) => resolveQuantStatusDetailed(
    isMarker: isMarker,
    areaAu: areaAu,
    belowLoq: belowLoq,
    saturated: saturated,
    integrationValid: integrationValid,
  ).status;

  /// Lane aggregate. Only a temporary Rf basis or an unassigned sample lane
  /// contributes; quant reliability, extrapolation and calibration coverage do
  /// not change this aggregate.
  static LaneStatus resolveLaneStatus({
    required Lane lane,
    Iterable<Band> laneBands = const <Band>[],
    bool rfBasisProvisional = false,
  }) {
    final unassigned =
        lane.role == LaneRole.sample &&
        lane.sampleIdStatus == SampleIdStatus.unassigned;
    final provisional = lane.frontSource.isProvisional || rfBasisProvisional;
    if (provisional && unassigned) return LaneStatus.provisionalUnassigned;
    if (unassigned) return LaneStatus.unassigned;
    if (provisional) return LaneStatus.provisional;
    return LaneStatus.ok;
  }

  /// Run aggregate = combination of provisional and unassigned flags over all
  /// lanes.
  static LaneStatus resolveRunStatus(Iterable<LaneStatus> laneStatuses) {
    var provisional = false;
    var unassigned = false;
    for (final status in laneStatuses) {
      if (status == LaneStatus.provisional ||
          status == LaneStatus.provisionalUnassigned) {
        provisional = true;
      }
      if (status == LaneStatus.unassigned ||
          status == LaneStatus.provisionalUnassigned) {
        unassigned = true;
      }
    }
    if (provisional && unassigned) return LaneStatus.provisionalUnassigned;
    if (unassigned) return LaneStatus.unassigned;
    if (provisional) return LaneStatus.provisional;
    return LaneStatus.ok;
  }

  static List<String> laneReasons(
    Lane lane,
    Iterable<Band> laneBands, {
    bool rfBasisProvisional = false,
  }) {
    final ordered = <String>{};
    if (lane.role == LaneRole.sample &&
        lane.sampleIdStatus == SampleIdStatus.unassigned) {
      ordered.add(reasonUnassigned);
    }
    if (lane.frontSource.isProvisional) ordered.add(reasonFrontProvisional);
    if (rfBasisProvisional) ordered.add(reasonRfBasisProvisional);
    ordered.addAll(lane.statusReasons);
    for (final band in laneBands) {
      ordered.addAll(band.statusReasons);
    }
    return ordered.toList(growable: false);
  }
}
