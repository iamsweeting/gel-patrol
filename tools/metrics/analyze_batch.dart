// Offline batch helper for tools/metrics/collect_metrics.py.
// It runs the real DartGelProcessor over fixture images and writes all
// artifacts under the requested --out directory (default: tools/metrics/out).
// It is not part of the APK and never writes into repository raw/.
import 'dart:io';

import 'package:gel_patrol/domain/models/lane.dart';
import 'package:gel_patrol/domain/params.dart';
import 'package:gel_patrol/processor/dart_gel_processor.dart';
import 'package:gel_patrol/processor/gel_processor.dart';
import 'package:path/path.dart' as p;

/// Formats one batch stdout line. Printing only: it never changes analysis
/// values. A rejected calibration keeps its diagnostic r2 but is clearly
/// marked fit=rejected plus a trailing (rejected) warning.
String formatBatchLine({
  required String fileName,
  required int laneCount,
  required int bandCount,
  required String overallStatus,
  required String? fitStatus,
  required double? r2,
}) {
  final fit = fitStatus ?? 'null';
  final rejectedMarker = fit == 'rejected' ? ' (rejected)' : '';
  return '$fileName: lanes=$laneCount bands=$bandCount '
      'overall=$overallStatus fit=$fit r2=${r2 ?? 'null'}$rejectedMarker';
}

Future<void> main(List<String> arguments) async {
  var rawDir = 'fixtures/raw';
  var outDir = 'tools/metrics/out/batch';
  var assay = 'auto';
  for (var i = 0; i < arguments.length; i++) {
    if (arguments[i] == '--raw-dir' && i + 1 < arguments.length) {
      rawDir = arguments[++i];
    } else if (arguments[i] == '--out' && i + 1 < arguments.length) {
      outDir = arguments[++i];
    } else if (arguments[i] == '--assay' && i + 1 < arguments.length) {
      assay = arguments[++i];
    }
  }
  if (assay != 'dna' && assay != 'protein' && assay != 'auto') {
    stderr.writeln('--assay must be dna, protein or auto (got: $assay)');
    exitCode = 64;
    return;
  }
  final params = AnalysisParams.loadFromFile('config/algorithm.yaml');
  final out = Directory(outDir);
  if (await out.exists()) {
    await out.delete(recursive: true);
  }
  await out.create(recursive: true);
  final files = Directory(rawDir)
      .listSync()
      .whereType<File>()
      .where((file) {
        final lower = file.path.toLowerCase();
        return lower.endsWith('.jpg') ||
            lower.endsWith('.jpeg') ||
            lower.endsWith('.png');
      })
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  final pattern = RegExp(
    r'^RAW_([A-Za-z0-9.-]+)_([A-Za-z0-9.-]+)_(\d{8})_\d{6}\.[^.]+$',
  );
  for (final file in files) {
    final match = pattern.firstMatch(p.basename(file.path));
    if (match == null) {
      stderr.writeln('skip non-RAW file ${file.path}');
      continue;
    }
    final project = match.group(1)!;
    final date = match.group(3)!;
    final processor = DartGelProcessor(
      appHome: out.path,
      params: params,
      clock: () => DateTime(2026, 12, 27, 12),
    );
    final run = await processor.analyze(
      rawPath: file.path,
      params: params,
      assignment: LaneAssignment(roles: const <LaneRole>[]),
      meta: SampleMeta(
        project: project,
        operator: 'op001',
        batch: '${date}_B001',
        assay: assay,
      ),
    );
    stdout.writeln(
      formatBatchLine(
        fileName: p.basename(file.path),
        laneCount: run.laneCount,
        bandCount: run.bandCount,
        overallStatus: run.overallStatus.wireName,
        fitStatus: run.calibration?.fitStatus.name,
        r2: run.calibration?.r2,
      ),
    );
  }
}
