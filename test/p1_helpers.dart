import 'dart:io';

import 'package:gel_patrol/domain/params.dart';
import 'package:gel_patrol/domain/quant.dart';
import 'package:gel_patrol/processor/geometry.dart';
import 'package:gel_patrol/processor/image_io.dart';
import 'package:gel_patrol/processor/lanes.dart';
import 'package:gel_patrol/processor/polarity.dart';

const String l01 = 'RAW_GT-LAB_L01_20261227_110000.jpg';
const String l02 = 'RAW_GT-LAB_L02_20261227_110500.jpg';
const String l03 = 'RAW_GT-LAB_L03_20261227_111000.jpg';
const String l04 = 'RAW_GT-LAB_L04_20261227_111500.jpg';
const String l05 = 'RAW_GT-LAB_L05_20261227_112000.jpg';

const List<String> allFixtureRawNames = <String>[l01, l02, l03, l04, l05];

// P5-2f 扩展夹具单独成组，不并入 allFixtureRawNames：
// 1. 五图那 20 个 canonical hash（lanes/bands/calibration/quality 各五张）
//    的语义是“基线五图逐字段不许动”；新图混入同一组会让这条闸失去对照基准，
//    以后无法区分“基线漂了”和“新图本来就这样”。
// 2. allFixtureRawNames 被 5 个测试文件循环使用（fixture_regression_test、
//    image_io_test、lane_detect_test、quant_equivalence_test、polarity_test）。
//    三张图塞进去等于每个文件多跑三次全流程分析，测试时长翻倍；
//    p5_2d_t2_assay_test 单文件已 31 秒贴住默认 30s 红线，不能再往上压。
const String q01 = 'RAW_GT-LAB_Q01_20261228_090000.jpg';
const String n01 = 'RAW_GT-LAB_N01_20261228_090500.jpg';
const String n02 = 'RAW_GT-LAB_N02_20261228_091000.jpg';

const List<String> extendedFixtureRawNames = <String>[q01, n01, n02];

/// 扩展夹具的 assay 输入：N02 必须显式声明 protein（见 §2）。
const Map<String, String> extendedFixtureAssay = <String, String>{
  q01: 'auto',
  n01: 'auto',
  n02: 'protein',
};

String rawFixturePath(String fileName) => 'fixtures/raw/$fileName';

/// Reads the shipped configuration so tests never carry private thresholds.
AnalysisParams fixtureParams() =>
    AnalysisParams.loadFromFile('config/algorithm.yaml');

/// Copy of the shipped YAML with a single textual substitution, used to
/// exercise configuration-driven behaviour without touching the real file.
AnalysisParams paramsWithReplacement(String from, String to) {
  final source = File('config/algorithm.yaml').readAsStringSync();
  final replaced = source.replaceFirst(from, to);
  if (replaced == source) {
    throw StateError('yaml substitution did not match: $from');
  }
  return AnalysisParams.loadFromString(replaced);
}

Future<Gray8Image> grayFixture(
  String fileName, [
  AnalysisParams? params,
]) async {
  final p = params ?? fixtureParams();
  final raw = await loadRaw(rawFixturePath(fileName));
  return toGray8(raw, p);
}

class P1Stage {
  P1Stage(this.gray, this.quad, this.rectified, this.polarity, this.params);

  final Gray8Image gray;
  final GelQuad? quad;
  final RectifiedImage rectified;
  final PolarityDecision polarity;
  final AnalysisParams params;
}

Future<P1Stage> runP1(String fileName, {AnalysisParams? params}) async {
  final p = params ?? fixtureParams();
  final raw = await loadRaw(rawFixturePath(fileName));
  final gray = toGray8(raw, p);
  final quad = detectGelQuad(gray, p);
  final rectified = rectify(gray, quad, p);
  final polarity = decidePolarity(rectified, p);
  return P1Stage(gray, quad, rectified, polarity, p);
}

class P2Stage extends P1Stage {
  P2Stage(
    super.gray,
    super.quad,
    super.rectified,
    super.polarity,
    super.params, {
    required this.effectivePolarity,
    required this.normalized,
    required this.detection,
    required this.roles,
  });

  final PolarityDecision effectivePolarity;
  final RectifiedImage normalized;
  final LaneDetection detection;
  final LaneRoleDecision roles;
}

/// Full P1 + P2 pipeline. The fallback frame (L04) gets the ROI-aware polarity
/// repair allowed by the task book; all other images keep the P1 decision.
Future<P2Stage> runP2(String fileName, {AnalysisParams? params}) async {
  final p = params ?? fixtureParams();
  final base = await runP1(fileName, params: p);
  final effective = decidePolarityWithRoiFallback(base.rectified, p);
  final normalized = applyPolarityGray(base.rectified, effective);
  final detection = detectLanes(normalized, p);
  final roles = assignRoles(detection, p);
  return P2Stage(
    base.gray,
    base.quad,
    base.rectified,
    base.polarity,
    p,
    effectivePolarity: effective,
    normalized: normalized,
    detection: detection,
    roles: roles,
  );
}
