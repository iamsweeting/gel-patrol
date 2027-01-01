// P3 end-to-end diagnostic probe. Writes only under the OS temp directory.
import 'dart:io';

import 'package:gel_patrol/domain/models/band.dart';
import 'package:gel_patrol/domain/models/lane.dart';
import 'package:gel_patrol/domain/params.dart';
import 'package:gel_patrol/processor/dart_gel_processor.dart';
import 'package:gel_patrol/processor/gel_processor.dart';

Future<void> main() async {
  final params = AnalysisParams.loadFromFile('config/algorithm.yaml');
  final home = Directory.systemTemp.createTempSync('gp_p3probe_');
  stdout.writeln('appHome=${home.path}');
  final files = Directory('fixtures/raw')
      .listSync()
      .whereType<File>()
      .where((file) => file.path.toLowerCase().endsWith('.jpg'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  for (final file in files) {
    final processor = DartGelProcessor(
      appHome: home.path,
      clock: () => DateTime(2026, 12, 27, 12),
      params: params,
    );
    try {
      final run = await processor.analyze(
        rawPath: file.path,
        params: params,
        assignment: LaneAssignment(roles: const <LaneRole>[]),
        meta: SampleMeta(project: 'GT-LAB', operator: 'op001', batch: '20261227_B001'),
      );
      final curve = run.calibration;
      final markers = run.lanes.where((lane) => lane.role == LaneRole.marker).map((lane) => lane.index).toList();
      final anchors = run.bands.where((band) => band.markerKnownSize != null).length;
      stdout.writeln(
        '${file.path.split(Platform.pathSeparator).last}: lanes=${run.laneCount} bands=${run.bandCount} '
        'markers=$markers anchors=$anchors '
        'r2=${curve?.r2} a=${curve?.a} b=${curve?.b} fit=${curve?.fitStatus.name} '
        'overall=${run.overallStatus.wireName} unit=${run.unit} assay=${run.assayType}\n'
        '  quality score=${run.quality?.score} gate=${run.quality?.gateStatus} '
        'components=${run.quality?.components} metrics=${run.quality?.metrics}\n'
        '  statusReasons=${run.statusReasons}',
      );
      for (final lane in run.lanes) {
        final laneBands = run.bandsForLane(lane.index);
        final mainBand = lane.mainBandId == null
            ? null
            : laneBands.firstWhere((band) => band.bandId == lane.mainBandId);
        stdout.writeln(
          '   L${lane.index} role=${lane.role.name} id=${lane.sampleId} '
          'bands=${laneBands.length} main=${mainBand?.sizeValue} ${mainBand?.sizeStatus.wireName} '
          '${mainBand?.quantStatus.wireName} rf=${mainBand?.rf} area=${mainBand?.areaAu} '
          'sizes=${laneBands.map((band) => band.sizeValue?.toStringAsFixed(1)).join(",")}',
        );
      }
    } catch (error, stack) {
      stdout.writeln('${file.path}: ERROR $error\n$stack');
    }
  }
}
