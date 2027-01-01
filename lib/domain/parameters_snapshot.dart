import 'jcs.dart';
import 'ladders.dart';
import 'params.dart';

/// Builtin enabled ladder library hash over sorted semantic records.
///
/// Records cover ID, profile version, unit and ordered known values; display
/// names and interface order are excluded. Per-ladder calibration definition
/// hashes remain [LadderDefinition.definitionSha256] (already serialized in
/// calibration) so this snapshot-only hash cannot alter calibration blocks.
String builtinLadderLibrarySha256() {
  final records = <Map<String, Object?>>[
    for (final ladder in kBuiltinLadders)
      <String, Object?>{
        ...ladder.toSemanticJson(),
        'profile_version': ladder.profileVersion,
      },
  ]..sort(
      (a, b) => (a['id'] as String).compareTo(b['id'] as String),
    );
  return jcsSha256(records);
}

/// The complete effective parameters snapshot shared by real and fake runs.
Map<String, Object?> buildParametersSnapshot(AnalysisParams params) {
  final keys = params.params.keys.toList()..sort();
  return <String, Object?>{
    'algorithm_version': params.algoVersion,
    'config_sha256': params.configSha256,
    'ladder_library_sha256': builtinLadderLibrarySha256(),
    'parameters': <String, Object?>{
      for (final key in keys) key: params.params[key]!.toCanonicalMap(),
    },
  };
}

/// SHA-256 of the whole snapshot under JCS, lowercase 64 hex.
String parametersSnapshotSha256(Map<String, Object?> snapshot) =>
    jcsSha256(snapshot);
