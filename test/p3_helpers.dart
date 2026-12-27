import 'dart:io';

import 'package:gel_patrol/domain/models/analysis_run.dart';
import 'package:gel_patrol/domain/models/lane.dart';
import 'package:gel_patrol/domain/params.dart';
import 'package:gel_patrol/processor/dart_gel_processor.dart';
import 'package:gel_patrol/processor/gel_processor.dart';

import 'p1_helpers.dart';

DateTime realClock() => DateTime(2026, 12, 27, 12, 0, 0);

Future<AnalysisRun> analyzeRealFixture(
  String fileName,
  Directory appHome, {
  AnalysisParams? params,
  DateTime Function()? clock,
}) {
  final p = params ?? fixtureParams();
  final processor = DartGelProcessor(
    appHome: appHome.path,
    params: p,
    clock: clock ?? realClock,
  );
  return processor.analyze(
    rawPath: rawFixturePath(fileName),
    params: p,
    // Empty roles mean "use the automatic marker/sample roles".
    assignment: LaneAssignment(roles: const <LaneRole>[]),
    meta: SampleMeta(project: 'GT-LAB', operator: 'op001', batch: '20261227_B001'),
  );
}

/// Path of the r0001 DATA JSON written by ResultWriter for a fixture run.
String dataJsonPath(Directory appHome, AnalysisRun run) {
  final base = run.analysisId.split(':').first;
  // analysisId is `<raw base>_v0.1_r0001`; strip the version/revision suffix.
  final rawBase = base.replaceFirst(RegExp(r'_v[0-9]+\.[0-9]+_r[0-9]+$'), '');
  return '${appHome.path}${Platform.pathSeparator}${run.project}'
      '${Platform.pathSeparator}${run.batch}${Platform.pathSeparator}data'
      '${Platform.pathSeparator}DATA_${rawBase}_v0.1_r0001.json';
}
