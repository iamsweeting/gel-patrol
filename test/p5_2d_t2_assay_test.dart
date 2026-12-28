@Timeout(Duration(minutes: 2))
library;

import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/ladders.dart';
import 'package:gel_patrol/domain/models/analysis_run.dart';
import 'package:gel_patrol/domain/models/band.dart';
import 'package:gel_patrol/domain/models/lane.dart';
import 'package:gel_patrol/processor/dart_gel_processor.dart';
import 'package:gel_patrol/processor/gel_processor.dart';

import 'p1_helpers.dart';
import 'test_helpers.dart';

const String _n02 = 'RAW_GT-LAB_N02_20261228_091000.jpg';

Future<AnalysisRun> _analyzeAssay(String fileName, String assay) async {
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
      assay: assay,
    ),
  );
}

List<Map<String, Object?>> _warnings(AnalysisRun run) =>
    (run.toJson()['warnings'] as List<Object?>).cast<Map<String, Object?>>();

void main() {
  test('P5-2d T2 assay=protein 候选梯剔除 bp（构造断言，不依赖图像）', () {
    final params = fixtureParams();
    final protein = builtinLaddersForAssay('protein');
    final dna = builtinLaddersForAssay('dna');
    expect(protein, isNotEmpty);
    expect(protein.every((ladder) => ladder.unit == 'kda'), isTrue);
    expect(protein.any((ladder) => ladder.unit == 'bp'), isFalse);
    expect(dna, isNotEmpty);
    expect(dna.every((ladder) => ladder.unit == 'bp'), isTrue);
    expect(builtinLaddersForAssay('auto'), hasLength(kBuiltinLadders.length));
    expect(() => builtinLaddersForAssay('rna'), throwsArgumentError);

    // Synthetic ladder_100bp band centres: perfect log10(size) vs y line.
    const sizes = <double>[2000, 1000, 750, 500, 250, 100];
    final centers = <double>[
      for (final size in sizes)
        50 + 100 * (math.log(2000) / math.ln10 - math.log(size) / math.ln10),
    ];
    expect(identifyMarker(centers, params)?.ladder.id, 'ladder_100bp');
    expect(
      identifyMarker(centers, params, assay: 'dna')?.ladder.id,
      'ladder_100bp',
    );
    expect(identifyMarker(centers, params, assay: 'protein'), isNull);
  });

  test('P5-2d T2 SampleMeta.assay 默认 auto，接受 dna/protein/auto，拒绝其它值', () {
    SampleMeta meta({String assay = 'auto'}) => SampleMeta(
      project: 'GT-LAB',
      operator: 'op001',
      batch: '20261228_B001',
      assay: assay,
    );
    expect(
      SampleMeta(
        project: 'GT-LAB',
        operator: 'op001',
        batch: '20261228_B001',
      ).assay,
      'auto',
    );
    for (final assay in <String>['dna', 'protein', 'auto']) {
      expect(meta(assay: assay).assay, assay);
    }
    expect(() => meta(assay: 'rna'), throwsArgumentError);
  });

  test('P5-2d T2 N02：auto 落到 bp 梯并写 ASSAY_INFERRED_FROM_LADDER；显式 dna 不写；显式 protein 不写且 size_bp 全 null', () async {
    final auto = await _analyzeAssay(_n02, 'auto');
    expect(auto.assayType, 'nucleic_acid_agarose');
    expect(auto.unit, 'bp');
    expect(auto.calibration!.ladderId, 'generuler_50bp');
    // T5 approved the N02 lane-set change (8 -> 10 lanes); its single-ladder
    // calibration is now based on the post-split marker lanes.
    expect(auto.calibration!.r2, closeTo(0.9846633700174727, 1e-12));
    final autoWarnings = _warnings(auto);
    expect(
      autoWarnings.where(
        (warning) =>
            warning['code'] == 'ASSAY_INFERRED_FROM_LADDER' &&
            warning['module'] == 'calibration',
      ),
      hasLength(1),
    );
    expect(auto.bands.where((band) => band.sizeBp != null), isNotEmpty);

    final dna = await _analyzeAssay(_n02, 'dna');
    expect(dna.assayType, 'nucleic_acid_agarose');
    expect(dna.calibration!.ladderId, 'generuler_50bp');
    expect(dna.calibration!.r2, closeTo(0.9846633700174727, 1e-12));
    expect(
      _warnings(dna).any(
        (warning) => warning['code'] == 'ASSAY_INFERRED_FROM_LADDER',
      ),
      isFalse,
      reason: 'explicit --assay dna is declared input, not inferred',
    );
    expect(dna.bands.where((band) => band.sizeBp != null), isNotEmpty);

    final protein = await _analyzeAssay(_n02, 'protein');
    expect(protein.assayType, 'protein_sds_page');
    expect(protein.unit, 'kda');
    expect(protein.calibration, isNull);
    expect(
      protein.bands.every((band) => band.sizeBp == null),
      isTrue,
      reason: 'protein input must never produce bp sizes',
    );
    expect(
      protein.bands.every((band) => band.sizeStatus.wireName != 'valid'),
      isTrue,
    );
    expect(
      _warnings(protein).any(
        (warning) => warning['code'] == 'ASSAY_INFERRED_FROM_LADDER',
      ),
      isFalse,
      reason: 'explicit --assay protein is declared input, not inferred',
    );
  });
}
