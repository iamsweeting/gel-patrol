/// Final lane roles. `empty` exists for early detection output only; an
/// empty lane cannot carry a sample id and is not written as a final lane.
enum LaneRole { marker, sample, empty }

/// How a lane's sample id originated. `none` means no bound id.
enum SampleIdSource { manual, auto, none }

/// Binding state from the updated data specification (v0.3, section 5.13).
enum SampleIdStatus { assigned, unassigned, notApplicable }

/// Source of the Rf denominator position for a lane.
enum FrontSource { auto, manual, provisionalBottom, manualProvisional, none }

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
    required this.sampleId,
    required this.bandCount,
    SampleIdSource? sampleIdSource,
    SampleIdStatus? sampleIdStatus,
    this.frontSource = FrontSource.auto,
    this.topRefY,
    this.dyeFrontY,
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
    _validateBinding();
  }

  final int index;
  final double xLeft;
  final double xRight;
  final double xCenter;
  final LaneRole role;
  final String? sampleId;
  final int bandCount;
  final SampleIdSource sampleIdSource;
  final SampleIdStatus sampleIdStatus;
  final FrontSource frontSource;
  final double? topRefY;
  final double? dyeFrontY;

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
  String get laneId => 'L${index.toString().padLeft(2, '0')}';

  /// Lane-level Rf reference status used by DATA CSV projection.
  String get rfStatusWire {
    if (frontSource.isProvisional) return 'provisional';
    if (frontSource.isConfirmed) return 'valid';
    return 'not_calculable';
  }

  Lane copyWith({
    int? index,
    double? xLeft,
    double? xRight,
    double? xCenter,
    LaneRole? role,
    Object? sampleId = _unset,
    int? bandCount,
    SampleIdSource? sampleIdSource,
    SampleIdStatus? sampleIdStatus,
    FrontSource? frontSource,
    Object? topRefY = _unset,
    Object? dyeFrontY = _unset,
    List<String>? statusReasons,
  }) {
    return Lane(
      index: index ?? this.index,
      xLeft: xLeft ?? this.xLeft,
      xRight: xRight ?? this.xRight,
      xCenter: xCenter ?? this.xCenter,
      role: role ?? this.role,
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
      statusReasons: statusReasons ?? this.statusReasons,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'index': index,
    'x_left_px': xLeft,
    'x_right_px': xRight,
    'x_center_px': xCenter,
    'role': role.name,
    'sample_id': sampleId,
    'sample_id_source': sampleIdSourceWire(sampleIdSource),
    'sample_id_status': sampleIdStatusWire(sampleIdStatus),
    'front_source': frontSource.wireName,
    'top_ref_y_px': topRefY,
    'dye_front_y_px': dyeFrontY,
    'band_count': bandCount,
    'status_reasons': statusReasons,
  };

  factory Lane.fromJson(Map<String, Object?> json) => Lane(
    index: json['index'] as int,
    xLeft: (json['x_left_px'] as num).toDouble(),
    xRight: (json['x_right_px'] as num).toDouble(),
    xCenter: (json['x_center_px'] as num).toDouble(),
    role: LaneRole.values.byName(json['role'] as String),
    sampleId: json['sample_id'] as String?,
    bandCount: json['band_count'] as int,
    sampleIdSource: sampleIdSourceFromWire(json['sample_id_source'] as String),
    sampleIdStatus: sampleIdStatusFromWire(json['sample_id_status'] as String),
    frontSource: frontSourceFromWire(
      (json['front_source'] as String?) ?? 'auto',
    ),
    topRefY: (json['top_ref_y_px'] as num?)?.toDouble(),
    dyeFrontY: (json['dye_front_y_px'] as num?)?.toDouble(),
    statusReasons:
        ((json['status_reasons'] as List<Object?>?) ?? const <Object?>[])
            .cast<String>(),
  );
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
