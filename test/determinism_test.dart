@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'p1_helpers.dart';
import 'p3_helpers.dart';
import 'test_helpers.dart';

void main() {
  test('L02 同图两次 analyze：除时间戳与修订字段外 DATA JSON 逐字节一致', () async {
    final homeA = await tempAppHome();
    final homeB = await tempAppHome();
    final runA = await analyzeRealFixture(
      l02,
      homeA,
      clock: () => DateTime(2026, 12, 27, 12, 0, 1),
    );
    final runB = await analyzeRealFixture(
      l02,
      homeB,
      clock: () => DateTime(2026, 12, 27, 12, 0, 2),
    );
    expect(runA.analyzedAt, isNot(runB.analyzedAt));
    expect(runA.revision, 1);
    expect(runB.revision, 1);
    expect(runA.analysisId, runB.analysisId);
    expect(runA.bandCount, runB.bandCount);
    expect(runA.laneCount, runB.laneCount);

    final textA = await File(dataJsonPath(homeA, runA)).readAsString();
    final textB = await File(dataJsonPath(homeB, runB)).readAsString();
    final normalizedA = textA.replaceAll(runA.analyzedAt, '<analysis_time>');
    final normalizedB = textB.replaceAll(runB.analyzedAt, '<analysis_time>');
    expect(normalizedA.length, normalizedB.length);
    expect(normalizedA, normalizedB);
    // The timestamp is the only differing content; paths/homes are not stored
    // in DATA by the writer, so no other normalisation is hidden here.
    expect(textA, isNot(textB));
  });

  test('L02 同图两次 analyze：band/lane 数值与校准结果逐项一致', () async {
    final homeA = await tempAppHome();
    final homeB = await tempAppHome();
    final runA = await analyzeRealFixture(l02, homeA, clock: () => DateTime(2026, 12, 27, 12, 1, 0));
    final runB = await analyzeRealFixture(l02, homeB, clock: () => DateTime(2026, 12, 27, 12, 2, 0));
    expect(runA.unit, runB.unit);
    expect(runA.calibration!.a, runB.calibration!.a);
    expect(runA.calibration!.b, runB.calibration!.b);
    expect(runA.calibration!.r2, runB.calibration!.r2);
    expect(runA.quality!.score, runB.quality!.score);
    expect(runA.quality!.gateStatus, runB.quality!.gateStatus);
    expect(runA.bands.length, runB.bands.length);
    for (var i = 0; i < runA.bands.length; i++) {
      final a = runA.bands[i];
      final b = runB.bands[i];
      expect(a.laneIndex, b.laneIndex);
      expect(a.yCenter, b.yCenter);
      expect(a.areaAu, b.areaAu);
      expect(a.peakHeight, b.peakHeight);
      expect(a.sizeValue, b.sizeValue);
      expect(a.sizeStatus, b.sizeStatus);
      expect(a.quantStatus, b.quantStatus);
      expect(a.relativePercent, b.relativePercent);
    }
  });
}
