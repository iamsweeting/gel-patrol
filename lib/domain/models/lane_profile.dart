/// Diagnostic lane profile sampled along the centerline arc length.
class LaneDiagnosticProfile {
  LaneDiagnosticProfile({
    required this.s0Px,
    required this.stepPx,
    required List<double> gray8Mean,
    required List<double> backgroundGray8Mean,
    required List<double> netGray8Mean,
  }) : gray8Mean = List<double>.unmodifiable(gray8Mean),
       backgroundGray8Mean = List<double>.unmodifiable(backgroundGray8Mean),
       netGray8Mean = List<double>.unmodifiable(netGray8Mean) {
    if (s0Px < 0 || !s0Px.isFinite) {
      throw ArgumentError.value(s0Px, 's0Px', 'must be finite and >= 0');
    }
    if (stepPx <= 0 || !stepPx.isFinite) {
      throw ArgumentError.value(stepPx, 'stepPx', 'must be finite and > 0');
    }
    final n = gray8Mean.length;
    if (n < 1 ||
        backgroundGray8Mean.length != n ||
        netGray8Mean.length != n) {
      throw ArgumentError('profile arrays must be equal length and >= 1');
    }
    for (var i = 0; i < n; i++) {
      final g = gray8Mean[i];
      final b = backgroundGray8Mean[i];
      final net = netGray8Mean[i];
      if (!g.isFinite || g < 0 || g > 255) {
        throw ArgumentError.value(g, 'gray8Mean[$i]', 'must be in 0..255');
      }
      if (!b.isFinite || b < 0 || b > 255) {
        throw ArgumentError.value(b, 'backgroundGray8Mean[$i]', 'must be in 0..255');
      }
      if (!net.isFinite || (net - (g - b)).abs() > 1e-9) {
        throw ArgumentError.value(net, 'netGray8Mean[$i]', 'must equal gray - background');
      }
    }
  }

  final double s0Px;
  final double stepPx;
  final List<double> gray8Mean;
  final List<double> backgroundGray8Mean;
  final List<double> netGray8Mean;

  Map<String, Object?> toJson() => <String, Object?>{
    'profile_s0_px': s0Px,
    'profile_step_px': stepPx,
    'profile_gray8_mean': gray8Mean,
    'profile_background_gray8_mean': backgroundGray8Mean,
    'profile_net_gray8_mean': netGray8Mean,
  };

  factory LaneDiagnosticProfile.fromJson(Map<String, Object?> json) {
    List<double> numbers(String key) {
      final raw = json[key];
      if (raw is! List<Object?> || raw.any((value) => value is! num)) {
        throw FormatException('Lane.$key must be an array of numbers');
      }
      return <double>[
        for (final value in raw) (value as num).toDouble(),
      ];
    }
    final s0 = json['profile_s0_px'];
    final step = json['profile_step_px'];
    if (s0 is! num || step is! num) {
      throw const FormatException(
        'Lane.profile_s0_px/profile_step_px must be numbers',
      );
    }
    return LaneDiagnosticProfile(
      s0Px: s0.toDouble(),
      stepPx: step.toDouble(),
      gray8Mean: numbers('profile_gray8_mean'),
      backgroundGray8Mean: numbers('profile_background_gray8_mean'),
      netGray8Mean: numbers('profile_net_gray8_mean'),
    );
  }

  static const List<String> jsonKeys = <String>[
    'profile_s0_px',
    'profile_step_px',
    'profile_gray8_mean',
    'profile_background_gray8_mean',
    'profile_net_gray8_mean',
  ];
}
