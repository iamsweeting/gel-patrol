import 'dart:math' as math;

import 'models/band.dart';
import 'models/lane.dart';
import 'naming.dart';
import 'rf_diagnostics.dart';

/// Deterministic band IDs for one revision. Within each lane bands are ordered
/// top-to-bottom by rectified y (ties: yTop, then original detection order),
/// then numbered from 1. The same inputs always produce the same IDs; no
/// timestamps or random values are involved.
List<Band> assignStableBandIds(List<Band> bands, List<Lane> lanes) {
  final result = List<Band>.from(bands);
  final laneByIndex = <int, Lane>{for (final lane in lanes) lane.index: lane};
  for (final lane in lanes) {
    final indices = <int>[
      for (var i = 0; i < result.length; i++)
        if (result[i].laneIndex == lane.index) i,
    ];
    indices.sort((i, j) {
      final a = result[i];
      final b = result[j];
      var order = a.yCenter.compareTo(b.yCenter);
      if (order != 0) return order;
      order = a.yTop.compareTo(b.yTop);
      if (order != 0) return order;
      return i.compareTo(j);
    });
    for (var k = 0; k < indices.length; k++) {
      final original = result[indices[k]];
      result[indices[k]] = original.copyWith(
        laneId: laneByIndex[lane.index]!.laneId,
        bandId: FileNaming.bandId(
          laneIndex: lane.index,
          bandOrdinal: k + 1,
        ),
      );
    }
  }
  return result;
}

/// Applies the lane's centerline arc projection to every band in one pass.
List<Band> projectBandsArc(List<Band> bands, List<Lane> lanes) {
  final laneByIndex = <int, Lane>{for (final lane in lanes) lane.index: lane};
  return <Band>[
    for (final band in bands)
      projectBandArc(band, laneByIndex[band.laneIndex]!),
  ];
}

/// Projects one rectified-y band onto its lane centerline using cumulative
/// Euclidean arc length `s`. The centerline is the audited geometry stored on
/// [lane]; no placeholder constants are synthesized here.
///
/// Rf is always computed from arc-length anchors:
/// `(center_s - origin_s) / (front_s - origin_s)`.
/// A provisional front can only produce `provisional` numeric Rf, never
/// `valid`.
Band projectBandArc(Band band, Lane lane) {
  final total = lane.totalArcLengthPx;
  double arcAtY(double y) {
    if (total <= 0) return 0;
    return lane.arcLengthAtY(y).clamp(0.0, total).toDouble();
  }

  final centerS = arcAtY(band.yCenter);
  final originS = lane.originSPx;
  final frontS = lane.frontSPx;
  final migrationDistance = originS == null ? null : centerS - originS;
  final notCalculableReason = rfNotCalculableReason(
    originS: originS,
    frontS: frontS,
  );

  RfStatus status;
  double? rf;
  if (originS == null || frontS == null || frontS <= originS) {
    status = RfStatus.notCalculable;
  } else if (centerS <= originS) {
    status = RfStatus.beforeOrigin;
  } else if (centerS >= frontS) {
    status = RfStatus.beyondFront;
  } else if (lane.frontSource.isProvisional) {
    status = RfStatus.provisional;
    rf = (centerS - originS) / (frontS - originS);
  } else if (lane.frontSource.isConfirmed) {
    status = RfStatus.valid;
    rf = (centerS - originS) / (frontS - originS);
  } else {
    status = RfStatus.notCalculable;
  }

  var startS = arcAtY(band.yTop);
  var endS = arcAtY(band.yBottom);
  if (!(endS > startS)) {
    // The pixel integration interval is half-open and may end at H while the
    // centerline's last vertex is H-1. Keep a non-empty, in-centerline audit
    // interval without changing the actual pixel integration rows.
    if (total > 0) {
      endS = math.min(total, startS + 1.0);
      if (!(endS > startS)) {
        startS = math.max(0.0, endS - 1.0);
      }
    }
  }

  return band.copyWith(
    centerSPx: centerS,
    migrationDistancePx: migrationDistance,
    rf: rf,
    rfStatus: status,
    integrationStartSPx: startS,
    integrationEndSPx: endS,
    statusReasons: <String>[
      ...band.statusReasons,
      if (notCalculableReason != null &&
          !band.statusReasons.contains(notCalculableReason))
        notCalculableReason,
    ],
  );
}
