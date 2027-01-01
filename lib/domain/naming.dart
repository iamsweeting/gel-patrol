import 'dart:io';

import 'package:path/path.dart' as p;

/// Files whose names carry the analysis base and a version / revision.
enum ArtifactKind { raw, annot, dataJson, dataCsv, report }

extension ArtifactKindInfo on ArtifactKind {
  String get directoryName => switch (this) {
    ArtifactKind.raw => 'raw',
    ArtifactKind.annot => 'annot',
    ArtifactKind.dataJson || ArtifactKind.dataCsv => 'data',
    ArtifactKind.report => 'report',
  };

  String get extension => switch (this) {
    ArtifactKind.raw || ArtifactKind.annot => 'png',
    ArtifactKind.dataJson => 'json',
    ArtifactKind.dataCsv => 'csv',
    ArtifactKind.report => 'pdf',
  };

  bool get isRevisioned => this != ArtifactKind.raw;
}

/// A parsed managed filename. Raw names have no version or revision.
class ParsedFileName {
  const ParsedFileName({
    required this.fileName,
    required this.kind,
    required this.base,
    this.project,
    this.rawSampleId,
    this.capturedAt,
    this.major,
    this.minor,
    this.revision,
  });

  final String fileName;
  final ArtifactKind kind;

  /// `{project}_{sampleId}_{yyyyMMdd_HHmmss}` (never includes the `RAW_` prefix).
  final String base;
  final String? project;
  final String? rawSampleId;
  final DateTime? capturedAt;
  final int? major;
  final int? minor;
  final int? revision;

  bool get isRaw => kind == ArtifactKind.raw;

  String get algorithmVersion =>
      major == null || minor == null ? '' : '$major.$minor';

  @override
  String toString() => 'ParsedFileName($fileName, kind=$kind, base=$base)';
}

/// The one and only implementation of the user-visible naming rules.
///
/// Generated names are strictly reversible by [parse].  All *input* project /
/// raw-sample-id values go through [sanitizeSegment]; derived names are built
/// from an already sanitized [base] and are never re-sanitized (which would
/// hide malformed values).
class FileNaming {
  FileNaming._();

  static final RegExp _rawPattern = RegExp(
    r'^RAW_([A-Za-z0-9.-]+)_([A-Za-z0-9.-]+)_(\d{8}_\d{6})\.png$',
  );
  static final RegExp _annotPattern = RegExp(
    r'^ANNOT_(.+)_v(\d+)\.(\d+)_r(\d{4})\.png$',
  );
  static final RegExp _dataPattern = RegExp(
    r'^DATA_(.+)_v(\d+)\.(\d+)_r(\d{4})\.(json|csv)$',
  );
  static final RegExp _reportPattern = RegExp(
    r'^REPORT_(.+)_v(\d+)\.(\d+)_r(\d{4})\.pdf$',
  );
  static final RegExp _basePattern = RegExp(
    r'^([A-Za-z0-9.-]+)_([A-Za-z0-9.-]+)_(\d{8}_\d{6})$',
  );
  static final RegExp _batchPattern = RegExp(r'^\d{8}_[A-Za-z0-9]{1,8}$');
  static final RegExp _stampPattern = RegExp(r'^\d{8}_\d{6}$');
  static final RegExp laneIdPattern = RegExp(r'^L[0-9]{2,}$');
  static final RegExp bandIdPattern = RegExp(r'^L[0-9]{2,}_B[0-9]{2,}$');

  /// Replaces underscores and every other disallowed run with one `-`, trims
  /// leading / trailing `-`, preserves case, and rejects an empty result.
  static String sanitizeSegment(String input) {
    final replaced = input
        .replaceAll('_', '-')
        .replaceAll(RegExp(r'[^A-Za-z0-9.-]'), '-')
        .replaceAll(RegExp('-+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    if (replaced.isEmpty) {
      throw ArgumentError.value(input, 'input', 'ID is empty after sanitizing');
    }
    if (replaced == '.' || replaced == '..') {
      throw ArgumentError.value(input, 'input', 'ID cannot be a path segment');
    }
    return replaced;
  }

  static String _two(int value) => value.toString().padLeft(2, '0');

  static String _four(int value) => value.toString().padLeft(4, '0');

  /// Stable lane ID for one revision: `L` + at least two digits, derived from
  /// the final left-to-right 1-based lane index. No random/time component.
  static String laneId(int laneIndex) {
    if (laneIndex < 1) {
      throw ArgumentError.value(laneIndex, 'laneIndex', 'must be >= 1');
    }
    return 'L${laneIndex.toString().padLeft(2, '0')}';
  }

  /// Parses a 1-based lane index from a lane_id (`L01`) or a band_id
  /// (`L01_B02`). Returns null when [ref] is null or has no valid `L<digits>`
  /// prefix. Parsing is intentionally lenient about leading zeros and a
  /// missing two-digit minimum so legacy data remains readable.
  static int? laneIndexFromRef(String? ref) {
    if (ref == null) return null;
    final lanePart = ref.contains('_') ? ref.split('_').first : ref;
    final match = RegExp(r'^L([0-9]+)$').firstMatch(lanePart);
    if (match == null) return null;
    final value = int.tryParse(match.group(1)!);
    return (value != null && value >= 1) ? value : null;
  }

  /// Stable band ID for one revision: `<lane_id>_B<at least two digits>`.
  /// [bandOrdinal] is the 1-based top-to-bottom order within that lane.
  static String bandId({
    required int laneIndex,
    required int bandOrdinal,
  }) => bandIdForLane(
    laneId: laneId(laneIndex),
    bandOrdinal: bandOrdinal,
  );

  static String bandIdForLane({
    required String laneId,
    required int bandOrdinal,
  }) {
    if (!laneIdPattern.hasMatch(laneId)) {
      throw ArgumentError.value(laneId, 'laneId', 'expected ^L[0-9]{2,}\$');
    }
    if (bandOrdinal < 1) {
      throw ArgumentError.value(bandOrdinal, 'bandOrdinal', 'must be >= 1');
    }
    return '${laneId}_B${bandOrdinal.toString().padLeft(2, '0')}';
  }

  /// Formats the local wall-clock fields as `yyyyMMdd_HHmmss`.
  static String timestamp(DateTime value) {
    final y = value.year.toString().padLeft(4, '0');
    final mo = _two(value.month);
    final d = _two(value.day);
    final h = _two(value.hour);
    final mi = _two(value.minute);
    final s = _two(value.second);
    return '$y$mo${d}_$h$mi$s';
  }

  /// Parses `yyyyMMdd_HHmmss` and rejects impossible calendar values.
  static DateTime parseTimestamp(String value) {
    if (!_stampPattern.hasMatch(value)) {
      throw FormatException('Invalid timestamp: $value');
    }
    final year = int.parse(value.substring(0, 4));
    final month = int.parse(value.substring(4, 6));
    final day = int.parse(value.substring(6, 8));
    final hour = int.parse(value.substring(9, 11));
    final minute = int.parse(value.substring(11, 13));
    final second = int.parse(value.substring(13, 15));
    final parsed = DateTime(year, month, day, hour, minute, second);
    if (parsed.year != year ||
        parsed.month != month ||
        parsed.day != day ||
        parsed.hour != hour ||
        parsed.minute != minute ||
        parsed.second != second) {
      throw FormatException('Invalid calendar timestamp: $value');
    }
    return parsed;
  }

  /// `{project}_{sampleId}_{yyyyMMdd_HHmmss}` after sanitizing the two IDs.
  static String baseName({
    required String project,
    required String sampleId,
    required DateTime capturedAt,
  }) {
    final safeProject = sanitizeSegment(project);
    final safeSample = sanitizeSegment(sampleId);
    return '${safeProject}_${safeSample}_${timestamp(capturedAt)}';
  }

  static String rawFileName({
    required String project,
    required String sampleId,
    required DateTime capturedAt,
  }) =>
      'RAW_${baseName(project: project, sampleId: sampleId, capturedAt: capturedAt)}.png';

  static String formatAlgorithmVersion(int major, int minor) => '$major.$minor';

  /// `v{major}.{minor}` used in derived filenames.
  static String versionLabel(int major, int minor) {
    if (major < 0 || minor < 0) {
      throw ArgumentError('Algorithm version parts must be non-negative');
    }
    return 'v${formatAlgorithmVersion(major, minor)}';
  }

  /// `r0001` … `r9999`.  The format has no revision 0 and no > 4-digit rollover.
  static String revisionLabel(int revision) {
    if (revision < 1 || revision > 9999) {
      throw ArgumentError.value(revision, 'revision', 'must be 1..9999');
    }
    return 'r${_four(revision)}';
  }

  static String _requireBase(String base) {
    if (!_basePattern.hasMatch(base)) {
      throw ArgumentError.value(base, 'base', 'is not a canonical RAW base');
    }
    return base;
  }

  static String annotatedFileName(
    String base, {
    required int major,
    required int minor,
    required int revision,
  }) =>
      'ANNOT_${_requireBase(base)}_${versionLabel(major, minor)}_${revisionLabel(revision)}.png';

  /// [extension] is `json` or `csv`.
  static String dataFileName(
    String base, {
    required int major,
    required int minor,
    required int revision,
    required String extension,
  }) {
    if (extension != 'json' && extension != 'csv') {
      throw ArgumentError.value(extension, 'extension', 'must be json or csv');
    }
    return 'DATA_${_requireBase(base)}_${versionLabel(major, minor)}_${revisionLabel(revision)}.$extension';
  }

  static String reportFileName(
    String base, {
    required int major,
    required int minor,
    required int revision,
  }) =>
      'REPORT_${_requireBase(base)}_${versionLabel(major, minor)}_${revisionLabel(revision)}.pdf';

  static String artifactFileName({
    required ArtifactKind kind,
    required String base,
    required int major,
    required int minor,
    required int revision,
  }) => switch (kind) {
    ArtifactKind.annot => annotatedFileName(
      base,
      major: major,
      minor: minor,
      revision: revision,
    ),
    ArtifactKind.dataJson => dataFileName(
      base,
      major: major,
      minor: minor,
      revision: revision,
      extension: 'json',
    ),
    ArtifactKind.dataCsv => dataFileName(
      base,
      major: major,
      minor: minor,
      revision: revision,
      extension: 'csv',
    ),
    ArtifactKind.report => reportFileName(
      base,
      major: major,
      minor: minor,
      revision: revision,
    ),
    ArtifactKind.raw => throw ArgumentError(
      'RAW names are generated by rawFileName()',
    ),
  };

  /// Parses a managed name and throws [FormatException] for anything else.
  static ParsedFileName parse(String fileName) {
    final raw = _rawPattern.firstMatch(fileName);
    if (raw != null) {
      final project = raw.group(1)!;
      final sample = raw.group(2)!;
      final stamp = raw.group(3)!;
      return ParsedFileName(
        fileName: fileName,
        kind: ArtifactKind.raw,
        base: '${project}_${sample}_$stamp',
        project: project,
        rawSampleId: sample,
        capturedAt: parseTimestamp(stamp),
      );
    }

    for (final artifact in ArtifactKind.values) {
      if (artifact == ArtifactKind.raw || artifact == ArtifactKind.dataJson) {
        continue;
      }
      final RegExp pattern;
      switch (artifact) {
        case ArtifactKind.annot:
          pattern = _annotPattern;
        case ArtifactKind.dataCsv:
          pattern = _dataPattern;
        case ArtifactKind.report:
          pattern = _reportPattern;
        default:
          continue;
      }
      final match = pattern.firstMatch(fileName);
      if (match == null) continue;
      if (artifact == ArtifactKind.dataCsv && match.group(5) != 'csv') {
        continue;
      }
      final base = match.group(1)!;
      final baseMatch = _basePattern.firstMatch(base);
      if (baseMatch == null) {
        throw FormatException('Invalid base in managed filename: $fileName');
      }
      return ParsedFileName(
        fileName: fileName,
        kind: artifact,
        base: base,
        project: baseMatch.group(1),
        rawSampleId: baseMatch.group(2),
        capturedAt: parseTimestamp(baseMatch.group(3)!),
        major: int.parse(match.group(2)!),
        minor: int.parse(match.group(3)!),
        revision: int.parse(match.group(4)!),
      );
    }

    final data = _dataPattern.firstMatch(fileName);
    if (data != null) {
      final base = data.group(1)!;
      final baseMatch = _basePattern.firstMatch(base);
      if (baseMatch == null) {
        throw FormatException('Invalid base in managed filename: $fileName');
      }
      return ParsedFileName(
        fileName: fileName,
        kind: data.group(5) == 'json'
            ? ArtifactKind.dataJson
            : ArtifactKind.dataCsv,
        base: base,
        project: baseMatch.group(1),
        rawSampleId: baseMatch.group(2),
        capturedAt: parseTimestamp(baseMatch.group(3)!),
        major: int.parse(data.group(2)!),
        minor: int.parse(data.group(3)!),
        revision: int.parse(data.group(4)!),
      );
    }
    throw FormatException('Not a managed GelPatrol filename: $fileName');
  }

  static ParsedFileName? tryParse(String fileName) {
    try {
      return parse(fileName);
    } on FormatException {
      return null;
    }
  }

  /// Highest existing revision across ANNOT/DATA/REPORT for this base and
  /// algorithm version, plus one.  Returns 1 when none exist.
  static int nextRevision({
    required String base,
    required int major,
    required int minor,
    required Iterable<String> existingFileNames,
  }) {
    _requireBase(base);
    var highest = 0;
    for (final rawName in existingFileNames) {
      final ParsedFileName parsed;
      try {
        parsed = parse(rawName);
      } on FormatException {
        continue;
      }
      if (parsed.isRaw ||
          parsed.base != base ||
          parsed.major != major ||
          parsed.minor != minor) {
        continue;
      }
      if (parsed.revision! > highest) highest = parsed.revision!;
    }
    if (highest >= 9999) {
      throw ArgumentError('Revision limit 9999 reached for $base');
    }
    return highest + 1;
  }

  static String nextRevisionedFileName({
    required ArtifactKind kind,
    required String base,
    required int major,
    required int minor,
    required Iterable<String> existingFileNames,
  }) {
    if (!kind.isRevisioned) {
      throw ArgumentError('use rawFileName() for RAW');
    }
    final revision = nextRevision(
      base: base,
      major: major,
      minor: minor,
      existingFileNames: existingFileNames,
    );
    return artifactFileName(
      kind: kind,
      base: base,
      major: major,
      minor: minor,
      revision: revision,
    );
  }

  static String batchDirectory({
    required String appHome,
    required String project,
    required String batch,
  }) {
    if (!_batchPattern.hasMatch(batch)) {
      throw ArgumentError.value(
        batch,
        'batch',
        'expected yyyyMMdd_<alnum1..8>',
      );
    }
    final date = batch.substring(0, 8);
    parseTimestamp('${date}_000000');
    return p.join(appHome, sanitizeSegment(project), batch);
  }

  /// RAW never gets an implicit next revision: an existing target is an error.
  static void ensureRawWritable({
    required String rawDirectory,
    required String rawFileName,
  }) {
    final parsed = parse(rawFileName);
    if (parsed.kind != ArtifactKind.raw) {
      throw ArgumentError.value(rawFileName, 'rawFileName', 'not a RAW name');
    }
    if (File(p.join(rawDirectory, rawFileName)).existsSync()) {
      throw FileSystemException(
        'RAW already exists; refusing to overwrite',
        rawFileName,
      );
    }
  }
}
