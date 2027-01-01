import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/models/band.dart';
import 'package:gel_patrol/domain/models/calibration.dart';
import 'package:gel_patrol/domain/models/lane.dart';
import 'package:gel_patrol/domain/params.dart';
import 'package:gel_patrol/domain/parameters_snapshot.dart';
import 'package:gel_patrol/domain/size_status_resolver.dart';
import 'package:gel_patrol/domain/version.dart';

import 'test_helpers.dart';

void main() {
  final originalSource = File('config/algorithm.yaml').readAsStringSync();
  final curve = CalibrationCurve(
    a: 3.6,
    b: -2.0,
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
    expect(params.rfExtrapolationMargin, 0.05);
    expect(AnalysisParams.requiredParamKeys, hasLength(57));
    expect(
      params.params['rf.extrapolation_margin']!.status,
      ParamStatus.uncalibrated,
    );
    expect(params.configSha256, matches(RegExp(r'^[0-9a-f]{64}$')));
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

  test('缺少 rf.extrapolation_margin 时加载报 CONFIG_MISSING_KEY', () {
    final missing = originalSource.replaceFirst(
      '  rf.extrapolation_margin:\n    value: 0.05\n    status: uncalibrated\n    calibration_gel_ids: []\n',
      '',
    );
    expect(missing, isNot(originalSource));
    expect(
      () => AnalysisParams.loadFromString(missing),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message.toString(),
          'message',
          contains('CONFIG_MISSING_KEY'),
        ),
      ),
    );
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

  test('存在 uncalibrated 参数时只记 params_calibration_status，不压成 provisional', () {
    final params = realParams();
    expect(params.calibrationStatus, ParamCalibrationStatus.uncalibrated);
    final decision = SizeStatusResolver.resolveSizeStatusDetailed(
      isMarker: false,
      rf: 0.5,
      sizeValue: curve.sizeAt(0.5),
      curve: curve,
      frontSource: FrontSource.auto,
      rfBasisProvisional: false,
      r2Threshold: params.r2Threshold,
      extrapolationMarginRf: 0.05,
    );
    expect(decision.status, SizeStatus.interpolated);
    expect(decision.reasons, isEmpty);

    final partialSource = originalSource.replaceFirst(
      'status: uncalibrated\n    calibration_gel_ids: []',
      'status: calibrated\n    calibration_gel_ids: ["GEL-STAGE2-001"]',
    );
    final partial = AnalysisParams.loadFromString(partialSource);
    expect(partial.allCalibrated, isFalse);
    expect(partial.calibrationStatus, ParamCalibrationStatus.partial);
    expect(
      calibratedParams().calibrationStatus,
      ParamCalibrationStatus.calibrated,
    );
  });

  test('全部 calibrated 且 r2 达标、rf 在锚点范围时输出 interpolated', () {
    final params = calibratedParams();
    expect(params.calibrationStatus, ParamCalibrationStatus.calibrated);
    final status = SizeStatusResolver.resolveSizeStatus(
      isMarker: false,
      rf: 0.5,
      sizeValue: curve.sizeAt(0.5),
      curve: curve,
      frontSource: FrontSource.auto,
      rfBasisProvisional: false,
      r2Threshold: params.r2Threshold,
      extrapolationMarginRf: 0.05,
    );
    expect(status, SizeStatus.interpolated);
    expect(
      SizeStatusResolver.resolveSizeStatus(
        isMarker: false,
        rf: 0.5,
        sizeValue: 100,
        curve: curve,
        frontSource: FrontSource.provisionalBottom,
        rfBasisProvisional: false,
        r2Threshold: params.r2Threshold,
        extrapolationMarginRf: 0.05,
      ),
      SizeStatus.provisional,
    );
    expect(
      SizeStatusResolver.resolveSizeStatus(
        isMarker: false,
        rf: 0.5,
        sizeValue: 100,
        curve: curve,
        frontSource: FrontSource.auto,
        rfBasisProvisional: true,
        r2Threshold: params.r2Threshold,
        extrapolationMarginRf: 0.05,
      ),
      SizeStatus.provisional,
    );
  });

  test('r2 低于门限时 fit_status 无效并输出 not_calculable', () {
    final rejected = SizeStatusResolver.resolveSizeStatusDetailed(
      isMarker: false,
      rf: 0.5,
      sizeValue: curve.sizeAt(0.5),
      curve: curve.copyWith(fitStatus: FitStatus.rejected),
      frontSource: FrontSource.auto,
      rfBasisProvisional: false,
      r2Threshold: 0.95,
      extrapolationMarginRf: 0.05,
    );
    expect(rejected.status, SizeStatus.notCalculable);
    expect(rejected.reasons, contains(SizeStatusResolver.reasonFitInvalid));
    expect(
      SizeStatusResolver.resolveSizeStatus(
        isMarker: false,
        rf: 0.5,
        sizeValue: curve.sizeAt(0.5),
        curve: curve,
        frontSource: FrontSource.auto,
        rfBasisProvisional: false,
        r2Threshold: 1.0,
        extrapolationMarginRf: 0.05,
      ),
      SizeStatus.notCalculable,
    );
    expect(
      SizeStatusResolver.resolveSizeStatus(
        isMarker: false,
        rf: 0.5,
        sizeValue: null,
        curve: curve.copyWith(fitStatus: FitStatus.rejected),
        frontSource: FrontSource.provisionalBottom,
        rfBasisProvisional: true,
        r2Threshold: 0.95,
        extrapolationMarginRf: 0.05,
      ),
      SizeStatus.notCalculable,
    );
  });

  test('rf 不在 [0,1] 时 sizeStatus 为 not_calculable 而非 na', () {
    for (final rf in <double>[-0.01, 1.01, double.nan]) {
      final decision = SizeStatusResolver.resolveSizeStatusDetailed(
        isMarker: false,
        rf: rf,
        sizeValue: 100,
        curve: curve,
        frontSource: FrontSource.auto,
        rfBasisProvisional: false,
        r2Threshold: 0.95,
        extrapolationMarginRf: 0.05,
      );
      expect(decision.status, SizeStatus.notCalculable, reason: 'rf=$rf');
      expect(decision.status.wireName, 'not_calculable');
      expect(decision.reasons, contains(SizeStatusResolver.reasonRfInvalid));
    }
  });

  test('below_loq 与 saturated 只进入 quant_status，不污染 size_status', () {
    final below = SizeStatusResolver.resolveQuantStatusDetailed(
      isMarker: false,
      areaAu: 50,
      belowLoq: true,
    );
    expect(below.status, QuantStatus.belowLoq);
    expect(below.status.wireName, 'below_loq');
    final saturated = SizeStatusResolver.resolveQuantStatusDetailed(
      isMarker: false,
      areaAu: 50,
      saturated: true,
    );
    expect(saturated.status, QuantStatus.saturated);
    final invalid = SizeStatusResolver.resolveQuantStatusDetailed(
      isMarker: false,
      areaAu: null,
    );
    expect(invalid.status, QuantStatus.invalid);
    final marker = SizeStatusResolver.resolveQuantStatusDetailed(
      isMarker: true,
      areaAu: 50,
    );
    expect(marker.status, QuantStatus.notApplicable);

    final size = SizeStatusResolver.resolveSizeStatus(
      isMarker: false,
      rf: 0.5,
      sizeValue: curve.sizeAt(0.5),
      curve: curve,
      frontSource: FrontSource.auto,
      rfBasisProvisional: false,
      r2Threshold: 0.95,
      extrapolationMarginRf: 0.05,
    );
    expect(size, SizeStatus.interpolated);
    expect(SizeStatus.values.map((value) => value.wireName).toSet(), <String>{
      'interpolated',
      'extrapolated',
      'provisional',
      'out_of_range',
      'not_calculable',
      'not_applicable',
      'marker_assigned',
    });
    expect(QuantStatus.values.map((value) => value.wireName).toSet(), <String>{
      'valid',
      'below_loq',
      'saturated',
      'invalid',
      'not_applicable',
    });
  });

  test('rf 超出锚点但在 [0,1] 内为 extrapolated，超出外推余量为 out_of_range', () {
    final extrapolated = SizeStatusResolver.resolveSizeStatusDetailed(
      isMarker: false,
      rf: 0.9,
      sizeValue: curve.sizeAt(0.9),
      curve: curve,
      frontSource: FrontSource.auto,
      rfBasisProvisional: false,
      r2Threshold: 0.95,
      extrapolationMarginRf: 0.2,
    );
    expect(extrapolated.status, SizeStatus.extrapolated);
    expect(extrapolated.sizeExtrapolated, isTrue);
    expect(
      extrapolated.reasons,
      contains(SizeStatusResolver.reasonRfOutsideCurve),
    );
    final outOfRange = SizeStatusResolver.resolveSizeStatus(
      isMarker: false,
      rf: 0.9,
      sizeValue: curve.sizeAt(0.9),
      curve: curve,
      frontSource: FrontSource.auto,
      rfBasisProvisional: false,
      r2Threshold: 0.95,
      extrapolationMarginRf: 0.05,
    );
    expect(outOfRange, SizeStatus.outOfRange);
    expect(
      SizeStatusResolver.resolveSizeStatusDetailed(
        isMarker: false,
        rf: 0.9,
        sizeValue: curve.sizeAt(0.9),
        curve: curve,
        frontSource: FrontSource.auto,
        rfBasisProvisional: false,
        r2Threshold: 0.95,
        extrapolationMarginRf: 0.05,
      ).sizeExtrapolated,
      isFalse,
    );
  });

  test('P5-2m 三个阶段二遗留键不再存在，保留 background_window_px/r2_threshold', () {
    final p = realParams();
    final snapshot = buildParametersSnapshot(p);
    final params = snapshot['parameters'] as Map<String, Object?>;
    for (final removed in <String>[
      'band_threshold_sigma',
      'min_band_height_px',
      'min_band_width_ratio',
    ]) {
      expect(p.params.containsKey(removed), isFalse, reason: removed);
      expect(params.containsKey(removed), isFalse, reason: removed);
    }
    for (final kept in <String>['background_window_px', 'r2_threshold']) {
      expect(p.params.containsKey(kept), isTrue, reason: kept);
      expect(params.containsKey(kept), isTrue, reason: kept);
    }
  });
}
