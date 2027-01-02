import '../naming.dart';
import 'lane.dart' show RfStatus, RfStatusInfo, rfStatusFromWire;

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
  'unknown' => 'unknown',
  _ => throw ArgumentError.value(unit, 'unit', 'must be bp, kda or unknown'),
};

String sizeUnitForDisplay(String unit) =>
    switch (normalizeSizeUnit(unit)) {
      'kda' => 'kDa',
      'unknown' => 'unknown',
      _ => 'bp',
    };

/// v0.4 5.7 marker match status for band-level calibration eligibility.
enum MarkerMatchStatus { matched, unmatched, excluded, notMarker }

extension MarkerMatchStatusInfo on MarkerMatchStatus {
  String get wireName => switch (this) {
    MarkerMatchStatus.matched => 'matched',
    MarkerMatchStatus.unmatched => 'unmatched',
    MarkerMatchStatus.excluded => 'excluded',
    MarkerMatchStatus.notMarker => 'not_marker',
  };
}

MarkerMatchStatus markerMatchStatusFromWire(String value) => switch (value) {
  'matched' => MarkerMatchStatus.matched,
  'unmatched' => MarkerMatchStatus.unmatched,
  'excluded' => MarkerMatchStatus.excluded,
  'not_marker' => MarkerMatchStatus.notMarker,
  _ => throw FormatException('Unknown marker_match_status: $value'),
};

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
    String? laneId,
    String? bandId,
    required this.yTop,
    required this.yBottom,
    required this.yCenter,
    required double? rf,
    double? centerSPx,
    this.migrationDistancePx,
    RfStatus? rfStatus,
    double? integrationStartSPx,
    double? integrationEndSPx,
    required this.areaAu,
    required this.peakHeight,
    required this.sizeValue,
    required String unit,
    required SizeStatus sizeStatus,
    required this.quantStatus,
    required this.relativePercent,
    this.sizeExtrapolated = false,
    this.markerKnownSize,
    this.markerMatchStatus = MarkerMatchStatus.notMarker,
    List<String> statusReasons = const <String>[],
  }) : laneId = laneId ?? FileNaming.laneId(laneIndex),
       bandId = bandId ?? FileNaming.bandId(laneIndex: laneIndex, bandOrdinal: 1),
       // ignore: prefer_initializing_formals
       rf = rf,
       // P5-2p legacy JSON compatibility: missing center_s_px currently falls
       // back to rectified yCenter (pixels, not arc length); this does not
       // mean arc projection ran. Source markers/null semantics/schema
       // migration are deferred to a separate compatibility batch.
       centerSPx = centerSPx ?? yCenter,
       rfStatus = rfStatus ??
           (rf == null || !rf.isFinite
               ? RfStatus.notCalculable
               : RfStatus.provisional),
       // P5-2p legacy JSON compatibility: missing integration_start_s_px
       // currently falls back to rectified yTop (pixels, not arc length).
       integrationStartSPx = integrationStartSPx ?? yTop,
       // P5-2p legacy JSON compatibility: missing integration_end_s_px
       // currently falls back to rectified yBottom (pixels, not arc length).
       integrationEndSPx = integrationEndSPx ?? yBottom,
       unit = normalizeSizeUnit(unit),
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
    final rfValue = rf;
    if (rfValue != null && !rfValue.isFinite) {
      throw ArgumentError('rf must be finite or null');
    }
  }

  final int laneIndex;
  final String laneId;
  final String bandId;
  final double yTop;
  final double yBottom;
  final double yCenter;
  final double? rf;
  // P5-2o: y_* 是校正图像素；以下 s 字段由中心线累计弧长投影得到
  // （arc_projection.dart），不得把 y_* 像素值直接当作 s 值混用。
  final double centerSPx;
  final double? migrationDistancePx;
  final RfStatus rfStatus;
  final double integrationStartSPx;
  final double integrationEndSPx;

  /// Null only when [quantStatus] is `invalid`; such a band contributes to
  /// neither its lane's area total nor the relative-percent denominator.
  final double? areaAu;
  // P5-2o: 读取兼容规范名 peak_height_gray8；但当前内存值仍是 prominence
  // 显著度而非「峰中心相对背景净高度」，故输出暂保留旧名 peak_height。
  // 净高度算法与输出键迁移随定量/P5-3 批次裁决，不得在此之前改名输出。
  final double? peakHeight;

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

  /// Matched marker bands on the selected ladder enter `calibration.anchors`.
  final MarkerMatchStatus markerMatchStatus;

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
    String? laneId,
    String? bandId,
    double? yTop,
    double? yBottom,
    double? yCenter,
    Object? rf = _unsetBand,
    Object? centerSPx = _unsetBand,
    Object? migrationDistancePx = _unsetBand,
    RfStatus? rfStatus,
    Object? integrationStartSPx = _unsetBand,
    Object? integrationEndSPx = _unsetBand,
    Object? areaAu = _unsetBand,
    Object? peakHeight = _unsetBand,
    Object? sizeValue = _unsetBand,
    String? unit,
    SizeStatus? sizeStatus,
    QuantStatus? quantStatus,
    Object? relativePercent = _unsetBand,
    bool? sizeExtrapolated,
    Object? markerKnownSize = _unsetBand,
    MarkerMatchStatus? markerMatchStatus,
    List<String>? statusReasons,
  }) => Band(
    laneIndex: laneIndex ?? this.laneIndex,
    laneId: laneId ?? this.laneId,
    bandId: bandId ?? this.bandId,
    yTop: yTop ?? this.yTop,
    yBottom: yBottom ?? this.yBottom,
    yCenter: yCenter ?? this.yCenter,
    rf: identical(rf, _unsetBand) ? this.rf : rf as double?,
    centerSPx: identical(centerSPx, _unsetBand)
        ? this.centerSPx
        : centerSPx as double,
    migrationDistancePx: identical(migrationDistancePx, _unsetBand)
        ? this.migrationDistancePx
        : migrationDistancePx as double?,
    rfStatus: rfStatus ?? this.rfStatus,
    integrationStartSPx: identical(integrationStartSPx, _unsetBand)
        ? this.integrationStartSPx
        : integrationStartSPx as double,
    integrationEndSPx: identical(integrationEndSPx, _unsetBand)
        ? this.integrationEndSPx
        : integrationEndSPx as double,
    areaAu: identical(areaAu, _unsetBand) ? this.areaAu : areaAu as double?,
    peakHeight: identical(peakHeight, _unsetBand)
        ? this.peakHeight
        : peakHeight as double?,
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
    markerMatchStatus: markerMatchStatus ?? this.markerMatchStatus,
    statusReasons: statusReasons ?? this.statusReasons,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'band_id': bandId,
    'lane_id': laneId,
    'y_top_px': yTop,
    'y_bottom_px': yBottom,
    'y_center_px': yCenter,
    'center_s_px': centerSPx,
    'migration_distance_px': migrationDistancePx,
    'rf': rf,
    'rf_status': rfStatus.wireName,
    'integration_start_s_px': integrationStartSPx,
    'integration_end_s_px': integrationEndSPx,
    'area_au': areaAu,
    'peak_height': peakHeight,
    'size_bp': sizeBp,
    'size_kda': sizeKda,
    'marker_value_bp': markerValueBp,
    'marker_value_kda': markerValueKda,
    'marker_match_status': markerMatchStatus.wireName,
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
    final markerStatus = json['marker_match_status'] == null
        ? (markerKnownSize != null
              ? MarkerMatchStatus.matched
              : (json['size_status'] == 'marker_assigned'
                    ? MarkerMatchStatus.unmatched
                    : MarkerMatchStatus.notMarker))
        : markerMatchStatusFromWire(json['marker_match_status'] as String);
    final legacyLaneIndex =
        json['lane_index'] is int ? json['lane_index'] as int : null;
    final parsedLaneIndex = legacyLaneIndex ??
        FileNaming.laneIndexFromRef(json['lane_id'] as String?) ??
        FileNaming.laneIndexFromRef(json['band_id'] as String?);
    if (parsedLaneIndex == null) {
      throw const FormatException(
        'Band requires lane_index or a parseable lane_id/band_id',
      );
    }
    return Band(
      laneIndex: parsedLaneIndex,
      laneId: json['lane_id'] as String?,
      bandId: json['band_id'] as String?,
      yTop: (json['y_top_px'] as num).toDouble(),
      yBottom: (json['y_bottom_px'] as num).toDouble(),
      yCenter: (json['y_center_px'] as num).toDouble(),
      rf: (json['rf'] as num?)?.toDouble(),
      centerSPx: (json['center_s_px'] as num?)?.toDouble(),
      migrationDistancePx: (json['migration_distance_px'] as num?)?.toDouble(),
      rfStatus: json['rf_status'] == null
          ? null
          : rfStatusFromWire(json['rf_status'] as String),
      integrationStartSPx: (json['integration_start_s_px'] as num?)
          ?.toDouble(),
      integrationEndSPx: (json['integration_end_s_px'] as num?)?.toDouble(),
      areaAu: (json['area_au'] as num?)?.toDouble(),
      peakHeight: ((json.containsKey('peak_height_gray8')
              ? json['peak_height_gray8']
              : json['peak_height']) as num?)
          ?.toDouble(),
      sizeValue: sizeValue,
      unit: unit,
      sizeStatus: sizeStatusFromWire(json['size_status'] as String),
      quantStatus: quantStatusFromWire(json['quant_status'] as String),
      relativePercent: (json['relative_percent'] as num?)?.toDouble(),
      sizeExtrapolated: (json['size_extrapolated'] as bool?) ?? false,
      markerKnownSize: markerKnownSize,
      markerMatchStatus: markerStatus,
      statusReasons:
          ((json['status_reasons'] as List<Object?>?) ?? const <Object?>[])
              .cast<String>(),
    );
  }
}

const Object _unsetBand = Object();
