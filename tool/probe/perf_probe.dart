// JIT performance probe for the L02 analyze path. Not part of flutter test.
// Writes only under the OS temp directory. Run: dart run tool/probe/perf_probe.dart
import 'dart:io';

import 'package:gel_patrol/domain/models/lane.dart';
import 'package:gel_patrol/domain/params.dart';
import 'package:gel_patrol/processor/dart_gel_processor.dart';
import 'package:gel_patrol/processor/gel_processor.dart';

Future<void> main() async {
  final params = AnalysisParams.loadFromFile('config/algorithm.yaml');
  final raw =
      '${Directory.current.path}/fixtures/raw/RAW_GT-LAB_L02_20261227_110500.jpg';
  for (var runIndex = 1; runIndex <= 3; runIndex++) {
    final home = Directory.systemTemp.createTempSync('gp_perf_');
    final processor = DartGelProcessor(
      appHome: home.path,
      params: params,
      clock: () => DateTime(2026, 12, 27, 12),
    );
    final stopwatch = Stopwatch()..start();
    final run = await processor.analyze(
      rawPath: raw,
      params: params,
      assignment: LaneAssignment(roles: const <LaneRole>[]),
      meta: SampleMeta(
        project: 'GT-LAB',
        operator: 'op001',
        batch: '20261227_B001',
      ),
    );
    stopwatch.stop();
    stdout.writeln(
      'run$runIndex: ${stopwatch.elapsedMilliseconds} ms '
      '(lanes=${run.laneCount}, bands=${run.bandCount})',
    );
    home.deleteSync(recursive: true);
  }
}
