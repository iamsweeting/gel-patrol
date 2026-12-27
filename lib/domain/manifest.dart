import 'dart:io';

import 'package:csv/csv.dart';

import 'models/analysis_run.dart';
import 'models/band.dart';
import 'models/lane.dart';
import 'quant.dart';

/// Fixed manifest column order from data-spec v0.4 §4.2 (25 columns).
const List<String> kManifestColumns = <String>[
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
];

String get manifestHeaderLine => kManifestColumns.join(',');

class ManifestHeaderMismatchException implements Exception {
  ManifestHeaderMismatchException(this.message);
  final String message;

  @override
  String toString() => 'ManifestHeaderMismatchException: $message';
}

class ManifestConflictException implements Exception {
  ManifestConflictException(this.message);
  final String message;

  @override
  String toString() => 'ManifestConflictException: $message';
}

/// Shortest round-trip numeric representation. No fixed decimal truncation.
String _num(num? value) => value == null ? '' : value.toString();

/// Projects an immutable [AnalysisRun] to the two manifest row kinds.
///
/// Run rows fill columns 1–14 and leave 15–25 blank. Lane rows fill columns
/// 1–3 and 15–25 and leave 4–14 blank. No notes / operator / per-band rows.
class ManifestProjector {
  ManifestProjector._();

  static List<List<String>> rowsFor(AnalysisRun run) {
    final rows = <List<String>>[runRow(run)];
    final lanesSorted = List<Lane>.from(run.lanes)
      ..sort((a, b) => a.index.compareTo(b.index));
    for (final lane in lanesSorted) {
      rows.add(laneRow(run, lane));
    }
    return rows;
  }

  static List<String> runRow(AnalysisRun run) {
    final curve = run.calibration;
    return <String>[
      run.analysisId,
      run.revision.toString(),
      'run',
      run.analyzedAt,
      run.project,
      run.batch,
      run.algoVersion,
      run.paramsSnapshotSha256,
      run.rawSha25612,
      run.laneCount.toString(),
      _num(curve?.a),
      _num(curve?.b),
      _num(curve?.r2),
      run.overallStatus.wireName,
      ...List<String>.filled(11, ''),
    ];
  }

  static List<String> laneRow(AnalysisRun run, Lane lane) {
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
    final sizeStatus = mainBand?.sizeStatus ?? SizeStatus.notApplicable;
    final quantStatus = mainBand?.quantStatus ?? QuantStatus.notApplicable;
    return <String>[
      run.analysisId,
      run.revision.toString(),
      'lane',
      ...List<String>.filled(11, ''),
      lane.index.toString(),
      lane.sampleId ?? '',
      lane.role.name,
      _num(rfStart),
      _num(rfEnd),
      _num(mainSize),
      mainSize == null ? '' : run.unit,
      _num(totalArea),
      _num(mainBand?.relativePercent),
      sizeStatus.wireName,
      quantStatus.wireName,
    ];
  }
}

/// Append-only manifest ledger. There is intentionally no rewrite/truncate
/// method anywhere in this class.
class ManifestAppender {
  ManifestAppender(this.filePath);

  final String filePath;

  static const CsvEncoder _encoder = ListToCsvConverter(eol: '\n');

  Future<void> ensureHeader() async {
    final file = File(filePath);
    if (!await file.exists()) {
      await file.parent.create(recursive: true);
      await file.writeAsString('$manifestHeaderLine\n', flush: true);
      return;
    }
    final content = await file.readAsString();
    final firstLine = content.split('\n').first;
    if (firstLine != manifestHeaderLine) {
      throw ManifestHeaderMismatchException(
        'Existing manifest header differs from the fixed 25-column header',
      );
    }
    if (content.isNotEmpty && !content.endsWith('\n')) {
      throw ManifestConflictException(
        'Manifest has an unterminated trailing row; refusing to append',
      );
    }
  }

  /// Appends exactly one run row followed by all lane rows. Returns the CSV
  /// lines appended in order.
  Future<List<String>> append(AnalysisRun run) async {
    await ensureHeader();
    final file = File(filePath);
    final rows = ManifestProjector.rowsFor(run);
    for (final row in rows) {
      if (row.length != kManifestColumns.length) {
        throw StateError(
          'Manifest row width is ${row.length}, expected ${kManifestColumns.length}',
        );
      }
    }
    final encoded = _encoder.convert(rows);
    final lines = encoded.split('\n');
    final payload = encoded.endsWith('\n') ? encoded : '$encoded\n';
    await file.writeAsString(payload, mode: FileMode.append, flush: true);
    return lines.where((line) => line.isNotEmpty).toList(growable: false);
  }
}

typedef CsvEncoder = ListToCsvConverter;
