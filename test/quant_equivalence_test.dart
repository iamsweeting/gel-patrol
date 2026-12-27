@Timeout(Duration(minutes: 3))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/models/band.dart';
import 'package:gel_patrol/domain/models/lane.dart';
import 'package:gel_patrol/domain/quant.dart';
import 'package:gel_patrol/processor/bands.dart';
import 'package:gel_patrol/processor/lanes.dart';

import 'p1_helpers.dart';

void main() {
  final params = fixtureParams();
  late Map<String, P2Stage> stages;

  setUpAll(() async {
    stages = <String, P2Stage>{
      for (final name in allFixtureRawNames) name: await runP2(name, params: params),
    };
  });

  for (final name in allFixtureRawNames) {
    test('$name：逐带 area_au 与 quant.areaAu 完全一致（1e-6），sample 相对百分比合计 100', () {
      final stage = stages[name]!;
      final normalized = stage.normalized;
      final detection = stage.detection;
      final lanes = <Lane>[];
      final laneBandsByIndex = <int, List<Band>>{};
      for (var i = 0; i < detection.bounds.length; i++) {
        final lane = detection.bounds[i];
        final role = stage.roles.roles[i];
        final cols = laneColumnsFor(lane, normalized.width);
        final bands = detectBands(normalized, lane, params);
        for (final band in bands) {
          final top = band.yTop.round();
          final bottom = band.yBottom.round();
          expect(bottom, greaterThan(top));
          final recomputed = areaAu(
            image: normalized.gray8,
            laneLeft: cols.left,
            laneRight: cols.right,
            bandTop: top,
            bandBottom: bottom,
            backgroundWindowPx: params.backgroundWindowPx,
          );
          expect(band.areaAu, isNotNull, reason: '$name lane ${lane.index} y=${band.yCenter}');
          expect(band.areaAu!, closeTo(recomputed, 1e-6), reason: '$name lane ${lane.index} y=${band.yCenter}');
          // No second area implementation: gross/background overall subtraction
          // gives a single clamp at zero, so recomputation is exact here.
          expect(recomputed, greaterThanOrEqualTo(0));
        }
        lanes.add(
          Lane(
            index: lane.index,
            xLeft: lane.xLeft,
            xRight: lane.xRight,
            xCenter: lane.xCenter,
            role: role,
            sampleId: role == LaneRole.sample ? 'S${lane.index.toString().padLeft(2, '0')}' : null,
            bandCount: bands.length,
            frontSource: FrontSource.provisionalBottom,
            centerlinePx: <List<double>>[
              <double>[lane.xCenter, 0],
              <double>[lane.xCenter, (normalized.height - 1).toDouble()],
            ],
          ),
        );
        laneBandsByIndex[lane.index] = bands;
      }
      final allBands = <Band>[
        for (final lane in lanes) ...laneBandsByIndex[lane.index]!,
      ];
      final assigned = assignRelativePercentages(lanes: lanes, bands: allBands);
      for (final lane in lanes) {
        final laneBands = assigned.where((band) => band.laneIndex == lane.index).toList();
        if (lane.role == LaneRole.marker) {
          expect(laneBands.every((band) => band.relativePercent == null), isTrue);
          continue;
        }
        final total = laneBands.fold<double>(0, (sum, band) => sum + (band.areaAu ?? 0));
        if (laneBands.isEmpty || total <= 0) {
          expect(laneBands.every((band) => band.relativePercent == null), isTrue);
          continue;
        }
        final sum = laneBands.fold<double>(0, (s, band) => s + (band.relativePercent ?? 0));
        expect(sum, closeTo(100, 1e-9), reason: '$name lane ${lane.index}');
        for (final band in laneBands) {
          if (band.areaAu == null) {
            expect(band.relativePercent, isNull);
          } else {
            expect(band.relativePercent, isNotNull);
            expect(band.relativePercent, inInclusiveRange(0, 100));
          }
        }
      }
    });
  }

  test('L02：marker 道面积可诊断但不进入任何 sample 分母', () {
    final stage = stages[l02]!;
    final normalized = stage.normalized;
    final detection = stage.detection;
    final markerLane = detection.bounds.first;
    final markerBands = detectBands(normalized, markerLane, params);
    expect(markerBands, isNotEmpty);
    expect(markerBands.every((band) => band.areaAu != null), isTrue);
    // Marker bands are excluded by assignRelativePercentages: only sample
    // lanes' own bands are in the denominators.
    final lanes = <Lane>[
      Lane(
        index: 1,
        xLeft: markerLane.xLeft,
        xRight: markerLane.xRight,
        xCenter: markerLane.xCenter,
        role: LaneRole.marker,
        sampleId: null,
        bandCount: markerBands.length,
        frontSource: FrontSource.provisionalBottom,
        centerlinePx: <List<double>>[
          <double>[markerLane.xCenter, 0],
          <double>[markerLane.xCenter, (normalized.height - 1).toDouble()],
        ],
      ),
    ];
    final assigned = assignRelativePercentages(lanes: lanes, bands: markerBands);
    expect(assigned.every((band) => band.relativePercent == null), isTrue);
    expect(markerBands.every((band) => band.quantStatus != QuantStatus.invalid), isTrue);
  });
}
