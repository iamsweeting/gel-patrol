import 'dart:convert';
import 'dart:io';

import 'package:csv/csv.dart';
import 'package:path/path.dart' as p;

import '../domain/manifest.dart';
import '../domain/models/analysis_run.dart';
import '../domain/models/band.dart';
import '../domain/models/gel_image.dart';
import '../domain/models/lane.dart';
import '../domain/naming.dart';
import '../domain/version.dart';
import 'annotator.dart';

class WriteReport {
  const WriteReport({
    required this.annotatedPath,
    required this.dataJsonPath,
    required this.dataCsvPath,
    required this.manifestRowsAppended,
    required this.revision,
  });

  final String annotatedPath;
  final String dataJsonPath;
  final String dataCsvPath;
  final List<String> manifestRowsAppended;
  final int revision;
}

/// Stage-2 on-disk result writer (ANNOT placeholder, DATA JSON/CSV, manifest).
///
/// Order matters: annotated + both DATA files must all be written before the
/// manifest rows are appended. On failure before that point, newly created
/// data files are removed and the exception is rethrown.
class ResultWriter {
  ResultWriter({required this.appHome, required this.annotator});

  final String appHome;
  final Annotator annotator;

  static const List<String> dataCsvHeader = <String>[
    'analysis_id',
    'analyzed_at',
    'project',
    'batch',
    'operator',
    'algo_version',
    'revision',
    'raw_file',
    'raw_sha256_12',
    'lane_index',
    'lane_role',
    'sample_id',
    'band_index',
    'y_top_px',
    'y_bottom_px',
    'y_center_px',
    'rf',
    'area_au',
    'peak_height',
    'size_value',
    'unit',
    'size_status',
    'relative_percent',
    'status_reasons',
  ];

  static const ListToCsvConverter _csv = ListToCsvConverter(eol: '\n');

  Future<WriteReport> write({
    required AnalysisRun run,
    required RectifiedGel? gelForAnnotation,
  }) async {
    final version = AlgorithmVersion.parse(run.algoVersion);
    final root = p.absolute(appHome);
    final batchDir = FileNaming.batchDirectory(
      appHome: root,
      project: run.project,
      batch: run.batch,
    );
    final dirs = <String>[
      for (final dir in const <String>[
        'raw',
        'annotated',
        'data',
        'report',
        'logs',
      ])
        p.join(batchDir, dir),
    ];
    for (final dir in dirs) {
      await Directory(dir).create(recursive: true);
    }
    final existingNames = <String>[];
    for (final dir in <String>[
      p.join(batchDir, 'annotated'),
      p.join(batchDir, 'data'),
      p.join(batchDir, 'report'),
    ]) {
      final directory = Directory(dir);
      if (await directory.exists()) {
        await for (final entity in directory.list(followLinks: false)) {
          existingNames.add(p.basename(entity.path));
        }
      }
    }
    final revision = FileNaming.nextRevision(
      base: run.baseName,
      major: version.major,
      minor: version.minor,
      existingFileNames: existingNames,
    );
    final revisionLabel = FileNaming.revisionLabel(revision);
    final analysisId =
        '${run.baseName}_${FileNaming.versionLabel(version.major, version.minor)}_$revisionLabel';
    final effectiveRun = run.copyWith(
      revision: revision,
      analysisId: analysisId,
      parentRevision: revision > 1 ? revision - 1 : null,
    );
    final annotatedPath = p.join(
      batchDir,
      'annotated',
      FileNaming.annotatedFileName(
        run.baseName,
        major: version.major,
        minor: version.minor,
        revision: revision,
      ),
    );
    final jsonPath = p.join(
      batchDir,
      'data',
      FileNaming.dataFileName(
        run.baseName,
        major: version.major,
        minor: version.minor,
        revision: revision,
        extension: 'json',
      ),
    );
    final csvPath = p.join(
      batchDir,
      'data',
      FileNaming.dataFileName(
        run.baseName,
        major: version.major,
        minor: version.minor,
        revision: revision,
        extension: 'csv',
      ),
    );
    for (final path in <String>[annotatedPath, jsonPath, csvPath]) {
      if (await File(path).exists()) {
        throw FileSystemException(
          'Refusing to overwrite an existing revision file',
          path,
        );
      }
    }

    final created = <String>[];
    try {
      await annotator.write(
        outputPath: annotatedPath,
        run: effectiveRun,
        gelForAnnotation: gelForAnnotation,
      );
      created.add(annotatedPath);
      await File(
        jsonPath,
      ).writeAsString(_encodeJson(effectiveRun.toJson()), flush: true);
      created.add(jsonPath);
      await File(
        csvPath,
      ).writeAsString(encodeDataCsv(effectiveRun), flush: true);
      created.add(csvPath);

      final appender = ManifestAppender(p.join(batchDir, 'manifest.csv'));
      final rows = await appender.append(effectiveRun);
      return WriteReport(
        annotatedPath: annotatedPath,
        dataJsonPath: jsonPath,
        dataCsvPath: csvPath,
        manifestRowsAppended: rows,
        revision: revision,
      );
    } catch (_) {
      // No manifest row was appended if we reach here before append().
      for (final path in created.reversed) {
        try {
          final file = File(path);
          if (await file.exists()) await file.delete();
        } catch (_) {
          // Best-effort cleanup; the original error is rethrown below.
        }
      }
      rethrow;
    }
  }

  /// Keys sorted recursively; 2-space indentation, UTF-8, LF, trailing LF.
  static String _encodeJson(Map<String, Object?> json) {
    final sorted = _sortedJson(_roundDoubles(json));
    return '${const JsonEncoder.withIndent('  ').convert(sorted)}\n';
  }

  static Object? _roundDoubles(Object? value) {
    if (value is double) {
      if (!value.isFinite) {
        throw ArgumentError('Non-finite number cannot be written to DATA JSON');
      }
      final rounded = double.parse(value.toStringAsFixed(6));
      return rounded;
    }
    if (value is Map) {
      return <String, Object?>{
        for (final entry in value.entries)
          entry.key as String: _roundDoubles(entry.value),
      };
    }
    if (value is List) {
      return <Object?>[for (final item in value) _roundDoubles(item)];
    }
    return value;
  }

  static Object? _sortedJson(Object? value) {
    if (value is Map<String, Object?>) {
      final keys = value.keys.toList()..sort();
      return <String, Object?>{
        for (final key in keys) key: _sortedJson(value[key]),
      };
    }
    if (value is List) {
      return <Object?>[for (final item in value) _sortedJson(item)];
    }
    return value;
  }

  static String _f(double? value) =>
      value == null ? '' : value.toStringAsFixed(6);

  /// DATA CSV: exactly one row per band, six decimal places for every numeric
  /// band value, ISO-8601 offset timestamp from the run.
  static String encodeDataCsv(AnalysisRun run) {
    final rows = <List<String>>[dataCsvHeader];
    final lanes = <int, Lane>{for (final lane in run.lanes) lane.index: lane};
    final perLaneBandCounters = <int, int>{};
    for (final band in run.bands) {
      final lane = lanes[band.laneIndex];
      if (lane == null) {
        throw StateError('Band references missing lane ${band.laneIndex}');
      }
      final bandIndex = (perLaneBandCounters[band.laneIndex] ?? 0) + 1;
      perLaneBandCounters[band.laneIndex] = bandIndex;
      rows.add(<String>[
        run.analysisId,
        run.analyzedAt,
        run.project,
        run.batch,
        run.operator,
        run.algoVersion,
        run.revision.toString(),
        run.rawFile,
        run.rawSha25612,
        band.laneIndex.toString(),
        lane.role.name,
        lane.sampleId ?? '',
        bandIndex.toString(),
        _f(band.yTop),
        _f(band.yBottom),
        _f(band.yCenter),
        _f(band.rf),
        _f(band.areaAu),
        _f(band.peakHeight),
        _f(band.sizeValue),
        band.unit,
        band.sizeStatus.wireName,
        _f(band.relativePercent),
        band.statusReasons.join('+'),
      ]);
    }
    final encoded = _csv.convert(rows);
    return encoded.endsWith('\n') ? encoded : '$encoded\n';
  }
}
