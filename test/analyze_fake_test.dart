import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/manifest.dart';
import 'package:gel_patrol/domain/models/analysis_run.dart';
import 'package:gel_patrol/domain/models/band.dart';
import 'package:gel_patrol/domain/models/calibration.dart';
import 'package:gel_patrol/domain/models/lane.dart';
import 'package:gel_patrol/domain/params.dart';
import 'package:gel_patrol/processor/fake_gel_processor.dart';
import 'package:gel_patrol/processor/result_writer.dart';
import 'package:path/path.dart' as p;

import 'test_helpers.dart';

const String base = 'P2026-01_S999_20261227_033000';
const String batch = '20261227_B001';

String batchDir(Directory appHome) => p.join(appHome.path, 'P2026-01', batch);

Future<AnalysisRun> analyzeWith(
  Directory appHome, {
  DateTime Function()? clock,
  bool calibrated = true,
  AnalysisParams? params,
  String? fixtureFilePath,
}) {
  final rawPath = rawPathForTest(appHome);
  final processor = fixtureFilePath == null
      ? fakeProcessor(appHome, clock: clock)
      : FakeGelProcessor(
          appHome: appHome.path,
          fixturePath: fixtureFilePath,
          clock: clock ?? fixedClock,
        );
  return processor.analyze(
    rawPath: rawPath,
    params: params ?? (calibrated ? calibratedParams() : realParams()),
    assignment: manualAssignment(),
    meta: sampleMeta(),
  );
}

/// Writes a temporary fixture derived from the checked-in fixture by [edit].
Future<String> editedFixture(
  Directory appHome,
  void Function(Map<String, dynamic> fixture) edit,
) async {
  final raw = File(fixturePath('fake_analysis.json')).readAsStringSync();
  final fixture = jsonDecode(raw) as Map<String, dynamic>;
  edit(fixture);
  final path = p.join(appHome.path, 'edited_fixture.json');
  await File(path).writeAsString(jsonEncode(fixture));
  return path;
}

AnalysisParams highR2ThresholdParams() {
  final source = File('config/algorithm.yaml').readAsStringSync().replaceFirst(
    'r2_threshold:\n    value: 0.95',
    'r2_threshold:\n    value: 1.1',
  );
  return AnalysisParams.loadFromString(
    source,
  ).withAllCalibrated(calibrationGelId: 'GEL-STAGE2-001');
}

void main() {
  test('假处理器端到端产出一套文件', () async {
    final appHome = await tempAppHome();
    final run = await analyzeWith(appHome);
    expect(run.revision, 1);
    expect(run.laneCount, 3);
    expect(run.bandCount, 9);
    expect(run.lanes.map((lane) => lane.role).toList(), <LaneRole>[
      LaneRole.marker,
      LaneRole.sample,
      LaneRole.sample,
    ]);
    expect(run.calibration, isNotNull);
    expect(run.calibration!.nPoints, 5);
    expect(run.calibration!.fitStatus, FitStatus.valid);
    expect(run.calibration!.r2, greaterThanOrEqualTo(0.95));
    expect(run.paramsCalibrationStatus, ParamCalibrationStatus.calibrated);
    expect(run.overallStatus, LaneStatus.ok);

    final dir = batchDir(appHome);
    for (final sub in <String>['raw', 'annot', 'data', 'report']) {
      expect(await Directory(p.join(dir, sub)).exists(), isTrue, reason: sub);
    }
    expect(await Directory(p.join(dir, 'annotated')).exists(), isFalse);
    expect(await Directory(p.join(dir, 'logs')).exists(), isFalse);
    final annotated = File(
      p.join(dir, 'annot', 'ANNOT_${base}_v0.1_r0001.png'),
    );
    final json = File(p.join(dir, 'data', 'DATA_${base}_v0.1_r0001.json'));
    final csv = File(p.join(dir, 'data', 'DATA_${base}_v0.1_r0001.csv'));
    final manifest = File(p.join(dir, 'manifest.csv'));
    for (final file in <File>[annotated, json, csv, manifest]) {
      expect(await file.exists(), isTrue, reason: file.path);
    }
    final png = await annotated.readAsBytes();
    expect(png.take(8).toList(), <int>[137, 80, 78, 71, 13, 10, 26, 10]);
    final jsonText = await json.readAsString();
    final decoded = jsonDecode(jsonText) as Map<String, Object?>;
    expect(decoded['analysis_id'], run.analysisId);
    expect(decoded['overall_status'], 'ok');
    expect(decoded['params_calibration_status'], 'calibrated');
    expect(
      decoded['calibration'] as Map<String, Object?>,
      containsPair('fit_status', 'valid'),
    );
    expect(decoded['status_reasons'] as List<Object?>, isNotEmpty);
    final lines = (await manifest.readAsString())
        .split('\n')
        .where((line) => line.isNotEmpty)
        .toList();
    expect(lines.length, 1 + 1 + 3);
    expect(lines[0], kManifestColumns.join(','));
    // Raw bytes are fixture data and untouched by the writer.
    expect(await File(rawPathForTest(appHome)).length(), 8);

    // B6: no fixed-decimal truncation in JSON or manifest numeric fields.
    final sampleSize = run.bands
        .firstWhere((band) => band.laneIndex == 2)
        .sizeValue!;
    expect(sampleSize.toString(), isNot(sampleSize.toStringAsFixed(6)));
    expect(jsonText, contains(sampleSize.toString()));
    final manifestText = await manifest.readAsString();
    expect(manifestText, contains(run.calibration!.a.toString()));
    expect(manifestText, contains(run.calibration!.b.toString()));
    expect(
      manifestText,
      isNot(contains(run.calibration!.b.toStringAsFixed(6))),
    );
  });

  test('Rf 单调递增（带越靠下 Rf 越大）', () async {
    final appHome = await tempAppHome();
    final run = await analyzeWith(appHome);
    for (final lane in run.lanes) {
      final bands = run.bands.where((b) => b.laneIndex == lane.index).toList()
        ..sort((a, b) => a.yCenter.compareTo(b.yCenter));
      expect(bands.length, greaterThanOrEqualTo(2));
      for (var i = 1; i < bands.length; i++) {
        expect(bands[i].yCenter, greaterThan(bands[i - 1].yCenter));
        expect(bands[i].rf, greaterThan(bands[i - 1].rf!));
      }
    }
    final low = run.bands.firstWhere(
      (b) => b.laneIndex == 2 && b.yCenter == 270,
    );
    final high = run.bands.firstWhere(
      (b) => b.laneIndex == 2 && b.yCenter == 390,
    );
    expect(low.rf, closeTo((270 - 100) / (500 - 100), 1e-12));
    expect(high.rf, greaterThan(low.rf!));
  });

  test(
    'r2 达标且 rf 在锚点范围内时 sizeStatus 为 interpolated，未标定不压成 provisional',
    () async {
      final appHome = await tempAppHome();
      final run = await analyzeWith(appHome);
      expect(run.calibration!.r2, greaterThanOrEqualTo(0.95));
      final lane2 = run.bands.where((b) => b.laneIndex == 2).toList();
      expect(lane2, hasLength(2));
      for (final band in lane2) {
        expect(band.sizeStatus, SizeStatus.interpolated);
        expect(band.sizeValue, isNotNull);
        expect(band.unit, 'bp');
      }
      // The checked-in config is all uncalibrated; that only changes the run-level
      // calibration coverage summary and must not degrade sizes/overall status.
      final otherHome = await tempAppHome();
      final uncalibrated = await analyzeWith(otherHome, calibrated: false);
      expect(
        uncalibrated.paramsCalibrationStatus,
        ParamCalibrationStatus.uncalibrated,
      );
      expect(
        uncalibrated.bands
            .where((b) => b.laneIndex == 2)
            .map((b) => b.sizeStatus),
        everyElement(SizeStatus.interpolated),
      );
      expect(uncalibrated.overallStatus, LaneStatus.ok);
      expect(
        uncalibrated.statusReasons,
        isNot(contains('uncalibrated_params')),
      );
    },
  );

  test('rf 超出锚点但在 [0,1] 内时按外推余量判 extrapolated 或 out_of_range', () async {
    final appHome = await tempAppHome();
    final run = await analyzeWith(appHome);
    final curve = run.calibration!;
    final outside = run.bands.firstWhere(
      (band) => band.laneIndex == 3 && (band.rf ?? -1) > curve.rfMax,
    );
    expect(outside.rf, greaterThan(curve.rfMax));
    expect(outside.rf, lessThanOrEqualTo(1));
    expect(outside.rf, greaterThan(curve.rfMax + 0.05));
    expect(outside.sizeStatus, SizeStatus.outOfRange);
    expect(outside.quantStatus, QuantStatus.valid);
    expect(outside.sizeValue, isNull);
    expect(outside.sizeExtrapolated, isFalse);
    expect(outside.statusReasons, contains('rf_out_of_range'));
    expect(
      run.bands
          .where((band) => band.laneIndex == 3 && (band.rf ?? 2) < curve.rfMax)
          .single
          .sizeStatus,
      SizeStatus.interpolated,
    );

    // Move the same band to rf=0.82, inside the 0.05 margin above rfMax=0.80.
    final withinMarginHome = await tempAppHome();
    final fixture = await editedFixture(withinMarginHome, (data) {
      final lanes = data['lanes'] as List<dynamic>;
      final bands =
          (lanes[2] as Map<String, dynamic>)['bands'] as List<dynamic>;
      final band = bands[1] as Map<String, dynamic>;
      band['y_top_px'] = 423.0;
      band['y_bottom_px'] = 433.0;
      band['y_center_px'] = 428.0;
    });
    final extrapolatedRun = await analyzeWith(
      withinMarginHome,
      fixtureFilePath: fixture,
    );
    final extrapolatedBand = extrapolatedRun.bands.firstWhere(
      (band) => band.laneIndex == 3 && (band.rf ?? -1) > curve.rfMax,
    );
    expect(extrapolatedBand.rf, closeTo(0.82, 1e-12));
    expect(extrapolatedBand.sizeStatus, SizeStatus.extrapolated);
    expect(extrapolatedBand.sizeValue, isNotNull);
    expect(extrapolatedBand.sizeExtrapolated, isTrue);
    expect(extrapolatedBand.statusReasons, contains('rf_outside_curve'));
  });

  test('同 lane 内 relativePercent 合计 100', () async {
    final appHome = await tempAppHome();
    final run = await analyzeWith(appHome);
    final markerBands = run.bands.where((b) => b.laneIndex == 1);
    expect(markerBands.every((b) => b.relativePercent == null), isTrue);
    for (final lane in run.lanes.where(
      (lane) => lane.role == LaneRole.sample,
    )) {
      final bands = run.bands.where((b) => b.laneIndex == lane.index).toList();
      final sum = bands.fold<double>(
        0,
        (sum, b) => sum + (b.relativePercent ?? 0),
      );
      expect(sum, closeTo(100, 1e-9), reason: 'lane ${lane.index}');
    }
    final lane2 = run.bands.where((b) => b.laneIndex == 2).toList();
    expect(lane2[0].relativePercent, closeTo(75, 1e-9));
    expect(lane2[1].relativePercent, closeTo(25, 1e-9));
  });

  test('同入参两次运行除 analyzed_at 外结果一致', () async {
    final homeA = await tempAppHome();
    final homeB = await tempAppHome();
    final runA = await analyzeWith(
      homeA,
      clock: () => DateTime(2026, 12, 27, 3, 30, 1),
    );
    final runB = await analyzeWith(
      homeB,
      clock: () => DateTime(2026, 12, 27, 3, 30, 2),
    );
    expect(runA.analyzedAt, isNot(runB.analyzedAt));
    final jsonA =
        jsonDecode(
              await File(
                p.join(batchDir(homeA), 'data', 'DATA_${base}_v0.1_r0001.json'),
              ).readAsString(),
            )
            as Map<String, Object?>;
    final jsonB =
        jsonDecode(
              await File(
                p.join(batchDir(homeB), 'data', 'DATA_${base}_v0.1_r0001.json'),
              ).readAsString(),
            )
            as Map<String, Object?>;
    expect(jsonA['analyzed_at'], isNot(jsonB['analyzed_at']));
    jsonA.remove('analyzed_at');
    jsonB.remove('analyzed_at');
    expect(jsonA, jsonB);
    final manifestA = (await File(
      p.join(batchDir(homeA), 'manifest.csv'),
    ).readAsString()).split('\n').where((line) => line.isNotEmpty).toList();
    final manifestB = (await File(
      p.join(batchDir(homeB), 'manifest.csv'),
    ).readAsString()).split('\n').where((line) => line.isNotEmpty).toList();
    expect(manifestA.length, manifestB.length);
    for (var i = 0; i < manifestA.length; i++) {
      expect(
        manifestA[i].replaceAll(runA.analyzedAt, '<ts>'),
        manifestB[i].replaceAll(runB.analyzedAt, '<ts>'),
      );
    }
  });

  test('manifest 追加两次后行数正确', () async {
    final appHome = await tempAppHome();
    final first = await analyzeWith(appHome);
    expect(first.revision, 1);
    final path = p.join(batchDir(appHome), 'manifest.csv');
    expect(
      (await File(
        path,
      ).readAsString()).split('\n').where((line) => line.isNotEmpty).length,
      1 + 1 + 3,
    );
    final second = await analyzeWith(
      appHome,
      clock: () => DateTime(2026, 12, 27, 3, 31, 0),
    );
    expect(second.revision, 2);
    expect(second.parentRevision, 1);
    expect(second.analysisId, endsWith(':0.1:r0002'));
    expect(
      second.analysisId,
      'RAW_P2026-01_S999_20261227_033000:0.1:r0002',
    );
    final lines = (await File(
      path,
    ).readAsString()).split('\n').where((line) => line.isNotEmpty).toList();
    expect(lines.length, 1 + 2 * (1 + 3));
    expect(lines.where((line) => line.split(',')[2] == 'run').length, 2);
    expect(lines.where((line) => line.split(',')[2] == 'lane').length, 6);
    expect(lines.first, kManifestColumns.join(','));
    expect(
      await File(
        p.join(batchDir(appHome), 'data', 'DATA_${base}_v0.1_r0002.json'),
      ).exists(),
      isTrue,
    );
  });

  test('DATA CSV 为泳道级：行数等于 lane 数，条带明细只在 JSON', () async {
    final appHome = await tempAppHome();
    final run = await analyzeWith(appHome);
    final csv = File(
      p.join(batchDir(appHome), 'data', 'DATA_${base}_v0.1_r0001.csv'),
    );
    final data = (await csv.readAsString())
        .split('\n')
        .where((line) => line.isNotEmpty)
        .toList();
    expect(data.length, 1 + run.laneCount);
    expect(data.length, isNot(1 + run.bandCount));
    expect(data.first.split(','), ResultWriter.dataCsvHeader);
    expect(ResultWriter.dataCsvHeader.length, 26);
    for (final line in data.skip(1)) {
      expect(line.split(',').length, 26);
    }
    expect(ResultWriter.dataCsvHeader, isNot(contains('y_center_px')));
    expect(ResultWriter.dataCsvHeader, isNot(contains('band_id')));
    expect(data.join('\n'), isNot(contains('y_center_px')));
    // Shortest round-trip numbers, not six-place fixed decimals.
    expect(data.last.split(',').last, 'valid');
    final json =
        jsonDecode(
              await File(
                p.join(
                  batchDir(appHome),
                  'data',
                  'DATA_${base}_v0.1_r0001.json',
                ),
              ).readAsString(),
            )
            as Map<String, Object?>;
    expect((json['bands'] as List<Object?>).length, run.bandCount);
  });

  test('低 r2 使 fit_status 无效，sample 条带为 not_calculable', () async {
    final appHome = await tempAppHome();
    final run = await analyzeWith(appHome, params: highR2ThresholdParams());
    expect(run.paramsCalibrationStatus, ParamCalibrationStatus.calibrated);
    expect(run.calibration!.fitStatus, FitStatus.rejected);
    expect(run.calibration!.r2, lessThan(1.1));
    final sampleBands = run.bands.where(
      (band) => band.laneIndex == 2 || band.laneIndex == 3,
    );
    for (final band in sampleBands) {
      expect(band.sizeStatus, SizeStatus.notCalculable);
      expect(band.sizeValue, isNull);
      expect(band.quantStatus, QuantStatus.valid);
      expect(band.statusReasons, contains('fit_status_invalid'));
    }
    // Fit failure is a size-status matter, not a temporary-Rf provisional or
    // an unassigned lane; overall_status stays based on those two flags.
    expect(run.overallStatus, LaneStatus.ok);
    final json =
        jsonDecode(
              await File(
                p.join(
                  batchDir(appHome),
                  'data',
                  'DATA_${base}_v0.1_r0001.json',
                ),
              ).readAsString(),
            )
            as Map<String, Object?>;
    expect(
      (json['calibration'] as Map<String, Object?>)['fit_status'],
      'rejected',
    );
  });

  test('provisional 只来自临时 Rf 基准或 provisional 标曲基准', () async {
    final appHome = await tempAppHome();
    final fixtureFile = await editedFixture(appHome, (fixture) {
      fixture['front_source'] = 'provisional_bottom';
      final lanes = fixture['lanes'] as List<dynamic>;
      final bands =
          (lanes[2] as Map<String, dynamic>)['bands'] as List<dynamic>;
      final band = bands[1] as Map<String, dynamic>;
      band['y_top_px'] = 423.0;
      band['y_bottom_px'] = 433.0;
      band['y_center_px'] = 428.0;
    });
    final run = await analyzeWith(appHome, fixtureFilePath: fixtureFile);
    for (final lane in run.lanes) {
      expect(lane.frontSource, FrontSource.provisionalBottom);
    }
    final sampleBands = run.bands.where((band) => band.laneIndex >= 2);
    for (final band in sampleBands) {
      expect(band.sizeStatus, SizeStatus.provisional);
      expect(band.sizeValue, isNotNull);
      expect(
        band.statusReasons,
        anyOf(contains('front_provisional'), contains('rf_basis_provisional')),
      );
    }
    expect(run.overallStatus, LaneStatus.provisional);
    expect(run.statusReasons, contains('front_provisional'));
  });

  test('below_loq 与 saturated 只改 quant_status，仍进入面积分母', () async {
    final appHome = await tempAppHome();
    final fixtureFile = await editedFixture(appHome, (fixture) {
      final lanes = fixture['lanes'] as List<dynamic>;
      final sampleBands =
          (lanes[1] as Map<String, dynamic>)['bands'] as List<dynamic>;
      (sampleBands[0] as Map<String, dynamic>)['below_loq'] = true;
      (sampleBands[1] as Map<String, dynamic>)['saturated'] = true;
    });
    final run = await analyzeWith(appHome, fixtureFilePath: fixtureFile);
    final lane2 = run.bands.where((band) => band.laneIndex == 2).toList();
    expect(lane2[0].quantStatus, QuantStatus.belowLoq);
    expect(lane2[1].quantStatus, QuantStatus.saturated);
    for (final band in lane2) {
      expect(band.sizeStatus, SizeStatus.interpolated);
      expect(band.areaAu, isNotNull);
    }
    expect(lane2[0].relativePercent, closeTo(75, 1e-9));
    expect(lane2[1].relativePercent, closeTo(25, 1e-9));
    expect(run.overallStatus, LaneStatus.ok);
    expect(run.statusReasons, containsAll(<String>['below_loq', 'saturated']));
  });

  test('invalid 面积为空且不计入泳道合计与相对百分比分母', () async {
    final appHome = await tempAppHome();
    final fixtureFile = await editedFixture(appHome, (fixture) {
      final lanes = fixture['lanes'] as List<dynamic>;
      final sampleBands =
          (lanes[1] as Map<String, dynamic>)['bands'] as List<dynamic>;
      (sampleBands[0] as Map<String, dynamic>)['area_au'] = null;
    });
    final run = await analyzeWith(appHome, fixtureFilePath: fixtureFile);
    final lane2 = run.bands.where((band) => band.laneIndex == 2).toList();
    expect(lane2[0].areaAu, isNull);
    expect(lane2[0].quantStatus, QuantStatus.invalid);
    expect(lane2[0].relativePercent, isNull);
    // size status is independent of quant reliability (still in anchor range).
    expect(lane2[0].sizeStatus, SizeStatus.interpolated);
    expect(lane2[1].areaAu, 1000);
    expect(lane2[1].quantStatus, QuantStatus.valid);
    expect(lane2[1].relativePercent, closeTo(100, 1e-9));
    final lane2Manifest = ManifestProjector.rowsFor(run)[2];
    expect(lane2Manifest[kManifestColumns.indexOf('area_au')], '1000.0');
    expect(
      lane2Manifest[kManifestColumns.indexOf('relative_percent')],
      '100.0',
    );
  });

  test(
    '外推余量：锚点 [0.30,0.80]、margin 0.05 时 rf=0.86 为 out_of_range 且 sizeValue=null、size_extrapolated=false；rf=0.82 为 extrapolated',
    () async {
      void setAnchorRange(Map<String, dynamic> data) {
        final lanes = data['lanes'] as List<dynamic>;
        final markerBands =
            (lanes[0] as Map<String, dynamic>)['bands'] as List<dynamic>;
        final centers = <double>[220, 270, 320, 370, 420];
        for (var i = 0; i < markerBands.length; i++) {
          final band = markerBands[i] as Map<String, dynamic>;
          band['y_top_px'] = centers[i] - 5;
          band['y_bottom_px'] = centers[i] + 5;
          band['y_center_px'] = centers[i];
        }
      }

      void setOuterSampleBand(Map<String, dynamic> data, double yCenter) {
        final lanes = data['lanes'] as List<dynamic>;
        final sampleBands =
            (lanes[2] as Map<String, dynamic>)['bands'] as List<dynamic>;
        final band = sampleBands[1] as Map<String, dynamic>;
        band['y_top_px'] = yCenter - 5;
        band['y_bottom_px'] = yCenter + 5;
        band['y_center_px'] = yCenter;
      }

      final outsideHome = await tempAppHome();
      final outsideFixture = await editedFixture(outsideHome, (data) {
        setAnchorRange(data);
        setOuterSampleBand(data, 444); // rf = (444-100)/400 = 0.86
      });
      final outsideRun = await analyzeWith(
        outsideHome,
        fixtureFilePath: outsideFixture,
      );
      final outsideCurve = outsideRun.calibration!;
      expect(outsideCurve.rfMin, closeTo(0.30, 1e-12));
      expect(outsideCurve.rfMax, closeTo(0.80, 1e-12));
      final outside = outsideRun.bands.firstWhere(
        (band) => band.laneIndex == 3 && (band.rf ?? -1) > 0.8,
      );
      expect(outside.rf, closeTo(0.86, 1e-12));
      expect(outside.sizeStatus, SizeStatus.outOfRange);
      expect(outside.sizeValue, isNull);
      expect(outside.sizeExtrapolated, isFalse);
      expect(outside.statusReasons, contains('rf_out_of_range'));

      final insideHome = await tempAppHome();
      final insideFixture = await editedFixture(insideHome, (data) {
        setAnchorRange(data);
        setOuterSampleBand(data, 428); // rf = 0.82, inside the 0.05 margin
      });
      final insideRun = await analyzeWith(
        insideHome,
        fixtureFilePath: insideFixture,
      );
      final inside = insideRun.bands.firstWhere(
        (band) => band.laneIndex == 3 && (band.rf ?? -1) > 0.8,
      );
      expect(inside.rf, closeTo(0.82, 1e-12));
      expect(inside.sizeStatus, SizeStatus.extrapolated);
      expect(inside.sizeValue, isNotNull);
      expect(inside.sizeExtrapolated, isTrue);
      expect(inside.statusReasons, contains('rf_outside_curve'));
    },
  );
}
