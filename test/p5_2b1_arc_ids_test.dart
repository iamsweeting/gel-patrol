import 'dart:math' as math;
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/arc_projection.dart';
import 'package:gel_patrol/domain/models/analysis_run.dart';
import 'package:gel_patrol/domain/models/band.dart';
import 'package:gel_patrol/domain/models/calibration.dart';
import 'package:gel_patrol/domain/models/lane.dart';
import 'package:gel_patrol/domain/naming.dart';

import 'test_helpers.dart';

Future<AnalysisRun> fakeRun(Directory home) {
  return fakeProcessor(home).analyze(
    rawPath: rawPathForTest(home),
    params: calibratedParams(),
    assignment: manualAssignment(),
    meta: sampleMeta(),
  );
}

void main() {
  test('P5-2b1 迁移：旧 DATA 的 a<0,b>0 交换为 a=截距,b=负斜率，fit_status 仍 valid 并记 migration warning', () async {
    final home = await tempAppHome();
    final run = await fakeRun(home);
    final json = run.toJson();
    final calibration = Map<String, Object?>.from(
      json['calibration'] as Map<Object?, Object?>,
    );
    final currentA = calibration['curve_a_log10_size'] as num;
    final currentB = calibration['curve_b_log10_size_per_rf'] as num;
    expect(currentA, greaterThan(0), reason: '新语义 a 是截距');
    expect(currentB, lessThan(0), reason: '新语义 b 是负斜率');

    // P5-2a 前的 DATA：a 存斜率（负），b 存截距（正），fit_status=valid。
    final legacy = <String, Object?>{
      'a': currentB,
      'b': currentA,
      'r2': calibration['curve_r2'],
      'n_points': calibration['n_anchors'],
      'unit': calibration['unit'],
      'rf_min': calibration['rf_min_anchor'],
      'rf_max': calibration['rf_max_anchor'],
      'fit_status': 'valid',
      'marker_lane_ids': calibration['marker_lane_ids'],
    };

    final direct = CalibrationCurve.fromJson(legacy);
    expect(direct.fitStatus, FitStatus.valid);
    expect(direct.a, closeTo(currentA.toDouble(), 1e-12));
    expect(direct.b, closeTo(currentB.toDouble(), 1e-12));
    expect(
      direct.migrationWarnings,
      contains(kCalibrationLegacyAbSwapped),
    );

    final legacyData = Map<String, Object?>.from(json)
      ..['calibration'] = legacy;
    final restored = AnalysisRun.fromJson(legacyData);
    expect(restored.calibration!.fitStatus, FitStatus.valid);
    expect(restored.calibration!.a, closeTo(currentA.toDouble(), 1e-12));
    expect(restored.calibration!.b, closeTo(currentB.toDouble(), 1e-12));
    expect(
      restored.calibration!.migrationWarnings,
      contains(kCalibrationLegacyAbSwapped),
    );

    // 当前语义的 DATA 不应被误判为旧数据。
    final current = CalibrationCurve.fromJson(calibration);
    expect(current.migrationWarnings, isEmpty);
    expect(current.fitStatus, FitStatus.valid);
    expect(current.a, closeTo(currentA.toDouble(), 1e-12));
    expect(current.b, closeTo(currentB.toDouble(), 1e-12));
  });

  test('P5-2b1 弧长投影：斜中心线的累计弧长为 s，Rf 用 (center_s-origin_s)/(front_s-origin_s)，不用 rectified y 直接相减', () {
    final lane = Lane(
      index: 1,
      xLeft: 0,
      xRight: 20,
      xCenter: 5,
      role: LaneRole.sample,
      sampleId: 'S1',
      bandCount: 1,
      frontSource: FrontSource.provisionalBottom,
      topRefY: 10,
      dyeFrontY: 50,
      centerlinePx: <List<double>>[
        <double>[5, 10],
        <double>[5, 30],
        <double>[8, 50],
      ],
    );
    final total = 20 + math.sqrt(409);
    expect(lane.totalArcLengthPx, closeTo(total, 1e-12));
    expect(lane.originSPx, closeTo(0, 1e-12));
    expect(lane.frontSPx, closeTo(total, 1e-12));
    expect(lane.originSource, OriginSource.auto);
    expect(lane.rfStatus, RfStatus.provisional);

    final band = Band(
      laneIndex: 1,
      yTop: 25,
      yBottom: 35,
      yCenter: 30,
      rf: null,
      areaAu: 10,
      peakHeight: 10,
      sizeValue: null,
      unit: 'bp',
      sizeStatus: SizeStatus.notCalculable,
      quantStatus: QuantStatus.valid,
      relativePercent: null,
    );
    final projected = projectBandArc(band, lane);
    expect(projected.centerSPx, closeTo(20, 1e-12));
    expect(projected.migrationDistancePx, closeTo(20, 1e-12));
    expect(projected.rfStatus, RfStatus.provisional);
    expect(projected.rf, closeTo(20 / total, 1e-12));
    // y 直减公式会得到 0.5；弧长公式不是 0.5，证明没有退化为 y 相减。
    final yOnlyRf = (30 - 10) / (50 - 10);
    expect((projected.rf! - yOnlyRf).abs(), greaterThan(1e-4));
    expect(projected.integrationStartSPx, closeTo(15, 1e-12));
    expect(
      projected.integrationEndSPx,
      closeTo(20 + (5 / 20) * math.sqrt(409), 1e-12),
    );
    expect(projected.integrationStartSPx, lessThan(projected.integrationEndSPx));
    expect(projected.integrationEndSPx, lessThanOrEqualTo(total));

    final json = projected.toJson();
    expect(json['center_s_px'], closeTo(20, 1e-12));
    expect(json['migration_distance_px'], closeTo(20, 1e-12));
    expect(json['rf_status'], 'provisional');
    expect(json['integration_start_s_px'], closeTo(15, 1e-12));
    expect(
      json['integration_end_s_px'],
      closeTo(projected.integrationEndSPx, 1e-12),
    );
  });

  test('P5-2b1 ID 外键：命名模块生成 lane_id/band_id，main_band_id 与 marker_lane_ids 全部落地且稳定', () async {
    expect(FileNaming.laneId(1), 'L01');
    expect(FileNaming.laneId(123), 'L123');
    expect(FileNaming.bandId(laneIndex: 2, bandOrdinal: 3), 'L02_B03');
    expect(FileNaming.bandIdForLane(laneId: 'L03', bandOrdinal: 10), 'L03_B10');
    expect(FileNaming.laneIdPattern.hasMatch('L01'), isTrue);
    expect(FileNaming.bandIdPattern.hasMatch('L02_B03'), isTrue);

    final home = await tempAppHome();
    final run = await fakeRun(home);
    expect(run.lanes.map((lane) => lane.laneId).toList(), <String>[
      'L01',
      'L02',
      'L03',
    ]);
    final bandIds = run.bands.map((band) => band.bandId).toList();
    expect(bandIds.toSet().length, bandIds.length, reason: 'band_id 修订内唯一');
    for (final band in run.bands) {
      expect(band.laneId, FileNaming.laneId(band.laneIndex));
      expect(band.bandId, startsWith('${band.laneId}_B'));
      expect(FileNaming.bandIdPattern.hasMatch(band.bandId), isTrue);
    }
    for (final lane in run.lanes) {
      final laneBands = run.bandsForLane(lane.index).toList()
        ..sort((a, b) => a.yCenter.compareTo(b.yCenter));
      for (var i = 0; i < laneBands.length; i++) {
        expect(
          laneBands[i].bandId,
          '${lane.laneId}_B${(i + 1).toString().padLeft(2, '0')}',
        );
      }
      if (lane.role == LaneRole.sample) {
        final mainIndex = run.mainBandIndexByLane[lane.index];
        expect(mainIndex, isNotNull);
        expect(lane.mainBandId, run.bandsForLane(lane.index)[mainIndex!].bandId);
      } else {
        expect(lane.mainBandId, isNull);
      }
    }
    expect(run.calibration!.markerLaneIds, <String>['L01']);

    final json = run.toJson();
    final lanes = (json['lanes'] as List<Object?>)
        .cast<Map<String, Object?>>();
    final bands = (json['bands'] as List<Object?>)
        .cast<Map<String, Object?>>();
    for (var i = 0; i < lanes.length; i++) {
      expect(lanes[i]['lane_id'], run.lanes[i].laneId);
      expect(lanes[i]['main_band_id'], run.lanes[i].mainBandId);
    }
    for (var i = 0; i < bands.length; i++) {
      expect(bands[i]['band_id'], run.bands[i].bandId);
      expect(bands[i]['lane_id'], run.bands[i].laneId);
    }
    expect(
      (json['calibration'] as Map<String, Object?>)['marker_lane_ids'],
      <String>['L01'],
    );

    // 同一输入再次分析（不同 appHome）生成同样的 ID，无随机/时间成分。
    final otherHome = await tempAppHome();
    final again = await fakeRun(otherHome);
    expect(
      again.lanes.map((lane) => lane.laneId).toList(),
      run.lanes.map((lane) => lane.laneId).toList(),
    );
    expect(
      again.bands.map((band) => band.bandId).toList(),
      run.bands.map((band) => band.bandId).toList(),
    );
  });
}
