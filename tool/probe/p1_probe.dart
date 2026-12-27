// P1 diagnostic probe. Not a test: `flutter test` never executes this file.
// Run from the repository root with: dart run tool/probe/p1_probe.dart
import 'dart:io';

import 'package:gel_patrol/domain/params.dart';
import 'package:gel_patrol/processor/geometry.dart';
import 'package:gel_patrol/processor/image_io.dart';
import 'package:gel_patrol/processor/polarity.dart';

Future<void> main() async {
  final params = AnalysisParams.loadFromFile('config/algorithm.yaml');
  final files = Directory('fixtures/raw')
      .listSync()
      .whereType<File>()
      .where((file) => file.path.toLowerCase().endsWith('.jpg'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  for (final file in files) {
    final raw = await loadRaw(file.path);
    final gray = toGray8(raw, params);
    final quad = detectGelQuad(gray, params);
    final rectified = rectify(gray, quad, params);
    final polarity = decidePolarity(rectified, params);
    final quadText = quad == null
        ? 'null'
        : 'TL=(${quad.topLeft.x.toStringAsFixed(0)},${quad.topLeft.y.toStringAsFixed(0)}) '
              'BR=(${quad.bottomRight.x.toStringAsFixed(0)},${quad.bottomRight.y.toStringAsFixed(0)})';
    stdout.writeln(
      '${raw.fileName} raw=${raw.width}x${raw.height} ch=${raw.channels} '
      'sha256=${raw.sha256.substring(0, 12)} gray=${gray.width}x${gray.height}\n'
      '  quad=$quadText rectified=${rectified.width}x${rectified.height} '
      'method=${rectified.method} confidence=${rectified.confidence} '
      'warnings=${rectified.warnings}\n'
      '  polarity=${polarity.polarity} inverted=${polarity.inverted} '
      'median=${polarity.medianGray8} sigma=${polarity.sigmaGray8} '
      'bright_mass=${polarity.brightMass} dark_mass=${polarity.darkMass} '
      'warnings=${polarity.warnings}\n'
      '  reason=${polarity.reason}',
    );
  }
}
