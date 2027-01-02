import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/jcs.dart';
import 'package:gel_patrol/domain/manifest.dart';
import 'package:gel_patrol/domain/models/analysis_run.dart';
import 'package:gel_patrol/domain/models/band.dart';
import 'package:gel_patrol/domain/naming.dart';

import 'test_helpers.dart';

Future<AnalysisRun> makeRun() async {
  final appHome = await tempAppHome();
  final rawPath = rawPathForTest(appHome);
  return fakeProcessor(appHome).analyze(
    rawPath: rawPath,
    params: calibratedParams(),
    assignment: manualAssignment(),
    meta: sampleMeta(),
  );
}

void main() {
  test('AnalysisRun 序列化后 key 为蛇形命名', () async {
    final run = await makeRun();
    final json = run.toJson();
    final keyPattern = RegExp(r'^[a-z][a-z0-9_]*$');
    void visit(Object? value, String path) {
      if (value is Map) {
        for (final entry in value.entries) {
          final key = entry.key as String;
          // Parameter names are dotted by data-spec §3.1; only those record
          // keys are exempt from the snake_case naming check.
          if (path != r'$.parameters_snapshot.parameters') {
            expect(keyPattern.hasMatch(key), isTrue, reason: '$path.$key');
          }
          visit(entry.value, '$path.$key');
        }
      } else if (value is List) {
        for (var i = 0; i < value.length; i++) {
          visit(value[i], '$path[$i]');
        }
      }
    }

    visit(json, r'$');
    expect(json.keys, contains('analysis_id'));
    expect(json.keys, contains('overall_status'));
    expect(json.keys, contains('params_calibration_status'));
    expect(json['params_calibration_status'], 'calibrated');
    expect(json.keys, contains('assay_type'));
    expect(json.keys, contains('status_reasons'));
    expect(json.containsKey('analysisId'), isFalse);
    expect(json.containsKey('main_band_index'), isFalse);
  });

  test('bands 按 v0.4 5.7 分列 size_bp/size_kda 与 marker_value_bp/kda；不再写通用 size_value+unit', () async {
    final run = await makeRun();
    final json = run.toJson();
    final bands = (json['bands'] as List<Object?>).cast<Map<String, Object?>>();
    expect(bands, isNotEmpty);
    for (final band in bands) {
      expect(band.containsKey('size_bp'), isTrue);
      expect(band.containsKey('size_kda'), isTrue);
      expect(band.containsKey('marker_value_bp'), isTrue);
      expect(band.containsKey('marker_value_kda'), isTrue);
      expect(band.containsKey('size_value'), isFalse);
      expect(band.containsKey('unit'), isFalse);
      expect(band.containsKey('marker_known_size'), isFalse);
      expect(
        (band['size_bp'] != null ? 1 : 0) + (band['size_kda'] != null ? 1 : 0),
        lessThanOrEqualTo(1),
      );
      if (band['size_bp'] != null) {
        expect(band['size_bp'], greaterThan(0));
        expect(band['size_kda'], isNull);
      }
      if (band['size_kda'] != null) {
        expect(band['size_kda'], greaterThan(0));
        expect(band['size_bp'], isNull);
      }
      if (band['marker_value_bp'] != null) {
        expect(band['marker_value_kda'], isNull);
        expect(band['size_bp'], isNull);
        expect(band['size_kda'], isNull);
      }
      if (band['marker_value_kda'] != null) {
        expect(band['marker_value_bp'], isNull);
        expect(band['size_bp'], isNull);
        expect(band['size_kda'], isNull);
      }
    }
    expect(json['size_unit'], 'bp');
    expect(json.containsKey('unit'), isFalse);
  });

  test('json 往返后数值按最短往返表示等价，不做六位定点截断', () async {
    final run = await makeRun();
    final encoded = jsonEncode(run.toJson());
    final decoded = jsonDecode(encoded) as Map<String, Object?>;
    final restored = AnalysisRun.fromJson(decoded);
    expect(restored.toJson()['analysis_id'], run.analysisId);
    expect(restored.revision, run.revision);
    expect(restored.bands.length, run.bands.length);
    for (var i = 0; i < run.bands.length; i++) {
      final a = run.bands[i];
      final b = restored.bands[i];
      expect(b.yCenter, a.yCenter);
      expect(b.rf, a.rf);
      expect(b.areaAu, a.areaAu);
      expect(b.peakHeight, a.peakHeight);
      if (a.sizeValue == null) {
        expect(b.sizeValue, isNull);
      } else {
        expect(b.sizeValue, a.sizeValue);
        expect(encoded, contains(a.sizeValue.toString()));
      }
      if (a.relativePercent == null) {
        expect(b.relativePercent, isNull);
      } else {
        expect(b.relativePercent, a.relativePercent);
      }
      expect(b.sizeStatus, a.sizeStatus);
      expect(b.quantStatus, a.quantStatus);
    }
    expect(restored.calibration!.r2, run.calibration!.r2);
    expect(restored.calibration!.fitStatus, run.calibration!.fitStatus);
    expect(restored.paramsCalibrationStatus, run.paramsCalibrationStatus);
    expect(
      restored.lanes.map((lane) => lane.mainBandId).toList(),
      run.lanes.map((lane) => lane.mainBandId).toList(),
    );
    final encodedBand = (decoded['bands'] as List<Object?>)
        .cast<Map<String, Object?>>()
        .firstWhere((band) => band['size_bp'] != null);
    final encodedSize = encodedBand['size_bp'] as num;
    expect(encodedSize.toString(), isNot(encodedSize.toStringAsFixed(6)));
  });

  test('null 字段被保留为 null 而不是 0', () async {
    final run = await makeRun();
    final decoded =
        jsonDecode(jsonEncode(run.toJson())) as Map<String, Object?>;
    final bands = (decoded['bands'] as List<Object?>)
        .cast<Map<String, Object?>>();
    final markerBand = bands.firstWhere((band) => band['marker_value_bp'] != null);
    expect(markerBand.containsKey('size_bp'), isTrue);
    expect(markerBand.containsKey('size_kda'), isTrue);
    expect(markerBand['size_bp'], isNull);
    expect(markerBand['size_kda'], isNull);
    expect(markerBand['marker_value_bp'], greaterThan(0));
    expect(markerBand['marker_value_kda'], isNull);
    expect(markerBand.containsKey('relative_percent'), isTrue);
    expect(markerBand['relative_percent'], isNull);
    final lanes = (decoded['lanes'] as List<Object?>)
        .cast<Map<String, Object?>>();
    expect(lanes.first.containsKey('sample_id'), isTrue);
    expect(lanes.first['sample_id'], isNull);
  });

  test('quality.checks[].severity 必须属于 v0.4 枚举 info / warning / error', () async {
    final run = await makeRun();
    final json = run.toJson();
    final quality = json['quality'] as Map<String, Object?>;
    final checks = (quality['checks'] as List<Object?>)
        .cast<Map<String, Object?>>();
    expect(checks, isNotEmpty);
    for (final check in checks) {
      expect(
        check['severity'],
        isIn(<Object?>['info', 'warning', 'error']),
        reason: 'check ${check['code']} severity=${check['severity']}',
      );
    }
  });

  test('warnings[].module 与 severity 必须属于 v0.4 枚举', () async {
    final run = await makeRun();
    final json = run.toJson();
    final warnings = ((json['warnings'] as List<Object?>?) ?? const <Object?>[])
        .cast<Map<String, Object?>>();
    for (final warning in warnings) {
      expect(
        warning['module'],
        isIn(<Object?>[
          'quality',
          'geometry',
          'lane',
          'band',
          'rf',
          'calibration',
          'quantification',
          'edit',
        ]),
        reason: 'warning ${warning['code']} module=${warning['module']}',
      );
      expect(
        warning['severity'],
        isIn(<Object?>['info', 'warning', 'error']),
        reason: 'warning ${warning['code']} severity=${warning['severity']}',
      );
    }
  });

  test('根对象仅输出 v0.4 规范键，7 个历史别名不再序列化', () async {
    final run = await makeRun();
    final json = run.toJson();
    for (final legacy in <String>[
      'algo_version',
      'analyzed_at',
      'project',
      'batch',
      'raw_file',
      'raw_sha256_12',
      'unit',
    ]) {
      expect(json.containsKey(legacy), isFalse, reason: legacy);
    }
    expect(json['algorithm_version'], run.algoVersion);
    expect(json['created_at'], run.analyzedAt);
    expect(json['project_code'], run.project);
    expect(json['batch_id'], run.batch);
    final rawImage = (json['raw_image'] as Map).cast<String, Object?>();
    expect(rawImage['file_name'], run.rawFile);
    expect((rawImage['sha256'] as String).substring(0, 12), run.rawSha25612);
    expect(json['size_unit'], run.unit);
  });

  test('fromJson 旧键优先、新键回退；新旧皆缺明确报错', () async {
    final run = await makeRun();
    final base = run.toJson();

    // (a) 新键回退：旧键已不在 toJson 输出中。
    final restored = AnalysisRun.fromJson(Map<String, Object?>.from(base));
    expect(restored.analyzedAt, run.analyzedAt);
    expect(restored.project, run.project);
    expect(restored.batch, run.batch);
    expect(restored.algoVersion, run.algoVersion);
    expect(restored.rawFile, run.rawFile);
    expect(restored.rawSha25612, run.rawSha25612);
    expect(restored.unit, run.unit);

    // (b) 旧键优先：保留新键的同时写回可区分的旧值。
    final legacy = Map<String, Object?>.from(base)
      ..['analyzed_at'] = '2025-01-02T03:04:05+08:00'
      ..['project'] = 'OLD'
      ..['batch'] = 'OLD_B'
      ..['algo_version'] = '0.0'
      ..['raw_file'] = 'OLD.png'
      ..['raw_sha256_12'] = '000000000000'
      ..['unit'] = 'kda';
    final old = AnalysisRun.fromJson(legacy);
    expect(old.analyzedAt, '2025-01-02T03:04:05+08:00');
    expect(old.project, 'OLD');
    expect(old.batch, 'OLD_B');
    expect(old.algoVersion, '0.0');
    expect(old.rawFile, 'OLD.png');
    expect(old.rawSha25612, '000000000000');
    expect(old.unit, 'kda');
    expect(old.baseName, 'OLD');

    // (c) 新旧皆缺必须抛错。
    for (final pair in <(String, String)>[
      ('analyzed_at', 'created_at'),
      ('project', 'project_code'),
      ('batch', 'batch_id'),
      ('algo_version', 'algorithm_version'),
      ('raw_file', 'raw_image'),
      ('raw_sha256_12', 'raw_image'),
      ('unit', 'size_unit'),
    ]) {
      final missing = Map<String, Object?>.from(base)
        ..remove(pair.$1)
        ..remove(pair.$2);
      expect(
        () => AnalysisRun.fromJson(missing),
        throwsFormatException,
        reason: '${pair.$1}/${pair.$2}',
      );
    }
    final noFileName = Map<String, Object?>.from(base);
    noFileName['raw_image'] = Map<String, Object?>.from(
      (base['raw_image'] as Map).cast<String, Object?>(),
    )..remove('file_name');
    expect(() => AnalysisRun.fromJson(noFileName), throwsFormatException);
    final noSha = Map<String, Object?>.from(base);
    noSha['raw_image'] = Map<String, Object?>.from(
      (base['raw_image'] as Map).cast<String, Object?>(),
    )..remove('sha256');
    expect(() => AnalysisRun.fromJson(noSha), throwsFormatException);
  });

  test('P5-2k DATA 根只输出 parameters_snapshot_sha256，且等于 JCS(snapshot) 与 manifest 第8列', () async {
    final run = await makeRun();
    final json = run.toJson();
    expect(json.containsKey('params_snapshot_sha256'), isFalse);
    final sha = json['parameters_snapshot_sha256'] as String;
    expect(sha, run.paramsSnapshotSha256);
    expect(sha, matches(RegExp(r'^[0-9a-f]{64}$')));
    expect(sha, jcsSha256(json['parameters_snapshot']));
    expect(ManifestProjector.runRow(run)[7], sha);
    final snapshot = json['parameters_snapshot'] as Map<String, Object?>;
    expect(snapshot['config_sha256'], hasLength(64));
    expect(snapshot['ladder_library_sha256'], hasLength(64));
  });

  test('P5-2k fromJson：parameters_snapshot_sha256 优先，旧 params_snapshot_sha256 回退，皆缺抛错', () async {
    final run = await makeRun();
    final base = run.toJson();
    final newValue = base['parameters_snapshot_sha256'] as String;

    final both = Map<String, Object?>.from(base)
      ..['params_snapshot_sha256'] = 'legacy-value';
    expect(AnalysisRun.fromJson(both).paramsSnapshotSha256, newValue);

    final legacy = Map<String, Object?>.from(base)
      ..remove('parameters_snapshot_sha256')
      ..['params_snapshot_sha256'] = '0123456789abcdef';
    expect(
      AnalysisRun.fromJson(legacy).paramsSnapshotSha256,
      '0123456789abcdef',
    );

    final missing = Map<String, Object?>.from(base)
      ..remove('parameters_snapshot_sha256');
    expect(() => AnalysisRun.fromJson(missing), throwsFormatException);
  });

  test('P5-2l fromJson 兼容旧根 main_band_index：仅当 lane 缺 main_band_id 时回填 band_id', () async {
    final run = await makeRun();
    final base = run.toJson();
    final rawLanes = (base['lanes'] as List<Object?>)
        .cast<Map<String, Object?>>();
    final legacyLanes = <Map<String, Object?>>[];
    final legacyMain = <Map<String, Object?>>[];
    for (final lane in run.lanes) {
      final raw = Map<String, Object?>.from(rawLanes[lane.index - 1])
        ..remove('main_band_id');
      legacyLanes.add(raw);
      final laneBands = run.bandsForLane(lane.index);
      final index = lane.mainBandId == null
          ? null
          : laneBands.indexWhere((band) => band.bandId == lane.mainBandId);
      legacyMain.add(<String, Object?>{
        'lane_index': lane.index,
        'band_index': index == null || index < 0 ? null : index,
      });
    }
    final legacy = <String, Object?>{
      ...base,
      'lanes': legacyLanes,
      'main_band_index': legacyMain,
    };
    final restored = AnalysisRun.fromJson(legacy);
    for (var i = 0; i < run.lanes.length; i++) {
      expect(
        restored.lanes[i].mainBandId,
        run.lanes[i].mainBandId,
        reason: run.lanes[i].laneId,
      );
    }
    expect(restored.toJson().containsKey('main_band_index'), isFalse);
  });


  test('P5-2l main_band_id 空串非法：fromJson 抛 FormatException，旧 main_band_index 不绕过', () async {
    final run = await makeRun();
    final base = run.toJson();
    final lanes = (base['lanes'] as List<Object?>)
        .cast<Map<String, Object?>>();
    final sampleIndex = lanes.indexWhere((lane) => lane['role'] == 'sample');
    expect(sampleIndex, greaterThanOrEqualTo(0));
    final badLanes = <Map<String, Object?>>[
      for (final lane in lanes) Map<String, Object?>.from(lane),
    ];
    badLanes[sampleIndex]['main_band_id'] = '';
    final bad = <String, Object?>{
      ...base,
      'lanes': badLanes,
      'main_band_index': <Map<String, Object?>>[
        <String, Object?>{
          'lane_index': sampleIndex + 1,
          'band_index': 0,
        },
      ],
    };
    expect(() => AnalysisRun.fromJson(bad), throwsFormatException);
  });


  test('P5-2n band 新输出不含 lane_index，旧 lane_index 优先且新引用可回退', () async {
    final run = await makeRun();
    final jsonBands = (run.toJson()['bands'] as List<Object?>)
        .cast<Map<String, Object?>>();
    expect(jsonBands, isNotEmpty);
    for (final band in jsonBands) {
      expect(band.containsKey('lane_index'), isFalse);
      expect(band['lane_id'], isA<String>());
      expect(band['lane_id'] as String, isNotEmpty);
      expect(band['band_id'], isA<String>());
    }

    final base = Map<String, Object?>.from(jsonBands.first);
    final legacy = Map<String, Object?>.from(base)..['lane_index'] = 7;
    final fromLegacy = Band.fromJson(legacy);
    expect(fromLegacy.laneIndex, 7);
    expect(fromLegacy.toJson().containsKey('lane_index'), isFalse);

    final fromLaneId = Band.fromJson(Map<String, Object?>.from(base));
    expect(
      fromLaneId.laneIndex,
      FileNaming.laneIndexFromRef(base['lane_id'] as String?),
    );
    final onlyBandId = Map<String, Object?>.from(base)..remove('lane_id');
    final fromBandId = Band.fromJson(onlyBandId);
    expect(
      fromBandId.laneIndex,
      FileNaming.laneIndexFromRef(base['band_id'] as String?),
    );
    expect(fromBandId.laneId, isNotEmpty);

    final noRefs = Map<String, Object?>.from(base)
      ..remove('lane_id')
      ..remove('band_id');
    expect(() => Band.fromJson(noRefs), throwsFormatException);
    final badLane = Map<String, Object?>.from(base)
      ..['lane_id'] = 'X01'
      ..remove('band_id');
    expect(() => Band.fromJson(badLane), throwsFormatException);
    final badBand = Map<String, Object?>.from(base)
      ..remove('lane_id')
      ..['band_id'] = 'L0';
    expect(() => Band.fromJson(badBand), throwsFormatException);
  });

  test('P5-2n FileNaming.laneIndexFromRef 解析 lane_id/band_id 与非法引用', () {
    expect(FileNaming.laneIndexFromRef('L01'), 1);
    expect(FileNaming.laneIndexFromRef('L10'), 10);
    expect(FileNaming.laneIndexFromRef('L001'), 1);
    expect(FileNaming.laneIndexFromRef('L01_B02'), 1);
    expect(FileNaming.laneIndexFromRef(null), isNull);
    expect(FileNaming.laneIndexFromRef('X1'), isNull);
    expect(FileNaming.laneIndexFromRef('L0'), isNull);
  });


  test('P5-2o peak_height_gray8 读取兼容：新名优先/旧名回退/显式 null 不回退', () async {
    final run = await makeRun();
    final base = Map<String, Object?>.from(
      (run.toJson()['bands'] as List<Object?>).first as Map,
    );

    final newOnly = Map<String, Object?>.from(base)
      ..remove('peak_height')
      ..['peak_height_gray8'] = 77.5;
    final parsedNew = Band.fromJson(newOnly);
    expect(parsedNew.peakHeight, 77.5);
    expect(parsedNew.toJson().containsKey('peak_height_gray8'), isFalse);
    expect(parsedNew.toJson()['peak_height'], 77.5);

    final both = Map<String, Object?>.from(base)
      ..['peak_height_gray8'] = 88.5
      ..['peak_height'] = 11.0;
    expect(Band.fromJson(both).peakHeight, 88.5);

    final oldOnly = Map<String, Object?>.from(base)
      ..remove('peak_height_gray8')
      ..['peak_height'] = 55.5;
    expect(Band.fromJson(oldOnly).peakHeight, 55.5);

    final explicitNull = Map<String, Object?>.from(base)
      ..['peak_height_gray8'] = null
      ..['peak_height'] = 99.5;
    expect(Band.fromJson(explicitNull).peakHeight, isNull);

    final bothMissing = Map<String, Object?>.from(base)
      ..remove('peak_height')
      ..remove('peak_height_gray8');
    expect(Band.fromJson(bothMissing).peakHeight, isNull);
  });


  test('P5-2o O4 marker_match_score 恒 null；s 字段由弧长投影提供且非空', () async {
    final run = await makeRun();
    final json = run.toJson();
    final lanes = (json['lanes'] as List<Object?>)
        .cast<Map<String, Object?>>();
    for (final lane in lanes) {
      expect(lane['marker_match_score'], isNull, reason: '${lane['lane_id']}');
    }
    final bands = (json['bands'] as List<Object?>)
        .cast<Map<String, Object?>>();
    for (final band in bands) {
      expect(band['center_s_px'], isA<num>());
      expect(band['integration_start_s_px'], isA<num>());
      expect(band['integration_end_s_px'], isA<num>());
      expect(band['migration_distance_px'], anyOf(isNull, isA<num>()));
    }
  });


  test('P5-2p 旧 JSON 缺 s_* 字段：当前 y 回退与显式值/显式 null 锁定', () async {
    final run = await makeRun();
    final base = Map<String, Object?>.from(
      (run.toJson()['bands'] as List<Object?>).first as Map,
    );
    final missing = Map<String, Object?>.from(base)
      ..remove('center_s_px')
      ..remove('integration_start_s_px')
      ..remove('integration_end_s_px')
      ..remove('migration_distance_px');
    final legacy = Band.fromJson(missing);
    expect(legacy.centerSPx, legacy.yCenter);
    expect(legacy.integrationStartSPx, legacy.yTop);
    expect(legacy.integrationEndSPx, legacy.yBottom);
    expect(legacy.migrationDistancePx, isNull);

    final rewritten = legacy.toJson();
    expect(rewritten['center_s_px'], legacy.yCenter);
    expect(rewritten['integration_start_s_px'], legacy.yTop);
    expect(rewritten['integration_end_s_px'], legacy.yBottom);

    final explicit = Map<String, Object?>.from(missing)
      ..['center_s_px'] = legacy.yCenter + 42.5
      ..['integration_start_s_px'] = legacy.yTop + 7.25
      ..['integration_end_s_px'] = legacy.yBottom - 3.5;
    final projected = Band.fromJson(explicit);
    expect(projected.centerSPx, legacy.yCenter + 42.5);
    expect(projected.integrationStartSPx, legacy.yTop + 7.25);
    expect(projected.integrationEndSPx, legacy.yBottom - 3.5);

    final explicitNull = Map<String, Object?>.from(missing)
      ..['center_s_px'] = null
      ..['integration_start_s_px'] = null
      ..['integration_end_s_px'] = null;
    final nullParsed = Band.fromJson(explicitNull);
    expect(nullParsed.centerSPx, legacy.yCenter);
    expect(nullParsed.integrationStartSPx, legacy.yTop);
    expect(nullParsed.integrationEndSPx, legacy.yBottom);
    expect(nullParsed.migrationDistancePx, isNull);
  });

}
