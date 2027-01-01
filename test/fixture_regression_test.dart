@Timeout(Duration(minutes: 4))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/ladders.dart';
import 'package:gel_patrol/domain/manifest.dart';
import 'package:gel_patrol/domain/models/analysis_run.dart';
import 'package:gel_patrol/domain/models/band.dart';
import 'package:gel_patrol/domain/models/calibration.dart';
import 'package:gel_patrol/domain/models/lane.dart';
import 'package:gel_patrol/domain/naming.dart';
import 'package:gel_patrol/domain/params.dart';
import 'package:gel_patrol/processor/result_writer.dart';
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

  test('L02：8 道；lane1 锚点≥5、lane7 锚点≥6；单 ladder 选 7 锚点 lane7（ladder_1kb），a=截距>0、b=负斜率', () {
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
    expect(combined.a, greaterThan(0));
    expect(combined.b, lessThan(0));
    expect(combined.r2, greaterThanOrEqualTo(0.98));
    // Single-ladder arbitration: lane7 has 7 anchors vs lane1's 5.
    expect(combined.ladderId, 'ladder_1kb');
    expect(combined.nAnchors, 7);
    expect(combined.nPoints, anchorsFor(7));
    expect(combined.markerLaneIds, <String>['L01', 'L07']);
    expect(
      combined.anchors.every((anchor) => anchor.laneId == 'L07'),
      isTrue,
    );
    expect(run.unit, 'bp');
    expect(run.assayType, 'nucleic_acid_agarose');

    CalibrationCurve laneCurve(int laneIndex) {
      final points = <CalibrationPoint>[
        for (final band in run.bandsForLane(laneIndex))
          if (band.markerKnownSize != null &&
              band.markerKnownSize! > 0 &&
              band.rf != null)
            CalibrationPoint(
              rf: band.rf!,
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
    expect(left.a, greaterThan(0));
    expect(right.a, greaterThan(0));
    expect(left.b, lessThan(0));
    expect(right.b, lessThan(0));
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
    expect(run.unit, 'kda');
    expect(run.assayType, 'protein_sds_page');
    expect(run.calibration!.fitStatus, FitStatus.valid);
    expect(run.calibration!.r2, greaterThanOrEqualTo(params.r2Threshold));

    // The image prints lane labels M/1/2/3; the pure-band lane labelled "3"
    // is lane_index 4 because lane_index counts the marker lane too.
    final lane4 = run.lanes.firstWhere((lane) => lane.index == 4);
    expect(lane4.mainBandId, isNotNull);
    final mainBand = run
        .bandsForLane(4)
        .firstWhere((band) => band.bandId == lane4.mainBandId);
    expect(mainBand.sizeKda, isNotNull);
    expect(mainBand.sizeBp, isNull);
    expect(mainBand.sizeKda!, inInclusiveRange(37.0, 50.0));
    expect(mainBand.sizeStatus, SizeStatus.provisional);
    expect(mainBand.quantStatus, QuantStatus.valid);
    expect(mainBand.unit, 'kda');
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
    expect(run.unit, 'kda');
    expect(run.assayType, 'protein_sds_page');
    expect(run.lanes.first.role, LaneRole.marker);
  });

  test('L04：gate_status != pass 或 score<0.55；检出泳道数≤3', () {
    final run = runs[l04]!;
    final gate = run.quality!.gateStatus;
    final score = run.quality!.score;
    expect(gate != 'pass' || score < 55, isTrue);
    expect(gate, 'reject');
    expect(score, lessThan(55));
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
      expect(quality.diagnostics['bright_mass'], isA<double>(), reason: name);
      expect(quality.diagnostics['dark_mass'], isA<double>(), reason: name);
      expect(quality.diagnostics['polarity_reason'], isA<String>(), reason: name);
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

  test('P5-2a 五图：manifest 第11/12列投影 a=截距、b=负斜率（无标曲两列为空）', () {
    for (final name in allFixtureRawNames) {
      final run = runs[name]!;
      final row = ManifestProjector.runRow(run);
      expect(row, hasLength(25), reason: name);
      final curve = run.calibration;
      if (curve == null) {
        expect(row[10], '', reason: '$name 第11列');
        expect(row[11], '', reason: '$name 第12列');
        continue;
      }
      expect(curve.fitStatus, FitStatus.valid, reason: name);
      expect(curve.a, greaterThan(0), reason: '$name a 应为正截距');
      expect(curve.b, lessThan(0), reason: '$name b 应为负斜率');
      expect(curve.a, greaterThan(curve.b), reason: name);
      expect(row[10], curve.a.toString(), reason: '$name 第11列 curve_a');
      expect(row[11], curve.b.toString(), reason: '$name 第12列 curve_b');
      expect(double.parse(row[10]), curve.a);
      expect(double.parse(row[11]), curve.b);
    }
  });

  test('P5-2a L02/L03/L05：marker 带 marker_assigned，marker_value_* 分列且 size_bp/size_kda 为 null', () {
    for (final name in <String>[l02, l03, l05]) {
      final run = runs[name]!;
      final markerBands = <Band>[
        for (final lane in run.lanes)
          if (lane.role == LaneRole.marker) ...run.bandsForLane(lane.index),
      ];
      expect(markerBands, isNotEmpty, reason: name);
      for (final band in markerBands) {
        expect(band.sizeStatus, SizeStatus.markerAssigned, reason: name);
        expect(band.quantStatus, QuantStatus.notApplicable, reason: name);
        final json = band.toJson();
        expect(json['size_status'], 'marker_assigned', reason: name);
        expect(json['size_bp'], isNull, reason: name);
        expect(json['size_kda'], isNull, reason: name);
        expect(json.containsKey('marker_value_bp'), isTrue, reason: name);
        expect(json.containsKey('marker_value_kda'), isTrue, reason: name);
      }
      final jsonBands = (run.toJson()['bands'] as List<Object?>)
          .cast<Map<String, Object?>>();
      if (name == l02) {
        final lane1 = jsonBands
            .where((b) => b['lane_id'] == FileNaming.laneId(1))
            .toList();
        expect(
          lane1.where((b) => b['marker_value_bp'] != null),
          isNotEmpty,
        );
        expect(lane1.every((b) => b['marker_value_kda'] == null), isTrue);
      } else {
        final markers = <Map<String, Object?>>[
          for (final lane in run.lanes)
            if (lane.role == LaneRole.marker)
              ...jsonBands.where(
                (b) => b['lane_id'] == FileNaming.laneId(lane.index),
              ),
        ];
        expect(
          markers.where((b) => b['marker_value_kda'] != null),
          isNotEmpty,
          reason: name,
        );
        expect(
          markers.every(
            (b) => b['marker_value_bp'] == null && b['size_bp'] == null && b['size_kda'] == null,
          ),
          isTrue,
          reason: name,
        );
      }
      final rows = ManifestProjector.rowsFor(run);
      final markerRows = rows.where(
        (row) => row[2] == 'lane' && row[16] == 'marker',
      );
      expect(markerRows, isNotEmpty, reason: name);
      for (final row in markerRows) {
        // Lane/manifest level is deliberately different from band level.
        expect(row[23], 'not_applicable', reason: '$name manifest size_status');
        expect(row[20], '', reason: '$name marker main_band_size_unit');
      }
      final sampleRows = rows.where(
        (row) => row[2] == 'lane' && row[16] == 'sample',
      );
      expect(
        sampleRows.every((row) => row[23] != 'marker_assigned'),
        isTrue,
        reason: name,
      );
    }
  });

  test('P5-2a 五图：analysis_id 冒号格式、产物文件名保持旧格式、L04 geometry 回退写 auto/0/GEOMETRY_FALLBACK', () async {
    for (final name in allFixtureRawNames) {
      final run = runs[name]!;
      final expectedId = 'RAW_${run.baseName}:0.1:r0001';
      expect(run.analysisId, expectedId, reason: name);
      expect(run.analysisId, startsWith('RAW_'));
      final home = homes[name]!;
      final json = jsonDecode(
        await File(dataJsonPath(home, run)).readAsString(),
      ) as Map<String, Object?>;
      expect(json['analysis_id'], expectedId, reason: name);
      final batchDir = p.join(home.path, run.project, run.batch);
      // Artifact file names deliberately stay in the legacy spelling.
      expect(
        await File(
          p.join(batchDir, 'data', 'DATA_${run.baseName}_v0.1_r0001.json'),
        ).exists(),
        isTrue,
        reason: name,
      );
      expect(
        await File(
          p.join(batchDir, 'annot', 'ANNOT_${run.baseName}_v0.1_r0001.png'),
        ).exists(),
        isTrue,
        reason: name,
      );
      final manifestLines = (await File(
        p.join(batchDir, 'manifest.csv'),
      ).readAsString()).split('\n').where((line) => line.isNotEmpty).toList();
      final runLine = manifestLines.firstWhere(
        (line) => line.split(',')[2] == 'run',
      );
      expect(runLine.split(',')[0], expectedId, reason: name);
      final csvRows = ResultWriter.encodeDataCsv(run)
          .split('\n')
          .where((line) => line.isNotEmpty)
          .map((line) => line.split(','))
          .toList();
      for (final row in csvRows.skip(1)) {
        expect(row[0], expectedId, reason: name);
      }
      final geometry = json['geometry'] as Map<String, Object?>;
      if (name == l04) {
        expect(geometry['method'], 'auto', reason: name);
        expect(geometry['confidence'], 0.0, reason: name);
        final warnings = (json['warnings'] as List<Object?>)
            .cast<Map<String, Object?>>();
        expect(
          warnings.any(
            (w) => w['code'] == 'GEOMETRY_FALLBACK' && w['module'] == 'geometry',
          ),
          isTrue,
          reason: name,
        );
        expect(jsonEncode(json), isNot(contains('fallback_full_frame')));
      } else {
        expect(geometry['method'], 'auto', reason: name);
        expect(geometry['confidence'], 1.0, reason: name);
      }
    }
  });

  test('P5-2a 单位线上值：蛋白图 bp/kda 小写且 DATA/CSV/manifest 无 kDa 驼峰；bands 不再写通用 size_value+unit', () {
    for (final name in allFixtureRawNames) {
      final run = runs[name]!;
      final expectedUnit = name == l04
          ? 'unknown'
          : ((name == l03 || name == l05) ? 'kda' : 'bp');
      expect(run.unit, expectedUnit, reason: name);
      expect(run.calibration?.unit ?? expectedUnit, expectedUnit, reason: name);
      final json = run.toJson();
      expect(json.containsKey('unit'), isFalse, reason: name);
      expect(json['size_unit'], expectedUnit, reason: name);
      expect(jsonEncode(json), isNot(contains('"kDa"')), reason: name);
      final bands = (json['bands'] as List<Object?>)
          .cast<Map<String, Object?>>();
      for (final band in bands) {
        expect(band.containsKey('size_value'), isFalse, reason: name);
        expect(band.containsKey('unit'), isFalse, reason: name);
        expect(band.containsKey('marker_known_size'), isFalse, reason: name);
        if (expectedUnit != 'kda') {
          expect(band['size_kda'], isNull, reason: name);
          expect(band['marker_value_kda'], isNull, reason: name);
        }
        if (expectedUnit != 'bp') {
          expect(band['size_bp'], isNull, reason: name);
          expect(band['marker_value_bp'], isNull, reason: name);
        }
      }
      final sampleBands = bands.where((band) {
        final laneIndex = FileNaming.laneIndexFromRef(
              band['lane_id'] as String?,
            ) ??
            FileNaming.laneIndexFromRef(band['band_id'] as String?);
        expect(
          laneIndex,
          isNotNull,
          reason: 'band must carry a parseable lane ref',
        );
        return run.lanes.any(
          (lane) => lane.index == laneIndex && lane.role == LaneRole.sample,
        );
      });
      for (final band in sampleBands) {
        expect(band['marker_value_bp'], isNull, reason: name);
        expect(band['marker_value_kda'], isNull, reason: name);
        if (band['size_bp'] != null) {
          expect(expectedUnit, 'bp', reason: name);
          expect(band['size_kda'], isNull, reason: name);
        }
        if (band['size_kda'] != null) {
          expect(expectedUnit, 'kda', reason: name);
          expect(band['size_bp'], isNull, reason: name);
        }
      }
      final rows = ManifestProjector.rowsFor(run);
      for (final row in rows.where((row) => row[2] == 'lane')) {
        if (row[20].isNotEmpty) {
          expect(row[20], expectedUnit, reason: '$name manifest 第21列');
        }
      }
      final csvHeader = ResultWriter.dataCsvHeader;
      final unitColumn = csvHeader.indexOf('size_unit');
      final mainSizeUnitColumn = csvHeader.indexOf('main_band_size_unit');
      expect(unitColumn, greaterThanOrEqualTo(0));
      expect(mainSizeUnitColumn, greaterThanOrEqualTo(0));
      final csvRows = ResultWriter.encodeDataCsv(run)
          .split('\n')
          .where((line) => line.isNotEmpty)
          .skip(1)
          .map((line) => line.split(','));
      for (final row in csvRows) {
        expect(row[unitColumn], expectedUnit, reason: '$name DATA CSV unit');
        if (row[mainSizeUnitColumn].isNotEmpty) {
          expect(row[mainSizeUnitColumn], expectedUnit, reason: name);
        }
      }
    }
  });

  test('P5-2b1 五图：弧长 s 字段、rf_status 全 provisional（无 valid）与 ID 外键链完整', () {
    const expectedArc = <String, double>{
      l01: 1342.0,
      l02: 710.0,
      l03: 1042.0,
      l04: 299.0,
      l05: 1409.0,
    };
    for (final name in allFixtureRawNames) {
      final run = runs[name]!;
      final json = run.toJson();
      final jsonLanes = (json['lanes'] as List<Object?>)
          .cast<Map<String, Object?>>();
      final jsonBands = (json['bands'] as List<Object?>)
          .cast<Map<String, Object?>>();
      final laneIds = <String>{};
      for (var i = 0; i < run.lanes.length; i++) {
        final lane = run.lanes[i];
        final laneJson = jsonLanes[i];
        expect(lane.laneId, FileNaming.laneId(lane.index), reason: name);
        expect(laneIds.add(lane.laneId), isTrue, reason: name);
        expect(laneJson['lane_id'], lane.laneId, reason: name);
        expect(laneJson['origin_s_px'], lane.originSPx, reason: name);
        expect(laneJson['front_s_px'], lane.frontSPx, reason: name);
        expect(laneJson['origin_source'], 'auto', reason: name);
        expect(laneJson['front_source'], 'provisional_bottom', reason: name);
        expect(laneJson['rf_status'], 'provisional', reason: name);
        expect(lane.originSPx, closeTo(0, 1e-12), reason: name);
        expect(
          lane.frontSPx,
          closeTo(expectedArc[name]!, 1e-12),
          reason: name,
        );
        expect(lane.totalArcLengthPx, closeTo(expectedArc[name]!, 1e-12));
        final centerline = lane.centerlinePx;
        expect(centerline.length, greaterThanOrEqualTo(2), reason: name);
        expect(laneJson['centerline_px'], centerline, reason: name);
        for (final point in centerline) {
          expect(point[0], inInclusiveRange(lane.xLeft, lane.xRight));
        }
        for (var k = 1; k < centerline.length; k++) {
          expect(
            centerline[k][1],
            greaterThanOrEqualTo(centerline[k - 1][1]),
            reason: name,
          );
        }
        final cumulative = cumulativeArcLengths(centerline);
        expect(lane.totalArcLengthPx, closeTo(cumulative.last, 1e-12));
        expect(
          lane.originSPx,
          closeTo(lane.arcLengthAtY(lane.topRefY!), 1e-12),
        );
        expect(
          lane.frontSPx,
          closeTo(lane.arcLengthAtY(lane.dyeFrontY!), 1e-12),
        );
        expect(lane.rfStatus, RfStatus.provisional, reason: name);
      }

      final bandIds = <String>{};
      for (var i = 0; i < run.bands.length; i++) {
        final band = run.bands[i];
        final bandJson = jsonBands[i];
        final lane = run.lanes.firstWhere(
          (candidate) => candidate.index == band.laneIndex,
        );
        expect(bandIds.add(band.bandId), isTrue, reason: name);
        expect(FileNaming.bandIdPattern.hasMatch(band.bandId), isTrue);
        expect(band.laneId, lane.laneId, reason: name);
        expect(band.bandId, startsWith('${lane.laneId}_B'), reason: name);
        expect(bandJson['band_id'], band.bandId, reason: name);
        expect(bandJson['lane_id'], lane.laneId, reason: name);
        expect(band.rfStatus, RfStatus.provisional, reason: name);
        expect(band.rf, isNotNull, reason: name);
        expect(
          band.centerSPx,
          closeTo(lane.arcLengthAtY(band.yCenter), 1e-12),
          reason: name,
        );
        expect(
          band.migrationDistancePx,
          closeTo(band.centerSPx - lane.originSPx!, 1e-12),
          reason: name,
        );
        expect(
          band.rf,
          closeTo(
            (band.centerSPx - lane.originSPx!) /
                (lane.frontSPx! - lane.originSPx!),
            1e-12,
          ),
          reason: name,
        );
        expect(band.integrationStartSPx, lessThan(band.integrationEndSPx));
        expect(
          band.integrationEndSPx,
          lessThanOrEqualTo(lane.totalArcLengthPx),
          reason: name,
        );
        expect(bandJson['center_s_px'], band.centerSPx, reason: name);
        expect(
          bandJson['migration_distance_px'],
          band.migrationDistancePx,
          reason: name,
        );
        expect(bandJson['rf_status'], 'provisional', reason: name);
        expect(
          bandJson['integration_start_s_px'],
          band.integrationStartSPx,
          reason: name,
        );
        expect(
          bandJson['integration_end_s_px'],
          band.integrationEndSPx,
          reason: name,
        );
      }

      for (final lane in run.lanes) {
        final laneBands = run.bandsForLane(lane.index);
        if (lane.role == LaneRole.sample) {
          expect(lane.mainBandId, isNotNull, reason: name);
          expect(
            laneBands.where((band) => band.bandId == lane.mainBandId),
            hasLength(1),
            reason: name,
          );
        } else {
          expect(lane.mainBandId, isNull, reason: name);
        }
      }

      final calibration = run.calibration;
      if (name == l04) {
        expect(calibration, isNull);
        expect(json['calibration'], isNull);
      } else {
        expect(calibration, isNotNull, reason: name);
        final markerLaneIds = <String>[
          for (final lane in run.lanes)
            if (lane.role == LaneRole.marker) lane.laneId,
        ];
        expect(calibration!.markerLaneIds, markerLaneIds, reason: name);
        expect(
          (json['calibration'] as Map<String, Object?>)['marker_lane_ids'],
          markerLaneIds,
          reason: name,
        );
        expect(calibration.fitStatus, FitStatus.valid, reason: name);
        expect(calibration.a, greaterThan(0), reason: name);
        expect(calibration.b, lessThan(0), reason: name);
      }
    }
  });

  test('P5-2b2 五图：起点未检测，lane 与根 warnings/status_reasons 记 ORIGIN_ASSUMED_TOP_EDGE', () {
    for (final name in allFixtureRawNames) {
      final run = runs[name]!;
      expect(
        run.lanes.every((lane) => lane.originSource == OriginSource.auto),
        isTrue,
        reason: name,
      );
      for (final lane in run.lanes) {
        expect(
          lane.statusReasons,
          contains(kOriginAssumedTopEdge),
          reason: '$name ${lane.laneId}',
        );
      }
      expect(run.statusReasons, contains(kOriginAssumedTopEdge), reason: name);
      final json = run.toJson();
      final lanesJson = (json['lanes'] as List<Object?>)
          .cast<Map<String, Object?>>();
      for (final laneJson in lanesJson) {
        expect(laneJson['origin_source'], 'auto', reason: name);
      }
      expect(
        json['status_reasons'] as List<Object?>,
        contains(kOriginAssumedTopEdge),
        reason: name,
      );
      final warnings = (json['warnings'] as List<Object?>)
          .cast<Map<String, Object?>>();
      final originWarnings = warnings
          .where((warning) => warning['code'] == kOriginAssumedTopEdge)
          .toList();
      expect(originWarnings.length, run.lanes.length, reason: name);
      expect(
        originWarnings.map((warning) => warning['lane_id']).toSet(),
        run.lanes.map((lane) => lane.laneId).toSet(),
        reason: name,
      );
      for (final warning in originWarnings) {
        expect(warning['module'], 'rf', reason: name);
        expect(warning['severity'], 'warning', reason: name);
        expect(warning['message'] as String, contains('top edge'));
      }
    }
  });

  test('P5-2b2 五图：完整 calibration、anchors 外键 matched、size 互斥，L02 单 ladder 选 ladder_1kb 且 13 条 sample 仍全 out_of_range', () {
    const expectedLadder = <String, String>{
      l01: 'generuler_50bp',
      l02: 'ladder_1kb',
      l03: 'labxchange_protein_partial',
      l05: 'prestained_protein_9',
    };
    for (final name in allFixtureRawNames) {
      final run = runs[name]!;
      final calibration = run.calibration;
      if (name == l04) {
        expect(calibration, isNull, reason: name);
        continue;
      }
      expect(calibration, isNotNull, reason: name);
      final curve = calibration!;
      expect(curve.fitMethod, 'ols', reason: name);
      expect(curve.fitStatus, FitStatus.valid, reason: name);
      expect(curve.a, greaterThan(0), reason: name);
      expect(curve.b, lessThan(0), reason: name);
      expect(curve.r2, greaterThan(0), reason: name);
      expect(curve.ladderId, expectedLadder[name], reason: name);
      final ladder = kBuiltinLadders.firstWhere(
        (candidate) => candidate.id == curve.ladderId,
      );
      expect(curve.ladderName, ladder.name, reason: name);
      expect(
        curve.ladderDefinitionSha256,
        ladder.definitionSha256,
        reason: name,
      );
      expect(
        RegExp(r'^[0-9a-f]{64}$').hasMatch(curve.ladderDefinitionSha256),
        isTrue,
        reason: name,
      );
      final markerLaneIds = <String>[
        for (final lane in run.lanes)
          if (lane.role == LaneRole.marker) lane.laneId,
      ];
      expect(curve.markerLaneIds, markerLaneIds, reason: name);
      expect(curve.rfBasisStatus, 'provisional', reason: name);
      expect(
        curve.extrapolationMarginRf,
        closeTo(params.rfExtrapolationMargin, 1e-12),
        reason: name,
      );
      expect(curve.anchors.length, curve.nAnchors, reason: name);
      expect(curve.anchors.length, curve.nPoints, reason: name);
      expect(curve.anchors, isNotEmpty, reason: name);
      expect(curve.rmseLog10Size, isNotNull, reason: name);
      expect(curve.rmseLog10Size!, greaterThanOrEqualTo(0), reason: name);
      final rms = math.sqrt(
        curve.anchors.fold<double>(
              0.0,
              (sum, anchor) =>
                  sum + anchor.residualLog10Size * anchor.residualLog10Size,
            ) /
            curve.anchors.length,
      );
      expect(curve.rmseLog10Size!, closeTo(rms, 1e-12), reason: name);
      final rfs = curve.anchors.map((anchor) => anchor.rf).toList();
      expect(
        curve.rfMin,
        closeTo(rfs.reduce(math.min), 1e-12),
        reason: name,
      );
      expect(
        curve.rfMax,
        closeTo(rfs.reduce(math.max), 1e-12),
        reason: name,
      );

      final bandsById = <String, Band>{
        for (final band in run.bands) band.bandId: band,
      };
      for (final anchor in curve.anchors) {
        final band = bandsById[anchor.bandId];
        expect(band, isNotNull, reason: '$name ${anchor.bandId}');
        expect(
          band!.markerMatchStatus,
          MarkerMatchStatus.matched,
          reason: '$name ${anchor.bandId}',
        );
        expect(anchor.laneId, band.laneId, reason: name);
        expect(anchor.rf, closeTo(band.rf!, 1e-12), reason: name);
        expect(anchor.rfStatus, RfStatus.provisional, reason: name);
        expect(
          (anchor.assignedSizeBp != null ? 1 : 0) +
              (anchor.assignedSizeKda != null ? 1 : 0),
          1,
          reason: '$name ${anchor.bandId} assigned size must be unit-exclusive',
        );
        final size = anchor.assignedSizeBp ?? anchor.assignedSizeKda!;
        expect(
          anchor.log10Size,
          closeTo(math.log(size) / math.ln10, 1e-12),
          reason: name,
        );
        expect(
          anchor.residualLog10Size,
          closeTo(
            anchor.log10Size - (curve.a + curve.b * anchor.rf),
            1e-12,
          ),
          reason: name,
        );
      }
      for (var i = 1; i < curve.anchors.length; i++) {
        final previous = bandsById[curve.anchors[i - 1].bandId]!;
        final current = bandsById[curve.anchors[i].bandId]!;
        expect(
          previous.laneIndex < current.laneIndex ||
              (previous.laneIndex == current.laneIndex &&
                  previous.centerSPx <= current.centerSPx),
          isTrue,
          reason: '$name anchors sorted by lane_index, center_s_px',
        );
      }

      final json = run.toJson();
      final calibrationJson = json['calibration'] as Map<String, Object?>;
      expect(calibrationJson.keys.toSet(), <String>{
        'fit_status',
        'fit_method',
        'ladder_id',
        'ladder_name',
        'ladder_definition_sha256',
        'marker_lane_ids',
        'curve_a_log10_size',
        'curve_b_log10_size_per_rf',
        'curve_r2',
        'n_anchors',
        'rf_basis_status',
        'rf_min_anchor',
        'rf_max_anchor',
        'rmse_log10_size',
        'extrapolation_margin_rf',
        'anchors',
      }, reason: name);
      final anchorsJson = (calibrationJson['anchors'] as List<Object?>)
          .cast<Map<String, Object?>>();
      expect(anchorsJson.length, calibrationJson['n_anchors'], reason: name);
      expect(anchorsJson.length, curve.anchors.length, reason: name);
      for (final anchorJson in anchorsJson) {
        expect(anchorJson.keys.toSet(), <String>{
          'band_id',
          'lane_id',
          'assigned_size_bp',
          'assigned_size_kda',
          'rf',
          'rf_status',
          'log10_size',
          'residual_log10_size',
        }, reason: name);
      }
      final warnings = (json['warnings'] as List<Object?>)
          .cast<Map<String, Object?>>();
      if (name == l02) {
        expect(curve.ladderId, 'ladder_1kb', reason: name);
        expect(curve.nAnchors, 7, reason: name);
        expect(
          curve.anchors.every((anchor) => anchor.laneId == 'L07'),
          isTrue,
          reason: 'L02 anchors all from selected lane7 ladder_1kb',
        );
        expect(curve.markerLaneIds, <String>['L01', 'L07'], reason: name);
        final ignored = warnings.where(
          (warning) =>
              warning['code'] == 'MULTI_LADDER_IGNORED' &&
              warning['lane_id'] == 'L01',
        );
        expect(ignored, hasLength(1), reason: name);
        expect(ignored.single['message'] as String, contains('ladder_100bp'));
        final sampleBands = <Band>[
          for (final band in run.bands)
            if (run.lanes.firstWhere((lane) => lane.index == band.laneIndex)
                    .role ==
                LaneRole.sample)
              band,
        ];
        expect(sampleBands, hasLength(13), reason: name);
        expect(
          sampleBands.every(
            (band) => band.sizeStatus == SizeStatus.outOfRange,
          ),
          isTrue,
          reason: 'L02 13 sample bands remain out_of_range',
        );
        expect(
          sampleBands.every(
            (band) => band.sizeBp == null && band.sizeKda == null,
          ),
          isTrue,
          reason: name,
        );
      } else {
        expect(
          warnings.any((warning) => warning['code'] == 'MULTI_LADDER_IGNORED'),
          isFalse,
          reason: name,
        );
      }
    }
  });

  test('P5-2b3 五图 quality：六分项/八指标/checks 与 score 0–100、gate、warnings_acknowledged', () {
    const expectedScore = <String, double>{
      l01: 97.98212147697441,
      l02: 98.88360301167457,
      l03: 84.05312523273511,
      l04: 38.01958629711443, // E3 归零 resolution
      l05: 95.66972708563853,
    };
    const expectedGate = <String, String>{
      l01: 'warn',
      l02: 'warn',
      l03: 'warn',
      l04: 'reject',
      l05: 'warn',
    };
    const componentKeys = <String>{
      'sharpness',
      'exposure',
      'glare',
      'geometry',
      'contrast',
      'resolution',
    };
    const metricKeys = <String>{
      'laplacian_variance',
      'clipped_high_fraction',
      'clipped_low_fraction',
      'glare_fraction',
      'snr_db',
      'gel_area_fraction',
      'gel_short_side_px',
      'front_detectability',
    };
    for (final name in allFixtureRawNames) {
      final run = runs[name]!;
      final quality = run.quality!;
      expect(quality.score, closeTo(expectedScore[name]!, 1e-9), reason: name);
      expect(quality.score, inInclusiveRange(0, 100), reason: name);
      expect(quality.gateStatus, expectedGate[name], reason: name);
      expect(
        quality.warningsAcknowledged,
        quality.gateStatus == 'warn',
        reason: name,
      );
      expect(quality.components.keys.toSet(), componentKeys, reason: name);
      for (final entry in quality.components.entries) {
        expect(
          entry.value,
          inInclusiveRange(0, 100),
          reason: '$name component ${entry.key}',
        );
      }
      expect(quality.metrics.keys.toSet(), metricKeys, reason: name);
      expect(quality.metrics['front_detectability'], 'unknown', reason: name);
      expect(quality.metrics['gel_short_side_px'], isA<int>(), reason: name);
      expect(quality.checks.length, greaterThanOrEqualTo(7), reason: name);
      final codes = quality.checks.map((check) => check.code).toList();
      expect(
        codes,
        containsAll(<String>[
          'SHARPNESS',
          'EXPOSURE',
          'GLARE',
          'GEOMETRY',
          'CONTRAST',
          'RESOLUTION',
          'FRONT_ABSENT',
        ]),
        reason: name,
      );
      final front = quality.checks
          .where((check) => check.code == 'FRONT_ABSENT')
          .single;
      expect(front.passed, isTrue, reason: name);
      expect(front.valueNumber, isNull, reason: name);
      expect(front.thresholdNumber, isNull, reason: name);
      expect(front.severity, 'warning', reason: name);

      var recomputed = 0.0;
      for (final key in componentKeys) {
        recomputed += params.number('quality.weights.$key') *
            quality.components[key]!;
      }
      expect(quality.score, closeTo(recomputed, 1e-9), reason: name);

      final jsonQuality = run.toJson()['quality'] as Map<String, Object?>;
      expect(jsonQuality.keys.toSet(), <String>{
        'score',
        'gate_status',
        'warnings_acknowledged',
        'components',
        'metrics',
        'checks',
      }, reason: name);
      expect(
        (jsonQuality['components'] as Map<String, Object?>).keys.toSet(),
        componentKeys,
        reason: name,
      );
      expect(
        (jsonQuality['metrics'] as Map<String, Object?>).keys.toSet(),
        metricKeys,
        reason: name,
      );
      final checksJson = (jsonQuality['checks'] as List<Object?>)
          .cast<Map<String, Object?>>();
      expect(checksJson.length, quality.checks.length, reason: name);
      for (final checkJson in checksJson) {
        expect(checkJson.keys.toSet(), <String>{
          'code',
          'severity',
          'passed',
          'value_number',
          'threshold_number',
          'message',
        }, reason: name);
      }
      // The old flat quality fields and 0..1 component map are gone.
      for (final oldKey in <String>[
        'overexposed_fraction',
        'blur',
        'tilt_angle_deg',
      ]) {
        expect(jsonQuality.containsKey(oldKey), isFalse, reason: oldKey);
      }
    }
  });

  test('P5-2d T2 五图 auto：新增 ASSAY_INFERRED_FROM_LADDER，calibration 数值与 anchors 不变', () {
    const expected = <String, ({
      String assayType,
      String ladderId,
      int n,
      double a,
      double b,
      double r2,
      List<String> anchorIds,
    })>{
      l01: (
        assayType: 'nucleic_acid_agarose',
        ladderId: 'generuler_50bp',
        n: 8,
        a: 3.097580168623341,
        b: -1.2174213664201619,
        r2: 0.99673943395125,
        anchorIds: <String>[
          'L01_B01',
          'L01_B02',
          'L01_B03',
          'L01_B04',
          'L01_B05',
          'L01_B06',
          'L01_B07',
          'L01_B08',
        ],
      ),
      l02: (
        assayType: 'nucleic_acid_agarose',
        ladderId: 'ladder_1kb',
        n: 7,
        a: 5.145091211714586,
        b: -3.1442783166816977,
        r2: 0.9987383423188443,
        anchorIds: <String>[
          'L07_B01',
          'L07_B02',
          'L07_B03',
          'L07_B04',
          'L07_B05',
          'L07_B06',
          'L07_B07',
        ],
      ),
      l03: (
        assayType: 'protein_sds_page',
        ladderId: 'labxchange_protein_partial',
        n: 3,
        a: 2.0429665954317073,
        b: -0.6683905115194192,
        r2: 0.994377710416784,
        anchorIds: <String>['L01_B06', 'L01_B09', 'L01_B10'],
      ),
      l05: (
        assayType: 'protein_sds_page',
        ladderId: 'prestained_protein_9',
        n: 8,
        a: 2.2270832142257766,
        b: -1.4033192068081757,
        r2: 0.9816950378181141,
        anchorIds: <String>[
          'L01_B02',
          'L01_B03',
          'L01_B04',
          'L01_B05',
          'L01_B06',
          'L01_B07',
          'L01_B08',
          'L01_B09',
        ],
      ),
    };
    for (final name in allFixtureRawNames) {
      final run = runs[name]!;
      final warnings = (run.toJson()['warnings'] as List<Object?>)
          .cast<Map<String, Object?>>();
      if (name == l04) {
        expect(
          warnings.any(
            (warning) => warning['code'] == 'ASSAY_INFERRED_FROM_LADDER',
          ),
          isFalse,
          reason: 'L04 has no matched ladder, so no assay inference warning',
        );
        expect(run.assayType, 'unknown');
        continue;
      }
      final inferred = warnings.where(
        (warning) =>
            warning['code'] == 'ASSAY_INFERRED_FROM_LADDER' &&
            warning['module'] == 'calibration',
      );
      expect(inferred, hasLength(1), reason: name);
      expect(inferred.single['severity'], 'warning', reason: name);
      final e = expected[name]!;
      expect(run.assayType, e.assayType, reason: name);
      final curve = run.calibration!;
      expect(curve.ladderId, e.ladderId, reason: name);
      expect(curve.nAnchors, e.n, reason: name);
      expect(curve.nPoints, e.n, reason: name);
      expect(curve.a, e.a, reason: name);
      expect(curve.b, e.b, reason: name);
      expect(curve.r2, e.r2, reason: name);
      expect(
        curve.anchors.map((anchor) => anchor.bandId).toList(),
        e.anchorIds,
        reason: name,
      );
    }
  });

  test('P5-2d T3 五图 auto：L01/L02/L03/L05 仍 valid 且无标定门禁 warning（L05 首档连续缺失=1 必须放行）', () {
    for (final name in <String>[l01, l02, l03, l05]) {
      final run = runs[name]!;
      expect(run.calibration, isNotNull, reason: name);
      expect(run.calibration!.fitStatus, FitStatus.valid, reason: name);
      final warnings = (run.toJson()['warnings'] as List<Object?>)
          .cast<Map<String, Object?>>();
      expect(
        warnings.any(
          (warning) =>
              warning['code'] == 'LADDER_TOP_BANDS_MISSING' ||
              warning['code'] == 'CALIBRATION_RF_SPAN_TOO_NARROW',
        ),
        isFalse,
        reason: name,
      );
    }
  });

  test('P5-2d T4 五图 contrast 否决：score/gate 零变化，L01/L02/L05 无 VETO，L03/L04 有 VETO 且 L04 仍 reject', () {
    const expectedScore = <String, double>{
      l01: 97.98212147697441,
      l02: 98.88360301167457,
      l03: 84.05312523273511,
      l04: 38.01958629711443, // E3 归零 resolution
      l05: 95.66972708563853,
    };
    const expectedGate = <String, String>{
      l01: 'warn',
      l02: 'warn',
      l03: 'warn',
      l04: 'reject',
      l05: 'warn',
    };
    const expectedContrast = <String, double>{
      l01: 88.1085338474889,
      l02: 94.78487057836821,
      l03: 64.1468479595547,
      l04: 69.78279753631843,
      l05: 77.20081208703014,
    };
    for (final name in allFixtureRawNames) {
      final run = runs[name]!;
      final quality = run.quality!;
      final contrast = quality.components['contrast']!;
      expect(contrast, closeTo(expectedContrast[name]!, 1e-12), reason: name);
      expect(quality.score, closeTo(expectedScore[name]!, 1e-9), reason: name);
      expect(quality.gateStatus, expectedGate[name], reason: name);
      final vetoes = quality.checks
          .where((check) => check.code == 'CONTRAST_VETO')
          .toList();
      final expectVeto = name == l03 || name == l04;
      expect(vetoes, hasLength(expectVeto ? 1 : 0), reason: name);
      if (expectVeto) {
        final veto = vetoes.single;
        expect(veto.severity, 'warning', reason: name);
        expect(veto.passed, isFalse, reason: name);
        expect(veto.valueNumber, closeTo(contrast, 1e-12), reason: name);
        expect(veto.thresholdNumber, 70, reason: name);
        expect(veto.message, isNotEmpty, reason: name);
        expect(
          quality.checks.last.code,
          name == l04 ? 'RESOLUTION_UNMEASURABLE' : 'CONTRAST_VETO',
          reason: name,
        );
      }
      expect(
        quality.warningsAcknowledged,
        expectedGate[name] == 'warn',
        reason: name,
      );
    }
  });

  test('P5-2d T4b 五图真实 DATA schema：quality.checks[].severity 只能是 info / warning / error', () {
    const allowed = <String>{'info', 'warning', 'error'};
    for (final name in allFixtureRawNames) {
      final json = runs[name]!.toJson();
      final quality = json['quality'] as Map<String, Object?>;
      final checks = (quality['checks'] as List<Object?>)
          .cast<Map<String, Object?>>();
      expect(checks, isNotEmpty, reason: name);
      final vetoChecks = checks
          .where((check) => check['code'] == 'CONTRAST_VETO')
          .toList();
      if (name == l03 || name == l04) {
        expect(vetoChecks, hasLength(1), reason: name);
        expect(vetoChecks.single['severity'], 'warning', reason: name);
      } else {
        expect(vetoChecks, isEmpty, reason: name);
      }
      for (final check in checks) {
        expect(
          allowed.contains(check['severity']),
          isTrue,
          reason: '$name check ${check['code']} severity=${check['severity']}',
        );
      }
    }
  });

  test('P5-2d T5 五图四块逐字段零变化（lanes/bands/calibration/quality canonical hash）', () {
    // P5-2i：calibration 移除 §5.8 表外键 unit，L01/L02/L03/L05 calibration canonical hash 有意更新；lanes/bands/quality 与 L04 (null) 不变
    // P5-2n：移除 band 层 lane_index 输出，五图 bands canonical hash 有意更新；lanes/calibration/quality 与 L04 calibration(null) 不变
    const expected = <String, Map<String, String>>{
      l01: <String, String>{
        'lanes':
            '51f37671a602ce1e4f7e49b1e71cba2d11b7066e203eb2a9f66504a3375f2dfb',
        'bands':
            '5eb1a2dc13ee3dbaa355b0b68f51c0aadf653106c9114eb0afbe43c953197e6a',
        'calibration':
            '0f91f34557e383154b7978cb7682d466c7b4c82952c3d614527671d54393d9bd',
        'quality':
            '38753d8909bf028e286e1300194e910821cb70ac629e415fc4f377079be78b8a',
      },
      l02: <String, String>{
        'lanes':
            'c65192d24709dc21d164bc19587b16de1d2d532602311d3a0a15d69d00d82a99',
        'bands':
            'f18afe5b89c77b05ebd5112070745b1b0ad549541dff6d94cab8a20c623b8b7a',
        'calibration':
            'ddfb32881183fb599f8ee0ccca97bb177e3e9f313bf274745eb0ae3036abe7c3',
        'quality':
            '2c9adc9bc3ff60664a5c6f849b188a8d64060954faa3f3e2c0ed5661eb521dc9',
      },
      l03: <String, String>{
        'lanes':
            '69e0be53b73ebfa9b73657c9d64c6ad37da8d7f6db62f39db07e5cd7c4c3fa8e',
        'bands':
            '9a90d742dddeb8d0a4d1603bf2dc4a483424b6833c171d398532b2be1753e9bb',
        'calibration':
            '2e4c60a0d15632e9f3a85c44dcc49528b3b5b668576fc4ddcfbed8b990a2bddd',
        'quality':
            'f9d845fc2a67f5885108fb0253ca3e6c6370062c188e6095c494649e934d13c7',
      },
      l04: <String, String>{
        'lanes':
            '106fa54687d78aa1a2db9b7b44dd8f7c73695ab406f59593d369787dbe91c000',
        'bands':
            '5bfdbf7d8e7b8c5b743b47ceed7d56f1c00c2105e085c17506cba8a7ee246f21',
        'calibration':
            '74234e98afe7498fb5daf1f36ac2d78acc339464f950703b8c019892f982b90b',
        // E3 归零 resolution；仅 L04 的 quality 块变化。
        'quality':
            '2cd0d041369ae5873e8c59d6bb3e2c03cc83d2824119fd1820c60796486a1e6f',
      },
      l05: <String, String>{
        'lanes':
            '2852d86cbae18b796a477b72f1ba7ec341be05fc447fada1329bb1625043cce6',
        'bands':
            'd4db1e20a08f0063e9fca5851ff7d6055d54f6ebd7a5ab66b1dc03bb6641c141',
        'calibration':
            'b1518ba198ee1bd2acaf3d11bf05469edba370617bcce41c444bb725485a467f',
        'quality':
            '6cbb9f5430d3718a42aac04283d6a7071b951c4eb5780f78aef2c3f15ba6b522',
      },
    };
    Object? canonical(Object? value) {
      if (value is Map) {
        final keys = value.keys.map((key) => key.toString()).toList()..sort();
        return <String, Object?>{
          for (final key in keys) key: canonical(value[key]),
        };
      }
      if (value is List) {
        return <Object?>[for (final item in value) canonical(item)];
      }
      return value;
    }

    String blockHash(Object? block) =>
        sha256.convert(utf8.encode(jsonEncode(canonical(block)))).toString();

    for (final name in allFixtureRawNames) {
      final json = runs[name]!.toJson();
      for (final block in <String>[
        'lanes',
        'bands',
        'calibration',
        'quality',
      ]) {
        expect(
          blockHash(json[block]),
          expected[name]![block],
          reason: '$name $block must be field-for-field unchanged',
        );
      }
    }
  });

  test('P5-2e E0 八图真实 DATA：warnings[].module 与 severity 必须属于 v0.4 枚举', () async {
    final all = <String, AnalysisRun>{...runs};
    for (final fileName in <String>[
      'RAW_GT-LAB_N01_20261228_090500.jpg',
      'RAW_GT-LAB_N02_20261228_091000.jpg',
      'RAW_GT-LAB_Q01_20261228_090000.jpg',
    ]) {
      final home = await tempAppHome();
      all[fileName] = await analyzeRealFixture(
        fileName,
        home,
        params: params,
        clock: realClock,
      );
    }
    const allowedModules = <String>{
      'quality',
      'geometry',
      'lane',
      'band',
      'rf',
      'calibration',
      'quantification',
      'edit',
    };
    const allowedSeverities = <String>{'info', 'warning', 'error'};
    for (final entry in all.entries) {
      final warnings = (entry.value.toJson()['warnings'] as List<Object?>)
          .cast<Map<String, Object?>>();
      expect(warnings, isNotEmpty, reason: entry.key);
      for (final warning in warnings) {
        expect(
          warning['module'],
          isIn(allowedModules),
          reason: '${entry.key} warning ${warning['code']} '
              'module=${warning['module']}',
        );
        expect(
          warning['severity'],
          isIn(allowedSeverities),
          reason: '${entry.key} warning ${warning['code']} '
              'severity=${warning['severity']}',
        );
      }
    }
    Map<String, Object?> laneWarning(String fileName, String code) =>
        (all[fileName]!.toJson()['warnings'] as List<Object?>)
            .cast<Map<String, Object?>>()
            .firstWhere((warning) => warning['code'] == code);
    expect(
      laneWarning(
        'RAW_GT-LAB_N01_20261228_090500.jpg',
        'LANE_TOO_NARROW',
      )['module'],
      'lane',
    );
    for (final fileName in <String>[
      'RAW_GT-LAB_N02_20261228_091000.jpg',
      'RAW_GT-LAB_Q01_20261228_090000.jpg',
    ]) {
      expect(laneWarning(fileName, 'LANE_WIDTH_OUTLIER')['module'], 'lane');
    }
  });

  test('P5-2e E2 五图 auto：L04 无匹配→unknown/unknown + ASSAY_UNRESOLVED；其余四图零变化且无该 warning', () {
    for (final name in allFixtureRawNames) {
      final run = runs[name]!;
      final warnings = (run.toJson()['warnings'] as List<Object?>)
          .cast<Map<String, Object?>>();
      final unresolved = warnings
          .where((w) => w['code'] == 'ASSAY_UNRESOLVED')
          .toList();
      if (name == l04) {
        expect(run.assayType, 'unknown');
        expect(run.unit, 'unknown');
        expect(run.toJson()['assay_type'], 'unknown');
        expect(run.toJson()['size_unit'], 'unknown');
        expect(unresolved, hasLength(1));
        expect(unresolved.single['module'], 'calibration');
        expect(unresolved.single['severity'], 'warning');
        expect(run.calibration, isNull);
        expect(run.quality!.gateStatus, 'reject');
        expect(run.bands, isNotEmpty);
        expect(
          run.bands.every(
            (b) =>
                b.sizeBp == null &&
                b.sizeKda == null &&
                b.sizeStatus == SizeStatus.notCalculable,
          ),
          isTrue,
        );
      } else {
        final expectedAssay = (name == l03 || name == l05)
            ? 'protein_sds_page'
            : 'nucleic_acid_agarose';
        final expectedUnit = (name == l03 || name == l05) ? 'kda' : 'bp';
        expect(run.assayType, expectedAssay, reason: name);
        expect(run.unit, expectedUnit, reason: name);
        expect(unresolved, isEmpty, reason: name);
        expect(
          warnings.any((w) => w['code'] == 'ASSAY_INFERRED_FROM_LADDER'),
          isTrue,
          reason: name,
        );
      }
    }
  });

  test('P5-2e E3 非几何回退四图：无 RESOLUTION_UNMEASURABLE，resolution 分项不变', () {
    for (final name in <String>[l01, l02, l03, l05]) {
      final quality = runs[name]!.quality!;
      expect(
        quality.checks.any((c) => c.code == 'RESOLUTION_UNMEASURABLE'),
        isFalse,
        reason: name,
      );
      expect(quality.components['resolution'], greaterThan(0), reason: name);
    }
  });

  test('P5-2e E4 五图 front_detectability=unknown；E3 后 score/gate 零变化', () {
    const expectedScore = <String, double>{
      l01: 97.98212147697441,
      l02: 98.88360301167457,
      l03: 84.05312523273511,
      l04: 38.01958629711443,
      l05: 95.66972708563853,
    };
    const expectedGate = <String, String>{
      l01: 'warn',
      l02: 'warn',
      l03: 'warn',
      l04: 'reject',
      l05: 'warn',
    };
    for (final name in allFixtureRawNames) {
      final quality = runs[name]!.quality!;
      expect(quality.metrics['front_detectability'], 'unknown', reason: name);
      expect(quality.score, closeTo(expectedScore[name]!, 1e-9), reason: name);
      expect(quality.gateStatus, expectedGate[name], reason: name);
    }
  });

  test('P5-2e E5 五图：valid/null 标定不得写 CALIBRATION_UNAVAILABLE，overall 仍 provisional', () {
    for (final name in allFixtureRawNames) {
      final run = runs[name]!;
      final warnings = (run.toJson()['warnings'] as List<Object?>)
          .cast<Map<String, Object?>>();
      expect(
        warnings.any(
          (warning) => warning['code'] == 'CALIBRATION_UNAVAILABLE',
        ),
        isFalse,
        reason: name,
      );
      if (name == l04) {
        expect(run.calibration, isNull, reason: name);
      } else {
        expect(run.calibration!.fitStatus, FitStatus.valid, reason: name);
      }
      expect(run.overallStatus, LaneStatus.provisional, reason: name);
    }
  });
}
