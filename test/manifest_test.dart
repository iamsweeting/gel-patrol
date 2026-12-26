import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/manifest.dart';
import 'package:gel_patrol/domain/models/analysis_run.dart';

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

void main() {
  test('首次写入生成表头且列序与本规范一致', () async {
    final appHome = await tempAppHome();
    await runAnalyze(appHome);
    final lines = (await File(
      manifestPath(appHome),
    ).readAsString()).split('\n');
    expect(lines.first, manifestHeaderLine);
    expect(lines.first.split(','), kManifestColumns);
    expect(kManifestColumns.length, 26);
    expect(kManifestColumns, <String>[
      'record_kind',
      'analysis_id',
      'analyzed_at',
      'project',
      'batch',
      'sample_id',
      'lane_index',
      'lane_role',
      'algo_version',
      'revision',
      'params_snapshot_sha256',
      'raw_file',
      'raw_sha256_12',
      'rf_start',
      'rf_end',
      'size_value',
      'unit',
      'size_status',
      'peak_area_au',
      'relative_percent',
      'curve_a',
      'curve_b',
      'curve_r2',
      'operator',
      'band_count',
      'notes',
    ]);
  });

  test('一次分析写入 1 条 run 行 + N 条 lane 行', () async {
    final appHome = await tempAppHome();
    final run = await runAnalyze(appHome);
    final lines = (await File(
      manifestPath(appHome),
    ).readAsString()).split('\n').where((line) => line.isNotEmpty).toList();
    expect(run.lanes.length, 3);
    expect(lines.length, 1 + 1 + 3);
    expect(lines[1], startsWith('run,'));
    expect(lines[2], startsWith('lane,'));
    expect(lines[3], startsWith('lane,'));
    expect(lines[4], startsWith('lane,'));
    expect(lines.skip(1).where((line) => line.startsWith('lane,')).length, 3);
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
    expect(lines.where((line) => line.startsWith('run,')).length, 2);
    final revisions = lines
        .where((line) => line.startsWith('run,'))
        .map((line) => line.split(',')[kManifestColumns.indexOf('revision')])
        .toList();
    expect(revisions, <String>['1', '2']);
  });

  test('表头被篡改时追加抛异常', () async {
    final appHome = await tempAppHome();
    final run = await runAnalyze(appHome);
    final path = manifestPath(appHome);
    final lines = (await File(path).readAsString()).split('\n');
    lines[0] = 'record_kind,analysis_id,TAMPERED';
    await File(path).writeAsString(lines.join('\n'));
    final before = await File(path).readAsString();
    await expectLater(
      ManifestAppender(path).append(run),
      throwsA(isA<ManifestHeaderMismatchException>()),
    );
    expect(await File(path).readAsString(), before);
  });

  test('run 行的 lane 专属列为空', () async {
    final appHome = await tempAppHome();
    final run = await runAnalyze(appHome);
    final rows = ManifestProjector.rowsFor(run);
    final runRow = rows.first;
    expect(runRow.length, kManifestColumns.length);
    for (final column in <String>[
      'sample_id',
      'lane_index',
      'lane_role',
      'rf_start',
      'rf_end',
      'size_value',
      'unit',
      'size_status',
      'peak_area_au',
      'relative_percent',
    ]) {
      expect(runRow[kManifestColumns.indexOf(column)], isEmpty, reason: column);
    }
    for (final column in <String>[
      'analysis_id',
      'analyzed_at',
      'project',
      'batch',
      'algo_version',
      'revision',
      'params_snapshot_sha256',
      'raw_file',
      'raw_sha256_12',
      'curve_a',
      'curve_b',
      'curve_r2',
      'operator',
      'band_count',
      'notes',
    ]) {
      expect(
        runRow[kManifestColumns.indexOf(column)],
        isNotEmpty,
        reason: column,
      );
    }
    expect(runRow[kManifestColumns.indexOf('notes')], 'lane_count=3;unit=bp');
    expect(
      runRow[kManifestColumns.indexOf('band_count')],
      run.bands.length.toString(),
    );
  });
}
