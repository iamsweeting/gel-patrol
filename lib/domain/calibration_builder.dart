import 'dart:math' as math;

import 'ladders.dart';
import 'models/band.dart';
import 'models/calibration.dart';
import 'models/lane.dart';

/// A marker lane/ladder that was fitted but not selected as the image's
/// single calibration ladder.
class IgnoredLadderCandidate {
  const IgnoredLadderCandidate({required this.laneId, required this.ladderId});

  final String laneId;
  final String ladderId;
}

class CalibrationBuildResult {
  const CalibrationBuildResult({
    required this.curve,
    required this.ignored,
    this.gateWarnings = const <String>[],
  });

  final CalibrationCurve? curve;
  final List<IgnoredLadderCandidate> ignored;

  /// Calibration gate warning codes for the selected ladder, in the order
  /// LADDER_TOP_BANDS_MISSING, CALIBRATION_RF_SPAN_TOO_NARROW.
  final List<String> gateWarnings;
}

class _Candidate {
  _Candidate({
    required this.lane,
    required this.ladder,
    required this.anchorBands,
    required this.fit,
    required this.coverageCount,
  });

  final Lane lane;
  final LadderDefinition ladder;
  final List<Band> anchorBands;
  final CalibrationCurve fit;
  final int coverageCount;
}

/// Builds the single v0.4 5.8 calibration object for one image.
///
/// Each marker lane is fitted independently from its own matched marker bands
/// and projected arc-length Rf. Exactly one lane becomes the image calibration,
/// chosen by:
///   1. more anchors,
///   2. higher R²,
///   3. broader Rf coverage overlap with sample bands (count of sample band
///      Rf values inside [rf_min_anchor, rf_max_anchor]),
///   4. deterministic fallbacks: wider anchor Rf span, ladder id, lane index.
///
/// Every marker lane stays in `marker_lane_ids`. Non-selected fitted ladders
/// are returned in [CalibrationBuildResult.ignored] and never enter `anchors`.
CalibrationBuildResult buildSingleLadderCalibration({
  required List<Lane> lanes,
  required List<Band> bands,
  required Map<int, LadderDefinition> ladderByMarkerLane,
  required String unit,
  required double r2Threshold,
  required double extrapolationMarginRf,
}) {
  final canonicalUnit = normalizeSizeUnit(unit);
  final markerLanes = lanes.where((lane) => lane.role == LaneRole.marker).toList()
    ..sort((a, b) => a.index.compareTo(b.index));
  final sampleLaneIndexes = <int>{
    for (final lane in lanes)
      if (lane.role == LaneRole.sample) lane.index,
  };
  final sampleRfs = <double>[
    for (final band in bands)
      if (sampleLaneIndexes.contains(band.laneIndex) &&
          band.rf != null &&
          band.rf!.isFinite)
        band.rf!,
  ];

  final candidates = <_Candidate>[];
  for (final lane in markerLanes) {
    final ladder = ladderByMarkerLane[lane.index];
    if (ladder == null) continue;
    final anchorBands = <Band>[
      for (final band in bands)
        if (band.laneIndex == lane.index &&
            band.markerMatchStatus == MarkerMatchStatus.matched &&
            band.markerKnownSize != null &&
            band.markerKnownSize! > 0 &&
            band.rf != null &&
            band.rfStatus != RfStatus.notCalculable &&
            band.rfStatus != RfStatus.beforeOrigin &&
            band.rfStatus != RfStatus.beyondFront)
          band,
    ];
    if (anchorBands.length < 2) continue;
    final points = <CalibrationPoint>[
      for (final band in anchorBands)
        CalibrationPoint(
          rf: band.rf!,
          sizeValue: band.markerKnownSize!,
          laneIndex: lane.index,
        ),
    ];
    final fit = CalibrationCurve.fit(points, unit: canonicalUnit);
    if (fit == null) continue;
    final coverage = sampleRfs
        .where((rf) => rf >= fit.rfMin && rf <= fit.rfMax)
        .length;
    candidates.add(
      _Candidate(
        lane: lane,
        ladder: ladder,
        anchorBands: anchorBands,
        fit: fit,
        coverageCount: coverage,
      ),
    );
  }

  if (candidates.isEmpty) {
    return const CalibrationBuildResult(
      curve: null,
      ignored: <IgnoredLadderCandidate>[],
    );
  }

  candidates.sort((a, b) {
    var order = b.anchorBands.length.compareTo(a.anchorBands.length);
    if (order != 0) return order;
    order = b.fit.r2.compareTo(a.fit.r2);
    if (order != 0) return order;
    order = b.coverageCount.compareTo(a.coverageCount);
    if (order != 0) return order;
    order = (b.fit.rfMax - b.fit.rfMin).compareTo(a.fit.rfMax - a.fit.rfMin);
    if (order != 0) return order;
    order = a.ladder.id.compareTo(b.ladder.id);
    if (order != 0) return order;
    return a.lane.index.compareTo(b.lane.index);
  });

  final selected = candidates.first;
  final anchorBands = List<Band>.from(selected.anchorBands)
    ..sort((a, b) {
      var order = a.laneIndex.compareTo(b.laneIndex);
      if (order != 0) return order;
      order = a.centerSPx.compareTo(b.centerSPx);
      if (order != 0) return order;
      return a.bandId.compareTo(b.bandId);
    });

  final anchors = <CalibrationAnchor>[];
  for (final band in anchorBands) {
    final size = band.markerKnownSize!;
    final rf = band.rf!;
    final log10Size = math.log(size) / math.ln10;
    final predicted = selected.fit.a + selected.fit.b * rf;
    anchors.add(
      CalibrationAnchor(
        bandId: band.bandId,
        laneId: band.laneId,
        assignedSizeBp: canonicalUnit == 'bp' ? size : null,
        assignedSizeKda: canonicalUnit == 'kda' ? size : null,
        rf: rf,
        rfStatus: band.rfStatus,
        log10Size: log10Size,
        residualLog10Size: log10Size - predicted,
      ),
    );
  }

  double? rmse;
  if (anchors.isNotEmpty) {
    final sumSquares = anchors.fold<double>(
      0.0,
      (sum, anchor) =>
          sum + anchor.residualLog10Size * anchor.residualLog10Size,
    );
    rmse = math.sqrt(sumSquares / anchors.length);
  }
  final rfBasisStatus = anchors.isNotEmpty &&
          anchors.every((anchor) => anchor.rfStatus == RfStatus.valid)
      ? 'valid'
      : 'provisional';
  final matchedSizes = <double>{
    for (final band in anchorBands) band.markerKnownSize!,
  };
  final leadingMissing =
      selected.ladder.leadingMissingKnownBands(matchedSizes);
  final rfSpan = selected.fit.rfMax - selected.fit.rfMin;
  final gateWarnings = <String>[
    if (leadingMissing > kMaxLeadingMissingLadderBands)
      kLadderTopBandsMissing,
    if (rfSpan < kMinCalibrationRfSpan) kCalibrationRfSpanTooNarrow,
  ];
  final fitValid = selected.fit.fitStatus == FitStatus.valid &&
      selected.fit.r2 >= r2Threshold &&
      gateWarnings.isEmpty;
  final curve = selected.fit.copyWith(
    nPoints: anchors.length,
    fitStatus: fitValid ? FitStatus.valid : FitStatus.rejected,
    markerLaneIds: <String>[for (final lane in markerLanes) lane.laneId],
    fitMethod: 'ols',
    ladderId: selected.ladder.id,
    ladderName: selected.ladder.name,
    ladderDefinitionSha256: selected.ladder.definitionSha256,
    rfBasisStatus: rfBasisStatus,
    rmseLog10Size: rmse,
    extrapolationMarginRf: extrapolationMarginRf,
    anchors: anchors,
  );
  final ignored = <IgnoredLadderCandidate>[
    for (final candidate in candidates.skip(1))
      IgnoredLadderCandidate(
        laneId: candidate.lane.laneId,
        ladderId: candidate.ladder.id,
      ),
  ];
  return CalibrationBuildResult(
    curve: curve,
    ignored: ignored,
    gateWarnings: gateWarnings,
  );
}
