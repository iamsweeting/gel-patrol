@Timeout(Duration(minutes: 4))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/models/analysis_run.dart';

import 'p1_helpers.dart';
import 'p3_helpers.dart';
import 'test_helpers.dart';

const List<String> _extended = <String>[
  'RAW_GT-LAB_N01_20261228_090500.jpg',
  'RAW_GT-LAB_N02_20261228_091000.jpg',
  'RAW_GT-LAB_Q01_20261228_090000.jpg',
];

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
  test('P5-2e E4 扩展三图 front_detectability=unknown，gate 零变化，N01 仍因 CONTRAST_VETO warn', () async {
    final expectedGate = <String, String>{
      'RAW_GT-LAB_N01_20261228_090500.jpg': 'warn',
      'RAW_GT-LAB_N02_20261228_091000.jpg': 'warn',
      'RAW_GT-LAB_Q01_20261228_090000.jpg': 'warn',
    };
    for (final fileName in _extended) {
      final run = await _runAuto(fileName);
      final quality = run.quality!;
      expect(quality.metrics['front_detectability'], 'unknown', reason: fileName);
      expect(quality.gateStatus, expectedGate[fileName], reason: fileName);
      if (fileName.contains('N01')) {
        expect(quality.components['contrast'], closeTo(59.80693449559183, 1e-12));
        expect(quality.gateStatus, 'warn');
        expect(
          quality.checks.any((check) => check.code == 'CONTRAST_VETO'),
          isTrue,
        );
      }
    }
  });
}
