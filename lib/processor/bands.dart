import '../domain/models/band.dart';
import '../domain/params.dart';
import '../domain/quant.dart';
import 'geometry.dart';
import 'lanes.dart';
import 'profile.dart';

/// Detect bands on one lane of the polarity-normalized rectified image
/// (task book v3.3 §6).
///
/// The 1-D lane profile is the row-wise high quantile minus the per-row lane
/// background median (see [computeRowProfile]); peaks are prominence/FWHM
/// filtered and close peaks are merged (MERGED_PEAK). Each band's 2-D region
/// is the full lane core width and
/// `[centerY - k*FWHM, centerY + k*FWHM]` rows; its area is computed by
/// [areaAu] from `quant.dart` (the single area implementation, overall
/// subtraction, no second integrator).
///
/// The returned bands carry provisional Rf = centerY / (H-1) and the
/// preliminary sample quant status; `DartGelProcessor` applies lane roles,
/// calibration validity, size status and relative percentages.
List<Band> detectBands(
  RectifiedImage r,
  LaneBounds lane,
  AnalysisParams p,
) {
  final columns = laneColumnsFor(lane, r.width);
  final profile = computeRowProfile(
    r,
    laneLeft: columns.left,
    laneRight: columns.right,
    p: p,
  );
  final peaks = findBandPeaks(profile, p);
  final halfWidthK = p.number('band.integration_halfwidth_fwhm');
  final backgroundWindowPx = p.backgroundWindowPx;
  final loqSnr = p.number('band.loq_snr');
  final saturationGray8 = p.intValue('band.saturation_gray8');
  final bands = <Band>[];
  for (final peak in peaks) {
    final top = (peak.centerY - halfWidthK * peak.fwhmPx)
        .round()
        .clamp(0, r.height - 1);
    var bottom = (peak.centerY + halfWidthK * peak.fwhmPx)
        .round()
        .clamp(0, r.height);
    if (bottom <= top) bottom = (top + 1).clamp(1, r.height);
    double? area;
    var invalid = false;
    try {
      final value = areaAu(
        image: r.gray8,
        laneLeft: columns.left,
        laneRight: columns.right,
        bandTop: top,
        bandBottom: bottom,
        backgroundWindowPx: backgroundWindowPx,
      );
      if (!value.isFinite || value < 0) {
        invalid = true;
      } else {
        area = value;
      }
    } on ArgumentError {
      invalid = true;
    }

    var maxGray = 0;
    for (var y = top; y < bottom; y++) {
      final row = r.gray8.rows[y];
      for (var x = columns.left; x < columns.right; x++) {
        if (row[x] > maxGray) maxGray = row[x];
      }
    }
    final snr = profile.sigma > 0
        ? peak.prominence / profile.sigma
        : peak.prominence;
    final QuantStatus quantStatus;
    if (invalid || area == null) {
      area = null;
      quantStatus = QuantStatus.invalid;
    } else if (snr < loqSnr) {
      quantStatus = QuantStatus.belowLoq;
    } else if (maxGray >= saturationGray8) {
      quantStatus = QuantStatus.saturated;
    } else {
      quantStatus = QuantStatus.valid;
    }
    final rf = r.height <= 1 ? 0.0 : peak.centerY / (r.height - 1);
    bands.add(
      Band(
        laneIndex: lane.index,
        yTop: top.toDouble(),
        yBottom: bottom.toDouble(),
        yCenter: peak.centerY,
        rf: rf,
        areaAu: area,
        peakHeight: peak.prominence,
        sizeValue: null,
        unit: p.sizeUnit,
        sizeStatus: SizeStatus.notApplicable,
        quantStatus: quantStatus,
        relativePercent: null,
        statusReasons: <String>[if (peak.merged) 'MERGED_PEAK'],
      ),
    );
  }
  return bands;
}
