@Timeout(Duration(minutes: 4))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/models/analysis_run.dart';
import 'package:gel_patrol/domain/models/band.dart';
import 'package:gel_patrol/domain/models/lane.dart';
import 'package:gel_patrol/processor/dart_gel_processor.dart';
import 'package:gel_patrol/processor/gel_processor.dart';

import 'p1_helpers.dart';
import 'test_helpers.dart';

const String _l04 = 'RAW_GT-LAB_L04_20261227_111500.jpg';

Future<AnalysisRun> _run(String assay) async {
  final home = await tempAppHome();
  final params = fixtureParams();
  final processor = DartGelProcessor(
    appHome: home.path,
    params: params,
    clock: () => DateTime(2026, 12, 28, 9),
  );
  return processor.analyze(
    rawPath: rawFixturePath(_l04),
    params: params,
    assignment: LaneAssignment(roles: const <LaneRole>[]),
    meta: SampleMeta(
      project: 'GT-LAB',
      operator: 'op001',
      batch: '20261228_B001',
      assay: assay,
    ),
  );
}

List<Map<String, Object?>> _warnings(AnalysisRun run) =>
    (run.toJson()['warnings'] as List<Object?>).cast<Map<String, Object?>>();

void main() {
  test('P5-2e E2 L04 显式 dna/protein：家族保持声明单位，不写 ASSAY_UNRESOLVED', () async {
    for (final entry in <(String, String, String)>[
      ('dna', 'nucleic_acid_agarose', 'bp'),
      ('protein', 'protein_sds_page', 'kda'),
    ]) {
      final run = await _run(entry.$1);
      expect(run.assayType, entry.$2, reason: entry.$1);
      expect(run.unit, entry.$3, reason: entry.$1);
      expect(run.toJson()['assay_input'], entry.$1);
      expect(run.calibration, isNull, reason: entry.$1);
      expect(
        _warnings(run).any((w) => w['code'] == 'ASSAY_UNRESOLVED'),
        isFalse,
        reason: entry.$1,
      );
      expect(
        run.bands.every((b) => b.sizeBp == null && b.sizeKda == null),
        isTrue,
        reason: entry.$1,
      );
    }
  });

  test('P5-2e E2 L04 auto：unknown/unknown + ASSAY_UNRESOLVED，尺寸全 null，仍 reject', () async {
    final run = await _run('auto');
    expect(run.assayType, 'unknown');
    expect(run.unit, 'unknown');
    final json = run.toJson();
    expect(json['assay_type'], 'unknown');
    expect(json['size_unit'], 'unknown');
    expect(run.calibration, isNull);
    expect(run.quality!.gateStatus, 'reject');
    expect(
      run.bands.every((b) => b.sizeBp == null && b.sizeKda == null),
      isTrue,
    );
    expect(
      run.bands.every((b) => b.sizeStatus == SizeStatus.notCalculable),
      isTrue,
    );
    final unresolved = _warnings(run)
        .where((w) => w['code'] == 'ASSAY_UNRESOLVED')
        .toList();
    expect(unresolved, hasLength(1));
    expect(unresolved.single['module'], 'calibration');
    expect(unresolved.single['severity'], 'warning');
    expect(
      _warnings(run).any((w) => w['code'] == 'ASSAY_INFERRED_FROM_LADDER'),
      isFalse,
    );
  });
}
