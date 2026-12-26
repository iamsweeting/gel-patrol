import 'models/band.dart';
import 'models/calibration.dart';
import 'models/lane.dart';
import 'params.dart';

/// The result of the single status decision, including traceable reasons.
class SizeStatusDecision {
  SizeStatusDecision(this.status, List<String> reasons)
    : reasons = List<String>.unmodifiable(reasons);

  final SizeStatus status;
  final List<String> reasons;
}

/// Single source of truth for band / lane / run status propagation.
///
/// Other code (fake processor, writer, future UI / export) must call these
/// methods instead of re-deriving status from individual conditions.
class SizeStatusResolver {
  SizeStatusResolver._();

  static const String reasonUncalibratedParams = 'uncalibrated_params';
  static const String reasonCurveMissing = 'curve_missing';
  static const String reasonR2BelowThreshold = 'r2_below_threshold';
  static const String reasonRfOutsideCurve = 'rf_outside_curve';
  static const String reasonRfInvalid = 'rf_invalid';
  static const String reasonSizeMissing = 'size_missing';
  static const String reasonFrontProvisional = 'front_provisional';
  static const String reasonBelowLoq = 'below_loq';
  static const String reasonSaturated = 'saturated';
  static const String reasonUnassigned = 'id_unassigned';
  static const String reasonIdConflict = 'id_conflict';

  /// Full band status decision. A band with a valid size is `ok` only when
  /// all five task-book conditions hold; otherwise it is explicitly degraded.
  static SizeStatusDecision resolveBandDetailed({
    required double rf,
    required double? sizeValue,
    required CalibrationCurve? curve,
    required AnalysisParams params,
    required FrontSource frontSource,
    bool belowLoq = false,
    bool saturated = false,
  }) {
    if (rf < 0 || rf > 1) {
      return SizeStatusDecision(SizeStatus.na, const <String>[reasonRfInvalid]);
    }
    if (belowLoq) {
      return SizeStatusDecision(SizeStatus.belowLoq, const <String>[
        reasonBelowLoq,
      ]);
    }
    if (saturated) {
      return SizeStatusDecision(SizeStatus.saturated, const <String>[
        reasonSaturated,
      ]);
    }
    if (curve == null) {
      return SizeStatusDecision(SizeStatus.na, const <String>[
        reasonCurveMissing,
      ]);
    }
    if (sizeValue == null || !sizeValue.isFinite || sizeValue <= 0) {
      return SizeStatusDecision(SizeStatus.na, const <String>[
        reasonSizeMissing,
      ]);
    }
    final reasons = <String>[];
    if (!params.allCalibrated) reasons.add(reasonUncalibratedParams);
    if (curve.r2 < params.r2Threshold) reasons.add(reasonR2BelowThreshold);
    if (curve.isExtrapolated(rf)) reasons.add(reasonRfOutsideCurve);
    if (!frontSource.isConfirmed) reasons.add(reasonFrontProvisional);
    if (reasons.isNotEmpty) {
      return SizeStatusDecision(SizeStatus.provisional, reasons);
    }
    return SizeStatusDecision(SizeStatus.ok, const <String>[]);
  }

  static SizeStatus resolveBand({
    required double rf,
    required double? sizeValue,
    required CalibrationCurve? curve,
    required AnalysisParams params,
    required FrontSource frontSource,
    bool belowLoq = false,
    bool saturated = false,
  }) => resolveBandDetailed(
    rf: rf,
    sizeValue: sizeValue,
    curve: curve,
    params: params,
    frontSource: frontSource,
    belowLoq: belowLoq,
    saturated: saturated,
  ).status;

  /// Lane status. A sample lane is unassigned only under the updated
  /// data-spec definition (`sample_id_status = unassigned`); machine-generated
  /// auto ids are assigned and carry their origin in `sample_id_source`.
  static LaneStatus resolveLaneStatus({
    required Lane lane,
    required Iterable<Band> laneBands,
  }) {
    final unassigned =
        lane.role == LaneRole.sample &&
        lane.sampleIdStatus == SampleIdStatus.unassigned;
    final degraded =
        lane.frontSource.isProvisional ||
        (lane.role == LaneRole.sample &&
            laneBands.any((band) => band.sizeStatus != SizeStatus.ok));
    if (degraded && unassigned) return LaneStatus.provisionalUnassigned;
    if (unassigned) return LaneStatus.unassigned;
    if (degraded) return LaneStatus.provisional;
    return LaneStatus.ok;
  }

  /// Run aggregate = worst combination of provisional degradation and
  /// unassigned sample lanes across all lanes.
  static LaneStatus resolveRunStatus(Iterable<LaneStatus> laneStatuses) {
    var degraded = false;
    var unassigned = false;
    for (final status in laneStatuses) {
      if (status == LaneStatus.provisional ||
          status == LaneStatus.provisionalUnassigned) {
        degraded = true;
      }
      if (status == LaneStatus.unassigned ||
          status == LaneStatus.provisionalUnassigned) {
        unassigned = true;
      }
    }
    if (degraded && unassigned) return LaneStatus.provisionalUnassigned;
    if (unassigned) return LaneStatus.unassigned;
    if (degraded) return LaneStatus.provisional;
    return LaneStatus.ok;
  }

  static List<String> laneReasons(Lane lane, Iterable<Band> laneBands) {
    final ordered = <String>{};
    if (lane.role == LaneRole.sample &&
        lane.sampleIdStatus == SampleIdStatus.unassigned) {
      ordered.add(reasonUnassigned);
    }
    ordered.addAll(lane.statusReasons);
    for (final band in laneBands) {
      ordered.addAll(band.statusReasons);
    }
    return ordered.toList(growable: false);
  }
}
