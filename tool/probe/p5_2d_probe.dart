// P5-2d T1 read-only probe. It only calls the existing DartGelProcessor and
// existing config; it does not change any threshold or processing path.
import 'dart:io';
import 'dart:math' as math;

import 'package:gel_patrol/domain/models/lane.dart';
import 'package:gel_patrol/domain/params.dart';
import 'package:gel_patrol/processor/dart_gel_processor.dart';
import 'package:gel_patrol/processor/gel_processor.dart';
import 'package:gel_patrol/processor/geometry.dart';
import 'package:path/path.dart' as p;

/// Nearest-rank percentile on the 0..255 histogram (rank = ceil(p*N/100)).
int _percentileNearestRank(List<int> histogram, int total, double p) {
  if (total <= 0) throw StateError('empty gray image');
  final rank = (total * p / 100.0).ceil();
  var cumulative = 0;
  for (var level = 0; level < 256; level++) {
    cumulative += histogram[level];
    if (cumulative >= rank) return level;
  }
  return 255;
}

/// Fraction of interior full-3x3 window centers whose population standard
/// deviation (ddof=0, 9 pixels) is < [threshold] and whose window mean is
/// strictly greater than the global gray P90 [backgroundP90].
double _flatHighlightFraction(
  List<List<int>> rows,
  double backgroundP90,
  double threshold,
) {
  final height = rows.length;
  if (height < 3) return 0;
  final width = rows[0].length;
  if (width < 3) return 0;
  final denominator = (height - 2) * (width - 2);
  var count = 0;
  for (var y = 1; y < height - 1; y++) {
    final above = rows[y - 1];
    final middle = rows[y];
    final below = rows[y + 1];
    for (var x = 1; x < width - 1; x++) {
      final sum = above[x - 1] + above[x] + above[x + 1] +
          middle[x - 1] + middle[x] + middle[x + 1] +
          below[x - 1] + below[x] + below[x + 1];
      final mean = sum / 9.0;
      if (mean <= backgroundP90) continue;
      final sumSquares =
          above[x - 1] * above[x - 1] +
          above[x] * above[x] +
          above[x + 1] * above[x + 1] +
          middle[x - 1] * middle[x - 1] +
          middle[x] * middle[x] +
          middle[x + 1] * middle[x + 1] +
          below[x - 1] * below[x - 1] +
          below[x] * below[x] +
          below[x + 1] * below[x + 1];
      final variance = sumSquares / 9.0 - mean * mean;
      final std = math.sqrt(variance < 0 ? 0.0 : variance);
      if (std < threshold) count++;
    }
  }
  return count / denominator;
}

double? _median(List<double> sortedValues) {
  if (sortedValues.isEmpty) return null;
  final middle = sortedValues.length ~/ 2;
  if (sortedValues.length.isOdd) return sortedValues[middle];
  return (sortedValues[middle - 1] + sortedValues[middle]) / 2.0;
}

Future<void> main() async {
  final params = AnalysisParams.loadFromFile('config/algorithm.yaml');
  final home = Directory.systemTemp.createTempSync('gp_p5_2d_probe_');
  stdout.writeln('# P5-2d T1 read-only probe');
  stdout.writeln('# gray = polarity-normalized rectified working image (same as scoreQuality)');
  stdout.writeln('# percentiles = nearest-rank on 0..255 histogram (rank=ceil(p*N/100)); dynamic_range = P99-P50');
  stdout.writeln('# flat_highlight = interior full 3x3 window centers only; population std (ddof=0) < t; window mean > global gray P90; denominator=(W-2)*(H-2)');
  final files = Directory('fixtures/raw')
      .listSync()
      .whereType<File>()
      .where((file) {
        final lower = file.path.toLowerCase();
        return lower.endsWith('.jpg') ||
            lower.endsWith('.jpeg') ||
            lower.endsWith('.png');
      })
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  final namePattern = RegExp(
    r'^RAW_([A-Za-z0-9.-]+)_([A-Za-z0-9.-]+)_(\d{8})_\d{6}\.[^.]+$',
  );
  for (final file in files) {
    final fileName = p.basename(file.path);
    stdout.writeln('=== $fileName ===');
    try {
      final match = namePattern.firstMatch(fileName);
      final project = match?.group(1) ?? 'GT-LAB';
      final date = match?.group(3) ?? '20261228';
      final processor = DartGelProcessor(
        appHome: home.path,
        clock: () => DateTime(2026, 12, 28, 9),
        params: params,
      );
      final image = await processor.load(file.path);
      final gel = await processor.rectify(image);
      final normalized = gel.metadata['rectified'];
      if (normalized is! RectifiedImage) {
        throw StateError('rectified metadata did not expose RectifiedImage');
      }
      final run = await processor.analyze(
        rawPath: file.path,
        params: params,
        assignment: LaneAssignment(roles: const <LaneRole>[]),
        meta: SampleMeta(
          project: project,
          operator: 'op001',
          batch: '${date}_B001',
        ),
      );
      final gray = normalized.gray8;
      final histogram = List<int>.filled(256, 0);
      for (final row in gray.rows) {
        for (final value in row) {
          histogram[value]++;
        }
      }
      final totalPixels = gray.width * gray.height;
      final p50 = _percentileNearestRank(histogram, totalPixels, 50);
      final p90 = _percentileNearestRank(histogram, totalPixels, 90);
      final p99 = _percentileNearestRank(histogram, totalPixels, 99);
      final p999 = _percentileNearestRank(histogram, totalPixels, 99.9);
      var maxGray = 0;
      for (var level = 255; level >= 0; level--) {
        if (histogram[level] > 0) {
          maxGray = level;
          break;
        }
      }
      stdout.writeln(
        'gray: p50=$p50 p90=$p90 p99=$p99 p99.9=$p999 max=$maxGray '
        'dynamic_range_p99_minus_p50=${p99 - p50}',
      );
      final widths = <double>[];
      final laneBands = <String>[];
      for (final lane in run.lanes) {
        widths.add(lane.xRight - lane.xLeft);
        laneBands.add('${lane.index}:${run.bandsForLane(lane.index).length}');
      }
      final t1 = _flatHighlightFraction(gray.rows, p90.toDouble(), 1);
      final t2 = _flatHighlightFraction(gray.rows, p90.toDouble(), 2);
      final t4 = _flatHighlightFraction(gray.rows, p90.toDouble(), 4);
      final t8 = _flatHighlightFraction(gray.rows, p90.toDouble(), 8);
      stdout.writeln(
        'flat_highlight_fraction: t1=$t1 t2=$t2 t4=$t4 t8=$t8',
      );
      final qualityMetrics = run.quality!.metrics;
      stdout.writeln(
        'clipped_high_fraction=${qualityMetrics['clipped_high_fraction']}',
      );
      final geometry = run.v04Extras['geometry'];
      final geometryMethod = geometry is Map ? geometry['method'] : null;
      stdout.writeln(
        'gel: gel_area_fraction=${qualityMetrics['gel_area_fraction']} '
        'geometry.method=$geometryMethod '
        'gel_short_side_px=${qualityMetrics['gel_short_side_px']}',
      );
      stdout.writeln('lanes: lane_count=${run.lanes.length}');
      for (var i = 0; i < run.lanes.length; i++) {
        final lane = run.lanes[i];
        stdout.writeln(
          '  lane ${lane.index}: x_left=${lane.xLeft} x_right=${lane.xRight} '
          'width=${lane.xRight - lane.xLeft}',
        );
      }
      final sortedWidths = List<double>.from(widths)..sort();
      final widthMedian = _median(sortedWidths);
      if (widthMedian == null || widthMedian <= 0) {
        stdout.writeln(
          'lane_width: median=${widthMedian ?? 'null'} '
          'max_over_median=null min_over_median=null',
        );
      } else {
        final maxWidth = sortedWidths.last;
        final minWidth = sortedWidths.first;
        stdout.writeln(
          'lane_width: median=$widthMedian '
          'max_over_median=${maxWidth / widthMedian} '
          'min_over_median=${minWidth / widthMedian}',
        );
      }
      stdout.writeln(
        'lane_band_counts=${laneBands.isEmpty ? 'none' : laneBands.join(',')}',
      );
      final peakHeights = run.bands
          .map((band) => band.peakHeight)
          .whereType<double>()
          .toList()
        ..sort();
      final peakMedian = _median(peakHeights);
      stdout.writeln(
        'peak_height: min=${peakHeights.isEmpty ? 'null' : peakHeights.first} '
        'median=${peakMedian ?? 'null'} '
        'max=${peakHeights.isEmpty ? 'null' : peakHeights.last}',
      );
      final calibration = run.calibration;
      stdout.writeln(
        'calibration: r2=${calibration?.r2} '
        'n_anchors=${calibration?.nAnchors} '
        'rf_min=${calibration?.rfMin} '
        'rf_max=${calibration?.rfMax} '
        'ladder_id=${calibration?.ladderId}',
      );
    } catch (error, stack) {
      stdout.writeln('ERROR: $error');
      stdout.writeln('$stack');
    }
  }
}
