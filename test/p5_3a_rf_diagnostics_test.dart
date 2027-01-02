import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/arc_projection.dart';
import 'package:gel_patrol/domain/calibration_builder.dart';
import 'package:gel_patrol/domain/ladders.dart';
import 'package:gel_patrol/domain/lane_aggregates.dart';
import 'package:gel_patrol/domain/models/band.dart';
import 'package:gel_patrol/domain/models/lane.dart';
import 'package:gel_patrol/domain/rf_diagnostics.dart';
import 'package:gel_patrol/domain/size_status_resolver.dart';

Lane _lane({
  int index = 1,
  double? topRefY = 0,
  double? dyeFrontY = 100,
  FrontSource frontSource = FrontSource.provisionalBottom,
  LaneRole role = LaneRole.sample,
}) => Lane(
  index: index,
  xLeft: 0,
  xRight: 100,
  xCenter: 50,
  role: role,
  sampleId: role == LaneRole.sample ? 'S001' : null,
  bandCount: 0,
  centerlinePx: const <List<double>>[
    <double>[50, 0],
    <double>[50, 100],
  ],
  topRefY: topRefY,
  dyeFrontY: dyeFrontY,
  frontSource: frontSource,
);

Band _band({
  int laneIndex = 1,
  String? bandId,
  double yTop = 30,
  double yBottom = 70,
  double yCenter = 50,
  double? rf,
  RfStatus? rfStatus,
  List<String> statusReasons = const <String>[],
  double? markerKnownSize,
  MarkerMatchStatus markerMatchStatus = MarkerMatchStatus.notMarker,
  SizeStatus sizeStatus = SizeStatus.notCalculable,
  QuantStatus quantStatus = QuantStatus.valid,
}) => Band(
  laneIndex: laneIndex,
  bandId: bandId,
  yTop: yTop,
  yBottom: yBottom,
  yCenter: yCenter,
  rf: rf,
  rfStatus: rfStatus,
  areaAu: 10,
  peakHeight: 10,
  sizeValue: null,
  unit: 'bp',
  sizeStatus: sizeStatus,
  quantStatus: quantStatus,
  relativePercent: null,
  statusReasons: statusReasons,
  markerKnownSize: markerKnownSize,
  markerMatchStatus: markerMatchStatus,
);

void main() {
  test('P5-3a 无起点/无前沿/零跨度/前沿早于起点原因码', () {
    final noOrigin = projectBandArc(
      _band(),
      _lane(topRefY: null, dyeFrontY: 100, frontSource: FrontSource.auto),
    );
    expect(noOrigin.rf, isNull);
    expect(noOrigin.rfStatus, RfStatus.notCalculable);
    expect(noOrigin.statusReasons, contains(kRfOriginNotFound));
    expect(_lane(topRefY: null).rfStatus, RfStatus.notCalculable);

    for (final lane in <Lane>[
      _lane(dyeFrontY: null, frontSource: FrontSource.provisionalBottom),
      _lane(dyeFrontY: 100, frontSource: FrontSource.none),
    ]) {
      final band = projectBandArc(_band(), lane);
      expect(band.rf, isNull);
      expect(band.rfStatus, RfStatus.notCalculable);
      expect(band.statusReasons, contains(kRfProvisionalFrontUnavailable));
    }

    final zeroSpan = projectBandArc(
      _band(),
      _lane(dyeFrontY: 0, frontSource: FrontSource.auto),
    );
    expect(zeroSpan.rf, isNull);
    expect(zeroSpan.rfStatus, RfStatus.notCalculable);
    expect(zeroSpan.statusReasons, contains(kRfZeroMigrationSpan));

    final earlierFront = projectBandArc(
      _band(),
      _lane(topRefY: 60, dyeFrontY: 20, frontSource: FrontSource.auto),
    );
    expect(earlierFront.rf, isNull);
    expect(earlierFront.rfStatus, RfStatus.notCalculable);
    expect(earlierFront.statusReasons, contains(kRfFrontNotAfterOrigin));
  });

  test('P5-3a 正常 provisional 路径仍为 provisional，不出现新增错误码', () {
    final lane = _lane(frontSource: FrontSource.provisionalBottom);
    final band = projectBandArc(_band(), lane);
    expect(band.rf, closeTo(0.5, 1e-12));
    expect(band.rfStatus, RfStatus.provisional);
    expect(lane.rfStatus, RfStatus.provisional);
    expect(
      band.statusReasons.where(kInvalidRfDiagnosticCodes.contains),
      isEmpty,
    );
  });

  test('P5-3a 新原因不覆盖已有 MERGED_PEAK/fit/quant 原因', () {
    final projected = projectBandArc(
      _band(statusReasons: <String>[
        'MERGED_PEAK',
        'fit_status_invalid',
        'below_loq',
      ]),
      _lane(topRefY: null, frontSource: FrontSource.auto),
    );
    expect(projected.statusReasons, containsAll(<String>[
      'MERGED_PEAK',
      'fit_status_invalid',
      'below_loq',
      kRfOriginNotFound,
    ]));
  });

  test('P5-3a lane 聚合原因与 warnings 传播、同 lane 同 code 去重', () {
    final lane = _lane(topRefY: null, frontSource: FrontSource.auto);
    final band1 = projectBandArc(_band(), lane);
    final band2 = projectBandArc(_band(yCenter: 60), lane);
    expect(
      SizeStatusResolver.laneReasons(lane, <Band>[band1, band2]),
      contains(kRfOriginNotFound),
    );
    final warnings =
        rfDiagnosticWarnings(<Lane>[lane], <Band>[band1, band2]).toList();
    expect(warnings, hasLength(1));
    expect(warnings.single['code'], kRfOriginNotFound);
    expect(warnings.single['module'], 'rf');
    expect(warnings.single['severity'], 'error');
    expect(warnings.single['lane_id'], lane.laneId);
    expect(warnings.single['band_id'], isNull);
    expect(warnings.single['message'], isA<String>());
    expect((warnings.single['message'] as String).length, lessThanOrEqualTo(500));
  });

  test('P5-3a 不可计算 band 不进入 Rf 聚合、标定锚点或有效 size', () {
    final invalidLane = _lane(topRefY: null, frontSource: FrontSource.auto);
    final invalidBand = projectBandArc(_band(), invalidLane);
    final aggregate = LaneAggregates.of(<Band>[invalidBand]);
    expect(aggregate.rfStart, isNull);
    expect(aggregate.rfEnd, isNull);
    expect(aggregate.areaAu, 10);

    final sizeDecision = SizeStatusResolver.resolveSizeStatusDetailed(
      isMarker: false,
      rf: invalidBand.rf,
      sizeValue: null,
      curve: null,
      frontSource: invalidLane.frontSource,
      rfBasisProvisional: false,
      r2Threshold: 0.95,
      extrapolationMarginRf: 0.05,
    );
    expect(sizeDecision.status, SizeStatus.notCalculable);

    final markerLane = _lane(
      role: LaneRole.marker,
      topRefY: 0,
      dyeFrontY: 100,
      frontSource: FrontSource.auto,
    );
    final valid1 = projectBandArc(
      _band(
        bandId: 'L01_B01',
        markerKnownSize: 100,
        markerMatchStatus: MarkerMatchStatus.matched,
        yCenter: 20,
      ),
      markerLane,
    );
    final valid2 = projectBandArc(
      _band(
        bandId: 'L01_B02',
        markerKnownSize: 50,
        markerMatchStatus: MarkerMatchStatus.matched,
        yCenter: 60,
      ),
      markerLane,
    );
    final invalidMarker = _band(
      bandId: 'L01_B03',
      markerKnownSize: 25,
      markerMatchStatus: MarkerMatchStatus.matched,
      rfStatus: RfStatus.notCalculable,
      statusReasons: <String>[kRfOriginNotFound],
    );
    const ladder = LadderDefinition(
      id: 'test_ladder',
      name: 'Test ladder',
      unit: 'bp',
      bandsTopToBottom: <double>[100, 50],
      minAnchors: 2,
    );
    final result = buildSingleLadderCalibration(
      lanes: <Lane>[markerLane],
      bands: <Band>[valid1, valid2, invalidMarker],
      ladderByMarkerLane: <int, LadderDefinition>{1: ladder},
      unit: 'bp',
      r2Threshold: 0.95,
      extrapolationMarginRf: 0.05,
    );
    expect(result.curve, isNotNull);
    expect(result.curve!.nAnchors, 2);
    expect(
      result.curve!.anchors.any((anchor) => anchor.bandId == invalidMarker.bandId),
      isFalse,
    );
  });
}
