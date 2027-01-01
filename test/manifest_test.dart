import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/manifest.dart';
import 'package:gel_patrol/domain/models/analysis_run.dart';
import 'package:gel_patrol/processor/result_writer.dart';

import 'test_helpers.dart';

Future<AnalysisRun> runAnalyze(
  Directory appHome, {
  DateTime Function()? clock,
}) async {
  final rawPath = rawPathForTest(appHome);
  return fakeProcessor(appHome, clock: clock).analyze(
    rawPath: rawPath,
    params: calibratedParams(),
    assignment: manualAssignment(),
    meta: sampleMeta(),
  );
}

String manifestPath(Directory appHome) =>
    '${appHome.path}/P2026-01/20261227_B001/manifest.csv';

List<String> columnsOf(String line) => line.split(',');

void main() {
  test('首次写入生成表头且列序与本规范一致', () async {
    final appHome = await tempAppHome();
    await runAnalyze(appHome);
    final lines = (await File(
      manifestPath(appHome),
    ).readAsString()).split('\n');
    expect(lines.first, manifestHeaderLine);
    expect(lines.first.split(','), kManifestColumns);
    expect(kManifestColumns.length, 25);
    expect(kManifestColumns, <String>[
      'analysis_id',
      'revision',
      'record_kind',
      'analysis_time',
      'project',
      'batch_id',
      'algorithm_version',
      'params_snapshot_sha256',
      'raw_sha256_12',
      'lane_count',
      'curve_a_log10_size',
      'curve_b_log10_size_per_rf',
      'curve_r2',
      'overall_status',
      'lane_index',
      'sample_id',
      'role',
      'rf_start',
      'rf_end',
      'main_band_size_value',
      'main_band_size_unit',
      'area_au',
      'relative_percent',
      'size_status',
      'quant_status',
    ]);
    for (final removed in <String>[
      'operator',
      'notes',
      'peak_area_au',
      'analyzed_at',
    ]) {
      expect(kManifestColumns, isNot(contains(removed)));
    }
  });

  test('一次分析写入 1 条 run 行 + N 条 lane 行', () async {
    final appHome = await tempAppHome();
    final run = await runAnalyze(appHome);
    final lines = (await File(
      manifestPath(appHome),
    ).readAsString()).split('\n').where((line) => line.isNotEmpty).toList();
    expect(run.lanes.length, 3);
    expect(lines.length, 1 + 1 + 3);
    expect(columnsOf(lines[1]).length, 25);
    expect(columnsOf(lines[2]).length, 25);
    expect(columnsOf(lines[1])[2], 'run');
    expect(columnsOf(lines[2])[2], 'lane');
    expect(columnsOf(lines[3])[2], 'lane');
    expect(columnsOf(lines[4])[2], 'lane');
    expect(
      lines.skip(1).where((line) => columnsOf(line)[2] == 'lane').length,
      3,
    );
  });

  test('第二次追加不重写表头', () async {
    final appHome = await tempAppHome();
    await runAnalyze(appHome);
    final path = manifestPath(appHome);
    final first = await File(path).readAsString();
    final firstLength = first.length;
    await runAnalyze(appHome, clock: () => DateTime(2026, 12, 27, 3, 30, 5));
    final second = await File(path).readAsString();
    expect(second.startsWith(first), isTrue);
    final lines = second.split('\n').where((line) => line.isNotEmpty).toList();
    expect(lines.where((line) => line == manifestHeaderLine).length, 1);
    expect(lines.length, 1 + 2 * (1 + 3));
    expect(second.length, greaterThan(firstLength));
    final runLines = lines
        .skip(1)
        .where((line) => columnsOf(line)[2] == 'run')
        .toList();
    expect(runLines.length, 2);
    final revisions = runLines
        .map((line) => columnsOf(line)[kManifestColumns.indexOf('revision')])
        .toList();
    expect(revisions, <String>['1', '2']);
  });

  test('表头被篡改时追加抛异常', () async {
    final appHome = await tempAppHome();
    final run = await runAnalyze(appHome);
    final path = manifestPath(appHome);
    final lines = (await File(path).readAsString()).split('\n');
    lines[0] = 'analysis_id,revision,TAMPERED';
    await File(path).writeAsString(lines.join('\n'));
    final before = await File(path).readAsString();
    await expectLater(
      ManifestAppender(path).append(run),
      throwsA(isA<ManifestHeaderMismatchException>()),
    );
    expect(await File(path).readAsString(), before);
  });

  test('run 行填 1–14 列，lane 专属 15–25 列为空', () async {
    final appHome = await tempAppHome();
    final run = await runAnalyze(appHome);
    final rows = ManifestProjector.rowsFor(run);
    final runRow = rows.first;
    expect(runRow.length, kManifestColumns.length);
    for (final column in kManifestColumns.sublist(0, 14)) {
      expect(
        runRow[kManifestColumns.indexOf(column)],
        isNotEmpty,
        reason: column,
      );
    }
    for (final column in kManifestColumns.sublist(14)) {
      expect(runRow[kManifestColumns.indexOf(column)], isEmpty, reason: column);
    }
    expect(runRow[2], 'run');
    expect(runRow[kManifestColumns.indexOf('lane_count')], '3');
    expect(runRow[kManifestColumns.indexOf('overall_status')], 'ok');
    expect(runRow[kManifestColumns.indexOf('analysis_time')], run.analyzedAt);
    // No run-level notes / operator escape hatch.
    expect(kManifestColumns.any((column) => column.contains('notes')), isFalse);

    final markerRow = rows[1];
    expect(markerRow[kManifestColumns.indexOf('sample_id')], isEmpty);
    expect(markerRow[kManifestColumns.indexOf('role')], 'marker');
    expect(
      markerRow[kManifestColumns.indexOf('size_status')],
      'not_applicable',
    );
    expect(
      markerRow[kManifestColumns.indexOf('quant_status')],
      'not_applicable',
    );

    // A fully populated sample lane exercises all columns 15-25.
    final laneRow = rows[2];
    for (var i = 0; i < 3; i++) {
      expect(laneRow[i], isNotEmpty, reason: kManifestColumns[i]);
    }
    for (final column in kManifestColumns.sublist(3, 14)) {
      expect(
        laneRow[kManifestColumns.indexOf(column)],
        isEmpty,
        reason: column,
      );
    }
    for (final column in kManifestColumns.sublist(14)) {
      expect(
        laneRow[kManifestColumns.indexOf(column)],
        isNotEmpty,
        reason: column,
      );
    }
  });

  test('P5-2l manifest 与 DATA CSV 的 main_band 投影均来自 lane.mainBandId', () async {
    final appHome = await tempAppHome();
    final run = await runAnalyze(appHome);
    final dataLines = ResultWriter.encodeDataCsv(run)
        .split('\n')
        .where((line) => line.isNotEmpty)
        .toList();
    final dataHeader = dataLines.first.split(',');
    final dataByLaneId = <String, List<String>>{
      for (final line in dataLines.skip(1))
        line.split(',')[dataHeader.indexOf('lane_id')]: line.split(','),
    };
    for (final lane in run.lanes) {
      final manifestRow = ManifestProjector.laneRow(run, lane);
      final dataRow = dataByLaneId[lane.laneId]!;
      expect(
        dataRow[dataHeader.indexOf('main_band_id')],
        lane.mainBandId ?? '',
        reason: lane.laneId,
      );
      const pairs = <(String, String)>[
        ('main_band_size_value', 'main_band_size_value'),
        ('main_band_size_unit', 'main_band_size_unit'),
        ('relative_percent', 'main_band_relative_percent'),
        ('size_status', 'size_status'),
        ('quant_status', 'quant_status'),
      ];
      for (final pair in pairs) {
        expect(
          manifestRow[kManifestColumns.indexOf(pair.$1)],
          dataRow[dataHeader.indexOf(pair.$2)],
          reason: '${lane.laneId} ${pair.$1}',
        );
      }
    }
  });

}
