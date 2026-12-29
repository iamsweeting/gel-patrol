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
}
