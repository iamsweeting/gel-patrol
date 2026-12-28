import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/models/analysis_run.dart';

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
          expect(keyPattern.hasMatch(key), isTrue, reason: '$path.$key');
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
    expect(json['main_band_index'], isA<List<Object?>>());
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
    expect(json['unit'], 'bp');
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
    expect(restored.mainBandIndexByLane, run.mainBandIndexByLane);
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
}
