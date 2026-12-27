/// Size interpretation status (data spec v0.4 §5.10).
///
/// `provisional` comes only from a temporary Rf reference or a provisional
/// calibration Rf basis. Parameter calibration coverage is tracked separately
/// on the run and never changes this enum.
enum SizeStatus {
  interpolated,
  extrapolated,
  provisional,
  outOfRange,
  notCalculable,
  notApplicable,
  markerAssigned,
}

extension SizeStatusInfo on SizeStatus {
  String get wireName => switch (this) {
    SizeStatus.interpolated => 'interpolated',
    SizeStatus.extrapolated => 'extrapolated',
    SizeStatus.provisional => 'provisional',
    SizeStatus.outOfRange => 'out_of_range',
    SizeStatus.notCalculable => 'not_calculable',
    SizeStatus.notApplicable => 'not_applicable',
    SizeStatus.markerAssigned => 'marker_assigned',
  };
}

SizeStatus sizeStatusFromWire(String value) => switch (value) {
  'interpolated' => SizeStatus.interpolated,
  'extrapolated' => SizeStatus.extrapolated,
  'provisional' => SizeStatus.provisional,
  'out_of_range' => SizeStatus.outOfRange,
  'not_calculable' => SizeStatus.notCalculable,
  'not_applicable' => SizeStatus.notApplicable,
  'marker_assigned' => SizeStatus.markerAssigned,
  _ => throw FormatException('Unknown size_status: $value'),
};

/// Canonical online size unit values are lowercase `bp` / `kda`. The display
/// layer may still render `kDa`.
String normalizeSizeUnit(String unit) => switch (unit) {
  'bp' => 'bp',
  'kda' || 'kDa' => 'kda',
  _ => throw ArgumentError.value(unit, 'unit', 'must be bp or kda'),
};

String sizeUnitForDisplay(String unit) =>
    normalizeSizeUnit(unit) == 'kda' ? 'kDa' : 'bp';

/// Band-level `size_status` uses `marker_assigned` for marker bands; the
/// `not_applicable` value remains only for lane-level / manifest projections of
/// marker lanes. A Band can therefore never carry `not_applicable`.
SizeStatus _normalizeBandSizeStatus(SizeStatus status) =>
    status == SizeStatus.notApplicable ? SizeStatus.markerAssigned : status;

/// Quantitation reliability status. Area quality outcomes are kept out of
/// [SizeStatus]; marker bands use `notApplicable` and only `invalid` has a
/// null area that is excluded from lane totals / percentage denominators.
enum QuantStatus { valid, belowLoq, saturated, invalid, notApplicable }

extension QuantStatusInfo on QuantStatus {
  String get wireName => switch (this) {
    QuantStatus.valid => 'valid',
    QuantStatus.belowLoq => 'below_loq',
    QuantStatus.saturated => 'saturated',
    QuantStatus.invalid => 'invalid',
    QuantStatus.notApplicable => 'not_applicable',
  };
}

QuantStatus quantStatusFromWire(String value) => switch (value) {
  'valid' => QuantStatus.valid,
  'below_loq' => QuantStatus.belowLoq,
  'saturated' => QuantStatus.saturated,
  'invalid' => QuantStatus.invalid,
  'not_applicable' => QuantStatus.notApplicable,
  _ => throw FormatException('Unknown quant_status: $value'),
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
    required String unit,
    required SizeStatus sizeStatus,
    required this.quantStatus,
    required this.relativePercent,
    this.sizeExtrapolated = false,
    this.markerKnownSize,
    List<String> statusReasons = const <String>[],
  }) : unit = normalizeSizeUnit(unit),
       sizeStatus = _normalizeBandSizeStatus(sizeStatus),
       statusReasons = List<String>.unmodifiable(statusReasons) {
    if (laneIndex < 1) {
      throw ArgumentError.value(laneIndex, 'laneIndex', 'must be >= 1');
    }
    final area = areaAu;
    if (area != null && (!area.isFinite || area < 0)) {
      throw ArgumentError.value(areaAu, 'areaAu', 'must be finite and >= 0');
    }
    if (quantStatus == QuantStatus.invalid && areaAu != null) {
      throw ArgumentError('invalid quant_status requires a null areaAu');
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

  /// Null only when [quantStatus] is `invalid`; such a band contributes to
  /// neither its lane's area total nor the relative-percent denominator.
  final double? areaAu;
  final double peakHeight;

  /// Sample size from the calibration curve; null when not calculable.
  final double? sizeValue;

  /// Canonical online unit: `bp` or `kda` (display layer may render `kDa`).
  final String unit;
  final SizeStatus sizeStatus;
  final QuantStatus quantStatus;
  final double? relativePercent;

  /// True only when a numeric sample size comes from outside the anchor Rf
  /// range (including provisional results that are numerically extrapolated).
  final bool sizeExtrapolated;

  /// Known marker value used only to fit the curve. Never a sample size.
  final double? markerKnownSize;

  /// Machine-readable reasons for a degraded or warning status.
  final List<String> statusReasons;

  /// v0.4 5.7 sample size split by unit. Exactly one of the two is non-null
  /// when [sizeValue] has a numeric sample size; both are null for markers.
  double? get sizeBp => unit == 'bp' ? sizeValue : null;
  double? get sizeKda => unit == 'kda' ? sizeValue : null;

  /// v0.4 5.7 marker known values split by unit. Never used as a sample size.
  double? get markerValueBp => unit == 'bp' ? markerKnownSize : null;
  double? get markerValueKda => unit == 'kda' ? markerKnownSize : null;

  Band copyWith({
    int? laneIndex,
    double? yTop,
    double? yBottom,
    double? yCenter,
    double? rf,
    Object? areaAu = _unsetBand,
    double? peakHeight,
    Object? sizeValue = _unsetBand,
    String? unit,
    SizeStatus? sizeStatus,
    QuantStatus? quantStatus,
    Object? relativePercent = _unsetBand,
    bool? sizeExtrapolated,
    Object? markerKnownSize = _unsetBand,
    List<String>? statusReasons,
  }) => Band(
    laneIndex: laneIndex ?? this.laneIndex,
    yTop: yTop ?? this.yTop,
    yBottom: yBottom ?? this.yBottom,
    yCenter: yCenter ?? this.yCenter,
    rf: rf ?? this.rf,
    areaAu: identical(areaAu, _unsetBand) ? this.areaAu : areaAu as double?,
    peakHeight: peakHeight ?? this.peakHeight,
    sizeValue: identical(sizeValue, _unsetBand)
        ? this.sizeValue
        : sizeValue as double?,
    unit: unit ?? this.unit,
    sizeStatus: sizeStatus ?? this.sizeStatus,
    quantStatus: quantStatus ?? this.quantStatus,
    relativePercent: identical(relativePercent, _unsetBand)
        ? this.relativePercent
        : relativePercent as double?,
    sizeExtrapolated: sizeExtrapolated ?? this.sizeExtrapolated,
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
    'size_bp': sizeBp,
    'size_kda': sizeKda,
    'marker_value_bp': markerValueBp,
    'marker_value_kda': markerValueKda,
    'size_status': sizeStatus.wireName,
    'quant_status': quantStatus.wireName,
    'relative_percent': relativePercent,
    'size_extrapolated': sizeExtrapolated,
    if (statusReasons.isNotEmpty) 'status_reasons': statusReasons,
  };

  factory Band.fromJson(Map<String, Object?> json) {
    final hasSplitFields =
        json.containsKey('size_bp') ||
        json.containsKey('size_kda') ||
        json.containsKey('marker_value_bp') ||
        json.containsKey('marker_value_kda');
    double? sizeValue;
    double? markerKnownSize;
    String unit;
    if (hasSplitFields) {
      final sizeBp = (json['size_bp'] as num?)?.toDouble();
      final sizeKda = (json['size_kda'] as num?)?.toDouble();
      final markerBp = (json['marker_value_bp'] as num?)?.toDouble();
      final markerKda = (json['marker_value_kda'] as num?)?.toDouble();
      if (sizeBp != null && sizeKda != null) {
        throw const FormatException('Band has both size_bp and size_kda');
      }
      if (markerBp != null && markerKda != null) {
        throw const FormatException(
          'Band has both marker_value_bp and marker_value_kda',
        );
      }
      sizeValue = sizeBp ?? sizeKda;
      markerKnownSize = markerBp ?? markerKda;
      unit = sizeKda != null || markerKda != null ? 'kda' : 'bp';
    } else {
      // Read the pre-P5-2a temporary shape as a migration convenience only;
      // new writes never emit size_value / unit / marker_known_size.
      sizeValue = (json['size_value'] as num?)?.toDouble();
      markerKnownSize = (json['marker_known_size'] as num?)?.toDouble();
      unit = (json['unit'] as String?) ?? 'bp';
    }
    return Band(
      laneIndex: json['lane_index'] as int,
      yTop: (json['y_top_px'] as num).toDouble(),
      yBottom: (json['y_bottom_px'] as num).toDouble(),
      yCenter: (json['y_center_px'] as num).toDouble(),
      rf: (json['rf'] as num).toDouble(),
      areaAu: (json['area_au'] as num?)?.toDouble(),
      peakHeight: (json['peak_height'] as num).toDouble(),
      sizeValue: sizeValue,
      unit: unit,
      sizeStatus: sizeStatusFromWire(json['size_status'] as String),
      quantStatus: quantStatusFromWire(json['quant_status'] as String),
      relativePercent: (json['relative_percent'] as num?)?.toDouble(),
      sizeExtrapolated: (json['size_extrapolated'] as bool?) ?? false,
      markerKnownSize: markerKnownSize,
      statusReasons:
          ((json['status_reasons'] as List<Object?>?) ?? const <Object?>[])
              .cast<String>(),
    );
  }
}

const Object _unsetBand = Object();
