import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/models/lane.dart';
import 'package:gel_patrol/domain/naming.dart';
import 'package:gel_patrol/domain/params.dart';
import 'package:gel_patrol/processor/fake_gel_processor.dart';
import 'package:gel_patrol/processor/gel_processor.dart';
import 'package:path/path.dart' as p;

const String fixtureDir = 'test/fixtures';

String fixturePath(String name) => p.join(fixtureDir, name);

AnalysisParams realParams() =>
    AnalysisParams.loadFromFile('config/algorithm.yaml');

AnalysisParams calibratedParams() =>
    realParams().withAllCalibrated(calibrationGelId: 'GEL-STAGE2-001');

SampleMeta sampleMeta({
  String project = 'P2026-01',
  String operator = 'op001',
  String batch = '20261227_B001',
}) => SampleMeta(project: project, operator: operator, batch: batch);

LaneAssignment manualAssignment() => LaneAssignment(
  roles: const <LaneRole>[LaneRole.marker, LaneRole.sample, LaneRole.sample],
  sampleIds: const <int, String>{2: 'S001', 3: 'S002'},
);

DateTime fixedClock() => DateTime(2026, 12, 27, 3, 30, 0);

Future<Directory> tempAppHome() async {
  final dir = await Directory.systemTemp.createTemp('gel_patrol_test_');
  addTearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });
  return dir;
}

Future<String> writeFakeRaw(
  Directory directory, {
  String project = 'P2026-01',
  String rawSampleId = 'S999',
  DateTime? capturedAt,
}) async {
  await directory.create(recursive: true);
  final fileName = FileNaming.rawFileName(
    project: project,
    sampleId: rawSampleId,
    capturedAt: capturedAt ?? fixedClock(),
  );
  final file = File(p.join(directory.path, fileName));
  await file.writeAsBytes(<int>[137, 80, 78, 71, 1, 2, 3, 4], flush: true);
  return file.path;
}

FakeGelProcessor fakeProcessor(
  Directory appHome, {
  DateTime Function()? clock,
}) => FakeGelProcessor(
  appHome: appHome.path,
  fixturePath: fixturePath('fake_analysis.json'),
  clock: clock ?? fixedClock,
);

String rawPathForTest(Directory dir) {
  final raw = File(
    '${dir.path}/raw/'
    '${FileNaming.rawFileName(project: 'P2026-01', sampleId: 'S999', capturedAt: fixedClock())}',
  );
  raw.parent.createSync(recursive: true);
  raw.writeAsBytesSync(<int>[137, 80, 78, 71, 1, 2, 3, 4]);
  return raw.path;
}
