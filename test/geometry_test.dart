@Timeout(Duration(minutes: 3))
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/quant.dart';
import 'package:gel_patrol/processor/geometry.dart';

import 'p1_helpers.dart';

List<double> applyHomography(List<double> m, double x, double y) {
  final w = m[6] * x + m[7] * y + m[8];
  return <double>[
    (m[0] * x + m[1] * y + m[2]) / w,
    (m[3] * x + m[4] * y + m[5]) / w,
  ];
}

double averageQuadWidth(GelQuad q) =>
    (q.topLeft.distanceTo(q.topRight) +
        q.bottomLeft.distanceTo(q.bottomRight)) /
    2;

double averageQuadHeight(GelQuad q) =>
    (q.topLeft.distanceTo(q.bottomLeft) +
        q.topRight.distanceTo(q.bottomRight)) /
    2;

Gray8Image syntheticRgbGray() {
  const w = 100;
  const h = 100;
  final rows = <List<int>>[
    for (var y = 0; y < h; y++) List<int>.filled(w, 128),
  ];
  final rgb = Uint8List(w * h * 3)..fillRange(0, w * h * 3, 128);
  for (var y = 20; y < 80; y++) {
    for (var x = 20; x < 80; x++) {
      final offset = (y * w + x) * 3;
      rgb[offset] = 200;
      rgb[offset + 1] = 80;
      rgb[offset + 2] = 150;
    }
  }
  return Gray8Image(
    rows,
    sourceRgb: SourceRgb8(width: w, height: h, bytes: rgb),
  );
}

void main() {
  final params = fixtureParams();

  group('detectGelQuad：页面主色偏离度法', () {
    test('L01 顶边落在 y>400，排除顶部白色表头表格', () async {
      final gray = await grayFixture(l01, params);
      final quad = detectGelQuad(gray, params);
      expect(quad, isNotNull);
      expect(quad!.topLeft.y, greaterThan(400));
      expect(quad.topRight.y, greaterThan(400));
      // Not inside the top 10% of the source image.
      expect(quad.topLeft.y, greaterThan(rawHeight(l01) * 0.10));
      // Frame spans the gel, not the left label gutter or header.
      expect(quad.topLeft.x, greaterThan(200));
      expect(quad.bottomRight.x, greaterThan(1300));
      expect(quad.bottomRight.y, greaterThan(1600));
      expect(quad.topLeft.y, lessThan(quad.bottomLeft.y));
      expect(quad.topLeft.x, lessThan(quad.topRight.x));
    });

    test('L02 / L03 / L05 自动定位非 null；L04 无合格行区间返回 null', () async {
      for (final name in <String>[l02, l03, l05]) {
        final gray = await grayFixture(name, params);
        final quad = detectGelQuad(gray, params);
        expect(quad, isNotNull, reason: name);
        expect(quad!.bottomRight.x, greaterThan(quad.topLeft.x));
        expect(quad.bottomLeft.y, greaterThan(quad.topLeft.y));
      }
      final l04Gray = await grayFixture(l04, params);
      expect(detectGelQuad(l04Gray, params), isNull);
    });

    test('L05 三块胶条之间的窄白缝按配置桥接，四边覆盖三条泳道', () async {
      final stage = await runP1(l05, params: params);
      final quad = stage.quad!;
      // Longest unbridged run would be a single strip (about 70-95 px wide).
      expect(quad.topLeft.x, lessThan(140));
      expect(quad.topRight.x, greaterThan(340));
      expect(quad.bottomLeft.y - quad.topLeft.y, greaterThan(500));
      expect(stage.rectified.width, 594);
    });

    test('使用四角中位 RGB 的最大通道偏离，而不是灰度差', () async {
      final g = syntheticRgbGray();
      final quad = detectGelQuad(g, params);
      expect(quad, isNotNull);
      expect(quad!.topLeft.x, closeTo(20, 1e-9));
      expect(quad.topLeft.y, closeTo(20, 1e-9));
      expect(quad.bottomRight.x, closeTo(79, 1e-9));
      expect(quad.bottomRight.y, closeTo(79, 1e-9));
    });

    test('灰度输入（无 RGB 缓冲）也能工作', () async {
      final rows = <List<int>>[
        for (var y = 0; y < 100; y++)
          <int>[for (var x = 0; x < 100; x++) (x >= 20 && x < 80 && y >= 20 && y < 80) ? 20 : 240],
      ];
      final quad = detectGelQuad(Gray8Image(rows), params);
      expect(quad, isNotNull);
      expect(quad!.topLeft.x, closeTo(20, 1e-9));
      expect(quad.bottomRight.y, closeTo(79, 1e-9));
    });

    test('阈值全部来自 yaml：偏离阈值/min_area_ratio 调高后 L02 返回 null', () async {
      final gray = await grayFixture(l02, params);
      expect(detectGelQuad(gray, params), isNotNull);
      final highDeviation = paramsWithReplacement(
        'geometry.page_deviation_gray8:\n    value: 6',
        'geometry.page_deviation_gray8:\n    value: 1000',
      );
      expect(detectGelQuad(gray, highDeviation), isNull);
      final highArea = paramsWithReplacement(
        'geometry.min_area_ratio:\n    value: 0.25',
        'geometry.min_area_ratio:\n    value: 0.99',
      );
      expect(detectGelQuad(gray, highArea), isNull);
    });
  });

  group('rectify：单应、重采样、回退', () {
    for (final name in <String>[l01, l02, l03, l05]) {
      test('$name：校正尺寸、homography 四角映射与端点像素', () async {
        final gray = await grayFixture(name, params);
        final quad = detectGelQuad(gray, params)!;
        final rect = rectify(gray, quad, params);
        expect(rect.method, 'auto');
        expect(rect.isFallback, isFalse);
        expect(rect.confidence, greaterThan(0));
        final maxWidth = params.intValue('image.rectified_max_width_px');
        final expectedWidth = math.min(gray.width, maxWidth);
        final expectedHeight = math.max(
          1,
          (expectedWidth * averageQuadHeight(quad) / averageQuadWidth(quad))
              .round(),
        );
        expect(rect.width, expectedWidth, reason: name);
        expect(rect.height, expectedHeight, reason: name);
        expect(rect.sourceWidth, gray.width);
        expect(rect.sourceHeight, gray.height);
        expect(rect.homographyPx, hasLength(9));
        expect(rect.homographyPx.every((value) => value.isFinite), isTrue);
        expect(rect.homographyPx[8], isNot(0));

        final corners = <List<double>>[
          applyHomography(rect.homographyPx, quad.topLeft.x, quad.topLeft.y),
          applyHomography(rect.homographyPx, quad.topRight.x, quad.topRight.y),
          applyHomography(rect.homographyPx, quad.bottomRight.x, quad.bottomRight.y),
          applyHomography(rect.homographyPx, quad.bottomLeft.x, quad.bottomLeft.y),
        ];
        expect(corners[0][0], closeTo(0, 1e-6));
        expect(corners[0][1], closeTo(0, 1e-6));
        expect(corners[1][0], closeTo(rect.width - 1, 1e-6));
        expect(corners[1][1], closeTo(0, 1e-6));
        expect(corners[2][0], closeTo(rect.width - 1, 1e-6));
        expect(corners[2][1], closeTo(rect.height - 1, 1e-6));
        expect(corners[3][0], closeTo(0, 1e-6));
        expect(corners[3][1], closeTo(rect.height - 1, 1e-6));

        // Endpoints land exactly on integer source pixels; bilinear sampling
        // there must reproduce the source gray level.
        expect(
          rect.gray8.valueAt(0, 0),
          gray.valueAt(quad.topLeft.x.round(), quad.topLeft.y.round()),
        );
        expect(
          rect.gray8.valueAt(rect.width - 1, rect.height - 1),
          gray.valueAt(quad.bottomRight.x.round(), quad.bottomRight.y.round()),
        );
        var minValue = 255;
        var maxValue = 0;
        for (final row in rect.gray8.rows) {
          for (final value in row) {
            if (value < minValue) minValue = value;
            if (value > maxValue) maxValue = value;
          }
        }
        expect(minValue, greaterThanOrEqualTo(0));
        expect(maxValue, lessThanOrEqualTo(255));
        expect(maxValue, greaterThan(minValue));
      });
    }

    test('q=null 回退整图：fallback_full_frame、confidence=0、GEOMETRY_FALLBACK', () async {
      final gray = await grayFixture(l04, params);
      final rect = rectify(gray, null, params);
      expect(rect.method, 'fallback_full_frame');
      expect(rect.isFallback, isTrue);
      expect(rect.quad, isNull);
      expect(rect.confidence, 0);
      expect(rect.warnings, contains('GEOMETRY_FALLBACK'));
      expect(rect.width, gray.width);
      expect(rect.height, gray.height);
      expect(rect.gray8.valueAt(10, 10), gray.valueAt(10, 10));
      expect(rect.gray8.valueAt(399, 299), gray.valueAt(399, 299));
      expect(rect.homographyPx[8], isNot(0));
    });

    test('L01 校正宽度被 rectified_max_width_px 限制为 1200', () async {
      final gray = await grayFixture(l01, params);
      final rect = rectify(gray, detectGelQuad(gray, params), params);
      expect(gray.width, 1455);
      expect(rect.width, 1200);
      expect(rect.height, inInclusiveRange(1250, 1450));
      final custom = paramsWithReplacement(
        'image.rectified_max_width_px:\n    value: 1200',
        'image.rectified_max_width_px:\n    value: 600',
      );
      final small = rectify(gray, detectGelQuad(gray, custom), custom);
      expect(small.width, 600);
      expect(small.height, lessThan(rect.height));
    });

    test('退化/越界/非凸四边形抛 GeometryFailed', () async {
      final gray = await grayFixture(l02, params);
      final q = detectGelQuad(gray, params)!;
      final duplicate = GelQuad(q.topLeft, q.topLeft, q.bottomRight, q.bottomLeft);
      expect(() => rectify(gray, duplicate, params), throwsA(isA<GeometryFailed>()));
      final outside = GelQuad(
        const math.Point(0, 0),
        const math.Point(-5, 0),
        const math.Point(10, 10),
        const math.Point(0, 10),
      );
      expect(() => rectify(gray, outside, params), throwsA(isA<GeometryFailed>()));
      final crossed = GelQuad(q.topLeft, q.bottomRight, q.topRight, q.bottomLeft);
      expect(() => rectify(gray, crossed, params), throwsA(isA<GeometryFailed>()));
    });
  });
}

int rawHeight(String name) => const <String, int>{
  l01: 1738,
  l02: 483,
  l03: 626,
  l04: 300,
  l05: 755,
}[name]!;
