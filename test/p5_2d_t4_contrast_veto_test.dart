@Timeout(Duration(minutes: 2))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/models/analysis_run.dart';
import 'package:gel_patrol/domain/models/lane.dart';
import 'package:gel_patrol/processor/dart_gel_processor.dart';
import 'package:gel_patrol/processor/gel_processor.dart';

import '../tools/metrics/analyze_batch.dart' as batch;
import 'p1_helpers.dart';
import 'test_helpers.dart';

const String _n01 = 'RAW_GT-LAB_N01_20261228_090500.jpg';

Future<AnalysisRun> _analyzeAuto() async {
  final home = await tempAppHome();
  final params = fixtureParams();
  final processor = DartGelProcessor(
    appHome: home.path,
    params: params,
    clock: () => DateTime(2026, 12, 28, 9),
  );
  return processor.analyze(
    rawPath: rawFixturePath(_n01),
    params: params,
    assignment: LaneAssignment(roles: const <LaneRole>[]),
    meta: SampleMeta(
      project: 'GT-LAB',
      operator: 'op001',
      batch: '20261228_B001',
    ),
  );
}

void main() {
  test('P5-2d T4 N01 contrast<70：追加 CONTRAST_VETO 字段正确，score 不变且 gate 不得 pass', () async {
    final run = await _analyzeAuto();
    final quality = run.quality!;
    final contrast = quality.components['contrast']!;
    expect(contrast, closeTo(59.80693449559183, 1e-12));
    expect(contrast, lessThan(70));
    expect(quality.score, closeTo(92.81416967074165, 1e-9));
    expect(quality.gateStatus, isNot('pass'));
    expect(quality.gateStatus, 'warn');
    expect(quality.warningsAcknowledged, isTrue);
    final veto = quality.checks
        .where((check) => check.code == 'CONTRAST_VETO')
        .toList();
    expect(veto, hasLength(1));
    expect(veto.single.severity, 'warning');
    expect(veto.single.passed, isFalse);
    expect(veto.single.valueNumber, closeTo(contrast, 1e-12));
    expect(veto.single.thresholdNumber, 70);
    expect(veto.single.message, contains('contrast'));
    final jsonQuality = run.toJson()['quality'] as Map<String, Object?>;
    final checksJson = (jsonQuality['checks'] as List<Object?>)
        .cast<Map<String, Object?>>();
    final vetoJson = checksJson.firstWhere(
      (check) => check['code'] == 'CONTRAST_VETO',
    );
    expect(vetoJson, <String, Object?>{
      'code': 'CONTRAST_VETO',
      'severity': 'warning',
      'passed': false,
      'value_number': contrast,
      'threshold_number': 70.0,
      'message': veto.single.message,
    });
  });

  test('P5-2d T4 analyze_batch 输出行：rejected 带 fit=rejected 与 (rejected)，valid/null 格式正确', () {
    expect(
      batch.formatBatchLine(
        fileName: 'RAW_GT-LAB_N01_20261228_090500.jpg',
        laneCount: 3,
        bandCount: 13,
        overallStatus: 'provisional',
        fitStatus: 'rejected',
        r2: 0.9841121872879693,
      ),
      'RAW_GT-LAB_N01_20261228_090500.jpg: lanes=3 bands=13 '
      'overall=provisional fit=rejected r2=0.9841121872879693 (rejected)',
    );
    expect(
      batch.formatBatchLine(
        fileName: 'RAW_GT-LAB_L01_20261227_110000.jpg',
        laneCount: 7,
        bandCount: 31,
        overallStatus: 'provisional',
        fitStatus: 'valid',
        r2: 0.99673943395125,
      ),
      'RAW_GT-LAB_L01_20261227_110000.jpg: lanes=7 bands=31 '
      'overall=provisional fit=valid r2=0.99673943395125',
    );
    expect(
      batch.formatBatchLine(
        fileName: 'RAW_GT-LAB_L04_20261227_111500.jpg',
        laneCount: 2,
        bandCount: 5,
        overallStatus: 'provisional',
        fitStatus: null,
        r2: null,
      ),
      'RAW_GT-LAB_L04_20261227_111500.jpg: lanes=2 bands=5 '
      'overall=provisional fit=null r2=null',
    );
  });
}
