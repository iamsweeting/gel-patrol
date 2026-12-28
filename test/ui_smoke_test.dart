import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/models/analysis_run.dart';
import 'package:gel_patrol/domain/models/lane.dart';
import 'package:gel_patrol/domain/models/quality.dart';
import 'package:gel_patrol/domain/params.dart';
import 'package:gel_patrol/processor/geometry.dart';
import 'package:gel_patrol/processor/image_io.dart';
import 'package:gel_patrol/ui/analysis_gateway.dart';
import 'package:gel_patrol/ui/gel_patrol_page.dart';

AnalysisRun sampleRun() => AnalysisRun(
  analysisId: 'GT-LAB_L02_20261227_110500_v0.1_r0001',
  baseName: 'GT-LAB_L02_20261227_110500',
  analyzedAt: '2026-12-27T12:00:00.000+08:00',
  project: 'GT-LAB',
  batch: '20261227_B001',
  operator: 'op001',
  paramsCalibrationStatus: ParamCalibrationStatus.uncalibrated,
  assayType: 'nucleic_acid_agarose',
  algoVersion: '0.1',
  revision: 1,
  paramsSnapshotSha256: '0123456789abcdef',
  rawFile: 'RAW_GT-LAB_L02_20261227_110500.jpg',
  rawSha25612: '4c3d1654d858',
  unit: 'bp',
  lanes: <Lane>[
    Lane(
      index: 1,
      xLeft: 0,
      xRight: 10,
      xCenter: 5,
      role: LaneRole.sample,
      sampleId: 'B001-L01',
      bandCount: 0,
      centerlinePx: <List<double>>[
        <double>[5, 0],
        <double>[5, 100],
      ],
    ),
  ],
  bands: const [],
  calibration: null,
  overallStatus: LaneStatus.provisional,
  statusReasons: const <String>['front_provisional'],
  mainBandIndexByLane: const <int, int?>{1: null},
  quality: const QualityReport(
    score: 70.0,
    gateStatus: 'warn',
    warningsAcknowledged: true,
    components: <String, double>{
      'sharpness': 70.0,
      'exposure': 70.0,
      'glare': 70.0,
      'geometry': 70.0,
      'contrast': 70.0,
      'resolution': 70.0,
    },
    metrics: <String, Object?>{
      'laplacian_variance': 38.0,
      'clipped_high_fraction': 0.01,
      'clipped_low_fraction': 0.01,
      'glare_fraction': 0.02,
      'snr_db': 1.0,
      'gel_area_fraction': 0.5,
      'gel_short_side_px': 300,
      'front_detectability': 'absent',
    },
  ),
);

AnalysisOutcome sampleOutcome() => AnalysisOutcome(
  run: sampleRun(),
  appHome: r'C:\tmp\gel_home',
  artifactPaths: const <String, String>{
    'DATA JSON': r'C:\tmp\gel_home\GT-LAB\20261227_B001\data\DATA_L02.json',
    'DATA CSV': r'C:\tmp\gel_home\GT-LAB\20261227_B001\data\DATA_L02.csv',
    'manifest': r'C:\tmp\gel_home\GT-LAB\20261227_B001\manifest.csv',
  },
);

void main() {
  testWidgets('单页可 build：选择图片按钮存在，初始无结果/无进度', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: GelPatrolPage()));
    expect(find.text('GelPatrol'), findsOneWidget);
    expect(find.text('选择图片'), findsOneWidget);
    expect(find.byKey(const Key('pick-image-button')), findsOneWidget);
    expect(find.byKey(const Key('analysis-progress')), findsNothing);
    expect(find.byKey(const Key('result-text')), findsNothing);
    expect(find.byKey(const Key('artifact-paths-text')), findsNothing);
    expect(find.byType(FilledButton), findsOneWidget);
  });

  testWidgets('选择后先显示进度；完成后显示七项指标、占位提示与产物路径', (tester) async {
    final completer = Completer<AnalysisOutcome>();
    String? seenPath;
    await tester.pumpWidget(
      MaterialApp(
        home: GelPatrolPage(
          pickImagePath: () async => r'C:\gels\picked.jpg',
          runAnalysis: (path) {
            seenPath = path;
            return completer.future;
          },
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('pick-image-button')));
    await tester.pump();
    expect(find.byKey(const Key('analysis-progress')), findsOneWidget);
    expect(seenPath, r'C:\gels\picked.jpg');
    expect(find.byKey(const Key('result-text')), findsNothing);

    completer.complete(sampleOutcome());
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('analysis-progress')), findsNothing);
    final result = tester.widget<SelectableText>(find.byKey(const Key('result-text')));
    final text = result.data!;
    for (final expected in <String>[
      '泳道数：1',
      '条带数：0',
      'marker 匹配数：0',
      'R²：不可计算',
      'overall_status：provisional',
      'params_calibration_status：uncalibrated',
      'gate_status：warn',
    ]) {
      expect(text, contains(expected));
    }
    final paths = tester.widget<SelectableText>(
      find.byKey(const Key('artifact-paths-text')),
    );
    expect(paths.data, contains('标注图为占位'));
    expect(paths.data, contains('DATA JSON'));
    expect(paths.data, contains('DATA_L02.json'));
    expect(paths.data, contains('manifest.csv'));
  });

  testWidgets('IMAGE_DECODE_FAILED 错误码能渲染（不生成结果区）', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: GelPatrolPage(
          pickImagePath: () async => r'C:\gels\broken.png',
          runAnalysis: (path) async => throw ImageDecodeError('broken jpeg'),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('pick-image-button')));
    await tester.pumpAndSettle();
    final error = tester.widget<SelectableText>(find.byKey(const Key('error-text')));
    expect(error.data, contains('IMAGE_DECODE_FAILED'));
    expect(error.data, contains('broken jpeg'));
    expect(find.byKey(const Key('result-text')), findsNothing);
    expect(find.byKey(const Key('analysis-progress')), findsNothing);
  });

  testWidgets('GEOMETRY_FAILED 错误码能渲染', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: GelPatrolPage(
          pickImagePath: () async => r'C:\gels\degenerate.png',
          runAnalysis: (path) async => throw GeometryFailed('degenerate quad'),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('pick-image-button')));
    await tester.pumpAndSettle();
    final error = tester.widget<SelectableText>(find.byKey(const Key('error-text')));
    expect(error.data, contains('GEOMETRY_FAILED'));
    expect(error.data, contains('degenerate quad'));
  });

  testWidgets('取消选图：不调用分析、不报错、进度消失', (tester) async {
    var called = false;
    await tester.pumpWidget(
      MaterialApp(
        home: GelPatrolPage(
          pickImagePath: () async => null,
          runAnalysis: (path) async {
            called = true;
            return sampleOutcome();
          },
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('pick-image-button')));
    await tester.pumpAndSettle();
    expect(called, isFalse);
    expect(find.byKey(const Key('error-text')), findsNothing);
    expect(find.byKey(const Key('analysis-progress')), findsNothing);
    expect(find.byKey(const Key('result-text')), findsNothing);
    expect(find.textContaining('尚未分析'), findsOneWidget);
  });
}
