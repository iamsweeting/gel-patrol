@Timeout(Duration(minutes: 2))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/processor/quality_gate.dart';

import 'p1_helpers.dart';

void main() {
  final params = fixtureParams();
  late Map<String, P2Stage> stages;

  setUpAll(() async {
    stages = <String, P2Stage>{
      l02: await runP2(l02, params: params),
      l04: await runP2(l04, params: params),
    };
  });

  test('L04 负向样本：gate_status=reject 且 score<0.55（不得 pass）', () {
    final stage = stages[l04]!;
    final report = scoreQuality(stage.normalized, params);
    expect(report.gateStatus, isNot('pass'));
    expect(report.gateStatus, 'reject');
    expect(report.score, isNotNull);
    expect(report.score!, lessThan(params.number('quality.min_score')));
    expect(report.score!, lessThan(0.55));
    // The damaged page: massive saturated white page, high background CV,
    // no reliable front -> rejection is explainable from the component scores.
    expect(report.metrics['saturated_fraction'] as double, greaterThan(0.5));
    expect(report.metrics['score_saturation'], 0.0);
    expect(report.metrics['front_detectability'], 'absent');
  });

  test('L02 主力图：gate_status 必须是 pass 或 warn（实测 warn, score≥0.55）', () {
    final stage = stages[l02]!;
    final report = scoreQuality(stage.normalized, params);
    expect(report.gateStatus, anyOf('pass', 'warn'));
    expect(report.gateStatus, 'warn');
    expect(report.score, isNotNull);
    expect(report.score!, greaterThanOrEqualTo(params.number('quality.min_score')));
    expect(report.score!, greaterThanOrEqualTo(0.55));
    expect(report.metrics['laplacian_variance'], isA<double>());
    expect(report.metrics['background_cv'], isA<double>());
    expect(report.metrics['saturated_fraction'], isA<double>());
    expect(report.metrics['laplacian_variance'] as double, greaterThan(0));
  });

  test('质量分由 yaml 权重线性合成，四项分项均在 0..1', () {
    final stage = stages[l02]!;
    final report = scoreQuality(stage.normalized, params);
    final m = report.metrics;
    double scoreOf(String key) => (m[key] as num).toDouble();
    for (final key in <String>[
      'score_sharpness',
      'score_background',
      'score_front',
      'score_saturation',
    ]) {
      expect(scoreOf(key), inInclusiveRange(0, 1), reason: key);
    }
    final recomputed =
        params.number('quality.weights.sharpness') * scoreOf('score_sharpness') +
        params.number('quality.weights.background') * scoreOf('score_background') +
        params.number('quality.weights.front') * scoreOf('score_front') +
        params.number('quality.weights.saturation') * scoreOf('score_saturation');
    expect(report.score!, closeTo(recomputed, 1e-12));
    final weights = <double>[
      params.number('quality.weights.sharpness'),
      params.number('quality.weights.background'),
      params.number('quality.weights.front'),
      params.number('quality.weights.saturation'),
    ];
    expect(weights.reduce((a, b) => a + b), closeTo(1.0, 1e-12));
    // Gate threshold ordering comes from the two configured cut scores.
    expect(params.number('quality.min_score'), lessThan(params.number('quality.warn_score')));
  });
}
