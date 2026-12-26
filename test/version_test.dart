import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/models/band.dart';
import 'package:gel_patrol/domain/models/calibration.dart';
import 'package:gel_patrol/domain/models/lane.dart';
import 'package:gel_patrol/domain/params.dart';
import 'package:gel_patrol/domain/size_status_resolver.dart';
import 'package:gel_patrol/domain/version.dart';

import 'test_helpers.dart';

void main() {
  final originalSource = File('config/algorithm.yaml').readAsStringSync();
  const curve = CalibrationCurve(
    a: -2.0,
    b: 3.6,
    r2: 0.99,
    nPoints: 5,
    unit: 'bp',
    rfMin: 0.2,
    rfMax: 0.8,
  );

  test('kAlgoVersion 等于 0.1', () {
    expect(kAlgoVersion, '0.1');
    expect(realParams().algoVersion, kAlgoVersion);
    expect(() => AlgorithmVersion.parse('v0.1'), throwsFormatException);
    expect(
      AlgorithmVersion.parse('0.10') > AlgorithmVersion.parse('0.9'),
      isTrue,
    );
  });

  test('config/algorithm.yaml 能加载且字段齐全', () {
    final params = realParams();
    expect(params.algoVersion, '0.1');
    expect(params.schemaVersion, '2.0');
    expect(
      params.params.keys.toSet(),
      AnalysisParams.requiredParamKeys.toSet(),
    );
    for (final key in AnalysisParams.requiredParamKeys) {
      final value = params.params[key]!;
      expect(value.status, ParamStatus.uncalibrated, reason: key);
      expect(value.calibrationGelIds, isEmpty, reason: key);
    }
    expect(params.number('r2_threshold'), 0.95);
    expect(params.backgroundWindowPx, 5);
    expect(params.sizeUnit, 'bp');
    expect(params.configSha256, matches(RegExp(r'^[0-9a-f]{16}$')));
    expect(params.allCalibrated, isFalse);
  });

  test('参数快照哈希稳定（golden: fixtures/config_sha256.txt）', () {
    final golden = File(
      fixturePath('config_sha256.txt'),
    ).readAsStringSync().trim();
    final first = realParams();
    final second = realParams();
    expect(first.configSha256, golden);
    expect(second.configSha256, golden);
    expect(first.canonicalText(), second.canonicalText());
    expect(first.canonicalText().contains('#'), isFalse);
    expect(first.canonicalText().contains('\r'), isFalse);
  });

  test('yaml 任一 value 变化后哈希变化', () {
    final changed = originalSource.replaceFirst(
      'background_window_px:\n    value: 5',
      'background_window_px:\n    value: 6',
    );
    expect(changed, isNot(originalSource));
    final oldParams = AnalysisParams.loadFromString(originalSource);
    final newParams = AnalysisParams.loadFromString(changed);
    expect(newParams.configSha256, isNot(oldParams.configSha256));
    expect(newParams.backgroundWindowPx, 6);
    // Reformatting/comments do not affect canonical text.
    final commented = '# leading comment\n$originalSource\n# trailing\n';
    expect(
      AnalysisParams.loadFromString(commented).configSha256,
      oldParams.configSha256,
    );
  });

  test('哈希变化但 algo_version 未升 minor 时 validateVersionBump 抛异常', () {
    final changed = originalSource.replaceFirst(
      'r2_threshold:\n    value: 0.95',
      'r2_threshold:\n    value: 0.94',
    );
    final oldParams = AnalysisParams.loadFromString(originalSource);
    final newParams = AnalysisParams.loadFromString(changed);
    expect(
      () => validateVersionBump(
        oldVersion: '0.1',
        oldConfigSha256: oldParams.configSha256,
        newVersion: '0.1',
        newConfigSha256: newParams.configSha256,
      ),
      throwsStateError,
    );
    expect(
      () => validateVersionBump(
        oldVersion: '0.1',
        oldConfigSha256: oldParams.configSha256,
        newVersion: '0.2',
        newConfigSha256: newParams.configSha256,
      ),
      returnsNormally,
    );
    expect(
      () => validateVersionBump(
        oldVersion: '0.1',
        oldConfigSha256: oldParams.configSha256,
        newVersion: '0.1',
        newConfigSha256: oldParams.configSha256,
      ),
      returnsNormally,
    );
  });

  test('status 出现非法值时加载抛异常', () {
    final bad = originalSource.replaceFirst(
      'status: uncalibrated',
      'status: maybe',
    );
    expect(() => AnalysisParams.loadFromString(bad), throwsFormatException);
  });

  test('status = calibrated 但 calibration_gel_ids 为空时加载抛异常', () {
    final bad = originalSource.replaceFirst(
      'status: uncalibrated',
      'status: calibrated',
    );
    expect(() => AnalysisParams.loadFromString(bad), throwsFormatException);
    final good = originalSource.replaceFirst(
      'status: uncalibrated\n    calibration_gel_ids: []',
      'status: calibrated\n    calibration_gel_ids: ["GEL-STAGE2-001"]',
    );
    expect(
      AnalysisParams.loadFromString(good).params.values.first.status,
      ParamStatus.calibrated,
    );
  });

  test('存在 uncalibrated 参数时 SizeStatusResolver 不输出 ok', () {
    final decision = SizeStatusResolver.resolveBandDetailed(
      rf: 0.5,
      sizeValue: 100,
      curve: curve,
      params: realParams(),
      frontSource: FrontSource.auto,
    );
    expect(decision.status, SizeStatus.provisional);
    expect(
      decision.reasons,
      contains(SizeStatusResolver.reasonUncalibratedParams),
    );
    expect(
      SizeStatusResolver.resolveBand(
        rf: 0.5,
        sizeValue: 100,
        curve: curve,
        params: realParams(),
        frontSource: FrontSource.auto,
      ),
      isNot(SizeStatus.ok),
    );
  });

  test('全部 calibrated 且 r2 达标、rf 不外推时输出 ok', () {
    final status = SizeStatusResolver.resolveBand(
      rf: 0.5,
      sizeValue: curve.sizeAt(0.5),
      curve: curve,
      params: calibratedParams(),
      frontSource: FrontSource.auto,
    );
    expect(status, SizeStatus.ok);
    expect(
      SizeStatusResolver.resolveBand(
        rf: 0.5,
        sizeValue: 100,
        curve: curve,
        params: calibratedParams(),
        frontSource: FrontSource.provisionalBottom,
      ),
      SizeStatus.provisional,
    );
  });
}
