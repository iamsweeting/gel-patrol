// P2 diagnostic probe. Writes polarity-normalized rectified gray rasters to
// the OS temp directory and prints lane detection / role evidence. Never runs
// in the test suite and never writes into the repository or raw fixtures.
import 'dart:io';
import 'dart:typed_data';

import 'package:gel_patrol/domain/params.dart';
import 'package:gel_patrol/processor/geometry.dart';
import 'package:gel_patrol/processor/image_io.dart';
import 'package:gel_patrol/processor/lanes.dart';
import 'package:gel_patrol/processor/polarity.dart';

Future<void> main() async {
  final params = AnalysisParams.loadFromFile('config/algorithm.yaml');
  final outDir = Directory('${Directory.systemTemp.path}/gp_probe')
    ..createSync(recursive: true);
  final files = Directory('fixtures/raw')
      .listSync()
      .whereType<File>()
      .where((file) => file.path.toLowerCase().endsWith('.jpg'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  for (final file in files) {
    final raw = await loadRaw(file.path);
    final gray = toGray8(raw, params);
    final rect = rectify(gray, detectGelQuad(gray, params), params);
    final decision = decidePolarityWithRoiFallback(rect, params);
    final normalized = applyPolarityGray(rect, decision);
    final g = normalized.gray8;
    final out = File('${outDir.path}/${raw.rawSampleId}.pgm');
    final header = 'P5\n${g.width} ${g.height}\n255\n';
    final bytes = BytesBuilder();
    bytes.add(header.codeUnits);
    for (final row in g.rows) {
      bytes.add(row);
    }
    out.writeAsBytesSync(bytes.toBytes());
    final detection = detectLanes(normalized, params);
    final roles = assignRoles(detection, params);
    stdout.writeln(
      '${raw.rawSampleId} ${g.width}x${g.height} '
      'polarity=${decision.polarity} warnings=${decision.warnings}\n'
      '  decision=${decision.reason}\n'
      '  peaks=${detection.peakCount} lanes=${detection.bounds.length} '
      'reasons=${detection.reasons}',
    );
    for (var i = 0; i < detection.bounds.length; i++) {
      final b = detection.bounds[i];
      final match = roles.markerMatches[i];
      stdout.writeln(
        '  L${b.index} [${b.xLeft.toStringAsFixed(1)},'
        '${b.xRight.toStringAsFixed(1)}] center=${b.xCenter.toStringAsFixed(1)} '
        'h=${b.peakHeight.toStringAsFixed(1)} evidence=${detection.bandEvidenceByLane[i].length} '
        'role=${roles.roles[i].name}'
        '${match == null ? '' : ' ladder=${match.ladder.id} anchors=${match.anchorCount} r2=${match.r2.toStringAsFixed(5)}'}',
      );
      final ys = detection.bandEvidenceByLane[i]
          .map((peak) => peak.centerY.round().toString())
          .join(',');
      stdout.writeln('     peaksY=[$ys]');
    }
    if (roles.reasons.isNotEmpty) stdout.writeln('  roleReasons=${roles.reasons}');
  }
}
