/// Band-level size/quality status. The task book's short enum
/// (`ok | provisional | na`) is extended with the two explicit quality
/// outcomes required by its state-propagation table.
enum SizeStatus { ok, provisional, belowLoq, saturated, na }

extension SizeStatusInfo on SizeStatus {
  String get wireName => switch (this) {
    SizeStatus.ok => 'ok',
    SizeStatus.provisional => 'provisional',
    SizeStatus.belowLoq => 'below_loq',
    SizeStatus.saturated => 'saturated',
    SizeStatus.na => 'na',
  };

  bool get isDegraded => this != SizeStatus.ok;
}

SizeStatus sizeStatusFromWire(String value) => switch (value) {
  'ok' => SizeStatus.ok,
  'provisional' => SizeStatus.provisional,
  'below_loq' => SizeStatus.belowLoq,
  'saturated' => SizeStatus.saturated,
  'na' => SizeStatus.na,
  _ => throw FormatException('Unknown size_status: $value'),
};

/// A detected band. Coordinates are in the rectified image; Rf is relative
/// mobility against the lane's current front reference.
class Band {
  Band({
    required this.laneIndex,
    required this.yTop,
    required this.yBottom,
    required this.yCenter,
    required this.rf,
    required this.areaAu,
    required this.peakHeight,
    required this.sizeValue,
    required this.unit,
    required this.sizeStatus,
    required this.relativePercent,
    this.markerKnownSize,
    List<String> statusReasons = const <String>[],
  }) : statusReasons = List<String>.unmodifiable(statusReasons) {
    if (laneIndex < 1) {
      throw ArgumentError.value(laneIndex, 'laneIndex', 'must be >= 1');
    }
    if (unit != 'bp' && unit != 'kDa') {
      throw ArgumentError.value(unit, 'unit', 'must be bp or kDa');
    }
    if (areaAu < 0) {
      throw ArgumentError.value(areaAu, 'areaAu', 'must be >= 0');
    }
    if (yBottom < yTop) {
      throw ArgumentError('yBottom must not be less than yTop');
    }
  }

  final int laneIndex;
  final double yTop;
  final double yBottom;
  final double yCenter;
  final double rf;
  final double areaAu;
  final double peakHeight;

  /// Sample size from the calibration curve; null when not calculable.
  final double? sizeValue;

  /// `bp` or `kDa`.
  final String unit;
  final SizeStatus sizeStatus;
  final double? relativePercent;

  /// Known marker value used only to fit the curve. Never a sample size.
  final double? markerKnownSize;

  /// Machine-readable reasons for a degraded status.
  final List<String> statusReasons;

  Band copyWith({
    int? laneIndex,
    double? yTop,
    double? yBottom,
    double? yCenter,
    double? rf,
    double? areaAu,
    double? peakHeight,
    Object? sizeValue = _unsetBand,
    String? unit,
    SizeStatus? sizeStatus,
    Object? relativePercent = _unsetBand,
    Object? markerKnownSize = _unsetBand,
    List<String>? statusReasons,
  }) => Band(
    laneIndex: laneIndex ?? this.laneIndex,
    yTop: yTop ?? this.yTop,
    yBottom: yBottom ?? this.yBottom,
    yCenter: yCenter ?? this.yCenter,
    rf: rf ?? this.rf,
    areaAu: areaAu ?? this.areaAu,
    peakHeight: peakHeight ?? this.peakHeight,
    sizeValue: identical(sizeValue, _unsetBand)
        ? this.sizeValue
        : sizeValue as double?,
    unit: unit ?? this.unit,
    sizeStatus: sizeStatus ?? this.sizeStatus,
    relativePercent: identical(relativePercent, _unsetBand)
        ? this.relativePercent
        : relativePercent as double?,
    markerKnownSize: identical(markerKnownSize, _unsetBand)
        ? this.markerKnownSize
        : markerKnownSize as double?,
    statusReasons: statusReasons ?? this.statusReasons,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'lane_index': laneIndex,
    'y_top_px': yTop,
    'y_bottom_px': yBottom,
    'y_center_px': yCenter,
    'rf': rf,
    'area_au': areaAu,
    'peak_height': peakHeight,
    'size_value': sizeValue,
    'unit': unit,
    'size_status': sizeStatus.wireName,
    'relative_percent': relativePercent,
    if (markerKnownSize != null) 'marker_known_size': markerKnownSize,
    if (statusReasons.isNotEmpty) 'status_reasons': statusReasons,
  };

  factory Band.fromJson(Map<String, Object?> json) => Band(
    laneIndex: json['lane_index'] as int,
    yTop: (json['y_top_px'] as num).toDouble(),
    yBottom: (json['y_bottom_px'] as num).toDouble(),
    yCenter: (json['y_center_px'] as num).toDouble(),
    rf: (json['rf'] as num).toDouble(),
    areaAu: (json['area_au'] as num).toDouble(),
    peakHeight: (json['peak_height'] as num).toDouble(),
    sizeValue: (json['size_value'] as num?)?.toDouble(),
    unit: json['unit'] as String,
    sizeStatus: sizeStatusFromWire(json['size_status'] as String),
    relativePercent: (json['relative_percent'] as num?)?.toDouble(),
    markerKnownSize: (json['marker_known_size'] as num?)?.toDouble(),
    statusReasons:
        ((json['status_reasons'] as List<Object?>?) ?? const <Object?>[])
            .cast<String>(),
  );
}

const Object _unsetBand = Object();
