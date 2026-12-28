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
import '../domain/quant.dart';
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

  /// Fixed lane-level DATA CSV columns from data-spec v0.4 §6.1.
  static const List<String> dataCsvHeader = <String>[
    'analysis_id',
    'revision',
    'created_at',
    'operator',
    'algorithm_version',
    'assay_type',
    'assay_input',
    'size_unit',
    'overall_status',
    'lane_id',
    'lane_index',
    'role',
    'sample_id',
    'sample_id_source',
    'sample_id_status',
    'rf_status',
    'rf_start',
    'rf_end',
    'band_count',
    'area_au',
    'main_band_id',
    'main_band_size_value',
    'main_band_size_unit',
    'main_band_relative_percent',
    'size_status',
    'quant_status',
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
      for (final dir in const <String>['raw', 'annot', 'data', 'report'])
        p.join(batchDir, dir),
    ];
    for (final dir in dirs) {
      await Directory(dir).create(recursive: true);
    }
    final existingNames = <String>[];
    for (final dir in <String>[
      p.join(batchDir, 'annot'),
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
      'annot',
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
  /// Numbers are emitted with Dart's shortest round-trip representation; no
  /// fixed decimal rounding/truncation is applied.
  static String _encodeJson(Map<String, Object?> json) {
    final sorted = _sortedJson(json);
    return '${const JsonEncoder.withIndent('  ').convert(sorted)}\n';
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
    if (value is double && !value.isFinite) {
      throw ArgumentError('Non-finite number cannot be written to DATA JSON');
    }
    return value;
  }

  /// Shortest round-trip number string; null becomes an empty CSV field.
  static String _n(num? value) => value == null ? '' : value.toString();

  /// DATA CSV (v0.4 §6.1): exactly one row per lane, never per band.
  static String encodeDataCsv(AnalysisRun run) {
    final rows = <List<String>>[dataCsvHeader];
    final lanes = List<Lane>.from(run.lanes)
      ..sort((a, b) => a.index.compareTo(b.index));
    for (final lane in lanes) {
      final laneBands = run.bandsForLane(lane.index);
      final isSample = lane.role == LaneRole.sample;
      final mainIndex = isSample
          ? mainBandIndex(laneBands, sampleId: lane.sampleId)
          : null;
      final mainBand = mainIndex == null ? null : laneBands[mainIndex];
      final totalArea = laneBands.fold<double>(
        0,
        (sum, band) => sum + (band.areaAu ?? 0),
      );
      double? rfStart;
      double? rfEnd;
      for (final band in laneBands) {
        final rf = band.rf;
        if (rf == null || !rf.isFinite) continue;
        if (band.rfStatus != RfStatus.valid &&
            band.rfStatus != RfStatus.provisional) {
          continue;
        }
        rfStart = rfStart == null || rf < rfStart ? rf : rfStart;
        rfEnd = rfEnd == null || rf > rfEnd ? rf : rfEnd;
      }
      final mainSize = mainBand?.sizeValue;
      final mainBandId = mainBand?.bandId ?? lane.mainBandId ?? '';
      rows.add(<String>[
        run.analysisId,
        run.revision.toString(),
        run.analyzedAt,
        run.operator,
        run.algoVersion,
        run.assayType,
        run.assayInput,
        run.unit,
        run.overallStatus.wireName,
        lane.laneId,
        lane.index.toString(),
        lane.role.name,
        lane.sampleId ?? '',
        sampleIdSourceWire(lane.sampleIdSource),
        sampleIdStatusWire(lane.sampleIdStatus),
        lane.rfStatusWire,
        _n(rfStart),
        _n(rfEnd),
        laneBands.length.toString(),
        _n(totalArea),
        mainBandId,
        _n(mainSize),
        mainSize == null ? '' : run.unit,
        _n(mainBand?.relativePercent),
        (mainBand?.sizeStatus ?? SizeStatus.notApplicable).wireName,
        (mainBand?.quantStatus ?? QuantStatus.notApplicable).wireName,
      ]);
    }
    final encoded = _csv.convert(rows);
    return encoded.endsWith('\n') ? encoded : '$encoded\n';
  }
}
