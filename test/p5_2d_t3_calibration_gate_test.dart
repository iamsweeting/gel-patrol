@Timeout(Duration(minutes: 2))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/ladders.dart';
import 'package:gel_patrol/domain/models/analysis_run.dart';
import 'package:gel_patrol/domain/models/band.dart';
import 'package:gel_patrol/domain/models/calibration.dart';
import 'package:gel_patrol/domain/models/lane.dart';
import 'package:gel_patrol/processor/dart_gel_processor.dart';
import 'package:gel_patrol/processor/gel_processor.dart';

import 'p1_helpers.dart';
import 'test_helpers.dart';

const String _n01 = 'RAW_GT-LAB_N01_20261228_090500.jpg';
const String _n02 = 'RAW_GT-LAB_N02_20261228_091000.jpg';
const String _q01 = 'RAW_GT-LAB_Q01_20261228_090000.jpg';

Future<AnalysisRun> _analyzeAuto(String fileName) async {
  final home = await tempAppHome();
  final params = fixtureParams();
  final processor = DartGelProcessor(
    appHome: home.path,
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
      batch: '20261228_B001',
    ),
  );
}

List<Map<String, Object?>> _warnings(AnalysisRun run) =>
    (run.toJson()['warnings'] as List<Object?>).cast<Map<String, Object?>>();

void main() {
  test('P5-2d T3 首档连续缺失数口径：L01=0、L05=1、L03 不适用、N01=4', () {
    final byId = <String, LadderDefinition>{
      for (final ladder in kBuiltinLadders) ladder.id: ladder,
    };
    expect(
      byId['generuler_50bp']!.leadingMissingKnownBands(<double>[
        1000,
        600,
        500,
        400,
        300,
        200,
        150,
        100,
      ]),
      0,
    );
    expect(
      byId['prestained_protein_9']!.leadingMissingKnownBands(<double>[
        150,
        100,
        70,
        55,
        35,
        25,
        15,
        10,
      ]),
      1,
    );
    expect(
      byId['labxchange_protein_partial']!.leadingMissingKnownBands(<double>[
        50,
        37,
        25,
      ]),
      0,
    );
    expect(
      byId['generuler_50bp']!.leadingMissingKnownBands(<double>[
        600,
        500,
        400,
        300,
        250,
        200,
        150,
        100,
        50,
      ]),
      4,
    );
  });

  test('P5-2d T3 N01 auto：fit_status=rejected，两条 warning 均有，size_status 不得 valid', () async {
    final run = await _analyzeAuto(_n01);
    final curve = run.calibration!;
    expect(curve.fitStatus, FitStatus.rejected);
    final json = run.toJson();
    final calibrationJson = json['calibration'] as Map<String, Object?>;
    expect(calibrationJson['fit_status'], 'rejected');
    expect(curve.nAnchors, 9);
    final warnings = _warnings(run);
    for (final code in <String>[
      kLadderTopBandsMissing,
      kCalibrationRfSpanTooNarrow,
    ]) {
      final matches = warnings.where(
        (warning) =>
            warning['code'] == code &&
            warning['module'] == 'calibration' &&
            warning['severity'] == 'warning',
      );
      expect(matches, hasLength(1), reason: code);
    }
    final sampleIndexes = <int>{
      for (final lane in run.lanes)
        if (lane.role == LaneRole.sample) lane.index,
    };
    final sampleBands = <Band>[
      for (final band in run.bands)
        if (sampleIndexes.contains(band.laneIndex)) band,
    ];
    expect(sampleBands, isNotEmpty);
    expect(
      sampleBands.every(
        (band) => band.sizeStatus == SizeStatus.notCalculable,
      ),
      isTrue,
      reason: 'rejected curve must make sample sizes not_calculable',
    );
    expect(
      sampleBands.every(
        (band) => band.sizeStatus.wireName != 'valid',
      ),
      isTrue,
    );
    expect(
      run.bands.every((band) => band.sizeBp == null && band.sizeKda == null),
      isTrue,
      reason: 'rejected curve must not be used by size parsing',
    );
  });

  test('P5-2d T3 N02/Q01 auto：首档缺失 0、跨度足，仍 valid 且无门禁 warning', () async {
    for (final fileName in <String>[_n02, _q01]) {
      final run = await _analyzeAuto(fileName);
      final curve = run.calibration!;
      expect(curve.ladderId, 'generuler_50bp', reason: fileName);
      expect(curve.fitStatus, FitStatus.valid, reason: fileName);
      expect(curve.r2, greaterThanOrEqualTo(0.98), reason: fileName);
      final warnings = _warnings(run);
      expect(
        warnings.any(
          (warning) =>
              warning['code'] == kLadderTopBandsMissing ||
              warning['code'] == kCalibrationRfSpanTooNarrow,
        ),
        isFalse,
        reason: fileName,
      );
    }
  });
}
