/// Shipped algorithm baseline for stage 2.
const String kAlgoVersion = '0.1';

final RegExp _algoVersionPattern = RegExp(r'^(0|[1-9][0-9]*)\.([0-9]+)$');

/// A `major.minor` algorithm version (never the application build version).
class AlgorithmVersion implements Comparable<AlgorithmVersion> {
  const AlgorithmVersion(this.major, this.minor);

  final int major;
  final int minor;

  static AlgorithmVersion parse(String value) {
    final match = _algoVersionPattern.firstMatch(value);
    if (match == null) {
      throw FormatException('Invalid algorithm version: $value');
    }
    return AlgorithmVersion(
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
    );
  }

  AlgorithmVersion bumpMinor() => AlgorithmVersion(major, minor + 1);

  @override
  int compareTo(AlgorithmVersion other) {
    final byMajor = major.compareTo(other.major);
    return byMajor != 0 ? byMajor : minor.compareTo(other.minor);
  }

  bool operator >(AlgorithmVersion other) => compareTo(other) > 0;

  bool operator <(AlgorithmVersion other) => compareTo(other) < 0;

  @override
  bool operator ==(Object other) =>
      other is AlgorithmVersion && other.major == major && other.minor == minor;

  @override
  int get hashCode => Object.hash(major, minor);

  @override
  String toString() => '$major.$minor';
}

AlgorithmVersion parseAlgorithmVersion(String value) =>
    AlgorithmVersion.parse(value);

/// A config content change requires at least a minor bump (or a major bump).
/// Throws [StateError] when the new version does not satisfy that rule.
void validateVersionBump({
  required String oldVersion,
  required String oldConfigSha256,
  required String newVersion,
  required String newConfigSha256,
}) {
  final oldV = AlgorithmVersion.parse(oldVersion);
  final newV = AlgorithmVersion.parse(newVersion);
  if (oldConfigSha256 == newConfigSha256) {
    if (newV < oldV) {
      throw StateError('Algorithm version cannot move backwards');
    }
    return;
  }
  final majorBumped = newV.major > oldV.major;
  final minorBumped = newV.major == oldV.major && newV.minor == oldV.minor + 1;
  if (!majorBumped && !minorBumped) {
    throw StateError(
      'Config hash changed: bump the algorithm minor version '
      '($oldVersion -> ${oldV.bumpMinor()})',
    );
  }
}
