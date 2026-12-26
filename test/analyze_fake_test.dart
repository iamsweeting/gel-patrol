import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/models/analysis_run.dart';
import 'package:gel_patrol/domain/models/band.dart';
import 'package:gel_patrol/domain/models/lane.dart';
import 'package:path/path.dart' as p;

import 'test_helpers.dart';

const String base = 'P2026-01_S999_20261227_033000';
const String batch = '20261227_B001';

String batchDir(Directory appHome) => p.join(appHome.path, 'P2026-01', batch);

Future<AnalysisRun> analyzeWith(
  Directory appHome, {
  DateTime Function()? clock,
  bool calibrated = true,
}) {
  final rawPath = rawPathForTest(appHome);
  return fakeProcessor(appHome, clock: clock).analyze(
    rawPath: rawPath,
    params: calibrated ? calibratedParams() : realParams(),
    assignment: manualAssignment(),
    meta: sampleMeta(),
  );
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
    expect(run.calibration!.r2, greaterThanOrEqualTo(0.95));
    expect(run.overallStatus, LaneStatus.provisional);

    final dir = batchDir(appHome);
    for (final sub in <String>['raw', 'annotated', 'data', 'report', 'logs']) {
      expect(await Directory(p.join(dir, sub)).exists(), isTrue, reason: sub);
    }
    final annotated = File(
      p.join(dir, 'annotated', 'ANNOT_${base}_v0.1_r0001.png'),
    );
    final json = File(p.join(dir, 'data', 'DATA_${base}_v0.1_r0001.json'));
    final csv = File(p.join(dir, 'data', 'DATA_${base}_v0.1_r0001.csv'));
    final manifest = File(p.join(dir, 'manifest.csv'));
    for (final file in <File>[annotated, json, csv, manifest]) {
      expect(await file.exists(), isTrue, reason: file.path);
    }
    final png = await annotated.readAsBytes();
    expect(png.take(8).toList(), <int>[137, 80, 78, 71, 13, 10, 26, 10]);
    final decoded =
        jsonDecode(await json.readAsString()) as Map<String, Object?>;
    expect(decoded['analysis_id'], run.analysisId);
    expect(decoded['overall_status'], 'provisional');
    expect((decoded['status_reasons'] as List<Object?>), isNotEmpty);
    final lines = (await manifest.readAsString())
        .split('\n')
        .where((line) => line.isNotEmpty)
        .toList();
    expect(lines.length, 1 + 1 + 3);
    // Raw bytes are fixture data and untouched by the writer.
    final raw = File(rawPathForTest(appHome));
    expect(await raw.length(), 8);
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
        expect(bands[i].rf, greaterThan(bands[i - 1].rf));
      }
    }
    final low = run.bands.firstWhere(
      (b) => b.laneIndex == 2 && b.yCenter == 270,
    );
    final high = run.bands.firstWhere(
      (b) => b.laneIndex == 2 && b.yCenter == 390,
    );
    expect(low.rf, closeTo((270 - 100) / (500 - 100), 1e-12));
    expect(high.rf, greaterThan(low.rf));
  });

  test('曲线 r2 在 0.95 以上时 sizeStatus 为 ok', () async {
    final appHome = await tempAppHome();
    final run = await analyzeWith(appHome);
    expect(run.calibration!.r2, greaterThanOrEqualTo(0.95));
    final lane2 = run.bands.where((b) => b.laneIndex == 2).toList();
    expect(lane2, hasLength(2));
    for (final band in lane2) {
      expect(band.sizeStatus, SizeStatus.ok);
      expect(band.sizeValue, isNotNull);
      expect(band.unit, 'bp');
    }
    // Default uncalibrated config must never yield ok.
    final otherHome = await tempAppHome();
    final uncalibrated = await analyzeWith(otherHome, calibrated: false);
    expect(
      uncalibrated.bands
          .where((b) => b.laneIndex == 2)
          .map((b) => b.sizeStatus),
      everyElement(SizeStatus.provisional),
    );
    expect(uncalibrated.overallStatus, LaneStatus.provisional);
  });

  test('rf 超出 rfMin/rfMax 时 sizeStatus 为 provisional', () async {
    final appHome = await tempAppHome();
    final run = await analyzeWith(appHome);
    final curve = run.calibration!;
    final outside = run.bands.firstWhere(
      (band) => band.laneIndex == 3 && band.rf > curve.rfMax,
    );
    expect(outside.rf, greaterThan(curve.rfMax));
    expect(outside.sizeStatus, SizeStatus.provisional);
    expect(outside.sizeValue, isNotNull);
    expect(outside.statusReasons, contains('rf_outside_curve'));
    expect(
      run.bands
          .where((band) => band.laneIndex == 3 && band.rf < curve.rfMax)
          .single
          .sizeStatus,
      SizeStatus.ok,
    );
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
      final sum = bands.fold<double>(0, (sum, b) => sum + b.relativePercent!);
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
    expect(second.analysisId, endsWith('_v0.1_r0002'));
    final lines = (await File(
      path,
    ).readAsString()).split('\n').where((line) => line.isNotEmpty).toList();
    expect(lines.length, 1 + 2 * (1 + 3));
    expect(lines.where((line) => line.startsWith('run,')).length, 2);
    expect(lines.where((line) => line.startsWith('lane,')).length, 6);
    expect(
      lines.first,
      'record_kind,analysis_id,analyzed_at,project,batch,sample_id,lane_index,lane_role,algo_version,revision,params_snapshot_sha256,raw_file,raw_sha256_12,rf_start,rf_end,size_value,unit,size_status,peak_area_au,relative_percent,curve_a,curve_b,curve_r2,operator,band_count,notes',
    );
    expect(
      await File(
        p.join(batchDir(appHome), 'data', 'DATA_${base}_v0.1_r0002.json'),
      ).exists(),
      isTrue,
    );
  });
}
