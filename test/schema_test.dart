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
    expect(json.keys, contains('status_reasons'));
    expect(json.containsKey('analysisId'), isFalse);
    expect(json['main_band_index'], isA<List<Object?>>());
  });

  test('单位出现在列名中（size_value + unit 成对出现，不得只有裸数字）', () async {
    final run = await makeRun();
    final json = run.toJson();
    final bands = (json['bands'] as List<Object?>).cast<Map<String, Object?>>();
    expect(bands, isNotEmpty);
    for (final band in bands) {
      expect(band.containsKey('size_value'), isTrue);
      expect(band.containsKey('unit'), isTrue);
      expect(band['unit'], anyOf('bp', 'kDa'));
      if (band['size_value'] != null) {
        expect(band['unit'], isNotNull);
        expect(band['size_value'], greaterThan(0));
      }
    }
    expect(json['unit'], 'bp');
  });

  test('json 往返后数值等价（6 位小数）', () async {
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
      expect(b.yCenter, closeTo(a.yCenter, 1e-6));
      expect(b.rf, closeTo(a.rf, 1e-6));
      expect(b.areaAu, closeTo(a.areaAu, 1e-6));
      expect(b.peakHeight, closeTo(a.peakHeight, 1e-6));
      if (a.sizeValue == null) {
        expect(b.sizeValue, isNull);
      } else {
        expect(b.sizeValue!, closeTo(a.sizeValue!, 1e-6));
      }
      if (a.relativePercent == null) {
        expect(b.relativePercent, isNull);
      } else {
        expect(b.relativePercent!, closeTo(a.relativePercent!, 1e-6));
      }
      expect(b.sizeStatus, a.sizeStatus);
    }
    expect(restored.calibration!.r2, closeTo(run.calibration!.r2, 1e-6));
    expect(restored.mainBandIndexByLane, run.mainBandIndexByLane);
  });

  test('null 字段被保留为 null 而不是 0', () async {
    final run = await makeRun();
    final decoded =
        jsonDecode(jsonEncode(run.toJson())) as Map<String, Object?>;
    final bands = (decoded['bands'] as List<Object?>)
        .cast<Map<String, Object?>>();
    final markerBand = bands.firstWhere((band) => band['size_value'] == null);
    expect(markerBand.containsKey('size_value'), isTrue);
    expect(markerBand['size_value'], isNull);
    expect(markerBand.containsKey('relative_percent'), isTrue);
    expect(markerBand['relative_percent'], isNull);
    final lanes = (decoded['lanes'] as List<Object?>)
        .cast<Map<String, Object?>>();
    expect(lanes.first.containsKey('sample_id'), isTrue);
    expect(lanes.first['sample_id'], isNull);
  });
}
