import 'dart:math' as math;

import '../naming.dart';
import 'lane_profile.dart';

/// Final lane roles. `empty` exists for early detection output only; an
/// empty lane cannot carry a sample id and is not written as a final lane.
enum LaneRole { marker, sample, empty }

/// How a lane's sample id originated. `none` means no bound id.
enum SampleIdSource { manual, auto, none }

/// Binding state from the updated data specification (v0.3, section 5.13).
enum SampleIdStatus { assigned, unassigned, notApplicable }

/// Source of the Rf denominator position for a lane.
enum FrontSource { auto, manual, provisionalBottom, manualProvisional, none }

enum OriginSource { auto, manual, none }

enum RoleSource { auto, manual }

extension RoleSourceInfo on RoleSource {
  String get wireName => name;
}

/// The real processor currently uses the rectified top edge y=0 as the
/// origin convention (no origin detector exists yet). Keep `origin_source=auto`
/// because v0.4 has no `assumed` enum, but record this code on the lane and in
/// the root warnings until a real origin detector replaces it.
const String kOriginAssumedTopEdge = 'ORIGIN_ASSUMED_TOP_EDGE';
const String kOriginAssumedTopEdgeMessage =
    'origin detection is not implemented; origin_s_px is the rectified image '
    'top edge (y=0) convention';

extension OriginSourceInfo on OriginSource {
  String get wireName => switch (this) {
    OriginSource.auto => 'auto',
    OriginSource.manual => 'manual',
    OriginSource.none => 'none',
  };
}

enum RfStatus { valid, provisional, beforeOrigin, beyondFront, notCalculable }

extension RfStatusInfo on RfStatus {
  String get wireName => switch (this) {
    RfStatus.valid => 'valid',
    RfStatus.provisional => 'provisional',
    RfStatus.beforeOrigin => 'before_origin',
    RfStatus.beyondFront => 'beyond_front',
    RfStatus.notCalculable => 'not_calculable',
  };
}

RfStatus rfStatusFromWire(String value) => switch (value) {
  'valid' => RfStatus.valid,
  'provisional' => RfStatus.provisional,
  'before_origin' => RfStatus.beforeOrigin,
  'beyond_front' => RfStatus.beyondFront,
  'not_calculable' => RfStatus.notCalculable,
  _ => throw FormatException('Unknown rf_status: $value'),
};

/// Validates and freezes a polyline in rectified pixel coordinates.
/// Consecutive y values must be nondecreasing, as required for a migration
/// centerline from top to bottom.
List<List<double>> normalizeCenterline(List<List<double>> points) {
  if (points.length < 2) {
    throw ArgumentError('centerlinePx must contain at least two points');
  }
  final out = <List<double>>[];
  double? previousY;
  for (final point in points) {
    if (point.length != 2) {
      throw ArgumentError('centerline point must be [x_px, y_px]');
    }
    final x = point[0];
    final y = point[1];
    if (!x.isFinite || !y.isFinite || y < 0) {
      throw ArgumentError('centerline point must be finite and y >= 0');
    }
    if (previousY != null && y < previousY) {
      throw ArgumentError('centerline y must be nondecreasing');
    }
    previousY = y;
    out.add(List<double>.unmodifiable(<double>[x, y]));
  }
  return List<List<double>>.unmodifiable(out);
}

/// Cumulative Euclidean arc length at every centerline vertex; index 0 is 0.
List<double> cumulativeArcLengths(List<List<double>> points) {
  final cumulative = <double>[0.0];
  for (var i = 1; i < points.length; i++) {
    final dx = points[i][0] - points[i - 1][0];
    final dy = points[i][1] - points[i - 1][1];
    cumulative.add(cumulative.last + math.sqrt(dx * dx + dy * dy));
  }
  return List<double>.unmodifiable(cumulative);
}

extension FrontSourceInfo on FrontSource {
  String get wireName => switch (this) {
    FrontSource.auto => 'auto',
    FrontSource.manual => 'manual',
    FrontSource.provisionalBottom => 'provisional_bottom',
    FrontSource.manualProvisional => 'manual_provisional',
    FrontSource.none => 'none',
  };

  bool get isProvisional =>
      this == FrontSource.provisionalBottom ||
      this == FrontSource.manualProvisional;

  bool get isConfirmed =>
      this == FrontSource.auto || this == FrontSource.manual;
}

/// Per-run aggregate status (also used as the per-lane status).
enum LaneStatus { ok, provisional, unassigned, provisionalUnassigned }

extension LaneStatusInfo on LaneStatus {
  String get wireName => switch (this) {
    LaneStatus.ok => 'ok',
    LaneStatus.provisional => 'provisional',
    LaneStatus.unassigned => 'unassigned',
    LaneStatus.provisionalUnassigned => 'provisional_unassigned',
  };

  int get severity => switch (this) {
    LaneStatus.ok => 0,
    LaneStatus.provisional => 1,
    LaneStatus.unassigned => 2,
    LaneStatus.provisionalUnassigned => 3,
  };
}

String sampleIdSourceWire(SampleIdSource value) => switch (value) {
  SampleIdSource.manual => 'manual',
  SampleIdSource.auto => 'auto',
  SampleIdSource.none => 'none',
};

String sampleIdStatusWire(SampleIdStatus value) => switch (value) {
  SampleIdStatus.assigned => 'assigned',
  SampleIdStatus.unassigned => 'unassigned',
  SampleIdStatus.notApplicable => 'not_applicable',
};

SampleIdStatus sampleIdStatusFromWire(String value) => switch (value) {
  'assigned' => SampleIdStatus.assigned,
  'unassigned' => SampleIdStatus.unassigned,
  'not_applicable' => SampleIdStatus.notApplicable,
  _ => throw FormatException('Unknown sample_id_status: $value'),
};

SampleIdSource sampleIdSourceFromWire(String value) => switch (value) {
  'manual' => SampleIdSource.manual,
  'auto' => SampleIdSource.auto,
  'none' => SampleIdSource.none,
  _ => throw FormatException('Unknown sample_id_source: $value'),
};

FrontSource frontSourceFromWire(String value) => switch (value) {
  'auto' => FrontSource.auto,
  'manual' => FrontSource.manual,
  'provisional_bottom' => FrontSource.provisionalBottom,
  'manual_provisional' => FrontSource.manualProvisional,
  'none' => FrontSource.none,
  _ => throw FormatException('Unknown front_source: $value'),
};

/// One lane. `index` is the 1-based, left-to-right position among all lanes,
/// including marker lanes. A lane has at most one sample id.
class Lane {
  Lane({
    required this.index,
    required this.xLeft,
    required this.xRight,
    required this.xCenter,
    required this.role,
    this.roleSource = RoleSource.auto,
    this.diagnosticProfile,
    required this.sampleId,
    required this.bandCount,
    SampleIdSource? sampleIdSource,
    SampleIdStatus? sampleIdStatus,
    this.frontSource = FrontSource.auto,
    this.topRefY,
    this.dyeFrontY,
    required List<List<double>> centerlinePx,
    Object? mainBandId = _unset,
    List<String> statusReasons = const <String>[],
  }) : sampleIdSource =
           sampleIdSource ??
           (role == LaneRole.sample && sampleId != null
               ? SampleIdSource.manual
               : SampleIdSource.none),
       sampleIdStatus =
           sampleIdStatus ??
           (role == LaneRole.sample
               ? (sampleId == null
                     ? SampleIdStatus.unassigned
                     : SampleIdStatus.assigned)
               : SampleIdStatus.notApplicable),
       centerlinePx = normalizeCenterline(centerlinePx),
       mainBandId = identical(mainBandId, _unset)
           ? null
           : mainBandId as String?,
       statusReasons = List<String>.unmodifiable(statusReasons) {
    if (index < 1) {
      throw ArgumentError.value(index, 'index', 'must be 1-based');
    }
    if (xRight < xLeft) {
      throw ArgumentError('xRight must not be less than xLeft');
    }
    if (bandCount < 0) {
      throw ArgumentError.value(bandCount, 'bandCount', 'must be >= 0');
    }
    for (final point in this.centerlinePx) {
      if (point[0] < xLeft || point[0] > xRight) {
        throw ArgumentError('centerline x must lie inside the lane ROI');
      }
    }
    _validateBinding();
  }

  final int index;
  final double xLeft;
  final double xRight;
  final double xCenter;
  final LaneRole role;
  final RoleSource roleSource;
  final LaneDiagnosticProfile? diagnosticProfile;
  final String? sampleId;
  final int bandCount;
  final SampleIdSource sampleIdSource;
  final SampleIdStatus sampleIdStatus;
  final FrontSource frontSource;
  final double? topRefY;
  final double? dyeFrontY;
  final List<List<double>> centerlinePx;
  final String? mainBandId;

  /// Extra reason codes such as `id_conflict`; never used as a status source.
  final List<String> statusReasons;

  void _validateBinding() {
    if (sampleId == '') {
      throw ArgumentError('sampleId must be null rather than an empty string');
    }
    if (role == LaneRole.sample) {
      if (sampleIdStatus == SampleIdStatus.assigned) {
        if (sampleId == null) {
          throw ArgumentError('assigned sample lane must carry a sampleId');
        }
        if (sampleIdSource != SampleIdSource.manual &&
            sampleIdSource != SampleIdSource.auto) {
          throw ArgumentError(
            'assigned sample lane must have manual/auto source',
          );
        }
      } else if (sampleIdStatus == SampleIdStatus.unassigned) {
        if (sampleId != null || sampleIdSource != SampleIdSource.none) {
          throw ArgumentError(
            'unassigned sample lane must have null id and source none',
          );
        }
      } else {
        throw ArgumentError('sample lane cannot use not_applicable');
      }
    } else if (sampleId != null ||
        sampleIdSource != SampleIdSource.none ||
        sampleIdStatus != SampleIdStatus.notApplicable) {
      throw ArgumentError('marker/empty lane cannot carry a sample id');
    }
  }

  bool get hasAssignedSample =>
      role == LaneRole.sample && sampleIdStatus == SampleIdStatus.assigned;

  /// Presentation-level lane identifier derived from the final 1-based index.
  String get laneId => FileNaming.laneId(index);

  OriginSource get originSource =>
      topRefY == null ? OriginSource.none : OriginSource.auto;

  String get originSourceWire => originSource.wireName;

  List<double> get _cumulativeArc => cumulativeArcLengths(centerlinePx);

  double get totalArcLengthPx => _cumulativeArc.last;

  /// Cumulative arc length at the point of the centerline with pixel y
  /// [yPx]. The straight vertical implementation used by the processors has
  /// s = y - centerline.first.y; this interpolation also supports an audited
  /// polyline without inventing a curve.
  double arcLengthAtY(double yPx) {
    final cumulative = _cumulativeArc;
    if (yPx <= centerlinePx.first[1]) return 0;
    for (var i = 1; i < centerlinePx.length; i++) {
      final y0 = centerlinePx[i - 1][1];
      final y1 = centerlinePx[i][1];
      if (yPx <= y1) {
        final dy = y1 - y0;
        if (dy <= 0) return cumulative[i];
        final t = (yPx - y0) / dy;
        return cumulative[i - 1] + t * (cumulative[i] - cumulative[i - 1]);
      }
    }
    return cumulative.last;
  }

  /// Nearest interpolation of y at cumulative arc length [s].
  double yAtArcLength(double s) {
    final cumulative = _cumulativeArc;
    if (centerlinePx.isEmpty) throw ArgumentError('centerlinePx must not be empty');
    if (s < 0 || s > cumulative.last) {
      throw RangeError.value(s, 's', 'must be within [0, ${cumulative.last}]');
    }
    if (s <= 0) return centerlinePx.first[1];
    for (var i = 1; i < centerlinePx.length; i++) {
      if (s <= cumulative[i]) {
        final span = cumulative[i] - cumulative[i - 1];
        if (span <= 0) return centerlinePx[i][1];
        final t = (s - cumulative[i - 1]) / span;
        return centerlinePx[i - 1][1] + t * (centerlinePx[i][1] - centerlinePx[i - 1][1]);
      }
    }
    return centerlinePx.last[1];
  }

  double? get originSPx {
    final y = topRefY;
    return y == null ? null : arcLengthAtY(y);
  }

  double? get frontSPx {
    final y = dyeFrontY;
    if (frontSource == FrontSource.none || y == null) return null;
    return arcLengthAtY(y);
  }

  RfStatus get rfStatus {
    final origin = originSPx;
    final front = frontSPx;
    if (origin == null || front == null || front <= origin) {
      return RfStatus.notCalculable;
    }
    if (frontSource.isProvisional) return RfStatus.provisional;
    if (frontSource.isConfirmed) return RfStatus.valid;
    return RfStatus.notCalculable;
  }

  /// Lane-level Rf reference status used by DATA CSV projection.
  String get rfStatusWire => rfStatus.wireName;

  Lane copyWith({
    int? index,
    double? xLeft,
    double? xRight,
    double? xCenter,
    LaneRole? role,
    RoleSource? roleSource,
    LaneDiagnosticProfile? diagnosticProfile,
    Object? sampleId = _unset,
    int? bandCount,
    SampleIdSource? sampleIdSource,
    SampleIdStatus? sampleIdStatus,
    FrontSource? frontSource,
    Object? topRefY = _unset,
    Object? dyeFrontY = _unset,
    List<List<double>>? centerlinePx,
    Object? mainBandId = _unset,
    List<String>? statusReasons,
  }) {
    return Lane(
      index: index ?? this.index,
      xLeft: xLeft ?? this.xLeft,
      xRight: xRight ?? this.xRight,
      xCenter: xCenter ?? this.xCenter,
      role: role ?? this.role,
      roleSource: roleSource ?? this.roleSource,
      diagnosticProfile: diagnosticProfile ?? this.diagnosticProfile,
      sampleId: identical(sampleId, _unset)
          ? this.sampleId
          : sampleId as String?,
      bandCount: bandCount ?? this.bandCount,
      sampleIdSource: sampleIdSource ?? this.sampleIdSource,
      sampleIdStatus: sampleIdStatus ?? this.sampleIdStatus,
      frontSource: frontSource ?? this.frontSource,
      topRefY: identical(topRefY, _unset) ? this.topRefY : topRefY as double?,
      dyeFrontY: identical(dyeFrontY, _unset)
          ? this.dyeFrontY
          : dyeFrontY as double?,
      centerlinePx: centerlinePx ?? this.centerlinePx,
      mainBandId: identical(mainBandId, _unset)
          ? this.mainBandId
          : mainBandId as String?,
      statusReasons: statusReasons ?? this.statusReasons,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'lane_id': laneId,
    'lane_index': index,
    'role': role.name,
    'role_source': roleSource.wireName,
    'sample_id': sampleId,
    'sample_id_source': sampleIdSourceWire(sampleIdSource),
    'sample_id_status': sampleIdStatusWire(sampleIdStatus),
    // GAP(P5-2c): marker auto-match score not computed yet; key is emitted as null per §5.6.
    // 不得用标定 r2 或锚点数冒充 marker 匹配分；口径待独立裁决。
    'marker_match_score': null,
    'left_x_px': xLeft,
    'right_x_px': xRight,
    'centerline_px': centerlinePx,
    'origin_s_px': originSPx,
    'front_s_px': frontSPx,
    'origin_source': originSourceWire,
    'front_source': frontSource.wireName,
    'rf_status': rfStatus.wireName,
    'band_count': bandCount,
    'main_band_id': mainBandId,
    ...(diagnosticProfile?.toJson() ?? <String, Object?>{
      'profile_s0_px': null,
      'profile_step_px': null,
      'profile_gray8_mean': null,
      'profile_background_gray8_mean': null,
      'profile_net_gray8_mean': null,
    }),
  };

  factory Lane.fromJson(Map<String, Object?> json) {
    if (!json.containsKey('lane_index') || json['lane_index'] is! int) {
      throw const FormatException('Lane.lane_index is required');
    }
    if (!json.containsKey('left_x_px') || json['left_x_px'] is! num) {
      throw const FormatException('Lane.left_x_px is required');
    }
    if (!json.containsKey('right_x_px') || json['right_x_px'] is! num) {
      throw const FormatException('Lane.right_x_px is required');
    }
    final rawCenterline = json['centerline_px'] as List<Object?>?;
    if (rawCenterline == null) {
      throw const FormatException('Lane.centerline_px is required');
    }
    final centerline = <List<double>>[
      for (final rawPoint in rawCenterline)
        <double>[
          for (final value in (rawPoint as List<Object?>))
            (value as num).toDouble(),
        ],
    ];
    if (centerline.length < 2 || centerline.first[0] != centerline.last[0]) {
      throw const FormatException(
        'Lane.centerline_px must be a vertical two-point line for reload',
      );
    }
    final profileKeys = LaneDiagnosticProfile.jsonKeys;
    final profilePresent = profileKeys.where(json.containsKey).length;
    LaneDiagnosticProfile? diagnosticProfile;
    if (profilePresent != 0) {
      if (profilePresent != profileKeys.length) {
        throw const FormatException(
          'Lane diagnostic profile fields must be all present or all absent',
        );
      }
      final allNull = profileKeys.every((key) => json[key] == null);
      if (!allNull) diagnosticProfile = LaneDiagnosticProfile.fromJson(json);
    }
    final rawMainBandId = json['main_band_id'];
    if (rawMainBandId != null &&
        (rawMainBandId is! String || rawMainBandId.isEmpty)) {
      throw const FormatException(
        'Lane.main_band_id must be a non-empty band_id or null',
      );
    }
    return Lane(
      index: json['lane_index'] as int,
      xLeft: (json['left_x_px'] as num).toDouble(),
      xRight: (json['right_x_px'] as num).toDouble(),
      xCenter: centerline.first[0],
      role: LaneRole.values.byName(json['role'] as String),
      roleSource: roleSourceFromWire((json['role_source'] as String?) ?? 'auto'),
      diagnosticProfile: diagnosticProfile,
      sampleId: json['sample_id'] as String?,
      bandCount: json['band_count'] as int,
      sampleIdSource: sampleIdSourceFromWire(json['sample_id_source'] as String),
      sampleIdStatus: sampleIdStatusFromWire(json['sample_id_status'] as String),
      frontSource: frontSourceFromWire((json['front_source'] as String?) ?? 'auto'),
      centerlinePx: centerline,
      mainBandId: rawMainBandId as String?,
      topRefY: centerline.first[1],
      dyeFrontY: centerline.last[1],
      statusReasons: ((json['status_reasons'] as List<Object?>?) ?? const <Object?>[]).cast<String>(),
    );
  }
}

const Object _unset = Object();

/// Inputs chosen on the analysis page for lane roles and manual sample ids.
class LaneAssignment {
  LaneAssignment({
    required this.roles,
    Map<int, String> sampleIds = const <int, String>{},
  }) : sampleIds = Map<int, String>.unmodifiable(sampleIds) {
    for (final entry in sampleIds.entries) {
      if (entry.key < 1 || entry.key > roles.length) {
        throw ArgumentError.value(
          entry.key,
          'sampleIds',
          'lane index out of range',
        );
      }
      if (entry.value.isEmpty) {
        throw ArgumentError.value(entry.key, 'sampleIds', 'empty sample id');
      }
      if (roles[entry.key - 1] != LaneRole.sample) {
        throw ArgumentError.value(
          entry.key,
          'sampleIds',
          'non-sample lane cannot have id',
        );
      }
    }
  }

  final List<LaneRole> roles;

  /// Manual ids keyed by 1-based lane index. Missing sample lanes stay
  /// unassigned until [SampleIdAssigner] explicitly generates their id.
  final Map<int, String> sampleIds;

  int get laneCount => roles.length;

  /// Cross-lane validation is done by the processor (detectLanes contract).
  void validate() {
    final seen = <String>{};
    for (final id in sampleIds.values) {
      if (!seen.add(id)) {
        throw ArgumentError('Duplicate sample id in lane assignment: $id');
      }
    }
  }

  /// Final 1-based indices of sample lanes.
  List<int> get sampleLaneIndexes => <int>[
    for (var i = 0; i < roles.length; i++)
      if (roles[i] == LaneRole.sample) i + 1,
  ];
}

/// Idempotent auto-numbering and statistics isolation (data spec v0.3 §5.13).
class SampleIdAssigner {
  SampleIdAssigner._();

  static final RegExp _batchPattern = RegExp(r'^\d{8}_([A-Za-z0-9]{1,8})$');

  static String batchCode(String batchId) {
    final match = _batchPattern.firstMatch(batchId);
    if (match == null) {
      throw ArgumentError.value(
        batchId,
        'batchId',
        'expected yyyyMMdd_<alphanumeric batch code of 1..8 chars>',
      );
    }
    return match.group(1)!;
  }

  /// Example: batch `20261227_B001`, lane 2 -> `B001-L02`.
  static String autoSampleId({
    required String batchId,
    required int laneIndex,
  }) {
    if (laneIndex < 1) {
      throw ArgumentError.value(laneIndex, 'laneIndex', 'must be >= 1');
    }
    final code = batchCode(batchId);
    final serial = laneIndex.toString().padLeft(2, '0');
    return '$code-L$serial';
  }

  /// Generates ids for sample lanes that still have no id. Existing ids are
  /// never overwritten. A candidate colliding with an existing id leaves the
  /// lane unassigned with the `id_conflict` reason.
  ///
  /// Auto numbering is assigned immediately (sample_id_status = assigned)
  /// under the updated data-spec rule; [SampleIdSource.auto] carries the
  /// machine-origin information.
  static List<Lane> assignMissing({
    required String batchId,
    required List<Lane> lanes,
  }) {
    batchCode(batchId); // validate even if there is nothing to assign
    final used = <String>{
      for (final lane in lanes)
        if (lane.role == LaneRole.sample && lane.sampleId != null)
          lane.sampleId!,
    };
    final out = <Lane>[];
    for (final lane in lanes) {
      if (lane.role != LaneRole.sample ||
          lane.sampleIdStatus != SampleIdStatus.unassigned) {
        out.add(lane);
        continue;
      }
      final candidate = autoSampleId(batchId: batchId, laneIndex: lane.index);
      if (used.contains(candidate)) {
        final reasons = <String>{
          ...lane.statusReasons,
          'id_conflict',
        }.toList(growable: false);
        out.add(lane.copyWith(statusReasons: reasons));
        continue;
      }
      used.add(candidate);
      out.add(
        lane.copyWith(
          sampleId: candidate,
          sampleIdSource: SampleIdSource.auto,
          sampleIdStatus: SampleIdStatus.assigned,
          statusReasons: lane.statusReasons
              .where((e) => e != 'id_conflict')
              .toList(),
        ),
      );
    }
    return out;
  }

  /// Manual confirmation of an auto id changes its recorded source to manual
  /// in the updated data spec; corrections[] retains the historical action.
  static Lane confirmAutoId(Lane lane) {
    if (lane.role != LaneRole.sample ||
        lane.sampleId == null ||
        lane.sampleIdSource != SampleIdSource.auto) {
      throw ArgumentError('Only an auto-numbered sample lane can be confirmed');
    }
    return lane.copyWith(
      sampleIdSource: SampleIdSource.manual,
      sampleIdStatus: SampleIdStatus.assigned,
    );
  }

  /// Updated data-spec statistics isolation: the default includes only
  /// assigned, manually identified sample lanes. Auto ids are included only
  /// when [includeAuto] is explicitly true and must be reported separately.
  static bool eligibleForStatistics(Lane lane, {bool includeAuto = false}) =>
      lane.role == LaneRole.sample &&
      lane.sampleIdStatus == SampleIdStatus.assigned &&
      (lane.sampleIdSource == SampleIdSource.manual ||
          (includeAuto && lane.sampleIdSource == SampleIdSource.auto));

  static bool eligibleForDefaultStatistics(Lane lane) =>
      eligibleForStatistics(lane);
}


RoleSource roleSourceFromWire(String value) => switch (value) {
  'auto' => RoleSource.auto,
  'manual' => RoleSource.manual,
  _ => throw FormatException('Unknown role_source: $value'),
};


/// Pure-Dart warning projection for sample-id conflicts (P5-2g).
List<Map<String, Object?>> idConflictWarnings(Iterable<Lane> lanes) => <Map<String, Object?>>[
  for (final lane in lanes)
    if (lane.statusReasons.contains('id_conflict'))
      <String, Object?>{
        'band_id': null,
        'code': 'ID_CONFLICT',
        'lane_id': lane.laneId,
        'message': 'auto sample_id conflicts with an existing sample_id; '
            'lane remains unassigned',
        'module': 'lane',
        'severity': 'warning',
      },
];
