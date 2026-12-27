import 'dart:io';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/ladders.dart';
import 'package:gel_patrol/domain/models/analysis_run.dart';
import 'package:gel_patrol/domain/models/band.dart';
import 'package:gel_patrol/domain/models/lane.dart';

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
  test('P5-2b2 ladder_definition_sha256：固定整数/null rung 定义按 JCS 得固定 64 hex 常量', () {
    final fixed = LadderDefinition(
      id: 'fixed_ladder_v1',
      name: 'display name does not enter the hash',
      unit: 'bp',
      minAnchors: 1,
      bandsTopToBottom: const <double?>[1000, null, 100],
    );
    expect(fixed.toSemanticJson(), <String, Object?>{
      'bands_top_to_bottom': <Object?>[1000, null, 100],
      'id': 'fixed_ladder_v1',
      'unit': 'bp',
    });
    expect(
      fixed.definitionSha256,
      '95810defb4d68e9d5df36b88fa6d32c146a74150ce2b71cb63d73ba573e4f96e',
    );
    expect(
      RegExp(r'^[0-9a-f]{64}$').hasMatch(fixed.definitionSha256),
      isTrue,
    );
    final renamed = LadderDefinition(
      id: 'fixed_ladder_v1',
      name: 'another display name',
      unit: 'bp',
      minAnchors: 1,
      bandsTopToBottom: const <double?>[1000, null, 100],
    );
    expect(renamed.definitionSha256, fixed.definitionSha256);
  });

  test('P5-2b2 中心线必填：centerline_px 缺失或点数<2 构造抛错，且不产出任何 DATA', () async {
    final sourceHome = await tempAppHome();
    final sourceRun = await fakeRun(sourceHome);
    final validLaneJson = Map<String, Object?>.from(
      (sourceRun.toJson()['lanes'] as List<Object?>).first
          as Map<Object?, Object?>,
    );

    final missing = Map<String, Object?>.from(validLaneJson)
      ..remove('centerline_px');
    expect(() => Lane.fromJson(missing), throwsA(isA<FormatException>()));
    expect(
      () => Lane(
        index: 1,
        xLeft: 0,
        xRight: 80,
        xCenter: 40,
        role: LaneRole.sample,
        sampleId: 'S1',
        bandCount: 0,
        centerlinePx: <List<double>>[
          <double>[40, 0],
        ],
      ),
      throwsA(isA<ArgumentError>()),
    );

    // Whole-DATA read with missing geometry fails before any result can exist.
    final dataJson = sourceRun.toJson();
    final lanes = (dataJson['lanes'] as List<Object?>)
        .cast<Map<String, Object?>>();
    lanes.first.remove('centerline_px');
    final emptyHome = await Directory.systemTemp.createTemp(
      'gp_p5b2_no_data_',
    );
    addTearDown(() async {
      if (await emptyHome.exists()) await emptyHome.delete(recursive: true);
    });
    expect(
      () => AnalysisRun.fromJson(dataJson),
      throwsA(isA<FormatException>()),
    );
    expect(emptyHome.listSync(), isEmpty);
    expect(
      emptyHome
          .listSync(recursive: true)
          .where((entity) => entity.path.contains('DATA_')),
      isEmpty,
    );
  });

  test('P5-2b2 fake 完整 calibration：anchors 长度==n_anchors，band_id 外键 matched，assigned_size 互斥', () async {
    final home = await tempAppHome();
    final run = await fakeRun(home);
    final calibration = run.calibration!;
    expect(calibration.fitMethod, 'ols');
    expect(calibration.ladderId, isNotEmpty);
    expect(calibration.ladderName, isNotEmpty);
    expect(
      RegExp(r'^[0-9a-f]{64}$').hasMatch(calibration.ladderDefinitionSha256),
      isTrue,
    );
    expect(calibration.markerLaneIds, <String>['L01']);
    expect(calibration.rfBasisStatus, 'valid');
    expect(calibration.extrapolationMarginRf, closeTo(0.05, 1e-12));
    expect(calibration.anchors.length, calibration.nAnchors);
    expect(calibration.anchors.length, calibration.nPoints);
    expect(calibration.anchors, isNotEmpty);
    expect(calibration.rmseLog10Size, isNotNull);
    expect(calibration.rmseLog10Size!, greaterThanOrEqualTo(0));
    final bandsById = <String, Band>{
      for (final band in run.bands) band.bandId: band,
    };
    for (final anchor in calibration.anchors) {
      final band = bandsById[anchor.bandId];
      expect(band, isNotNull);
      expect(band!.markerMatchStatus, MarkerMatchStatus.matched);
      expect(anchor.laneId, band.laneId);
      expect(anchor.rf, closeTo(band.rf!, 1e-12));
      expect(
        (anchor.assignedSizeBp != null ? 1 : 0) +
            (anchor.assignedSizeKda != null ? 1 : 0),
        1,
      );
      final size = anchor.assignedSizeBp ?? anchor.assignedSizeKda!;
      expect(anchor.log10Size, closeTo(math.log(size) / math.ln10, 1e-12));
      expect(
        anchor.residualLog10Size,
        closeTo(
          anchor.log10Size - (calibration.a + calibration.b * anchor.rf),
          1e-12,
        ),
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
      'unit',
    });
    final anchorsJson = (calibrationJson['anchors'] as List<Object?>)
        .cast<Map<String, Object?>>();
    expect(anchorsJson.length, calibrationJson['n_anchors']);
    for (final anchor in anchorsJson) {
      expect(anchor.keys.toSet(), <String>{
        'band_id',
        'lane_id',
        'assigned_size_bp',
        'assigned_size_kda',
        'rf',
        'rf_status',
        'log10_size',
        'residual_log10_size',
      });
    }
    // Round-trip keeps the canonical calibration object and its anchors.
    final restored = AnalysisRun.fromJson(
      jsonDecode(jsonEncode(json)) as Map<String, Object?>,
    );
    expect(restored.calibration!.anchors.length, calibration.anchors.length);
    expect(restored.calibration!.ladderId, calibration.ladderId);
    expect(restored.calibration!.toJson()['anchors'], anchorsJson);
  });
}
