@Timeout(Duration(minutes: 4))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/manifest.dart';
import 'package:gel_patrol/domain/models/analysis_run.dart';
import 'package:gel_patrol/domain/models/lane.dart';
import 'package:gel_patrol/processor/dart_gel_processor.dart';
import 'package:gel_patrol/processor/gel_processor.dart';
import 'package:gel_patrol/processor/result_writer.dart';

import 'p1_helpers.dart';
import 'test_helpers.dart';

const List<String> _images = <String>[
  'RAW_GT-LAB_L04_20261227_111500.jpg',
  'RAW_GT-LAB_N01_20261228_090500.jpg',
  'RAW_GT-LAB_N02_20261228_091000.jpg',
];

Future<AnalysisRun> _run(String fileName, String assay) async {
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

void main() {
  test('P5-2e E1 assay_input：三图 × auto/dna/protein 的 DATA 根与 CSV 同步，manifest 仍 25 列', () async {
    expect(kManifestColumns.length, 25);
    expect(kManifestColumns, isNot(contains('assay_input')));
    for (final fileName in _images) {
      for (final assay in <String>['auto', 'dna', 'protein']) {
        final run = await _run(fileName, assay);
        final json = run.toJson();
        expect(json['assay_input'], assay, reason: '$fileName $assay');
        expect(run.assayInput, assay, reason: '$fileName $assay');
        final rows = ResultWriter.encodeDataCsv(run)
            .split('\n')
            .where((line) => line.isNotEmpty)
            .toList();
        final header = rows.first.split(',');
        expect(header, ResultWriter.dataCsvHeader);
        expect(header, contains('assay_input'));
        final assayInputColumn = header.indexOf('assay_input');
        expect(assayInputColumn, greaterThanOrEqualTo(0));
        expect(rows.length, 1 + run.laneCount);
        for (final row in rows.skip(1)) {
          final cells = row.split(',');
          expect(cells.length, header.length, reason: '$fileName $assay');
          expect(cells[assayInputColumn], assay, reason: '$fileName $assay');
        }
        final manifestRows = ManifestProjector.rowsFor(run);
        expect(manifestRows, isNotEmpty);
        for (final row in manifestRows) {
          expect(row.length, 25, reason: '$fileName $assay');
        }
      }
    }
  });
}
