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

  test('L04 负向样本：gate_status=reject 且 score<55，曝光/眩光/几何是主因', () {
    final stage = stages[l04]!;
    final report = scoreQuality(stage.normalized, params);
    expect(report.gateStatus, isNot('pass'));
    expect(report.gateStatus, 'reject');
    expect(report.score, inInclusiveRange(0, 100));
    expect(report.score, lessThan(params.number('quality.warn_score')));
    expect(report.score, lessThan(55));
    expect(report.warningsAcknowledged, isFalse);
    final c = report.components;
    final m = report.metrics;
    expect(m['clipped_high_fraction'] as double, greaterThan(0.5));
    expect(m['glare_fraction'] as double, greaterThan(0.5));
    expect(m['gel_area_fraction'], 0.0);
    expect(c['exposure']!, lessThan(20));
    expect(c['glare'], 0.0);
    expect(c['geometry'], 0.0);
    expect(c['resolution'], 0.0);
    expect(m['front_detectability'], 'unknown');
    expect(
      report.checks.where((check) => check.code == 'EXPOSURE').single.passed,
      isTrue,
    );
    expect(
      report.checks.where((check) => check.code == 'GLARE').single.passed,
      isFalse,
    );
    expect(
      report.checks.where((check) => check.code == 'GEOMETRY').single.passed,
      isFalse,
    );
    expect(
      report.checks.where((check) => check.code == 'FRONT_ABSENT').single.passed,
      isTrue,
    );
    final resolutionCheck = report.checks
        .where((check) => check.code == 'RESOLUTION_UNMEASURABLE')
        .single;
    expect(resolutionCheck.severity, 'warning');
    expect(resolutionCheck.passed, isFalse);
    expect(resolutionCheck.valueNumber, 0);
    expect(resolutionCheck.thresholdNumber, 0);
  });

  test('L02 主力图：新口径 score≥80 但 front=absent 封顶 warn，warnings_acknowledged=true', () {
    final stage = stages[l02]!;
    final report = scoreQuality(stage.normalized, params);
    expect(report.gateStatus, anyOf('pass', 'warn'));
    expect(report.gateStatus, 'warn');
    expect(report.score, greaterThanOrEqualTo(params.number('quality.pass_score')));
    expect(report.score, greaterThanOrEqualTo(80));
    expect(report.score, inInclusiveRange(0, 100));
    expect(report.warningsAcknowledged, isTrue);
    expect(report.metrics.keys.toSet(), <String>{
      'laplacian_variance',
      'clipped_high_fraction',
      'clipped_low_fraction',
      'glare_fraction',
      'snr_db',
      'gel_area_fraction',
      'gel_short_side_px',
      'front_detectability',
    });
    expect(report.components.keys.toSet(), <String>{
      'sharpness',
      'exposure',
      'glare',
      'geometry',
      'contrast',
      'resolution',
    });
    expect(report.metrics['front_detectability'], 'unknown');
    expect(report.metrics['laplacian_variance'] as double, greaterThan(0));
    expect(report.checks.length, greaterThanOrEqualTo(7));
    final front = report.checks.where((check) => check.code == 'FRONT_ABSENT');
    expect(front, hasLength(1));
    expect(front.single.passed, isTrue);
    expect(front.single.valueNumber, isNull);
    expect(front.single.thresholdNumber, isNull);
  });

  test('质量分由 yaml 六个权重线性合成，六分项 0..100 且公式逐项可复算', () {
    final stage = stages[l02]!;
    final report = scoreQuality(stage.normalized, params);
    final c = report.components;
    final m = report.metrics;
    double n(String key) => (m[key] as num).toDouble();
    double clamp100(double value) => value.clamp(0.0, 100.0).toDouble();
    for (final key in <String>[
      'sharpness',
      'exposure',
      'glare',
      'geometry',
      'contrast',
      'resolution',
    ]) {
      expect(c[key], isNotNull, reason: key);
      expect(c[key]!, inInclusiveRange(0, 100), reason: key);
    }
    final lvZero = params.number('quality.blur_laplacian_min');
    final lvFull = params.number('quality.blur_laplacian_full');
    expect(lvZero, 0.5);
    expect(lvFull, 3.5);
    expect(
      c['sharpness']!,
      closeTo(
        clamp100((n('laplacian_variance') - lvZero) / (lvFull - lvZero) * 100),
        1e-12,
      ),
    );
    expect(
      c['exposure']!,
      closeTo(
        clamp100(
          100 *
              (1 -
                  n('clipped_high_fraction') -
                  n('clipped_low_fraction')),
        ),
        1e-12,
      ),
    );
    expect(
      c['glare']!,
      closeTo(
        clamp100(
          100 *
              (1 - n('glare_fraction') /
                  params.number('quality.glare_zero_fraction')),
        ),
        1e-12,
      ),
    );
    expect(c['geometry']!, closeTo(100, 1e-12));
    final cv = report.diagnostics['background_cv'] as double;
    expect(
      c['contrast']!,
      closeTo(
        clamp100(
          (params.number('quality.background_cv_zero') - cv) /
              (params.number('quality.background_cv_zero') -
                  params.number('quality.background_cv_full')) *
              100,
        ),
        1e-12,
      ),
    );
    expect(
      c['resolution']!,
      closeTo(
        clamp100(
          (n('gel_short_side_px') - params.number('quality.resolution_zero_px')) /
              (params.number('quality.resolution_full_px') -
                  params.number('quality.resolution_zero_px')) *
              100,
        ),
        1e-12,
      ),
    );

    final weights = <String, double>{
      'sharpness': params.number('quality.weights.sharpness'),
      'exposure': params.number('quality.weights.exposure'),
      'glare': params.number('quality.weights.glare'),
      'geometry': params.number('quality.weights.geometry'),
      'contrast': params.number('quality.weights.contrast'),
      'resolution': params.number('quality.weights.resolution'),
    };
    expect(weights, <String, double>{
      'sharpness': 0.25,
      'exposure': 0.20,
      'glare': 0.15,
      'geometry': 0.15,
      'contrast': 0.15,
      'resolution': 0.10,
    });
    expect(weights.values.reduce((a, b) => a + b), closeTo(1.0, 1e-12));
    final recomputed = weights.entries
        .map((entry) => entry.value * c[entry.key]!)
        .reduce((a, b) => a + b);
    expect(report.score, closeTo(recomputed, 1e-12));
    expect(params.number('quality.pass_score'), 80);
    expect(params.number('quality.warn_score'), 55);

    // Old four-component/0..1 keys are gone; only the new six-component set
    // exists in the effective config.
    for (final oldKey in <String>[
      'quality.min_score',
      'quality.saturation_fraction_max',
      'quality.background_cv_max',
      'quality.weights.background',
      'quality.weights.front',
      'quality.weights.saturation',
    ]) {
      expect(params.params.containsKey(oldKey), isFalse, reason: oldKey);
    }
  });

  test('门禁阈值与 front 封顶：80 pass、55 warn、其余 reject；absent/faint 永不为 pass', () {
    String gate(double score, String front) => qualityGateStatus(
      score: score,
      passScore: params.number('quality.pass_score'),
      warnScore: params.number('quality.warn_score'),
      frontDetectability: front,
    );
    expect(gate(80.0, 'clear'), 'pass');
    expect(gate(100.0, 'clear'), 'pass');
    expect(gate(79.999, 'clear'), 'warn');
    expect(gate(55.0, 'clear'), 'warn');
    expect(gate(54.999, 'clear'), 'reject');
    expect(gate(95.0, 'absent'), 'warn');
    expect(gate(95.0, 'faint'), 'warn');
    expect(gate(40.0, 'absent'), 'reject');
  });

  test('P5-2d T4 contrast=65 其余分项 100、score≥80、front=clear 时 gate 不得 pass', () {
    const components = <String, double>{
      'sharpness': 100,
      'exposure': 100,
      'glare': 100,
      'geometry': 100,
      'contrast': 65,
      'resolution': 100,
    };
    const weights = <String, double>{
      'sharpness': 0.25,
      'exposure': 0.20,
      'glare': 0.15,
      'geometry': 0.15,
      'contrast': 0.15,
      'resolution': 0.10,
    };
    final score = components.entries
        .map((entry) => entry.value * weights[entry.key]!)
        .reduce((a, b) => a + b);
    expect(score, closeTo(94.75, 1e-12));
    expect(score, greaterThanOrEqualTo(80));
    String gate(double contrast, double score) => qualityGateStatus(
      score: score,
      passScore: 80,
      warnScore: 55,
      frontDetectability: 'clear',
      contrast: contrast,
    );
    expect(gate(65, score), 'warn');
    expect(gate(69.999, score), 'warn');
    expect(gate(70, score), 'pass');
    // Veto only raises pass to warn; an existing reject stays reject.
    expect(gate(60, 40), 'reject');
  });

  test('P5-2e E4 frontDetectability=unknown、score=97 必须封顶 warn；clear 时 pass', () {
    String gate(String front) => qualityGateStatus(
      score: 97,
      passScore: 80,
      warnScore: 55,
      frontDetectability: front,
    );
    expect(gate('unknown'), 'warn');
    expect(gate('absent'), 'warn');
    expect(gate('faint'), 'warn');
    expect(gate('clear'), 'pass');
    expect(
      () => qualityGateStatus(
        score: 97,
        passScore: 80,
        warnScore: 55,
        frontDetectability: 'bogus',
      ),
      throwsArgumentError,
    );
  });
}
