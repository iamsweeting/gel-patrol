import 'dart:convert';
import 'dart:math' as math;
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/manifest.dart';
import 'package:gel_patrol/domain/models/analysis_run.dart';
import 'package:gel_patrol/domain/models/band.dart';
import 'package:gel_patrol/domain/models/calibration.dart';
import 'package:gel_patrol/domain/models/lane.dart';
import 'package:gel_patrol/domain/params.dart';
import 'package:gel_patrol/processor/dart_gel_processor.dart';
import 'package:gel_patrol/processor/gel_processor.dart';
import 'package:gel_patrol/processor/result_writer.dart';

import 'p1_helpers.dart';

final Map<String, AnalysisRun> _runs = <String, AnalysisRun>{};
late Directory _sharedHome;
late AnalysisParams _sharedParams;
var _batchSequence = 0;
var _analysisCallCount = 0;

Future<AnalysisRun> _analyzeOnce(String fileName, String assay) async {
  _analysisCallCount++;
  final params = _sharedParams;
  final batch = '20261228_B'
      '${(_batchSequence++).toString().padLeft(3, '0')}';
  final processor = DartGelProcessor(
    appHome: _sharedHome.path,
    params: params,
    clock: () => DateTime(2026, 12, 28, 9),
  );
  return processor.analyze(
    rawPath: rawFixturePath(fileName),
    params: params,
    assignment: LaneAssignment(roles: const <LaneRole>[]),
    meta: SampleMeta(
      project: 'GT-LAB',
      operator: 'op001',
      batch: batch,
      assay: assay,
    ),
  );
}

Future<AnalysisRun> _analyze(String fileName, String assay) async {
  final key = '$fileName|$assay';
  final cached = _runs[key];
  if (cached != null) return cached;
  final run = await _analyzeOnce(fileName, assay);
  _runs[key] = run;
  return run;
}

Future<void> _preload(Iterable<(String, String)> cases) async {
  await Future.wait(<Future<AnalysisRun>>[
    for (final (fileName, assay) in cases) _analyze(fileName, assay),
  ]);
}

List<String> _warningCodes(AnalysisRun run) => <String>[
  for (final warning
      in (run.toJson()['warnings'] as List<Object?>)
          .cast<Map<String, Object?>>())
    warning['code'] as String,
];


const Set<String> specLaneKeys = <String>{
  'lane_id', 'lane_index', 'role', 'role_source', 'sample_id',
  'sample_id_source', 'sample_id_status', 'marker_match_score',
  'left_x_px', 'right_x_px', 'centerline_px', 'origin_s_px', 'front_s_px',
  'origin_source', 'front_source', 'rf_status',
  'profile_s0_px', 'profile_step_px', 'profile_gray8_mean',
  'profile_background_gray8_mean', 'profile_net_gray8_mean',
  'band_count', 'area_au', 'main_band_id', 'rf_start', 'rf_end',
};
const Set<String> deferredLaneKeys = <String>{};

void main() {
  setUpAll(() {
    _sharedHome = Directory.systemTemp.createTempSync('gel_patrol_p5_2f_');
    _sharedParams = fixtureParams();
  });

  group('P5-2f 扩展三图身份', () {
    test('N01', () async {
      await _preload(<(String, String)>[(l01, 'auto'), (n01, 'auto')]);
    final n01Run = await _analyze(n01, extendedFixtureAssay[n01]!);
    expect(n01Run.laneCount, 3);
    final n01Widths = <double>[
      for (final lane in n01Run.lanes) lane.xRight - lane.xLeft,
    ];
    expect(n01Widths[0], closeTo(108.2, 1e-6));
    expect(n01Widths[1], closeTo(106.7, 1e-6));
    expect(n01Widths[2], closeTo(116.7, 1e-6));
    expect(n01Widths.every((width) => width >= 40), isTrue);
    expect(n01Run.bandCount, 15);
    expect(n01Run.calibration!.fitStatus, FitStatus.rejected);
    final n01Codes = _warningCodes(n01Run);
    for (final code in <String>[
      'LANE_TOO_NARROW',
      'CALIBRATION_UNAVAILABLE',
      'LADDER_TOP_BANDS_MISSING',
      'CALIBRATION_RF_SPAN_TOO_NARROW',
      'ASSAY_INFERRED_FROM_LADDER',
    ]) {
      expect(n01Codes, contains(code), reason: 'N01 must contain $code');
    }
    expect(n01Codes, isNot(contains('LANE_WIDTH_OUTLIER')));
    expect(n01Codes, isNot(contains('CONTRAST_VETO')));
    expect(n01Run.overallStatus, LaneStatus.provisional);
    expect(n01Run.quality!.gateStatus, 'warn');
    final n01ContrastVetoes = n01Run.quality!.checks
        .where((check) => check.code == 'CONTRAST_VETO')
        .toList();
    expect(n01ContrastVetoes, hasLength(1));
    expect(n01ContrastVetoes.single.severity, 'warning');
    expect(n01ContrastVetoes.single.passed, isFalse);
    expect(
      n01ContrastVetoes.single.valueNumber,
      closeTo(59.80693449559183, 1e-12),
    );
    expect(n01ContrastVetoes.single.thresholdNumber, 70);
    expect(
      n01Run.bands.every((band) => band.sizeStatus.wireName != 'valid'),
      isTrue,
    );

    });

    test('N02（protein + auto）', () async {
      await _preload(<(String, String)>[
        (n02, 'protein'),
        (n02, 'auto'),
        (l02, 'auto'),
      ]);
    final n02ProteinRun = await _analyze(
      n02,
      extendedFixtureAssay[n02]!,
    );
    expect(n02ProteinRun.assayType, 'protein_sds_page');
    expect(n02ProteinRun.unit, 'kda');
    expect(n02ProteinRun.laneCount, 8);
    expect(n02ProteinRun.bandCount, 70);
    expect(n02ProteinRun.calibration, isNull);
    expect(
      n02ProteinRun.bands.every(
        (band) => band.sizeBp == null && band.sizeKda == null,
      ),
      isTrue,
    );
    final n02ProteinCodes = _warningCodes(n02ProteinRun);
    expect(n02ProteinCodes, contains('LANE_SET_NO_MARKER'));
    for (final code in <String>[
      'LANE_WIDTH_OUTLIER',
      'LANE_TOO_NARROW',
      'ASSAY_INFERRED_FROM_LADDER',
      'ASSAY_UNRESOLVED',
      'CALIBRATION_UNAVAILABLE',
    ]) {
      expect(
        n02ProteinCodes,
        isNot(contains(code)),
        reason: 'N02 protein must not contain $code',
      );
    }
    expect(n02ProteinRun.quality!.gateStatus, 'warn');

    // N02 auto is the separate, explicitly ambiguous interpretation:
    // auto = 9 lanes/78 bands, while protein = raw 8 lanes/70 bands.
    final n02AutoRun = await _analyze(n02, 'auto');
    expect(n02AutoRun.laneCount, 9);
    expect(n02AutoRun.bandCount, 78);
    final n02AutoCalibration = n02AutoRun.calibration!;
    expect(n02AutoCalibration.ladderId, 'generuler_50bp');
    expect(n02AutoCalibration.fitStatus, FitStatus.valid);
    expect(n02AutoCalibration.nAnchors, 7);
    expect(n02AutoCalibration.r2, closeTo(0.9924002996937816, 1e-12));
    final n02AutoCodes = _warningCodes(n02AutoRun);
    expect(n02AutoCodes, contains('ASSAY_INFERRED_FROM_LADDER'));
    expect(n02AutoCodes, contains('LANE_WIDTH_OUTLIER'));
    final n02Outliers = (n02AutoRun.toJson()['warnings'] as List<Object?>)
        .cast<Map<String, Object?>>()
        .where((warning) => warning['code'] == 'LANE_WIDTH_OUTLIER')
        .toList();
    expect(n02Outliers, hasLength(1));
    expect(n02Outliers.single['lane_id'], 'L09');
    expect(n02Outliers.single['message'], contains('0.760'));
    expect(
      n02AutoRun.lanes[8].xRight - n02AutoRun.lanes[8].xLeft,
      closeTo(257.8, 1e-6),
    );
    if (n02AutoRun.bands.any((band) => band.sizeBp != null)) {
      expect(n02AutoCodes, contains('ASSAY_INFERRED_FROM_LADDER'));
    }

    });

    test('Q01', () async {
      await _preload(<(String, String)>[
        (q01, 'auto'),
        (l03, 'auto'),
        (l04, 'auto'),
        (l05, 'auto'),
      ]);
    final q01Run = await _analyze(q01, extendedFixtureAssay[q01]!);
    expect(q01Run.laneCount, 4);
    expect(q01Run.bandCount, 55);
    final q01Calibration = q01Run.calibration!;
    expect(q01Calibration.ladderId, 'generuler_50bp');
    expect(q01Calibration.fitStatus, FitStatus.valid);
    expect(q01Calibration.nAnchors, 10);
    expect(q01Calibration.r2, closeTo(0.9836101555977165, 1e-12));
    final q01Codes = _warningCodes(q01Run);
    expect(q01Codes, contains('LANE_WIDTH_OUTLIER'));
    expect(q01Codes, isNot(contains('LANE_TOO_NARROW')));
    expect(q01Codes, isNot(contains('CALIBRATION_UNAVAILABLE')));
    expect(q01Run.quality!.score, closeTo(72.69973308414309, 1e-9));
    expect(q01Run.quality!.gateStatus, 'warn');

    // lanes[].area_au 是 v0.5 §5.6 必需字段、§6.4 要求与各带合计一致，
    // 但 Lane.toJson 当前不输出该字段；本断言暂以 manifest lane 行等价替代，
    // 待 P5-2g 修复后改回 lanes[].area_au。
    final manifestRows = ManifestProjector.rowsFor(q01Run);
    final manifestLaneRows = manifestRows
        .where((row) => row[2] == 'lane')
        .toList();
    expect(manifestLaneRows, hasLength(q01Run.lanes.length));
    final areaColumn = kManifestColumns.indexOf('area_au');
    final laneIndexColumn = kManifestColumns.indexOf('lane_index');
    for (final lane in q01Run.lanes) {
      final laneRow = manifestLaneRows.firstWhere(
        (row) => int.parse(row[laneIndexColumn]) == lane.index,
      );
      final bandAreaSum = q01Run
          .bandsForLane(lane.index)
          .fold<double>(0.0, (sum, band) => sum + (band.areaAu ?? 0));
      expect(
        double.parse(laneRow[areaColumn]),
        closeTo(bandAreaSum, 1e-6),
        reason: '${lane.laneId} area_au manifest == bands sum',
      );
    }
    for (final lane in q01Run.lanes.where(
      (lane) => lane.role == LaneRole.sample,
    )) {
      final relativeSum = q01Run
          .bandsForLane(lane.index)
          .where((band) => band.areaAu != null)
          .fold<double>(
            0.0,
            (sum, band) => sum + (band.relativePercent ?? 0),
          );
      expect(relativeSum, closeTo(100, 1e-6), reason: lane.laneId);
    }
  });

  });

  test('P5-2f 八图 schema 全表', () async {
    expect(_analysisCallCount, 9);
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
    const requiredWarnings = <String, Set<String>>{
      n01: <String>{
        'LANE_TOO_NARROW',
        'CALIBRATION_UNAVAILABLE',
        'LADDER_TOP_BANDS_MISSING',
        'CALIBRATION_RF_SPAN_TOO_NARROW',
        'ASSAY_INFERRED_FROM_LADDER',
      },
      // N02's schema row uses the declared protein identity.
      n02: <String>{'LANE_SET_NO_MARKER'},
      q01: <String>{'LANE_WIDTH_OUTLIER'},
    };
    const forbiddenWarnings = <String, Set<String>>{
      n01: <String>{'LANE_WIDTH_OUTLIER', 'CONTRAST_VETO'},
      n02: <String>{
        'LANE_WIDTH_OUTLIER',
        'LANE_TOO_NARROW',
        'ASSAY_INFERRED_FROM_LADDER',
        'ASSAY_UNRESOLVED',
        'CALIBRATION_UNAVAILABLE',
        'CONTRAST_VETO',
      },
      q01: <String>{
        'LANE_TOO_NARROW',
        'CALIBRATION_UNAVAILABLE',
        'CONTRAST_VETO',
      },
    };
    const contrastVetoValues = <String, double>{
      n01: 59.80693449559183,
      l03: 64.1468479595547,
      l04: 69.78279753631843,
    };
    final all = <String>[...allFixtureRawNames, ...extendedFixtureRawNames];
    expect(all, hasLength(8));
    for (final fileName in all) {
      final assay = extendedFixtureAssay[fileName] ?? 'auto';
      final key = '$fileName|$assay';
      expect(
        _runs.containsKey(key),
        isTrue,
        reason: '$key must be preloaded by the identity Future.wait',
      );
      final run = _runs[key]!;
      final json = run.toJson();
      final warnings = (json['warnings'] as List<Object?>)
          .cast<Map<String, Object?>>();
      final checks = run.quality!.checks;
      expect(warnings, isNotEmpty, reason: fileName);
      for (final warning in warnings) {
        expect(
          allowedModules.contains(warning['module']),
          isTrue,
          reason: '$fileName warning ${warning['code']} '
              'module=${warning['module']}',
        );
        expect(
          allowedSeverities.contains(warning['severity']),
          isTrue,
          reason: '$fileName warning ${warning['code']} '
              'severity=${warning['severity']}',
        );
      }
      for (final check in checks) {
        expect(
          allowedSeverities.contains(check.severity),
          isTrue,
          reason: '$fileName check ${check.code} severity=${check.severity}',
        );
      }
      final warningCodes = <String>{
        for (final warning in warnings) warning['code'] as String,
      };
      final required = requiredWarnings[fileName];
      if (required != null) {
        expect(
          warningCodes.containsAll(required),
          isTrue,
          reason: '$fileName missing required warning: '
              '${required.difference(warningCodes)}',
        );
      }
      final forbidden = forbiddenWarnings[fileName] ?? const <String>{};
      expect(
        warningCodes.intersection(forbidden),
        isEmpty,
        reason: '$fileName forbidden warnings: '
            '${warningCodes.intersection(forbidden)}',
      );
      final vetoChecks = checks
          .where((check) => check.code == 'CONTRAST_VETO')
          .toList();
      final vetoValue = contrastVetoValues[fileName];
      if (vetoValue != null) {
        expect(
          warningCodes.contains('CONTRAST_VETO'),
          isFalse,
          reason: '$fileName CONTRAST_VETO belongs to quality.checks',
        );
        expect(vetoChecks, hasLength(1), reason: fileName);
        expect(vetoChecks.single.severity, 'warning', reason: fileName);
        expect(vetoChecks.single.passed, isFalse, reason: fileName);
        expect(
          vetoChecks.single.valueNumber,
          closeTo(vetoValue, 1e-12),
          reason: fileName,
        );
        expect(vetoChecks.single.thresholdNumber, 70.0, reason: fileName);
        expect(vetoChecks.single.valueNumber, closeTo(vetoValue, 1e-12));
      } else {
        expect(vetoChecks, isEmpty, reason: fileName);
      }
    }
    expect(_analysisCallCount, 9);
    for (final fileName in all) {
      final assay = extendedFixtureAssay[fileName] ?? 'auto';
      final run = _runs['$fileName|$assay']!;
      final warningCodes = (run.toJson()['warnings'] as List<Object?>)
          .cast<Map<String, Object?>>()
          .map((warning) => warning['code'] as String)
          .toList()
        ..sort();
      final checkCodes = (run.quality!.checks.map((check) => check.code))
          .toList()
        ..sort();
      final cal = run.calibration;
      stdout.writeln(
        'P5-2f schema row: $fileName assay=$assay '
        'lanes=${run.laneCount} bands=${run.bandCount} '
        'assay_type=${run.assayType} size_unit=${run.unit} '
        'overall=${run.overallStatus.wireName} '
        'score=${run.quality!.score} gate=${run.quality!.gateStatus} '
        'fit=${cal?.fitStatus.name ?? 'null'} '
        'ladder=${cal?.ladderId ?? 'null'} n=${cal?.nAnchors ?? 'null'} '
        'a=${cal?.a ?? 'null'} b=${cal?.b ?? 'null'} '
        'r2=${cal?.r2 ?? 'null'} '
        'warnings=${warningCodes.join('|')} '
        'checks=${checkCodes.join('|')}',
      );
    }
  });

  test('P5-2g 八图 lanes[] 规范对齐', () async {
    expect(_analysisCallCount, 9);
    final expectedKeys = specLaneKeys.difference(deferredLaneKeys);
    final all = <String>[...allFixtureRawNames, ...extendedFixtureRawNames];
    double? csvDouble(String text) => text.isEmpty ? null : double.parse(text);
    for (final fileName in all) {
      final assay = extendedFixtureAssay[fileName] ?? 'auto';
      final run = _runs['$fileName|$assay']!;
      final json = run.toJson();
      final lanesJson = (json['lanes'] as List<Object?>)
          .cast<Map<String, Object?>>();
      final csvRows = ResultWriter.encodeDataCsv(run)
          .split('\n')
          .where((line) => line.isNotEmpty)
          .map((line) => line.split(','))
          .toList();
      final header = csvRows.first;
      int col(String name) => header.indexOf(name);
      expect(lanesJson, hasLength(run.laneCount), reason: fileName);
      for (var i = 0; i < lanesJson.length; i++) {
        final lj = lanesJson[i];
        // T2: exactly specLaneKeys - deferredLaneKeys.
        expect(lj.length, expectedKeys.length, reason: '$fileName T2 length');
        expect(lj.keys.toSet().difference(expectedKeys), isEmpty,
            reason: '$fileName T2 extra keys');
        expect(expectedKeys.difference(lj.keys.toSet()), isEmpty,
            reason: '$fileName T2 missing keys');
        // P5-2g-2: diagnostic profile values on every lane (including markers).
        expect(lj['profile_s0_px'], 0.0, reason: '$fileName profile s0');
        expect(lj['profile_step_px'], 4.0, reason: '$fileName profile step');
        final profileGray = (lj['profile_gray8_mean'] as List<Object?>)
            .cast<num>().map((v) => v.toDouble()).toList();
        final profileBg =
            (lj['profile_background_gray8_mean'] as List<Object?>)
                .cast<num>().map((v) => v.toDouble()).toList();
        final profileNet = (lj['profile_net_gray8_mean'] as List<Object?>)
            .cast<num>().map((v) => v.toDouble()).toList();
        expect(profileGray.length, greaterThanOrEqualTo(1), reason: fileName);
        expect(profileBg.length, profileGray.length, reason: fileName);
        expect(profileNet.length, profileGray.length, reason: fileName);
        for (var pi = 0; pi < profileGray.length; pi++) {
          expect(profileGray[pi], inInclusiveRange(-1e-9, 255 + 1e-9));
          expect(profileBg[pi], inInclusiveRange(-1e-9, 255 + 1e-9));
          expect(profileNet[pi], closeTo(profileGray[pi] - profileBg[pi], 1e-9));
        }
        final points = (lj['centerline_px'] as List<Object?>)
            .cast<List<Object?>>();
        var arcLength = 0.0;
        for (var pi = 1; pi < points.length; pi++) {
          final dx = (points[pi][0] as num).toDouble() -
              (points[pi - 1][0] as num).toDouble();
          final dy = (points[pi][1] as num).toDouble() -
              (points[pi - 1][1] as num).toDouble();
          arcLength += math.sqrt(dx * dx + dy * dy);
        }
        expect(profileGray.length, (arcLength / 4.0).floor() + 1,
            reason: '$fileName profile sample count');
        expect((profileGray.length - 1) * 4.0, lessThanOrEqualTo(arcLength));
        expect(profileGray.length * 4.0, greaterThan(arcLength));
        // T9: removed legacy keys are absent.
        for (final oldKey in <String>[
          'x_center_px', 'top_ref_y_px', 'dye_front_y_px', 'status_reasons',
          'index', 'x_left_px', 'x_right_px',
        ]) {
          expect(lj.containsKey(oldKey), isFalse,
              reason: '$fileName $oldKey must be absent');
        }
        // T5: contiguous lane_index.
        expect(lj['lane_index'], i + 1, reason: '$fileName T5');
        final row = csvRows[i + 1];
        expect(int.parse(row[col('lane_index')]), i + 1,
            reason: '$fileName T5 CSV');
        // T6/T7.
        expect(lj['role_source'], 'auto', reason: '$fileName T6');
        expect(lj['marker_match_score'], isNull,
            reason: '$fileName T7 GAP(P5-2c)');
        final lane = run.lanes.firstWhere((l) => l.index == i + 1);
        final laneBands = run.bandsForLane(lane.index);
        // T3: area_au.
        final area = (lj['area_au'] as num).toDouble();
        final bandArea = laneBands.fold<double>(
          0.0, (sum, band) => sum + (band.areaAu ?? 0.0));
        expect(area, closeTo(bandArea, 1e-9), reason: '$fileName T3 bands');
        expect(double.parse(row[col('area_au')]), closeTo(area, 1e-9),
            reason: '$fileName T3 CSV/manifest');
        // T4: rf_start/rf_end.
        final rfStart = (lj['rf_start'] as num?)?.toDouble();
        final rfEnd = (lj['rf_end'] as num?)?.toDouble();
        final eligible = laneBands
            .where((band) => band.rf != null &&
                band.rf!.isFinite &&
                (band.rfStatus == RfStatus.valid ||
                    band.rfStatus == RfStatus.provisional))
            .map((band) => band.rf!)
            .toList();
        if (eligible.isEmpty) {
          expect(rfStart, isNull, reason: '$fileName T4 start');
          expect(rfEnd, isNull, reason: '$fileName T4 end');
        } else {
          expect(rfStart, closeTo(eligible.reduce((a, b) => a < b ? a : b), 1e-9));
          expect(rfEnd, closeTo(eligible.reduce((a, b) => a > b ? a : b), 1e-9));
        }
        final csvRfStart = csvDouble(row[col('rf_start')]);
        final csvRfEnd = csvDouble(row[col('rf_end')]);
        if (rfStart == null) {
          expect(csvRfStart, isNull, reason: '$fileName T4 CSV start');
        } else {
          expect(csvRfStart, closeTo(rfStart, 1e-9), reason: '$fileName T4 CSV start');
        }
        if (rfEnd == null) {
          expect(csvRfEnd, isNull, reason: '$fileName T4 CSV end');
        } else {
          expect(csvRfEnd, closeTo(rfEnd, 1e-9), reason: '$fileName T4 CSV end');
        }
        // T8: round-trip lossless and byte-identical.
        final reloaded = Lane.fromJson(Map<String, Object?>.from(lj));
        expect(reloaded.xCenter, closeTo(lane.xCenter, 1e-12));
        expect(reloaded.topRefY, closeTo(lane.topRefY!, 1e-12));
        expect(reloaded.dyeFrontY, closeTo(lane.dyeFrontY!, 1e-12));
        expect(jsonEncode(reloaded.toJson()), jsonEncode(lane.toJson()),
            reason: '$fileName T8');
      }
    }
    expect(_analysisCallCount, 9);
  });

}
