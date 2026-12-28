@Timeout(Duration(minutes: 4))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/models/analysis_run.dart';
import 'package:gel_patrol/domain/models/calibration.dart';
import 'package:gel_patrol/domain/models/lane.dart';
import 'package:gel_patrol/processor/dart_gel_processor.dart';
import 'package:gel_patrol/processor/gel_processor.dart';

import 'p1_helpers.dart';
import 'test_helpers.dart';

const String _n01 = 'RAW_GT-LAB_N01_20261228_090500.jpg';
const String _n02 = 'RAW_GT-LAB_N02_20261228_091000.jpg';
const String _q01 = 'RAW_GT-LAB_Q01_20261228_090000.jpg';

Future<AnalysisRun> _analyzeAuto(String fileName) async {
  final home = await tempAppHome();
  final params = fixtureParams();
  final processor = DartGelProcessor(
    appHome: home.path,
    params: params,
    clock: () => DateTime(2026, 12, 28, 9),
  );
  return processor.analyze(
    rawPath: rawFixturePath(fileName),
    params: params,
    assignment: LaneAssignment(roles: const <LaneRole>[]),
    meta: SampleMeta(
      project: 'GT-LAB',
      operator: 'op001',
      batch: '20261228_B001',
    ),
  );
}

List<double> _widths(AnalysisRun run) => <double>[
  for (final lane in run.lanes) lane.xRight - lane.xLeft,
];

double _median(List<double> values) {
  final sorted = List<double>.from(values)..sort();
  final middle = sorted.length ~/ 2;
  if (sorted.length.isOdd) return sorted[middle];
  return (sorted[middle - 1] + sorted[middle]) / 2.0;
}

List<Map<String, Object?>> _warnings(AnalysisRun run) =>
    (run.toJson()['warnings'] as List<Object?>).cast<Map<String, Object?>>();

void main() {
  test('P5-2d T5 N01：丢窄道后重切宽道→3 道、无<40px、max/中位≤1.2、无 OUTLIER', () async {
    final run = await _analyzeAuto(_n01);
    expect(run.laneCount, 3);
    final widths = _widths(run);
    expect(widths[0], closeTo(108.2, 1e-6));
    expect(widths[1], closeTo(106.7, 1e-6));
    expect(widths[2], closeTo(116.7, 1e-6));
    expect(widths.every((width) => width >= 40), isTrue);
    final median = _median(widths);
    expect(median, closeTo(108.2, 1e-6));
    expect(
      widths.reduce((a, b) => a > b ? a : b) / median,
      lessThanOrEqualTo(1.2),
    );
    expect(run.lanes.map((lane) => lane.bandCount).toList(), <int>[10, 2, 3]);
    expect(run.lanes.every((lane) => lane.bandCount >= 1), isTrue);
    expect(run.bandCount, 15);
    final warnings = _warnings(run);
    final narrow = warnings.where((w) => w['code'] == 'LANE_TOO_NARROW');
    expect(narrow, hasLength(1));
    expect(narrow.single['module'], 'lanes');
    expect(narrow.single['severity'], 'warning');
    expect(warnings.where((w) => w['code'] == 'LANE_WIDTH_OUTLIER'), isEmpty);
    expect(warnings.where((w) => w['code'] == 'LANE_SET_NO_MARKER'), isEmpty);
    expect(run.quality!.gateStatus, 'warn');
    expect(run.quality!.gateStatus, isNot('pass'));
    expect(run.calibration!.fitStatus, FitStatus.rejected);
  });

  test('P5-2d T5 N02：重切 L07/L08 →10 道、每道带数≥1、band 总数 91、gate 仍 warn', () async {
    final run = await _analyzeAuto(_n02);
    expect(run.laneCount, 10);
    final widths = _widths(run);
    const expectedWidths = <double>[
      83.0,
      85.4,
      69.8,
      69.8,
      72.2,
      88.75,
      85.95,
      123.6,
      177.4,
      80.4,
    ];
    expect(widths, hasLength(expectedWidths.length));
    for (var i = 0; i < expectedWidths.length; i++) {
      expect(widths[i], closeTo(expectedWidths[i], 1e-6), reason: 'L${i + 1}');
    }
    expect(run.lanes.map((lane) => lane.bandCount).toList(), <int>[
      8,
      8,
      11,
      10,
      8,
      6,
      8,
      10,
      11,
      11,
    ]);
    expect(run.lanes.every((lane) => lane.bandCount >= 1), isTrue);
    expect(run.bandCount, 91);
    final warnings = _warnings(run);
    expect(
      warnings.where(
        (w) =>
            w['code'] == 'LANE_TOO_NARROW' ||
            w['code'] == 'LANE_WIDTH_OUTLIER' ||
            w['code'] == 'LANE_SET_NO_MARKER',
      ),
      isEmpty,
    );
    expect(run.quality!.gateStatus, 'warn');
    expect(run.calibration!.ladderId, 'generuler_50bp');
    expect(run.calibration!.fitStatus, FitStatus.valid);
  });

  test(
    'P5-2d T5 Q01：谷深比 0.638>0.6 不切 L04，仍 4 道/55 带/valid，记 LANE_WIDTH_OUTLIER',
    () async {
      final run = await _analyzeAuto(_q01);
      expect(run.laneCount, 4);
      final widths = _widths(run);
      expect(widths[0], closeTo(121.4, 1e-6));
      expect(widths[1], closeTo(109.4, 1e-6));
      expect(widths[2], closeTo(102.2, 1e-6));
      expect(widths[3], closeTo(201.4, 1e-6));
      expect(run.lanes.map((lane) => lane.bandCount).toList(), <int>[
        14,
        14,
        14,
        13,
      ]);
      expect(run.bandCount, 55);
      expect(run.lanes[3].role, LaneRole.marker);
      expect(run.calibration!.fitStatus, FitStatus.valid);
      expect(run.calibration!.ladderId, 'generuler_50bp');
      expect(run.calibration!.r2, closeTo(0.9836101555977165, 1e-12));
      final warnings = _warnings(run);
      final outlier = warnings
          .where((w) => w['code'] == 'LANE_WIDTH_OUTLIER')
          .toList();
      expect(outlier, hasLength(1));
      expect(outlier.single['module'], 'lanes');
      expect(outlier.single['severity'], 'warning');
      expect(outlier.single['lane_id'], 'L04');
      expect(outlier.single['message'], contains('0.638'));
      expect(warnings.where((w) => w['code'] == 'LANE_TOO_NARROW'), isEmpty);
      expect(warnings.where((w) => w['code'] == 'LANE_SET_NO_MARKER'), isEmpty);
      expect(run.quality!.gateStatus, 'warn');
    },
  );
}
