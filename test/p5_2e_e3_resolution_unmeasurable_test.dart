@Timeout(Duration(minutes: 4))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/models/analysis_run.dart';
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

void main() {
  test('P5-2e E3 Q01：resolution=0 + RESOLUTION_UNMEASURABLE，score 降至 72.699733，gate 仍 warn', () async {
    final run = await _runAuto('RAW_GT-LAB_Q01_20261228_090000.jpg');
    final quality = run.quality!;
    expect(quality.metrics['gel_short_side_px'], 696);
    expect(quality.components['resolution'], 0.0);
    expect(quality.score, closeTo(72.69973308414309, 1e-9));
    expect(quality.gateStatus, 'warn');
    final checks = quality.checks
        .where((check) => check.code == 'RESOLUTION_UNMEASURABLE')
        .toList();
    expect(checks, hasLength(1));
    final check = checks.single;
    expect(check.severity, 'warning');
    expect(check.passed, isFalse);
    expect(check.valueNumber, 0);
    expect(check.thresholdNumber, 0);
    expect(check.message, contains('geometry fallback'));
  });

  test('P5-2e E3 L04：resolution=0 + RESOLUTION_UNMEASURABLE，score 降至 38.019586，gate 仍 reject', () async {
    final run = await _runAuto('RAW_GT-LAB_L04_20261227_111500.jpg');
    final quality = run.quality!;
    expect(quality.metrics['gel_short_side_px'], 300);
    expect(quality.components['resolution'], 0.0);
    expect(quality.score, closeTo(38.01958629711443, 1e-9));
    expect(quality.gateStatus, 'reject');
    final checks = quality.checks
        .where((check) => check.code == 'RESOLUTION_UNMEASURABLE')
        .toList();
    expect(checks, hasLength(1));
    final check = checks.single;
    expect(check.severity, 'warning');
    expect(check.passed, isFalse);
    expect(check.valueNumber, 0);
    expect(check.thresholdNumber, 0);
    expect(check.message, contains('geometry fallback'));
    expect(
      quality.checks.where((c) => c.code == 'CONTRAST_VETO'),
      hasLength(1),
    );
  });
}
