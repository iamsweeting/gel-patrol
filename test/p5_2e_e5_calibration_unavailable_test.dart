@Timeout(Duration(minutes: 4))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/models/analysis_run.dart';
import 'package:gel_patrol/domain/models/calibration.dart';
import 'package:gel_patrol/domain/models/lane.dart';

import 'p1_helpers.dart';
import 'p3_helpers.dart';
import 'test_helpers.dart';

Future<AnalysisRun> _runAuto(String fileName) async {
  final home = await tempAppHome();
  return analyzeRealFixture(
    fileName,
    home,
    params: fixtureParams(),
    clock: realClock,
  );
}

List<Map<String, Object?>> _warnings(AnalysisRun run) =>
    (run.toJson()['warnings'] as List<Object?>).cast<Map<String, Object?>>();

void main() {
  test('P5-2e E5 N01：fit_status=rejected → CALIBRATION_UNAVAILABLE（含两条拒因 code），overall 仍 provisional', () async {
    final run = await _runAuto('RAW_GT-LAB_N01_20261228_090500.jpg');
    expect(run.calibration!.fitStatus, FitStatus.rejected);
    expect(run.overallStatus, LaneStatus.provisional);
    final matches = _warnings(run)
        .where((warning) => warning['code'] == 'CALIBRATION_UNAVAILABLE')
        .toList();
    expect(matches, hasLength(1));
    expect(matches.single['module'], 'calibration');
    expect(matches.single['severity'], 'warning');
    final message = matches.single['message'] as String;
    expect(message, contains('fit_status=rejected'));
    expect(message, contains('LADDER_TOP_BANDS_MISSING'));
    expect(message, contains('CALIBRATION_RF_SPAN_TOO_NARROW'));
  });

  test('P5-2e E5 fit_status=null/valid 不得写 CALIBRATION_UNAVAILABLE', () async {
    for (final entry in <(String, FitStatus?)>[
      ('RAW_GT-LAB_L04_20261227_111500.jpg', null),
      ('RAW_GT-LAB_N02_20261228_091000.jpg', FitStatus.valid),
      ('RAW_GT-LAB_Q01_20261228_090000.jpg', FitStatus.valid),
    ]) {
      final run = await _runAuto(entry.$1);
      expect(run.calibration?.fitStatus, entry.$2, reason: entry.$1);
      expect(run.overallStatus, LaneStatus.provisional, reason: entry.$1);
      expect(
        _warnings(run).any(
          (warning) => warning['code'] == 'CALIBRATION_UNAVAILABLE',
        ),
        isFalse,
        reason: entry.$1,
      );
    }
  });
}
