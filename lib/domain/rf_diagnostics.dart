import 'models/band.dart';
import 'models/lane.dart';

const String kRfOriginNotFound = 'ORIGIN_NOT_FOUND';
const String kRfProvisionalFrontUnavailable = 'PROVISIONAL_FRONT_UNAVAILABLE';
const String kRfFrontNotAfterOrigin = 'FRONT_NOT_AFTER_ORIGIN';
const String kRfZeroMigrationSpan = 'ZERO_MIGRATION_SPAN';

const Set<String> kInvalidRfDiagnosticCodes = <String>{
  kRfOriginNotFound,
  kRfProvisionalFrontUnavailable,
  kRfFrontNotAfterOrigin,
  kRfZeroMigrationSpan,
};

/// Stable not-calculable Rf reason for the lane's current reference geometry.
String? rfNotCalculableReason({
  required double? originS,
  required double? frontS,
}) {
  if (originS == null) return kRfOriginNotFound;
  if (frontS == null) return kRfProvisionalFrontUnavailable;
  if (frontS <= originS) {
    return frontS == originS
        ? kRfZeroMigrationSpan
        : kRfFrontNotAfterOrigin;
  }
  return null;
}

String rfDiagnosticMessage(String code) => switch (code) {
  kRfOriginNotFound =>
    'Rf is not calculable: no origin position is available for this lane',
  kRfProvisionalFrontUnavailable =>
    'Rf is not calculable: no usable dye front reference is available',
  kRfFrontNotAfterOrigin =>
    'Rf is not calculable: the dye front is not after the origin position',
  kRfZeroMigrationSpan =>
    'Rf is not calculable: origin and front span is zero',
  _ => 'Rf is not calculable: $code',
};

/// Lane-scoped RF warnings, deduplicated by (lane_id, code).
Iterable<Map<String, Object?>> rfDiagnosticWarnings(
  Iterable<Lane> lanes,
  Iterable<Band> bands,
) sync* {
  for (final lane in lanes) {
    final codes = <String>{};
    for (final band in bands) {
      if (band.laneIndex != lane.index) continue;
      for (final code in band.statusReasons) {
        if (kInvalidRfDiagnosticCodes.contains(code)) codes.add(code);
      }
    }
    for (final code in codes) {
      yield <String, Object?>{
        'band_id': null,
        'code': code,
        'lane_id': lane.laneId,
        'message': rfDiagnosticMessage(code),
        'module': 'rf',
        'severity': 'error',
      };
    }
  }
}
