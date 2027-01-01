import 'band.dart';
import 'calibration.dart';
import 'lane.dart';
import 'quality.dart';
import '../size_status_resolver.dart';
import '../params.dart';
import '../lane_aggregates.dart';

/// Formats a local or UTC [DateTime] as ISO-8601 with an explicit offset.
String formatIso8601WithOffset(DateTime value) {
  String two(int n) => n.toString().padLeft(2, '0');
  String three(int n) => n.toString().padLeft(3, '0');
  final offset = value.timeZoneOffset;
  final sign = offset.isNegative ? '-' : '+';
  final totalMinutes = offset.inMinutes.abs();
  final offsetText =
      '$sign${two(totalMinutes ~/ 60)}:${two(totalMinutes % 60)}';
  final y = value.year.toString().padLeft(4, '0');
  final ms = three(value.millisecond);
  return '$y-${two(value.month)}-${two(value.day)}T'
      '${two(value.hour)}:${two(value.minute)}:${two(value.second)}'
      '.$ms$offsetText';
}

/// v0.4 analysis_id: `<RAW file base>:<algorithm version>:r<4+ digits>`.
/// Artifact file names stay on the legacy `_{V}_r{RRRR}` spelling.
String canonicalAnalysisId({
  required String baseName,
  required String algoVersion,
  required int revision,
}) {
  final rawBase = baseName.startsWith('RAW_') ? baseName : 'RAW_$baseName';
  return '$rawBase:$algoVersion:r${revision.toString().padLeft(4, '0')}';
}

/// Complete result of one analysis revision. All fields are pure Dart data.
class AnalysisRun {
  AnalysisRun({
    this.schemaVersion = '2.0',
    this.paramsCalibrationStatus = ParamCalibrationStatus.uncalibrated,
    this.assayType = 'nucleic_acid_agarose',
    this.assayInput = 'auto',
    required String analysisId,
    required this.baseName,
    required this.analyzedAt,
    required this.project,
    required this.batch,
    required this.operator,
    required this.algoVersion,
    required this.revision,
    this.parentRevision,
    required this.paramsSnapshotSha256,
    required this.rawFile,
    required this.rawSha25612,
    required String unit,
    required List<Lane> lanes,
    required List<Band> bands,
    required this.calibration,
    required this.overallStatus,
    List<String> statusReasons = const <String>[],
    this.quality,
    Map<String, Object?> v04Extras = const <String, Object?>{},
  }) : analysisId = canonicalAnalysisId(
         baseName: baseName,
         algoVersion: algoVersion,
         revision: revision,
       ),
       unit = normalizeSizeUnit(unit),
       lanes = List<Lane>.unmodifiable(lanes),
       bands = List<Band>.unmodifiable(bands),
       statusReasons = List<String>.unmodifiable(statusReasons),
       v04Extras = Map<String, Object?>.unmodifiable(v04Extras) {
    if (revision < 1 || revision > 9999) {
      throw ArgumentError.value(revision, 'revision', 'must be 1..9999');
    }
    if (assayInput != 'dna' && assayInput != 'protein' && assayInput != 'auto') {
      throw ArgumentError.value(
        assayInput,
        'assayInput',
        'must be dna, protein or auto',
      );
    }
    if (laneCount < 1) {
      throw ArgumentError('AnalysisRun must contain at least one lane');
    }
    final laneIndexes = lanes.map((lane) => lane.index).toSet();
    if (laneIndexes.length != lanes.length || !laneIndexes.contains(1)) {
      throw ArgumentError('Lane indexes must be unique and include lane 1');
    }
    for (final band in bands) {
      if (!laneIndexes.contains(band.laneIndex)) {
        throw ArgumentError('Band references missing lane ${band.laneIndex}');
      }
    }
  }

  final String schemaVersion;
  final ParamCalibrationStatus paramsCalibrationStatus;
  final String assayType;
  final String assayInput;
  final String analysisId;

  /// RAW basename without `RAW_` prefix / extension: project_sample_timestamp.
  final String baseName;
  final String analyzedAt;
  final String project;
  final String batch;
  final String operator;
  final String algoVersion;
  final int revision;
  final int? parentRevision;
  final String paramsSnapshotSha256;
  final String rawFile;
  final String rawSha25612;
  final String unit;
  final List<Lane> lanes;
  final List<Band> bands;
  final CalibrationCurve? calibration;
  final LaneStatus overallStatus;
  final List<String> statusReasons;

  final QualityReport? quality;

  /// Optional data-spec v0.4 root objects supplied by the real stage-3
  /// processor (`raw_image`, `geometry`, `parameters_snapshot`,
  /// `quantification`, `warnings`, ...). The stage-2 fake leaves this empty so
  /// all existing stage-2 fixtures stay byte-identical.
  final Map<String, Object?> v04Extras;

  int get laneCount => lanes.length;
  int get bandCount => bands.length;

  List<Band> bandsForLane(int laneIndex) => bands
      .where((band) => band.laneIndex == laneIndex)
      .toList(growable: false);

  List<LaneStatus> get laneStatuses => <LaneStatus>[
    for (final lane in lanes)
      SizeStatusResolver.resolveLaneStatus(
        lane: lane,
        laneBands: bandsForLane(lane.index),
      ),
  ];

  AnalysisRun copyWith({
    String? schemaVersion,
    ParamCalibrationStatus? paramsCalibrationStatus,
    String? assayType,
    String? assayInput,
    String? analysisId,
    String? baseName,
    String? analyzedAt,
    String? project,
    String? batch,
    String? operator,
    String? algoVersion,
    int? revision,
    Object? parentRevision = _unsetRunValue,
    String? paramsSnapshotSha256,
    String? rawFile,
    String? rawSha25612,
    String? unit,
    List<Lane>? lanes,
    List<Band>? bands,
    Object? calibration = _unsetRunValue,
    LaneStatus? overallStatus,
    List<String>? statusReasons,
    Object? quality = _unsetRunValue,
    Map<String, Object?>? v04Extras,
  }) => AnalysisRun(
    schemaVersion: schemaVersion ?? this.schemaVersion,
    paramsCalibrationStatus:
        paramsCalibrationStatus ?? this.paramsCalibrationStatus,
    assayType: assayType ?? this.assayType,
    assayInput: assayInput ?? this.assayInput,
    analysisId: analysisId ?? this.analysisId,
    baseName: baseName ?? this.baseName,
    analyzedAt: analyzedAt ?? this.analyzedAt,
    project: project ?? this.project,
    batch: batch ?? this.batch,
    operator: operator ?? this.operator,
    algoVersion: algoVersion ?? this.algoVersion,
    revision: revision ?? this.revision,
    parentRevision: identical(parentRevision, _unsetRunValue)
        ? this.parentRevision
        : parentRevision as int?,
    paramsSnapshotSha256: paramsSnapshotSha256 ?? this.paramsSnapshotSha256,
    rawFile: rawFile ?? this.rawFile,
    rawSha25612: rawSha25612 ?? this.rawSha25612,
    unit: unit ?? this.unit,
    lanes: lanes ?? this.lanes,
    bands: bands ?? this.bands,
    calibration: identical(calibration, _unsetRunValue)
        ? this.calibration
        : calibration as CalibrationCurve?,
    overallStatus: overallStatus ?? this.overallStatus,
    statusReasons: statusReasons ?? this.statusReasons,
    quality: identical(quality, _unsetRunValue)
        ? this.quality
        : quality as QualityReport?,
    v04Extras: v04Extras ?? this.v04Extras,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'analysis_id': analysisId,
    'assay_type': assayType,
    'assay_input': assayInput,
    'bands': bands.map((band) => band.toJson()).toList(growable: false),
    'calibration': calibration?.toJson(),
    'lanes': <Map<String, Object?>>[
      for (final lane in lanes)
        <String, Object?>{
          ...lane.toJson(),
          ...() {
            final aggregates = LaneAggregates.of(bandsForLane(lane.index));
            return <String, Object?>{
              'area_au': aggregates.areaAu,
              'rf_start': aggregates.rfStart,
              'rf_end': aggregates.rfEnd,
            };
          }(),
        },
    ],
    'operator': operator,
    'overall_status': overallStatus.wireName,
    'params_calibration_status': paramsCalibrationStatus.wireName,
    'parent_revision': parentRevision,
    'quality': quality?.toJson(),
    'revision': revision,
    'schema_version': schemaVersion,
    'status_reasons': statusReasons,
    ...v04Extras,
    if (!v04Extras.containsKey('algorithm_version'))
      'algorithm_version': algoVersion,
    if (!v04Extras.containsKey('created_at')) 'created_at': analyzedAt,
    if (!v04Extras.containsKey('project_code')) 'project_code': project,
    if (!v04Extras.containsKey('batch_id')) 'batch_id': batch,
    if (!v04Extras.containsKey('size_unit')) 'size_unit': unit,
    if (!v04Extras.containsKey('raw_image'))
      'raw_image': <String, Object?>{
        'file_name': rawFile,
        'sha256': rawSha25612,
      },
    if (!v04Extras.containsKey('parameters_snapshot_sha256'))
      'parameters_snapshot_sha256': paramsSnapshotSha256,
  };

  factory AnalysisRun.fromJson(Map<String, Object?> json) {
    final rawLanes = (json['lanes'] as List<Object?>)
        .cast<Map<String, Object?>>();
    final rawBands = (json['bands'] as List<Object?>)
        .cast<Map<String, Object?>>();
    final rawMain =
        (json['main_band_index'] as List<Object?>?) ?? const <Object?>[];
    final rawFileName = _rawFileName(json);
    final bands = rawBands.map(Band.fromJson).toList(growable: false);
    final baseLanes = rawLanes.map(Lane.fromJson).toList(growable: false);
    final legacyIndexByLane = <int, int?>{
      for (final raw in rawMain)
        ((raw as Map<Object?, Object?>)['lane_index'] as int):
            (raw['band_index'] as int?),
    };
    final lanes = <Lane>[
      for (var i = 0; i < baseLanes.length; i++)
        _applyLegacyMainBandId(
          baseLanes[i],
          rawLanes[i],
          bands,
          legacyIndexByLane,
        ),
    ];
    return AnalysisRun(
      schemaVersion: (json['schema_version'] as String?) ?? '2.0',
      paramsCalibrationStatus: paramCalibrationStatusFromWire(
        (json['params_calibration_status'] as String?) ?? 'uncalibrated',
      ),
      assayType: (json['assay_type'] as String?) ?? 'nucleic_acid_agarose',
      assayInput: (json['assay_input'] as String?) ?? 'auto',
      analysisId: json['analysis_id'] as String,
      baseName: _deriveBase(rawFileName),
      analyzedAt: _requiredRootString(json, 'analyzed_at', 'created_at'),
      project: _requiredRootString(json, 'project', 'project_code'),
      batch: _requiredRootString(json, 'batch', 'batch_id'),
      operator: json['operator'] as String,
      algoVersion: _requiredRootString(
        json,
        'algo_version',
        'algorithm_version',
      ),
      revision: json['revision'] as int,
      parentRevision: json['parent_revision'] as int?,
      paramsSnapshotSha256: _requiredRootString(
        json,
        'parameters_snapshot_sha256',
        'params_snapshot_sha256',
      ),
      rawFile: rawFileName,
      rawSha25612: _rawSha25612(json),
      unit: _requiredRootString(json, 'unit', 'size_unit'),
      lanes: lanes,
      bands: bands,
      calibration: json['calibration'] == null
          ? null
          : CalibrationCurve.fromJson(
              (json['calibration'] as Map<Object?, Object?>)
                  .cast<String, Object?>(),
            ),
      overallStatus: _laneStatusFromWire(json['overall_status'] as String),
      statusReasons:
          ((json['status_reasons'] as List<Object?>?) ?? const <Object?>[])
              .cast<String>(),
      quality: json['quality'] == null
          ? null
          : QualityReport.fromJson(
              (json['quality'] as Map<Object?, Object?>)
                  .cast<String, Object?>(),
            ),
    );
  }
}

Lane _applyLegacyMainBandId(
  Lane lane,
  Map<String, Object?> rawLane,
  List<Band> bands,
  Map<int, int?> legacyIndexByLane,
) {
  if (rawLane['main_band_id'] != null) return lane;
  final legacyIndex = legacyIndexByLane[lane.index];
  if (legacyIndex == null) return lane;
  final laneBands = bands
      .where((band) => band.laneIndex == lane.index)
      .toList(growable: false);
  if (legacyIndex < 0 || legacyIndex >= laneBands.length) {
    throw FormatException(
      'Legacy main_band_index $legacyIndex out of range for lane ${lane.index}',
    );
  }
  return lane.copyWith(mainBandId: laneBands[legacyIndex].bandId);
}

LaneStatus _laneStatusFromWire(String value) => switch (value) {
  'ok' => LaneStatus.ok,
  'provisional' => LaneStatus.provisional,
  'unassigned' => LaneStatus.unassigned,
  'provisional_unassigned' => LaneStatus.provisionalUnassigned,
  _ => throw FormatException('Unknown overall_status: $value'),
};

String _deriveBase(String rawFile) {
  var base = rawFile;
  if (base.startsWith('RAW_')) {
    base = base.substring(4);
  }
  final dot = base.lastIndexOf('.');
  if (dot > 0) base = base.substring(0, dot);
  return base;
}

String _requiredRootString(
  Map<String, Object?> json,
  String legacyKey,
  String canonicalKey,
) {
  final legacy = json[legacyKey];
  if (legacy is String && legacy.isNotEmpty) return legacy;
  final canonical = json[canonicalKey];
  if (canonical is String && canonical.isNotEmpty) return canonical;
  throw FormatException(
    'AnalysisRun.$legacyKey or AnalysisRun.$canonicalKey is required',
  );
}

String _rawFileName(Map<String, Object?> json) {
  final legacy = json['raw_file'];
  if (legacy is String && legacy.isNotEmpty) return legacy;
  final rawImage = json['raw_image'];
  if (rawImage is Map) {
    final fileName = rawImage['file_name'];
    if (fileName is String && fileName.isNotEmpty) return fileName;
  }
  throw const FormatException(
    'AnalysisRun.raw_file or AnalysisRun.raw_image.file_name is required',
  );
}

String _rawSha25612(Map<String, Object?> json) {
  final legacy = json['raw_sha256_12'];
  if (legacy is String && legacy.isNotEmpty) return legacy;
  final rawImage = json['raw_image'];
  if (rawImage is Map) {
    final sha256 = rawImage['sha256'];
    if (sha256 is String && sha256.length >= 12) {
      return sha256.substring(0, 12);
    }
  }
  throw const FormatException(
    'AnalysisRun.raw_sha256_12 or AnalysisRun.raw_image.sha256 is required',
  );
}

const Object _unsetRunValue = Object();
