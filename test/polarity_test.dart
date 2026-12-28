@Timeout(Duration(minutes: 2))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/models/gel_image.dart';
import 'package:gel_patrol/domain/models/quality.dart';
import 'package:gel_patrol/domain/quant.dart';
import 'package:gel_patrol/processor/geometry.dart';
import 'package:gel_patrol/processor/polarity.dart';

import 'p1_helpers.dart';

RectifiedImage rectifiedFromGray(Gray8Image gray) => RectifiedImage(
  gray8: gray,
  method: 'auto',
  quad: null,
  roi: Rect(
    left: 0,
    top: 0,
    width: gray.width.toDouble(),
    height: gray.height.toDouble(),
  ),
  sourceWidth: gray.width,
  sourceHeight: gray.height,
  homographyPx: const <double>[1, 0, 0, 0, 1, 0, 0, 0, 1],
  rectToSourcePx: const <double>[1, 0, 0, 0, 1, 0, 0, 0, 1],
  confidence: 1,
);

const QualityReport emptyReport = QualityReport(
  score: 0,
  gateStatus: 'reject',
  warningsAcknowledged: false,
  components: <String, double>{
    'sharpness': 0,
    'exposure': 0,
    'glare': 0,
    'geometry': 0,
    'contrast': 0,
    'resolution': 0,
  },
  metrics: <String, Object?>{
    'laplacian_variance': 0.0,
    'clipped_high_fraction': 0.0,
    'clipped_low_fraction': 0.0,
    'glare_fraction': 0.0,
    'snr_db': 0.0,
    'gel_area_fraction': 0.0,
    'gel_short_side_px': 0,
    'front_detectability': 'absent',
  },
);

void main() {
  final params = fixtureParams();
  late Map<String, P1Stage> cached;

  setUpAll(() async {
    cached = <String, P1Stage>{
      for (final name in allFixtureRawNames)
        name: await runP1(name, params: params),
    };
  });

  group('auto 极性（质量法）在真实胶图上', () {
    test('L01 / L02 判 bright_bands_on_dark（不反转）', () async {
      for (final name in <String>[l01, l02]) {
        final stage = cached[name]!;
        expect(stage.polarity.polarity, 'bright_bands_on_dark', reason: name);
        expect(stage.polarity.inverted, isFalse, reason: name);
        expect(stage.polarity.brightMass, greaterThan(stage.polarity.darkMass));
        expect(stage.polarity.gray8.rows, stage.rectified.gray8.rows);
      }
    });

    test('L03 / L05 判 dark_bands_on_bright，并同时记录 bright_mass/dark_mass 且 dark_mass>bright_mass', () async {
      for (final name in <String>[l03, l05]) {
        final stage = cached[name]!;
        final decision = stage.polarity;
        expect(decision.polarity, 'dark_bands_on_bright', reason: name);
        expect(decision.inverted, isTrue, reason: name);
        expect(decision.darkMass, greaterThan(decision.brightMass), reason: name);
        expect(decision.metrics['bright_mass'], decision.brightMass);
        expect(decision.metrics['dark_mass'], decision.darkMass);
        expect(decision.metrics.keys, containsAll(<String>['bright_mass', 'dark_mass']));
        // The handed-off gray image is the inverted one: 255 - G8.
        expect(decision.gray8.rows, stage.rectified.gray8.inverted().rows);
        final report = attachPolarityMetrics(emptyReport, decision);
        expect(report.diagnostics['bright_mass'], decision.brightMass);
        expect(report.diagnostics['dark_mass'], decision.darkMass);
        expect(report.toJson().containsKey('bright_mass'), isFalse);
      }
    });

    test('L03 改动后不回退：极性、质量与非空依据都被记录', () async {
      final stage = cached[l03]!;
      expect(stage.polarity.polarity, 'dark_bands_on_bright');
      expect(stage.polarity.reason, contains('quality_mass'));
      expect(stage.polarity.reason, contains('bright_mass='));
      expect(stage.polarity.reason, contains('dark_mass='));
      expect(stage.polarity.brightMass.isFinite, isTrue);
      expect(stage.polarity.darkMass.isFinite, isTrue);
      final report = attachPolarityMetrics(emptyReport, stage.polarity);
      expect(report.diagnostics['polarity'], 'dark_bands_on_bright');
      expect(report.diagnostics['polarity_reason'], contains('dark_mass='));
    });

    test('L04 不强制结论，但记录 polarity、两个 mass、reason 与 warnings', () async {
      final stage = cached[l04]!;
      final decision = stage.polarity;
      expect(
        decision.polarity,
        anyOf('bright_bands_on_dark', 'dark_bands_on_bright'),
      );
      expect(decision.brightMass.isFinite, isTrue);
      expect(decision.darkMass.isFinite, isTrue);
      expect(decision.brightMass, greaterThanOrEqualTo(0));
      expect(decision.darkMass, greaterThanOrEqualTo(0));
      expect(decision.reason, contains('quality_mass'));
      expect(decision.metrics['bright_mass'], decision.brightMass);
      expect(decision.metrics['dark_mass'], decision.darkMass);
      expect(
        decision.warnings.every((code) => code == 'POLARITY_AMBIGUOUS'),
        isTrue,
      );
    });

    test('全部 5 张图的依据都写入 QualityReport.metrics', () async {
      for (final name in allFixtureRawNames) {
        final stage = cached[name]!;
        final report = attachPolarityMetrics(emptyReport, stage.polarity);
        expect(report.diagnostics['bright_mass'], isA<double>(), reason: name);
        expect(report.diagnostics['dark_mass'], isA<double>(), reason: name);
        expect(report.diagnostics['polarity_reason'], isA<String>(), reason: name);
        expect(stage.polarity.metrics['polarity'], stage.polarity.polarity);
      }
    });
  });

  group('手动指定 image.polarity 按配置执行', () {
    test('L01 强制 dark_bands_on_bright → 反转后的 gray8 = 255 - 原值', () async {
      final manual = paramsWithReplacement(
        'image.polarity:\n    value: auto',
        'image.polarity:\n    value: dark_bands_on_bright',
      );
      final stage = await runP1(l01, params: manual);
      expect(stage.polarity.polarity, 'dark_bands_on_bright');
      expect(stage.polarity.inverted, isTrue);
      expect(stage.polarity.gray8.rows, stage.rectified.gray8.inverted().rows);
      expect(stage.polarity.reason, contains('configured=dark_bands_on_bright'));
    });

    test('L03 强制 bright_bands_on_dark → 不反转，即使 mass 指向相反', () async {
      final autoStage = cached[l03]!;
      expect(autoStage.polarity.polarity, 'dark_bands_on_bright');
      final manual = paramsWithReplacement(
        'image.polarity:\n    value: auto',
        'image.polarity:\n    value: bright_bands_on_dark',
      );
      final stage = await runP1(l03, params: manual);
      expect(stage.polarity.polarity, 'bright_bands_on_dark');
      expect(stage.polarity.inverted, isFalse);
      expect(stage.polarity.gray8.rows, stage.rectified.gray8.rows);
      expect(stage.polarity.darkMass, greaterThan(stage.polarity.brightMass));
      expect(stage.polarity.warnings, isNot(contains('POLARITY_AMBIGUOUS')));
    });

    test('非法 image.polarity 抛 FormatException', () async {
      final bad = paramsWithReplacement(
        'image.polarity:\n    value: auto',
        'image.polarity:\n    value: sometimes',
      );
      await expectLater(runP1(l02, params: bad), throwsA(isA<FormatException>()));
    });
  });

  test('对称亮/暗质量相等时追加 POLARITY_AMBIGUOUS（阈值来自配置）', () async {
    const size = 100;
    final rows = <List<int>>[
      for (var y = 0; y < size; y++) List<int>.filled(size, 128),
    ];
    for (var y = 20; y < 30; y++) {
      for (var x = 20; x < 30; x++) {
        rows[y][x] = 255;
      }
    }
    for (var y = 70; y < 80; y++) {
      for (var x = 70; x < 80; x++) {
        rows[y][x] = 1;
      }
    }
    final rect = rectifiedFromGray(Gray8Image(rows));
    final decision = decidePolarity(rect, params);
    expect(decision.brightMass, closeTo(decision.darkMass, 1e-12));
    expect(decision.warnings, contains('POLARITY_AMBIGUOUS'));
    expect(decision.metrics['polarity_warnings'], contains('POLARITY_AMBIGUOUS'));

    // Manual polarity is not ambiguous: it was explicitly chosen.
    final manual = paramsWithReplacement(
      'image.polarity:\n    value: auto',
      'image.polarity:\n    value: bright_bands_on_dark',
    );
    final forced = decidePolarity(rect, manual);
    expect(forced.polarity, 'bright_bands_on_dark');
    expect(forced.warnings, isEmpty);

    // The ambiguity band is configuration-driven: a band that excludes 1.0
    // removes the warning.
    final narrow = paramsWithReplacement(
      'polarity.ambiguous_ratio_max:\n    value: 1.25',
      'polarity.ambiguous_ratio_max:\n    value: 0.99',
    );
    final outside = decidePolarity(rect, narrow);
    expect(outside.warnings, isNot(contains('POLARITY_AMBIGUOUS')));
  });

  test('质量法不使用分位差：整页白色页边不影响中心裁剪判定', () async {
    // A mostly-white page with a tiny dark gel in the middle of the crop must
    // not be called "bright bands" just because the median sits at 255.
    final rows = <List<int>>[
      for (var y = 0; y < 100; y++)
        <int>[for (var x = 0; x < 100; x++) (y >= 40 && y < 60 && x >= 30 && x < 70) ? 20 : 245],
    ];
    final rect = rectifiedFromGray(Gray8Image(rows));
    final decision = decidePolarity(rect, params);
    expect(decision.darkMass, greaterThan(decision.brightMass));
    expect(decision.polarity, 'dark_bands_on_bright');
    expect(decision.metrics.keys, containsAll(<String>['bright_mass', 'dark_mass']));
  });
}
