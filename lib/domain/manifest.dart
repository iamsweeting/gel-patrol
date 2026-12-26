import 'dart:io';

import 'package:csv/csv.dart';

import 'models/analysis_run.dart';
import 'models/band.dart';
import 'models/lane.dart';
import 'quant.dart';
import 'size_status_resolver.dart';

/// Fixed manifest column order from the stage-2 task book (26 columns).
const List<String> kManifestColumns = <String>[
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

String _fixed(double value) => value.toStringAsFixed(6);

String? _fixedOrNull(double? value) => value == null ? null : _fixed(value);

String _emptyIfNull(String? value) => value ?? '';

/// Projects an immutable [AnalysisRun] to manifest rows. This pure projection
/// is shared by the appender, the writer and tests.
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

  static List<String> runRow(AnalysisRun run) => <String>[
    'run',
    run.analysisId,
    run.analyzedAt,
    run.project,
    run.batch,
    '', // sample_id
    '', // lane_index
    '', // lane_role
    run.algoVersion,
    run.revision.toString(),
    run.paramsSnapshotSha256,
    run.rawFile,
    run.rawSha25612,
    '', // rf_start
    '', // rf_end
    '', // size_value
    '', // unit
    '', // size_status
    '', // peak_area_au
    '', // relative_percent
    _emptyIfNull(_fixedOrNull(run.calibration?.a)),
    _emptyIfNull(_fixedOrNull(run.calibration?.b)),
    _emptyIfNull(_fixedOrNull(run.calibration?.r2)),
    run.operator,
    run.bandCount.toString(),
    'lane_count=${run.laneCount};unit=${run.unit}',
  ];

  static List<String> laneRow(AnalysisRun run, Lane lane) {
    final laneBands = run.bandsForLane(lane.index);
    final ordered = _orderedBands(laneBands);
    final isSample = lane.role == LaneRole.sample;
    final mainIndex = isSample
        ? mainBandIndex(laneBands, sampleId: lane.sampleId)
        : null;
    final mainBand = mainIndex == null ? null : laneBands[mainIndex];
    final totalArea = laneBands.fold<double>(
      0,
      (sum, band) => sum + band.areaAu,
    );
    final rfStart = ordered.isEmpty ? null : ordered.first.rf;
    final rfEnd = ordered.isEmpty ? null : ordered.last.rf;
    final reasons = SizeStatusResolver.laneReasons(lane, laneBands);
    final notes = <String>[
      'id_src=${sampleIdSourceWire(lane.sampleIdSource)}',
      if (lane.role == LaneRole.sample &&
          lane.sampleIdStatus == SampleIdStatus.unassigned)
        'id_status=unassigned',
      if (lane.frontSource.isProvisional) 'front=${lane.frontSource.wireName}',
      if (isSample)
        'lane_status=${SizeStatusResolver.resolveLaneStatus(lane: lane, laneBands: laneBands).wireName}',
      if (isSample)
        'size_status=${mainBand?.sizeStatus.wireName ?? SizeStatus.na.wireName}',
      if (reasons.isNotEmpty) 'reasons=${reasons.join('+')}',
    ].join(';');

    return <String>[
      'lane',
      run.analysisId,
      '', // analyzed_at is written on the run row only
      run.project,
      run.batch,
      _emptyIfNull(lane.sampleId),
      lane.index.toString(),
      lane.role.name,
      run.algoVersion,
      run.revision.toString(),
      '', // params_snapshot_sha256
      '', // raw_file
      '', // raw_sha256_12
      _emptyIfNull(_fixedOrNull(rfStart)),
      _emptyIfNull(_fixedOrNull(rfEnd)),
      _emptyIfNull(_fixedOrNull(mainBand?.sizeValue)),
      isSample ? run.unit : '',
      isSample
          ? (mainBand?.sizeStatus.wireName ?? SizeStatus.na.wireName)
          : SizeStatus.na.wireName,
      _fixed(totalArea),
      isSample ? _emptyIfNull(_fixedOrNull(mainBand?.relativePercent)) : '',
      '', // curve_a
      '', // curve_b
      '', // curve_r2
      run.operator,
      laneBands.length.toString(),
      notes,
    ];
  }

  static List<Band> _orderedBands(List<Band> bands) {
    final indexed = <(int, Band)>[
      for (var i = 0; i < bands.length; i++) (i, bands[i]),
    ];
    indexed.sort((a, b) {
      final y = a.$2.yCenter.compareTo(b.$2.yCenter);
      return y != 0 ? y : a.$1.compareTo(b.$1);
    });
    return <Band>[for (final pair in indexed) pair.$2];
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
        'Existing manifest header differs from the fixed 26-column header',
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
    // ListToCsvConverter already emits LF; normalize any library-specific
    // trailing line separator without rewriting a single existing byte.
    final payload = encoded.endsWith('\n') ? encoded : '$encoded\n';
    await file.writeAsString(payload, mode: FileMode.append, flush: true);
    return lines.where((line) => line.isNotEmpty).toList(growable: false);
  }
}

typedef CsvEncoder = ListToCsvConverter;
