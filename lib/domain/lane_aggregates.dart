import 'models/band.dart';
import 'models/lane.dart';

/// Lane-level aggregates derived from that lane's bands.
class LaneAggregates {
  const LaneAggregates({
    required this.areaAu,
    required this.rfStart,
    required this.rfEnd,
  });

  final double areaAu;
  final double? rfStart;
  final double? rfEnd;

  static LaneAggregates of(Iterable<Band> bands) {
    var areaAu = 0.0;
    double? rfStart;
    double? rfEnd;
    for (final band in bands) {
      final area = band.areaAu;
      if (area != null) areaAu += area;
      final rf = band.rf;
      if (rf == null || !rf.isFinite) continue;
      if (band.rfStatus != RfStatus.valid &&
          band.rfStatus != RfStatus.provisional) {
        continue;
      }
      rfStart = rfStart == null || rf < rfStart ? rf : rfStart;
      rfEnd = rfEnd == null || rf > rfEnd ? rf : rfEnd;
    }
    return LaneAggregates(areaAu: areaAu, rfStart: rfStart, rfEnd: rfEnd);
  }
}
