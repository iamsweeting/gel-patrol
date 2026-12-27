@Timeout(Duration(minutes: 3))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/models/band.dart';
import 'package:gel_patrol/domain/quant.dart' as quant;
import 'package:gel_patrol/processor/bands.dart';
import 'package:gel_patrol/processor/lanes.dart';

import 'p1_helpers.dart';

void main() {
  final params = fixtureParams();
  late Map<String, P2Stage> stages;

  setUpAll(() async {
    stages = <String, P2Stage>{
      l01: await runP2(l01, params: params),
      l02: await runP2(l02, params: params),
      l03: await runP2(l03, params: params),
    };
  });

  test('L03 marker 道（lane1）检出 ≥8 带（实测 10 带，含 25/37/50 kDa 所在带）', () {
    final stage = stages[l03]!;
    final lane = stage.detection.bounds.first;
    final bands = detectBands(stage.normalized, lane, params);
    expect(bands.length, greaterThanOrEqualTo(8));
    expect(bands, hasLength(10));
    expect(bands.every((band) => band.laneIndex == 1), isTrue);
    final centers = bands.map((band) => band.yCenter).toList();
    expect(centers, orderedEquals(<double>[...centers]..sort()));
    // Anchor bands visually aligned with the 50/37/25 printed labels.
    expect(centers.any((y) => (y - 549).abs() <= 2 || (y - 567).abs() <= 2), isTrue);
    expect(centers.any((y) => (y - 721).abs() <= 2), isTrue);
    expect(centers.any((y) => (y - 1013).abs() <= 2), isTrue);
  });

  test('L02 lane1 marker 道 ≥6 带（实测 6 带：416/495/524/559/616/658 附近）', () {
    final stage = stages[l02]!;
    final lane = stage.detection.bounds.first;
    final bands = detectBands(stage.normalized, lane, params);
    expect(bands.length, greaterThanOrEqualTo(6));
    expect(bands, hasLength(6));
    expect(
      bands.map((band) => band.yCenter.round()).toList(),
      containsAll(<int>[416, 495, 524, 559, 616, 658]),
    );
    // Every band has a numeric area from the single quant.areaAu integrator.
    for (final band in bands) {
      expect(band.areaAu, isNotNull);
      expect(band.areaAu, greaterThanOrEqualTo(0));
      expect(band.peakHeight, greaterThan(0));
    }
  });

  test('LOQ：SNR < band.loq_snr 判 below_loq，保留数值面积并计入相对百分比分母', () {
    final stage = stages[l02]!;
    final lane = stage.detection.bounds.first;
    final normal = detectBands(stage.normalized, lane, params);
    expect(normal.every((band) => band.areaAu != null), isTrue);
    final strict = paramsWithReplacement(
      'band.loq_snr:\n    value: 10.0',
      'band.loq_snr:\n    value: 1000000.0',
    );
    final low = detectBands(stage.normalized, lane, strict);
    expect(low, isNotEmpty);
    for (final band in low) {
      expect(band.quantStatus, QuantStatus.belowLoq);
      expect(band.areaAu, isNotNull);
      expect(band.areaAu, greaterThanOrEqualTo(0));
    }
    // below_loq still enters the lane total / relative percentage denominator.
    final total = low.fold<double>(0, (sum, band) => sum + (band.areaAu ?? 0));
    expect(total, greaterThan(0));
  });

  test('饱和：峰顶 ≥ band.saturation_gray8 判 saturated，阈值来自 yaml', () {
    final stage = stages[l02]!;
    final lane = stage.detection.bounds.first;
    final normal = detectBands(stage.normalized, lane, params);
    expect(normal.any((band) => band.quantStatus == QuantStatus.saturated), isTrue);
    final relaxed = paramsWithReplacement(
      'band.saturation_gray8:\n    value: 250',
      'band.saturation_gray8:\n    value: 256',
    );
    final notSaturated = detectBands(stage.normalized, lane, relaxed);
    expect(notSaturated.any((band) => band.quantStatus == QuantStatus.saturated), isFalse);
    expect(notSaturated.any((band) => band.quantStatus == QuantStatus.valid), isTrue);
    // Saturation is a quant_status only; band-level marker size status is
    // marker_assigned (lane/manifest projections remain not_applicable).
    expect(normal.every((band) => band.sizeStatus == SizeStatus.markerAssigned), isTrue);
  });

  test('合并峰：band.merge_gap_px 调到 20 后 L03 marker 的 549/567 邻峰合并并记 MERGED_PEAK', () {
    final stage = stages[l03]!;
    final lane = stage.detection.bounds.first;
    final normal = detectBands(stage.normalized, lane, params);
    expect(normal.any((band) => band.statusReasons.contains('MERGED_PEAK')), isFalse);
    final mergedParams = paramsWithReplacement(
      'band.merge_gap_px:\n    value: 2',
      'band.merge_gap_px:\n    value: 20',
    );
    final merged = detectBands(stage.normalized, lane, mergedParams);
    final flagged = merged.where((band) => band.statusReasons.contains('MERGED_PEAK')).toList();
    expect(flagged, isNotEmpty);
    expect(merged.length, lessThan(normal.length));
    // The merged peak sits between the original 549 and 567 centres.
    expect(flagged.first.yCenter, greaterThan(548));
    expect(flagged.first.yCenter, lessThan(568));
    // Area still comes from quant.areaAu over the merged integration window.
    final cols = laneColumnsFor(lane, stage.normalized.width);
    final recomputed = quant.areaAu(
      image: stage.normalized.gray8,
      laneLeft: cols.left,
      laneRight: cols.right,
      bandTop: flagged.first.yTop.round(),
      bandBottom: flagged.first.yBottom.round(),
      backgroundWindowPx: params.backgroundWindowPx,
    );
    expect(flagged.first.areaAu, closeTo(recomputed, 1e-6));
  });
}
