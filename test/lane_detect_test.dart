@Timeout(Duration(minutes: 3))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/models/gel_image.dart';
import 'package:gel_patrol/domain/models/lane.dart';
import 'package:gel_patrol/domain/quant.dart';
import 'package:gel_patrol/processor/geometry.dart';
import 'package:gel_patrol/processor/lanes.dart';

import 'p1_helpers.dart';

/// Build a rectified test raster whose vertical band-energy projection
/// P(x) is proportional to [amplitudes]: a bright vertical stripe occupies
/// rows 50..119 (< half the 200 rows), so each column median stays at the
/// dark background level and P(x) = 70 * amplitude[x].
RectifiedImage syntheticLanes(List<int> amplitudes) {
  const height = 200;
  const top = 50;
  const bottom = 120;
  final width = amplitudes.length;
  final rows = <List<int>>[
    for (var y = 0; y < height; y++)
      <int>[
        for (var x = 0; x < width; x++)
          y >= top && y < bottom ? 10 + amplitudes[x].clamp(0, 245) : 10,
      ],
  ];
  return RectifiedImage(
    gray8: Gray8Image(rows),
    method: 'auto',
    quad: null,
    roi: Rect(
      left: 0,
      top: 0,
      width: width.toDouble(),
      height: height.toDouble(),
    ),
    sourceWidth: width,
    sourceHeight: height,
    homographyPx: const <double>[1, 0, 0, 0, 1, 0, 0, 0, 1],
    rectToSourcePx: const <double>[1, 0, 0, 0, 1, 0, 0, 0, 1],
    confidence: 1,
  );
}

void main() {
  final params = fixtureParams();
  late Map<String, P2Stage> stages;
  setUpAll(() async {
    stages = <String, P2Stage>{
      for (final name in allFixtureRawNames) name: await runP2(name, params: params),
    };
  });

  group('真实图泳道数（v3.3 验收口径）', () {
    test('L02 检出 8 道（含第 7 道右 ladder 与末道弱井号道）', () {
      final d = stages[l02]!.detection;
      expect(d.bounds, hasLength(8));
      expect(d.peakCount, 8);
      expect(d.reasons, contains('EDGE_LANE_RECOVERED'));
      // The last lane is recovered from its weak loading-well energy, not from
      // a spurious ladder band; its centre sits well right of lane 7.
      expect(d.bounds[6].xCenter, greaterThan(660));
      expect(d.bounds[7].xCenter, greaterThan(d.bounds[6].xCenter + 60));
      expect(d.bounds[7].peakHeight, lessThan(d.bounds[6].peakHeight));
      for (var i = 0; i < d.bounds.length; i++) {
        expect(d.bounds[i].index, i + 1);
        expect(d.bounds[i].xLeft, lessThan(d.bounds[i].xCenter));
        expect(d.bounds[i].xCenter, lessThan(d.bounds[i].xRight));
        if (i > 0) {
          expect(d.bounds[i].xLeft, greaterThanOrEqualTo(d.bounds[i - 1].xRight));
        }
      }
      expect(stages[l02]!.roles.markerLaneIndexes, <int>[1, 7]);
    });

    test('L01 检出 7 道', () {
      final d = stages[l01]!.detection;
      expect(d.bounds, hasLength(7));
      expect(d.peakCount, 7);
      expect(d.bounds.map((b) => b.xCenter).toList(), orderedEquals(<double>[...d.bounds.map((b) => b.xCenter)]..sort()));
      // No wrapped or zero-width lanes.
      for (final bound in d.bounds) {
        expect(bound.xRight, greaterThan(bound.xLeft));
        expect(bound.xLeft, greaterThanOrEqualTo(0));
        expect(bound.xRight, lessThanOrEqualTo(stages[l01]!.normalized.width - 1));
      }
    });

    test('L03 检出 4 道、L05 检出 3 道', () {
      expect(stages[l03]!.detection.bounds, hasLength(4));
      expect(stages[l05]!.detection.bounds, hasLength(3));
      for (final name in <String>[l03, l05]) {
        final d = stages[name]!.detection;
        expect(d.peakCount, equals(d.bounds.length), reason: name);
        for (var i = 1; i < d.bounds.length; i++) {
          expect(
            d.bounds[i].xLeft,
            greaterThanOrEqualTo(d.bounds[i - 1].xRight),
            reason: name,
          );
        }
      }
    });

    test('L04 全图回退不改变 P1 结论；ROI 修正后仅 2 道（≤3）', () {
      final stage = stages[l04]!;
      // P1 decision on the whole fallback frame stays as committed in P1.
      expect(stage.polarity.polarity, 'dark_bands_on_bright');
      // P2 ROI-aware repair over foreground gel strips corrects the polarity.
      expect(stage.effectivePolarity.polarity, 'bright_bands_on_dark');
      expect(stage.effectivePolarity.warnings, contains('POLARITY_ROI_CORRECTED'));
      expect(stage.rectified.isFallback, isTrue);
      expect(stage.detection.bounds.length, lessThanOrEqualTo(3));
      expect(stage.detection.bounds, hasLength(2));
      expect(stage.normalized.gray8.rows, stage.rectified.gray8.rows);
    });
  });

  group('lane.count_hint 强制生效', () {
    test('L02 count_hint=4 → 输出 4 道且记 COUNT_HINT_APPLIED + COUNT_HINT_MISMATCH', () async {
      final hinted = paramsWithReplacement(
        'lane.count_hint:\n    value: null',
        'lane.count_hint:\n    value: 4',
      );
      final stage = await runP2(l02, params: hinted);
      final d = stage.detection;
      expect(d.bounds, hasLength(4));
      expect(d.peakCount, 8, reason: '真实峰数仍须记录在 peakCount');
      expect(d.reasons, containsAll(<String>['COUNT_HINT_APPLIED', 'COUNT_HINT_MISMATCH']));
      for (var i = 0; i < d.bounds.length; i++) {
        expect(d.bounds[i].index, i + 1);
        expect(d.bounds[i].xRight, greaterThan(d.bounds[i].xLeft));
        if (i > 0) {
          expect(d.bounds[i].xLeft, greaterThanOrEqualTo(d.bounds[i - 1].xRight));
        }
      }
      // Four forced clusters span the gel left to right.
      expect(d.bounds.first.xLeft, lessThan(100));
      expect(d.bounds.last.xRight, greaterThan(700));
    });

    test('非法 count_hint（0）报配置错误', () {
      final bad = paramsWithReplacement(
        'lane.count_hint:\n    value: null',
        'lane.count_hint:\n    value: 0',
      );
      expect(
        () => detectLanes(syntheticLanes(List<int>.filled(80, 0)), bad),
        throwsFormatException,
      );
    });
  });

  group('真实图 marker 角色（打分失败不猜）', () {
    test('L01：仅第 1 道 marker（GeneRuler 50bp，锚点 8，R²≥0.98）', () {
      final roles = stages[l01]!.roles;
      expect(roles.roles, <LaneRole>[
        LaneRole.marker,
        LaneRole.sample,
        LaneRole.sample,
        LaneRole.sample,
        LaneRole.sample,
        LaneRole.sample,
        LaneRole.sample,
      ]);
      final match = roles.markerMatches[0]!;
      expect(match.ladder.id, 'generuler_50bp');
      expect(match.anchorCount, 8);
      expect(match.r2, greaterThanOrEqualTo(params.number('calibration.marker_fit_r2_min')));
      // Sample lane 7 has 7 detected bands but no ladder fits; it stays sample.
      expect(stages[l01]!.detection.bandEvidenceByLane[6].length, greaterThanOrEqualTo(3));
      expect(roles.markerMatches[6], isNull);
    });

    test('L02：第 1 道与第 7 道均为 marker；两条 ladder 与锚点数', () {
      final roles = stages[l02]!.roles;
      expect(roles.roles, <LaneRole>[
        LaneRole.marker,
        LaneRole.sample,
        LaneRole.sample,
        LaneRole.sample,
        LaneRole.sample,
        LaneRole.sample,
        LaneRole.marker,
        LaneRole.sample,
      ]);
      final left = roles.markerMatches[0]!;
      final right = roles.markerMatches[6]!;
      expect(left.ladder.id, 'ladder_100bp');
      expect(right.ladder.id, 'ladder_1kb');
      expect(left.anchorCount, greaterThanOrEqualTo(5));
      expect(right.anchorCount, greaterThanOrEqualTo(6));
      expect(left.r2, greaterThanOrEqualTo(0.98));
      expect(right.r2, greaterThanOrEqualTo(0.98));
      expect(roles.markerMatches[7], isNull);
      expect(roles.reasons, isNot(contains('MARKER_NOT_IDENTIFIED')));
    });

    test('L03：第 1 道 marker，稀疏 25/37/50 kDa 三锚点全部匹配', () {
      final roles = stages[l03]!.roles;
      expect(roles.roles.first, LaneRole.marker);
      expect(roles.roles.skip(1), everyElement(LaneRole.sample));
      final match = roles.markerMatches[0]!;
      expect(match.ladder.id, 'labxchange_protein_partial');
      expect(match.ladder.unit, 'kDa');
      expect(match.anchorSizes, <double>[50, 37, 25]);
      expect(match.anchorCount, 3);
      expect(match.r2, greaterThan(0.99));
      // All ten visible bands are present, even though seven are unlabelled.
      expect(stages[l03]!.detection.bandEvidenceByLane[0], hasLength(10));
    });

    test('L05：第 1 道 marker（预染 9 带，剪除 1 个离群后锚点 8 ≥7）', () {
      final roles = stages[l05]!.roles;
      expect(roles.roles, <LaneRole>[
        LaneRole.marker,
        LaneRole.sample,
        LaneRole.sample,
      ]);
      final match = roles.markerMatches[0]!;
      expect(match.ladder.id, 'prestained_protein_9');
      expect(match.ladder.unit, 'kDa');
      expect(match.anchorCount, greaterThanOrEqualTo(7));
      expect(match.r2, greaterThanOrEqualTo(0.98));
      expect(stages[l05]!.detection.bandEvidenceByLane[1].length, 1);
    });

    test('L04：没有 ladder 匹配 → 全部 sample + MARKER_NOT_IDENTIFIED', () {
      final roles = stages[l04]!.roles;
      expect(roles.roles, everyElement(LaneRole.sample));
      expect(roles.markerMatches, everyElement(isNull));
      expect(roles.reasons, contains('MARKER_NOT_IDENTIFIED'));
    });
  });

  group('合成投影的峰合并 / 丢弃 / 边界规则', () {
    test('三条宽峰 → 三条泳道且边界有序不重叠', () {
      final profile = List<int>.filled(400, 0);
      for (var x = 50; x < 70; x++) {
        profile[x] = 100;
      }
      for (var x = 150; x < 170; x++) {
        profile[x] = 80;
      }
      for (var x = 280; x < 300; x++) {
        profile[x] = 120;
      }
      final d = detectLanes(syntheticLanes(profile), params);
      expect(d.bounds, hasLength(3));
      expect(d.peakCount, 3);
      expect(d.bounds[0].xCenter, closeTo(59.5, 2));
      expect(d.bounds[1].xCenter, closeTo(159.5, 2));
      expect(d.bounds[2].xCenter, closeTo(289.5, 2));
      expect(d.bounds[0].xRight, lessThan(d.bounds[1].xLeft));
      expect(d.bounds[1].xRight, lessThan(d.bounds[2].xLeft));
    });

    test('谷/低峰比达到 separation_ratio 的相邻峰合并；调高 ratio 后分开', () {
      // 100-wide plateau with a central dip to 60: valley/lower-peak = 0.6.
      final profile = List<int>.filled(400, 0);
      for (var x = 100; x < 160; x++) {
        profile[x] = x >= 126 && x < 134 ? 60 : 100;
      }
      final merged = detectLanes(syntheticLanes(profile), params);
      expect(merged.bounds, hasLength(1));
      expect(merged.bounds.single.peakWidthPx, greaterThan(45));
      final splitParams = paramsWithReplacement(
        'lane.separation_ratio:\n    value: 0.4',
        'lane.separation_ratio:\n    value: 0.9',
      );
      final split = detectLanes(syntheticLanes(profile), splitParams);
      expect(split.bounds, hasLength(2));
      expect(split.bounds[0].xCenter, lessThan(128));
      expect(split.bounds[1].xCenter, greaterThan(132));
    });

    test('窄于 lane.min_width_ratio×W 的峰被丢弃并记 NARROW_PEAKS_DROPPED', () {
      final profile = List<int>.filled(400, 0);
      for (var x = 80; x < 120; x++) {
        profile[x] = 100;
      }
      for (var x = 260; x < 263; x++) {
        profile[x] = 100;
      }
      final d = detectLanes(syntheticLanes(profile), params);
      expect(d.bounds, hasLength(1));
      expect(d.reasons, contains('NARROW_PEAKS_DROPPED'));
      expect(d.bounds.single.xCenter, closeTo(99.5, 2));
    });

    test('低于 lane.min_peak_ratio×最大峰 的弱峰被丢弃；阈值来自 yaml', () {
      final profile = List<int>.filled(400, 0);
      for (var x = 80; x < 120; x++) {
        profile[x] = 100;
      }
      for (var x = 260; x < 290; x++) {
        profile[x] = 4;
      }
      final d = detectLanes(syntheticLanes(profile), params);
      expect(d.bounds, hasLength(1));
      expect(d.reasons, contains('WEAK_PEAKS_DROPPED'));
      final relaxed = paramsWithReplacement(
        'lane.min_peak_ratio:\n    value: 0.05',
        'lane.min_peak_ratio:\n    value: 0.03',
      );
      final kept = detectLanes(syntheticLanes(profile), relaxed);
      expect(kept.bounds, hasLength(2));
      expect(kept.reasons, isNot(contains('WEAK_PEAKS_DROPPED')));
    });

    test('boundary_expand_ratio 控制边界外扩（0 → 1.0，0.1 → 1.2）', () {
      final profile = List<int>.filled(400, 0);
      for (var x = 100; x < 140; x++) {
        profile[x] = 100;
      }
      final zero = paramsWithReplacement(
        'lane.boundary_expand_ratio:\n    value: 0.10',
        'lane.boundary_expand_ratio:\n    value: 0.0',
      );
      final baseLane = detectLanes(syntheticLanes(profile), zero).bounds.single;
      final expanded = detectLanes(syntheticLanes(profile), params).bounds.single;
      expect(expanded.xLeft, lessThan(baseLane.xLeft));
      expect(expanded.xRight, greaterThan(baseLane.xRight));
      // width is xRight - xLeft (inclusive pixel count minus one); the
      // expansion factor applies to the inclusive half-height span.
      expect(expanded.width, closeTo((baseLane.width + 1) * 1.2 - 1, 1e-6));
    });

    test('无 ladder 证据的合成道：assignRoles 全部 sample 并记 MARKER_NOT_IDENTIFIED', () {
      final profile = List<int>.filled(400, 0);
      for (var x = 80; x < 120; x++) {
        profile[x] = 100;
      }
      final d = detectLanes(syntheticLanes(profile), params);
      final roles = assignRoles(d, params);
      expect(roles.roles, everyElement(LaneRole.sample));
      expect(roles.reasons, contains('MARKER_NOT_IDENTIFIED'));
    });
  });
}
