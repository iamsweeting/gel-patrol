import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../domain/models/analysis_run.dart';
import '../domain/models/lane.dart';
import '../domain/params.dart';
import '../processor/dart_gel_processor.dart';
import '../processor/gel_processor.dart';

/// Result shown by the minimal entry page: the complete run plus the paths of
/// the artifacts written by ResultWriter.
class AnalysisOutcome {
  AnalysisOutcome({required this.run, required this.artifactPaths, required this.appHome});

  final AnalysisRun run;
  final Map<String, String> artifactPaths;
  final String appHome;
}

typedef PickImagePath = Future<String?> Function();
typedef AnalyzeImagePath = Future<AnalysisOutcome> Function(String path);

/// Default picker: gallery only, image/* (image_picker contract).
Future<String?> pickGalleryImagePath() async {
  final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
  return picked?.path;
}

String _stamp(DateTime value) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${value.year.toString().padLeft(4, '0')}${two(value.month)}'
      '${two(value.day)}_${two(value.hour)}${two(value.minute)}${two(value.second)}';
}

/// The real pipeline expects a managed RAW_ name. Files already carrying a
/// valid RAW name (the bundled fixtures) are used read-only in place; a
/// picked gallery image is copied into APP_HOME/.staging with a canonical RAW
/// name derived from the capture/import time. Nothing is written into raw/.
Future<String> _ensureRawNamedPath(
  String pickedPath,
  Directory appHome,
  DateTime now,
) async {
  final name = p.basename(pickedPath);
  final validRaw = RegExp(
    r'^RAW_[A-Za-z0-9.-]+_[A-Za-z0-9.-]+_\d{8}_\d{6}\.(png|jpe?g)$',
  );
  if (validRaw.hasMatch(name)) return pickedPath;
  var extension = p.extension(name).toLowerCase();
  if (extension != '.png' && extension != '.jpg' && extension != '.jpeg') {
    extension = '.jpg';
  }
  final staging = Directory(p.join(appHome.path, '.staging', 'picked'));
  await staging.create(recursive: true);
  final staged = File(
    p.join(staging.path, 'RAW_GT-LAB_S001_${_stamp(now)}$extension'),
  );
  await File(pickedPath).copy(staged.path);
  return staged.path;
}

Map<String, String> _artifactPaths(String appHome, AnalysisRun run) {
  final batchDir = p.join(appHome, run.project, run.batch);
  final version = 'v${run.algoVersion}';
  final revision = 'r${run.revision.toString().padLeft(4, '0')}';
  final base = run.baseName;
  return <String, String>{
    '标注图（占位）': p.join(batchDir, 'annot', 'ANNOT_${base}_${version}_$revision.png'),
    'DATA JSON': p.join(batchDir, 'data', 'DATA_${base}_${version}_$revision.json'),
    'DATA CSV': p.join(batchDir, 'data', 'DATA_${base}_${version}_$revision.csv'),
    'manifest': p.join(batchDir, 'manifest.csv'),
  };
}

/// Load the bundled yaml, run the real DartGelProcessor and return the run
/// plus artifact paths. No parameter comes from a widget; the only source is
/// config/algorithm.yaml.
Future<AnalysisOutcome> analyzePickedImagePath(String pickedPath) async {
  final configSource = await rootBundle.loadString('config/algorithm.yaml');
  final params = AnalysisParams.loadFromString(configSource);
  final docs = await getApplicationDocumentsDirectory();
  await docs.create(recursive: true);
  final now = DateTime.now();
  final rawPath = await _ensureRawNamedPath(pickedPath, docs, now);
  final date = '${now.year.toString().padLeft(4, '0')}'
      '${now.month.toString().padLeft(2, '0')}'
      '${now.day.toString().padLeft(2, '0')}';
  final batch = '${date}_B001';
  final processor = DartGelProcessor(
    appHome: docs.path,
    params: params,
    clock: () => now,
  );
  final run = await processor.analyze(
    rawPath: rawPath,
    params: params,
    // No manual lane edits in stage 3: empty roles use automatic roles.
    assignment: LaneAssignment(roles: const <LaneRole>[]),
    meta: SampleMeta(project: 'GT-LAB', operator: 'op001', batch: batch),
  );
  return AnalysisOutcome(
    run: run,
    artifactPaths: _artifactPaths(docs.path, run),
    appHome: docs.path,
  );
}
