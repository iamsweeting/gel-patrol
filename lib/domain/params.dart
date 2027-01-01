import 'dart:convert';
import 'dart:io';

import 'package:yaml/yaml.dart';

import 'jcs.dart';
import 'version.dart';

enum ParamStatus { uncalibrated, calibrated }

extension ParamStatusInfo on ParamStatus {
  String get wireName => name;
}

/// Run-level calibration coverage. This is provenance / UI information only
/// and must never be consulted when deciding any result status.
enum ParamCalibrationStatus { uncalibrated, partial, calibrated }

extension ParamCalibrationStatusInfo on ParamCalibrationStatus {
  String get wireName => name;
}

ParamCalibrationStatus paramCalibrationStatusFromWire(String value) =>
    switch (value) {
      'uncalibrated' => ParamCalibrationStatus.uncalibrated,
      'partial' => ParamCalibrationStatus.partial,
      'calibrated' => ParamCalibrationStatus.calibrated,
      _ => throw FormatException('Unknown params_calibration_status: $value'),
    };

ParamStatus parseParamStatus(String value) => switch (value) {
  'uncalibrated' => ParamStatus.uncalibrated,
  'calibrated' => ParamStatus.calibrated,
  _ => throw FormatException('Invalid parameter status: $value'),
};

class ParamValue {
  ParamValue({
    required this.value,
    required this.status,
    required List<String> calibrationGelIds,
  }) : calibrationGelIds = List<String>.unmodifiable(calibrationGelIds) {
    final isNumberList =
        value is List<Object?> &&
        (value as List<Object?>).every((element) => element is num);
    if (value is! num && value is! String && value != null && !isNumberList) {
      throw const FormatException(
        'Parameter value must be num, String, a numeric list or null',
      );
    }
    if (status == ParamStatus.calibrated && calibrationGelIds.isEmpty) {
      throw FormatException(
        'calibrated parameter must list calibration gel ids',
      );
    }
    if (status == ParamStatus.uncalibrated && calibrationGelIds.isNotEmpty) {
      throw FormatException(
        'uncalibrated parameter must have empty calibration_gel_ids',
      );
    }
    if (calibrationGelIds.any((id) => id.trim().isEmpty)) {
      throw FormatException('calibration_gel_ids must not contain empty ids');
    }
    if (calibrationGelIds.toSet().length != calibrationGelIds.length) {
      throw FormatException('calibration_gel_ids contains duplicates');
    }
  }

  final Object? value;
  final ParamStatus status;
  final List<String> calibrationGelIds;

  Map<String, Object?> toCanonicalMap() => <String, Object?>{
    'calibration_gel_ids': calibrationGelIds,
    'status': status.wireName,
    'value': value,
  };
}

/// Effective configuration loaded from `config/algorithm.yaml`.
class AnalysisParams {
  AnalysisParams({
    required this.algoVersion,
    required this.schemaVersion,
    required Map<String, ParamValue> params,
    required this.configSha256,
  }) : params = Map<String, ParamValue>.unmodifiable(params);

  static const List<String> requiredParamKeys = <String>[
    'band_threshold_sigma',
    'min_band_height_px',
    'min_band_width_ratio',
    'background_window_px',
    'r2_threshold',
    'size_unit',
    'rf.extrapolation_margin',
    'image.rectified_max_width_px',
    'image.gray8.weights_rgb',
    'image.polarity',
    'lane.count_hint',
    'lane.min_width_ratio',
    'lane.profile_smooth_px',
    'lane.profile_step_px',
    'lane.core_width_fraction',
    'lane.separation_ratio',
    'lane.boundary_expand_ratio',
    'band.threshold_sigma',
    'band.min_height_px',
    'band.merge_gap_px',
    'band.loq_snr',
    'band.saturation_gray8',
    'band.integration_halfwidth_fwhm',
    'rf.min_span_px',
    'quality.pass_score',
    'quality.warn_score',
    'quality.blur_laplacian_min',
    'quality.blur_laplacian_full',
    'quality.background_quantile',
    'quality.background_cv_full',
    'quality.background_cv_zero',
    'quality.glare_zero_fraction',
    'quality.resolution_zero_px',
    'quality.resolution_full_px',
    'quality.weights.sharpness',
    'quality.weights.exposure',
    'quality.weights.glare',
    'quality.weights.geometry',
    'quality.weights.contrast',
    'quality.weights.resolution',
    'geometry.page_deviation_gray8',
    'geometry.min_row_fraction',
    'geometry.min_col_fraction',
    'geometry.min_area_ratio',
    'geometry.page_patch_px',
    'geometry.max_gap_fraction',
    'polarity.crop_height_fraction',
    'polarity.crop_width_fraction',
    'polarity.mass_sigma_k',
    'polarity.ambiguous_ratio_min',
    'polarity.ambiguous_ratio_max',
    'lane.min_peak_ratio',
    'lane.edge_min_prominence_ratio',
    'band.profile_quantile',
    'band.profile_smooth_px',
    'band.noise_window_px',
    'band.min_prominence_gray8',
    'marker.min_band_count',
    'marker.min_ladder_coverage',
    'calibration.marker_fit_r2_min',
  ];

  final String algoVersion;
  final String schemaVersion;
  final Map<String, ParamValue> params;

  /// Full 64-char lowercase SHA-256 of the parsed config under JCS.
  final String configSha256;

  factory AnalysisParams.loadFromFile(String path) {
    return AnalysisParams.loadFromString(
      File(path).readAsStringSync(),
      sourceName: path,
    );
  }

  factory AnalysisParams.loadFromString(String source, {String? sourceName}) {
    final Object? parsed;
    try {
      parsed = loadYaml(source);
    } on YamlException catch (error) {
      throw FormatException(
        'Invalid YAML${sourceName == null ? '' : ' in $sourceName'}: $error',
      );
    }
    final map = _asStringKeyedMap(parsed, 'config root');
    final algo = map['algo_version'];
    final schema = map['schema_version'];
    final rawParams = map['params'];
    if (algo is! String ||
        schema is! String ||
        rawParams is! Map<Object?, Object?>) {
      throw const FormatException(
        'Config requires string algo_version, schema_version and a params mapping',
      );
    }
    AlgorithmVersion.parse(algo);
    final plugin = <String, ParamValue>{};
    for (final entry in rawParams.entries) {
      final key = entry.key;
      if (key is! String) {
        throw const FormatException('Parameter keys must be strings');
      }
      final valueMap = _asStringKeyedMap(entry.value, 'params.$key');
      if (!valueMap.containsKey('value') ||
          !valueMap.containsKey('status') ||
          !valueMap.containsKey('calibration_gel_ids')) {
        throw FormatException(
          'Parameter $key needs value/status/calibration_gel_ids',
        );
      }
      final rawStatus = valueMap['status'];
      if (rawStatus is! String) {
        throw FormatException('Invalid parameter status for $key');
      }
      final status = parseParamStatus(rawStatus);
      final rawIds = valueMap['calibration_gel_ids'];
      if (rawIds is! List<Object?>) {
        throw FormatException('calibration_gel_ids for $key must be a list');
      }
      final ids = <String>[];
      for (final id in rawIds) {
        if (id is! String) {
          throw FormatException(
            'calibration_gel_ids for $key must contain strings',
          );
        }
        ids.add(id);
      }
      plugin[key] = ParamValue(
        value: valueMap['value'],
        status: status,
        calibrationGelIds: ids,
      );
    }
    for (final required in requiredParamKeys) {
      if (!plugin.containsKey(required)) {
        throw FormatException(
          'CONFIG_MISSING_KEY: Missing required parameter: $required',
        );
      }
    }
    final canonical = <String, Object?>{
      'algo_version': algo,
      'params': <String, Object?>{
        for (final key in (plugin.keys.toList()..sort()))
          key: plugin[key]!.toCanonicalMap(),
      },
      'schema_version': schema,
    };
    final hash = jcsSha256(canonical);
    return AnalysisParams(
      algoVersion: algo,
      schemaVersion: schema,
      params: plugin,
      configSha256: hash,
    );
  }

  bool get allCalibrated =>
      params.values.every((value) => value.status == ParamStatus.calibrated);

  /// All uncalibrated -> uncalibrated, all calibrated -> calibrated, any
  /// mixture -> partial. Derived only from the parameter snapshot.
  ParamCalibrationStatus get calibrationStatus {
    if (params.isEmpty) return ParamCalibrationStatus.uncalibrated;
    final calibratedCount = params.values
        .where((value) => value.status == ParamStatus.calibrated)
        .length;
    if (calibratedCount == 0) return ParamCalibrationStatus.uncalibrated;
    if (calibratedCount == params.length) {
      return ParamCalibrationStatus.calibrated;
    }
    return ParamCalibrationStatus.partial;
  }

  List<String> get uncalibratedKeys => <String>[
    for (final entry in params.entries)
      if (entry.value.status == ParamStatus.uncalibrated) entry.key,
  ];

  double number(String key) {
    final value = params[key]?.value;
    if (value is! num) {
      throw StateError('Parameter $key is not numeric');
    }
    return value.toDouble();
  }

  String get sizeUnit {
    final value = params['size_unit']?.value;
    if (value is! String) {
      throw StateError('Parameter size_unit is not a string');
    }
    return value;
  }

  double get r2Threshold => number('r2_threshold');

  int get backgroundWindowPx => number('background_window_px').round();
  double get laneProfileStepPx {
    final value = number('lane.profile_step_px');
    if (!value.isFinite || value <= 0) {
      throw const FormatException(
        'CONFIG_INVALID_VALUE: lane.profile_step_px must be a finite number > 0',
      );
    }
    return value;
  }

  double get laneCoreWidthFraction {
    final value = number('lane.core_width_fraction');
    if (!value.isFinite || value <= 0 || value > 1) {
      throw const FormatException(
        'CONFIG_INVALID_VALUE: lane.core_width_fraction must be a finite number in (0, 1]',
      );
    }
    return value;
  }


  int intValue(String key) => number(key).round();

  String textValue(String key) {
    final value = params[key]?.value;
    if (value is! String) {
      throw StateError('Parameter $key is not a string');
    }
    return value;
  }

  List<double> numberList(String key) {
    final value = params[key]?.value;
    if (value is! List<Object?> || value.any((item) => item is! num)) {
      throw StateError('Parameter $key is not a numeric list');
    }
    return value
        .map((item) => (item as num).toDouble())
        .toList(growable: false);
  }

  int? nullableInt(String key) {
    final value = params[key]?.value;
    if (value == null) return null;
    if (value is! num) throw StateError('Parameter $key is not numeric/null');
    return value.round();
  }

  /// Required extrapolation margin from `rf.extrapolation_margin`. A missing
  /// key is a configuration error; Dart never falls back to infinity.
  double get rfExtrapolationMargin {
    final entry = params['rf.extrapolation_margin'];
    if (entry == null) {
      throw const FormatException(
        'CONFIG_MISSING_KEY: rf.extrapolation_margin is required',
      );
    }
    final value = entry.value;
    if (value is! num || !value.isFinite || value < 0) {
      throw FormatException(
        'CONFIG_INVALID_VALUE: rf.extrapolation_margin must be a finite number >= 0',
      );
    }
    return value.toDouble();
  }

  /// Backward-compatible name used by callers of the stage-2 resolver.
  double get extrapolationMarginRf => rfExtrapolationMargin;

  /// Sorted plain representation used for canonical text / comparisons.
  Map<String, Object?> toCanonicalMap() {
    final sortedParams = <String, Object?>{};
    final keys = params.keys.toList()..sort();
    for (final key in keys) {
      sortedParams[key] = params[key]!.toCanonicalMap();
    }
    return <String, Object?>{
      'algo_version': algoVersion,
      'params': sortedParams,
      'schema_version': schemaVersion,
    };
  }

  String canonicalText() => canonicalizeConfig(toCanonicalMap());

  /// Returns a copy whose parameters are all marked calibrated and whose
  /// config hash is recomputed. Used by calibrated-contract tests and by a
  /// future calibration workflow; callers must supply real gel ids in the
  /// latter case.
  AnalysisParams withAllCalibrated({String calibrationGelId = 'TEST-GEL-001'}) {
    final next = <String, ParamValue>{
      for (final entry in params.entries)
        entry.key: ParamValue(
          value: entry.value.value,
          status: ParamStatus.calibrated,
          calibrationGelIds: <String>[calibrationGelId],
        ),
    };
    final map = <String, Object?>{
      'algo_version': algoVersion,
      'params': <String, Object?>{
        for (final key in (next.keys.toList()..sort()))
          key: next[key]!.toCanonicalMap(),
      },
      'schema_version': schemaVersion,
    };
    final hash = jcsSha256(map);
    return AnalysisParams(
      algoVersion: algoVersion,
      schemaVersion: schemaVersion,
      params: next,
      configSha256: hash,
    );
  }

  static Map<String, Object?> _asStringKeyedMap(Object? value, String label) {
    if (value is! Map<Object?, Object?>) {
      throw FormatException('$label must be a mapping');
    }
    final out = <String, Object?>{};
    for (final entry in value.entries) {
      final key = entry.key;
      if (key is! String) {
        throw FormatException('$label has a non-string key');
      }
      out[key] = _plain(entry.value);
    }
    return out;
  }

  static Object? _plain(Object? value) {
    if (value is Map<Object?, Object?>) {
      return _asStringKeyedMap(value, 'value');
    }
    if (value is List<Object?>) return value.map(_plain).toList();
    return value;
  }
}

/// Canonical YAML text: sorted keys, 2-space indentation, LF, no BOM, no
/// comments. Scalars keep their YAML type; strings are double quoted.
String canonicalizeConfig(Object? config) {
  final buffer = StringBuffer();
  _emitYaml(buffer, config, 0);
  return buffer.toString();
}

void _emitYaml(StringBuffer buffer, Object? value, int indent) {
  final pad = ' ' * indent;
  if (value is Map) {
    if (value.isEmpty) {
      buffer.write('{}');
      return;
    }
    final keys = value.keys.map((key) {
      if (key is! String) {
        throw const FormatException('YAML keys must be strings');
      }
      return key;
    }).toList()..sort();
    var first = true;
    for (final key in keys) {
      if (!first) buffer.write('\n');
      first = false;
      buffer.write('$pad$key:');
      final child = value[key];
      if (child is Map || child is List) {
        final isEmpty = child is Map ? child.isEmpty : (child as List).isEmpty;
        if (isEmpty) {
          buffer.write(child is Map ? ' {}' : ' []');
        } else {
          buffer.write('\n');
          _emitYaml(buffer, child, indent + 2);
        }
      } else {
        buffer.write(' ${_scalar(child)}');
      }
    }
  } else if (value is List) {
    if (value.isEmpty) {
      buffer.write('[]');
      return;
    }
    for (var i = 0; i < value.length; i++) {
      if (i > 0) buffer.write('\n');
      final child = value[i];
      if (child is Map || child is List) {
        buffer.write('$pad-');
        if (child is Map) {
          buffer.write('\n');
          _emitYaml(buffer, child, indent + 2);
        } else {
          buffer.write(' ');
          _emitYaml(buffer, child, indent + 2);
        }
      } else {
        buffer.write('$pad- ${_scalar(child)}');
      }
    }
  } else {
    buffer.write(pad);
    buffer.write(_scalar(value));
  }
}

String _scalar(Object? value) {
  if (value == null) return 'null';
  if (value is String) return jsonEncode(value);
  if (value is num || value is bool) return value.toString();
  throw FormatException('Unsupported YAML scalar: ${value.runtimeType}');
}
