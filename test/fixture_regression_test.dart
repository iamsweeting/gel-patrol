@Timeout(Duration(minutes: 4))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/models/analysis_run.dart';
import 'package:gel_patrol/domain/models/band.dart';
import 'package:gel_patrol/domain/models/calibration.dart';
import 'package:gel_patrol/domain/models/lane.dart';
import 'package:gel_patrol/domain/params.dart';
import 'package:path/path.dart' as p;

import 'p1_helpers.dart';
import 'p3_helpers.dart';
import 'test_helpers.dart';

void main() {
  final params = fixtureParams();
  late Map<String, AnalysisRun> runs;
  late Map<String, Directory> homes;

  setUpAll(() async {
    runs = <String, AnalysisRun>{};
    homes = <String, Directory>{};
    for (final name in allFixtureRawNames) {
      final home = await tempAppHome();
      homes[name] = home;
      runs[name] = await analyzeRealFixture(
        name,
        home,
        params: params,
        clock: realClock,
      );
    }
  });

  test('L02：8 道；lane1 锚点≥5、lane7 锚点≥6；合并 R²≥0.98；两 curve 的 a/b 相对差≤15%', () {
    final run = runs[l02]!;
    expect(run.laneCount, 8);
    expect(
      run.lanes.where((lane) => lane.role == LaneRole.marker).map((lane) => lane.index).toList(),
      <int>[1, 7],
    );
    int anchorsFor(int laneIndex) => run
        .bandsForLane(laneIndex)
        .where((band) => band.markerKnownSize != null)
        .length;
    expect(anchorsFor(1), greaterThanOrEqualTo(5));
    expect(anchorsFor(7), greaterThanOrEqualTo(6));
    final combined = run.calibration!;
    expect(combined.fitStatus, FitStatus.valid);
    expect(combined.r2, greaterThanOrEqualTo(0.98));
    expect(combined.nPoints, anchorsFor(1) + anchorsFor(7));
    expect(run.unit, 'bp');
    expect(run.assayType, 'nucleic_acid_agarose');

    CalibrationCurve laneCurve(int laneIndex) {
      final points = <CalibrationPoint>[
        for (final band in run.bandsForLane(laneIndex))
          if (band.markerKnownSize != null && band.markerKnownSize! > 0)
            CalibrationPoint(
              rf: band.rf,
              sizeValue: band.markerKnownSize!,
              laneIndex: laneIndex,
            ),
      ];
      final curve = CalibrationCurve.fit(points, unit: run.unit);
      expect(curve, isNotNull);
      return curve!;
    }

    final left = laneCurve(1);
    final right = laneCurve(7);
    expect(left.r2, greaterThanOrEqualTo(0.98));
    expect(right.r2, greaterThanOrEqualTo(0.98));
    double relativeDifference(double x, double y) =>
        (x - y).abs() / math.max(x.abs(), y.abs());
    // Same gel / same concentration: intercept a and slope b must agree.
    expect(relativeDifference(left.a, right.a), lessThanOrEqualTo(0.15));
    expect(relativeDifference(left.b, right.b), lessThanOrEqualTo(0.15));
  });

  test('L01：7 道；锚点≥6；检出条带总数≥7', () {
    final run = runs[l01]!;
    expect(run.laneCount, 7);
    final anchorCount = run.bands
        .where((band) => band.markerKnownSize != null)
        .length;
    expect(anchorCount, greaterThanOrEqualTo(6));
    expect(run.calibration, isNotNull);
    expect(run.calibration!.nPoints, anchorCount);
    expect(run.calibration!.fitStatus, FitStatus.valid);
    expect(run.bandCount, greaterThanOrEqualTo(7));
    expect(run.lanes.where((lane) => lane.role == LaneRole.marker).map((lane) => lane.index), <int>[1]);
    expect(run.unit, 'bp');
  });

  test('L03：marker 道≥8 带；25/37/50 kDa 至少 2 个匹配；Lane 3 纯带测得大小 ∈[37,50] kDa', () {
    final run = runs[l03]!;
    expect(run.lanes.where((lane) => lane.role == LaneRole.marker).map((lane) => lane.index), <int>[1]);
    final markerBands = run.bandsForLane(1);
    expect(markerBands.length, greaterThanOrEqualTo(8));
    final matchedKnown = <double>{
      for (final band in markerBands)
        if (band.markerKnownSize != null) band.markerKnownSize!,
    };
    final matchedTargets = matchedKnown.where((size) => <double>[25, 37, 50].contains(size)).toList();
    expect(matchedTargets.length, greaterThanOrEqualTo(2));
    expect(matchedKnown, containsAll(<double>[25, 37, 50]));
    expect(run.unit, 'kDa');
    expect(run.assayType, 'protein_sds_page');
    expect(run.calibration!.fitStatus, FitStatus.valid);
    expect(run.calibration!.r2, greaterThanOrEqualTo(params.r2Threshold));

    // The image prints lane labels M/1/2/3; the pure-band lane labelled "3"
    // is lane_index 4 because lane_index counts the marker lane too.
    final mainIndex = run.mainBandIndexByLane[4];
    expect(mainIndex, isNotNull);
    final mainBand = run.bandsForLane(4)[mainIndex!];
    expect(mainBand.sizeValue, isNotNull);
    expect(mainBand.sizeValue!, inInclusiveRange(37.0, 50.0));
    expect(mainBand.sizeStatus, SizeStatus.provisional);
    expect(mainBand.quantStatus, QuantStatus.valid);
    expect(mainBand.unit, 'kDa');
  });

  test('L05：3 道；marker 锚点≥7（实测 8）', () {
    final run = runs[l05]!;
    expect(run.laneCount, 3);
    final anchorCount = run.bands
        .where((band) => band.markerKnownSize != null)
        .length;
    expect(anchorCount, greaterThanOrEqualTo(7));
    expect(run.calibration!.nPoints, anchorCount);
    expect(run.calibration!.fitStatus, FitStatus.valid);
    expect(run.unit, 'kDa');
    expect(run.assayType, 'protein_sds_page');
    expect(run.lanes.first.role, LaneRole.marker);
  });

  test('L04：gate_status != pass 或 score<0.55；检出泳道数≤3', () {
    final run = runs[l04]!;
    final gate = run.quality!.gateStatus;
    final score = run.quality!.score!;
    expect(gate != 'pass' || score < 0.55, isTrue);
    expect(gate, 'reject');
    expect(score, lessThan(0.55));
    expect(run.laneCount, lessThanOrEqualTo(3));
    expect(run.laneCount, 2);
    expect(run.lanes.where((lane) => lane.role == LaneRole.marker), isEmpty);
    expect(run.overallStatus, LaneStatus.provisional);
  });

  test('五张图全部 provisional（front_source=provisional_bottom），质量报告保留两个 mass', () {
    for (final name in allFixtureRawNames) {
      final run = runs[name]!;
      expect(run.overallStatus, LaneStatus.provisional, reason: name);
      expect(
        run.lanes.every((lane) => lane.frontSource == FrontSource.provisionalBottom),
        isTrue,
        reason: name,
      );
      expect(run.bands, isNotEmpty, reason: name);
      expect(
        run.bands.where((band) => band.laneIndex <= (run.lanes.length)).length,
        run.bandCount,
      );
      final quality = run.quality!;
      expect(quality.metrics['bright_mass'], isA<double>(), reason: name);
      expect(quality.metrics['dark_mass'], isA<double>(), reason: name);
      expect(quality.metrics['polarity_reason'], isA<String>(), reason: name);
      expect(quality.gateStatus, isNotNull, reason: name);
      // Params are still uncalibrated; that fact must not suppress numbers.
      expect(run.paramsCalibrationStatus.wireName, 'uncalibrated', reason: name);
      if (name == l01 || name == l03 || name == l05) {
        expect(
          run.bands.any((band) => band.sizeStatus == SizeStatus.provisional),
          isTrue,
          reason: name,
        );
      }
      if (name == l02) {
        // The visible sample bands migrate above the largest ladder anchor,
        // so they are correctly out_of_range rather than provisional sizes;
        // the run stays provisional because the front basis is provisional.
        expect(
          run.bands.any(
            (band) =>
                band.sizeStatus == SizeStatus.outOfRange ||
                band.sizeStatus == SizeStatus.provisional,
          ),
          isTrue,
        );
      }
    }
  });

  test('五张图均通过真实 ResultWriter 落盘：ANNOT/DATA JSON/DATA CSV/manifest 齐全', () async {
    for (final name in allFixtureRawNames) {
      final run = runs[name]!;
      final home = homes[name]!;
      final json = File(dataJsonPath(home, run));
      expect(await json.exists(), isTrue, reason: name);
      final batchDir = p.join(home.path, run.project, run.batch);
      for (final relative in <String>[
        'annot/ANNOT_${run.baseName}_v0.1_r0001.png',
        'data/DATA_${run.baseName}_v0.1_r0001.json',
        'data/DATA_${run.baseName}_v0.1_r0001.csv',
        'manifest.csv',
      ]) {
        expect(await File(p.join(batchDir, relative)).exists(), isTrue, reason: '$name $relative');
      }
      final manifest = await File(p.join(batchDir, 'manifest.csv')).readAsString();
      final lines = manifest.split('\n').where((line) => line.isNotEmpty).toList();
      expect(lines.length, 1 + 1 + run.laneCount, reason: name);
      final decoded = jsonDecode(await json.readAsString()) as Map<String, Object?>;
      // v0.4 traceability objects emitted by DartGelProcessor.
      expect(decoded, containsPair('geometry', isA<Map<String, Object?>>()), reason: name);
      expect(decoded, containsPair('raw_image', isA<Map<String, Object?>>()), reason: name);
      expect(decoded, containsPair('parameters_snapshot', isA<Map<String, Object?>>()), reason: name);
      expect(decoded, containsPair('quantification', isA<Map<String, Object?>>()), reason: name);
      expect(decoded['corrections'], isEmpty, reason: name);
      final quantification = decoded['quantification'] as Map<String, Object?>;
      expect(quantification['area_unit'], 'gray8_px');
      expect(quantification['percent_basis'], 'within_lane_all_sample_bands');
      final snapshot = decoded['parameters_snapshot'] as Map<String, Object?>;
      final snapshotParams = snapshot['parameters'] as Map<String, Object?>;
      expect(snapshotParams.keys.length, params.params.length);
      for (final element in snapshotParams.values) {
        final entry = element as Map<String, Object?>;
        expect(entry['status'], 'uncalibrated');
        expect(entry['calibration_gel_ids'], isEmpty);
      }
    }
  });
}
