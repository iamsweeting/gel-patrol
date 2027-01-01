import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';

import 'params.dart';

/// One visible ladder band, top (largest size) to bottom. A null size is a
/// visible but unlabelled band: it still occupies an ordinal slot so labelled
/// anchors can be assigned to the correct band, but it never becomes an anchor.
class LadderDefinition {
  const LadderDefinition({
    required this.id,
    required this.name,
    required this.unit,
    required this.bandsTopToBottom,
    required this.minAnchors,
    this.allowMissingBands = false,
    this.profileVersion = 1,
  });

  final String id;
  final String name;

  /// Canonical lowercase online unit: `bp` or `kda`.
  final String unit;

  /// Known (or null for unlabelled) sizes from top / largest to bottom.
  final List<double?> bandsTopToBottom;
  final int minAnchors;

  /// Whether a gel may show only a prefix/subset of the ladder's visible
  /// bands (the 13-band GeneRuler has unresolved low-size bands at this
  /// rectification scale). Sparse labelled ladders must match all slots.
  final bool allowMissingBands;

  /// Semantic ladder-profile version. Display names / interface order are
  /// deliberately excluded from semantic hashes.
  final int profileVersion;

  int get bandCount => bandsTopToBottom.length;
  int get knownCount =>
      bandsTopToBottom.where((value) => value != null).length;

  /// Number of known-size rungs above the highest matched rung.
  ///
  /// Only rungs with a known size count (null-annotated rungs are ignored).
  /// A ladder whose top rung is null-annotated (e.g. the sparse protein
  /// ladder) is explicitly not subject to the leading-gap gate and returns 0.
  /// Returns 0 when none of [matchedSizes] appears in the definition.
  int leadingMissingKnownBands(Iterable<double> matchedSizes) {
    if (bandsTopToBottom.isEmpty || bandsTopToBottom.first == null) return 0;
    final matched = matchedSizes.toSet();
    var highestMatchedSlot = -1;
    for (var i = 0; i < bandsTopToBottom.length; i++) {
      final value = bandsTopToBottom[i];
      if (value != null && matched.contains(value)) {
        highestMatchedSlot = i;
        break;
      }
    }
    if (highestMatchedSlot < 0) return 0;
    var missing = 0;
    for (var i = 0; i < highestMatchedSlot; i++) {
      if (bandsTopToBottom[i] != null) missing++;
    }
    return missing;
  }

  bool get isSparse => knownCount < bandCount;

  /// JCS-canonical semantic record: keys sorted by UTF-16 code units and
  /// known ladder rungs emitted as integers (never `2000.0`) or null. The
  /// built-in ladders contain only integral rungs and UTF-16-safe ASCII keys,
  /// so `jsonEncode` of this ordered map is byte-for-byte RFC 8785 JCS.
  Map<String, Object?> toSemanticJson() => <String, Object?>{
    'bands_top_to_bottom': <Object?>[
      for (final value in bandsTopToBottom)
        if (value == null)
          null
        else if (value == value.truncateToDouble())
          value.toInt()
        else
          value,
    ],
    'id': id,
    'unit': unit,
  };

  /// JCS-canonical UTF-8 SHA-256 of the semantic ladder record (ID, unit,
  /// ordered integer/null known values). Name / display order are excluded.
  String get definitionSha256 {
    final canonical = jsonEncode(toSemanticJson());
    return sha256.convert(utf8.encode(canonical)).toString();
  }
}

/// Built-in ladder library available to stage 3. Values are the ladder
/// definitions printed on the public source figures (fixtures/README.md).
const List<LadderDefinition> kBuiltinLadders = <LadderDefinition>[
  LadderDefinition(
    id: 'generuler_50bp',
    name: 'GeneRuler 50 bp DNA Ladder',
    unit: 'bp',
    minAnchors: 5,
    allowMissingBands: true,
    bandsTopToBottom: <double?>[
      1000, 900, 800, 700, 600, 500, 400, 300, 250, 200, 150, 100, 50,
    ],
  ),
  LadderDefinition(
    id: 'ladder_100bp',
    name: '100 bp DNA Ladder',
    unit: 'bp',
    minAnchors: 5,
    bandsTopToBottom: <double?>[2000, 1000, 750, 500, 250, 100],
  ),
  LadderDefinition(
    id: 'ladder_1kb',
    name: '1 kb DNA Ladder',
    unit: 'bp',
    minAnchors: 5,
    bandsTopToBottom: <double?>[10000, 7000, 4000, 2000, 1000, 500, 250],
  ),
  LadderDefinition(
    id: 'prestained_protein_9',
    name: 'Prestained Protein Ladder (9 bands)',
    unit: 'kda',
    minAnchors: 7,
    bandsTopToBottom: <double?>[250, 150, 100, 70, 55, 35, 25, 15, 10],
  ),
  // Only 25/37/50 kDa are printed on the source figure. The other seven
  // visible bands stay unlabelled (null) and are never used as anchors.
  LadderDefinition(
    id: 'labxchange_protein_partial',
    name: 'LabXchange SDS-PAGE marker (25/37/50 kDa labelled)',
    unit: 'kda',
    minAnchors: 3,
    bandsTopToBottom: <double?>[
      null, null, null, null, null, 50, null, null, 37, 25,
    ],
  ),
];

class MarkerMatch {
  MarkerMatch({
    required this.ladder,
    required List<double> bandCenters,
    required List<double?> assignedSizeByBand,
    required List<int> anchorBandIndexes,
    required List<double> anchorSizes,
    required this.slopeLog10PerPx,
    required this.interceptLog10,
    required this.r2,
  }) : bandCenters = List<double>.unmodifiable(bandCenters),
       assignedSizeByBand = List<double?>.unmodifiable(assignedSizeByBand),
       anchorBandIndexes = List<int>.unmodifiable(anchorBandIndexes),
       anchorSizes = List<double>.unmodifiable(anchorSizes);

  final LadderDefinition ladder;
  final List<double> bandCenters;

  /// Null for unlabelled / pruned / unmatched bands.
  final List<double?> assignedSizeByBand;
  final List<int> anchorBandIndexes;
  final List<double> anchorSizes;

  /// `log10(size) = slopeLog10PerPx * yPx + interceptLog10`.
  final double slopeLog10PerPx;
  final double interceptLog10;
  final double r2;

  int get anchorCount => anchorBandIndexes.length;
  String get unit => ladder.unit;

  double sizeAt(double yPx) =>
      math.pow(10, slopeLog10PerPx * yPx + interceptLog10).toDouble();
}

class _Anchor {
  _Anchor(this.bandIndex, this.slot, this.size, this.yPx);
  final int bandIndex;
  final int slot;
  final double size;
  final double yPx;
}

class _Fit {
  _Fit(this.slope, this.intercept, this.r2);
  final double slope;
  final double intercept;
  final double r2;
}

class _Alignment {
  _Alignment(this.bandToSlot, this.anchors, this.fit);
  final List<int?> bandToSlot;
  final List<_Anchor> anchors;
  final _Fit fit;
}

List<List<int>> _combinations(int n, int k) {
  if (k < 0 || k > n) return const <List<int>>[];
  if (k == 0) return <List<int>>[<int>[]];
  final out = <List<int>>[];
  final current = List<int>.filled(k, 0);
  void recurse(int start, int depth) {
    if (depth == k) {
      out.add(List<int>.from(current));
      return;
    }
    final remaining = k - depth;
    for (var i = start; i <= n - remaining; i++) {
      current[depth] = i;
      recurse(i + 1, depth + 1);
    }
  }

  recurse(0, 0);
  return out;
}

_Fit? _fitAnchors(List<_Anchor> anchors) {
  final n = anchors.length;
  if (n < 2) return null;
  var sumX = 0.0;
  var sumY = 0.0;
  for (final anchor in anchors) {
    sumX += anchor.yPx;
    sumY += math.log(anchor.size) / math.ln10;
  }
  final meanX = sumX / n;
  final meanY = sumY / n;
  var sxx = 0.0;
  var sxy = 0.0;
  for (final anchor in anchors) {
    final dx = anchor.yPx - meanX;
    final dy = math.log(anchor.size) / math.ln10 - meanY;
    sxx += dx * dx;
    sxy += dx * dy;
  }
  if (sxx <= 1e-12) return null;
  final slope = sxy / sxx;
  if (!slope.isFinite || slope >= 0) return null;
  final intercept = meanY - slope * meanX;
  var ssRes = 0.0;
  var ssTot = 0.0;
  for (final anchor in anchors) {
    final y = math.log(anchor.size) / math.ln10;
    final predicted = slope * anchor.yPx + intercept;
    ssRes += (y - predicted) * (y - predicted);
    ssTot += (y - meanY) * (y - meanY);
  }
  if (ssTot <= 1e-18) return null;
  final r2 = 1.0 - ssRes / ssTot;
  if (!r2.isFinite) return null;
  return _Fit(slope, intercept, r2);
}

_Alignment? _alignmentForSlots(
  List<double> centers,
  LadderDefinition ladder,
  List<int?> bandToSlot,
) {
  final anchors = <_Anchor>[];
  for (var band = 0; band < centers.length; band++) {
    final slot = bandToSlot[band];
    if (slot == null) continue;
    final value = ladder.bandsTopToBottom[slot];
    if (value == null) continue;
    anchors.add(_Anchor(band, slot, value, centers[band]));
  }
  final fit = _fitAnchors(anchors);
  if (fit == null) return null;
  return _Alignment(bandToSlot, anchors, fit);
}

/// Match band centres (top to bottom) to one ladder. Returns null when the
/// ladder cannot be aligned monotonically, has too few labelled anchors, or
/// the log10(size)-vs-y fit does not reach `calibration.marker_fit_r2_min`.
///
/// When the initial alignment is below the quality floor, the single worst
/// residual anchor is removed repeatedly (never below the ladder's
/// [LadderDefinition.minAnchors]) until the fit reaches the floor.
MarkerMatch? matchLadder(
  List<double> centers,
  LadderDefinition ladder,
  AnalysisParams p,
) {
  if (centers.length < 2) return null;
  final n = centers.length;
  final m = ladder.bandCount;
  final minR2 = p.number('calibration.marker_fit_r2_min');
  if (n != m) {
    if (!ladder.allowMissingBands) return null;
    final minCoverage = p.number('marker.min_ladder_coverage');
    if (math.min(n, m) / m < minCoverage) return null;
  }
  final alignments = <_Alignment>[];
  if (n == m) {
    final mapping = <int?>[for (var i = 0; i < n; i++) i];
    final alignment = _alignmentForSlots(centers, ladder, mapping);
    if (alignment != null) alignments.add(alignment);
  } else if (n > m) {
    // Every ladder slot is matched to an order-preserving subset of bands.
    for (final chosenBands in _combinations(n, m)) {
      final mapping = List<int?>.filled(n, null);
      for (var slot = 0; slot < m; slot++) {
        mapping[chosenBands[slot]] = slot;
      }
      final alignment = _alignmentForSlots(centers, ladder, mapping);
      if (alignment != null) alignments.add(alignment);
    }
  } else {
    // Fewer visible bands than ladder slots: choose which slots are visible.
    for (final chosenSlots in _combinations(m, n)) {
      final mapping = <int?>[for (final slot in chosenSlots) slot];
      final alignment = _alignmentForSlots(centers, ladder, mapping);
      if (alignment != null) alignments.add(alignment);
    }
  }
  if (alignments.isEmpty) return null;
  alignments.sort((a, b) {
    final byAnchors = b.anchors.length.compareTo(a.anchors.length);
    if (byAnchors != 0) return byAnchors;
    final byR2 = b.fit.r2.compareTo(a.fit.r2);
    if (byR2 != 0) return byR2;
    return 0;
  });
  var best = alignments.first;
  var anchors = List<_Anchor>.from(best.anchors);
  var fit = best.fit;
  while (anchors.length > ladder.minAnchors && fit.r2 < minR2) {
    _Fit? bestDropFit;
    var bestDropIndex = -1;
    for (var i = 0; i < anchors.length; i++) {
      final candidate = List<_Anchor>.from(anchors)..removeAt(i);
      final candidateFit = _fitAnchors(candidate);
      if (candidateFit == null) continue;
      if (bestDropFit == null || candidateFit.r2 > bestDropFit.r2) {
        bestDropFit = candidateFit;
        bestDropIndex = i;
      }
    }
    if (bestDropFit == null || bestDropIndex < 0) break;
    anchors.removeAt(bestDropIndex);
    fit = bestDropFit;
  }
  if (anchors.length < ladder.minAnchors) return null;
  if (fit.r2 < minR2) return null;
  anchors.sort((a, b) => a.bandIndex.compareTo(b.bandIndex));
  final assigned = List<double?>.filled(n, null);
  for (final anchor in anchors) {
    assigned[anchor.bandIndex] = anchor.size;
  }
  return MarkerMatch(
    ladder: ladder,
    bandCenters: centers,
    assignedSizeByBand: assigned,
    anchorBandIndexes: <int>[for (final anchor in anchors) anchor.bandIndex],
    anchorSizes: <double>[for (final anchor in anchors) anchor.size],
    slopeLog10PerPx: fit.slope,
    interceptLog10: fit.intercept,
    r2: fit.r2,
  );
}

/// Built-in ladder candidates permitted by an input assay family.
///
/// `dna` admits only `bp` ladders; `protein` only `kda` ladders; `auto`
/// admits both families. Cross-family matching is impossible by construction
/// (the disallowed ladder objects never enter the candidate list).
List<LadderDefinition> builtinLaddersForAssay(String assay) {
  return switch (assay) {
    'dna' => <LadderDefinition>[
      for (final ladder in kBuiltinLadders)
        if (ladder.unit == 'bp') ladder,
    ],
    'protein' => <LadderDefinition>[
      for (final ladder in kBuiltinLadders)
        if (ladder.unit == 'kda') ladder,
    ],
    'auto' => List<LadderDefinition>.from(kBuiltinLadders),
    _ => throw ArgumentError.value(
      assay,
      'assay',
      'must be dna, protein or auto',
    ),
  };
}

/// Identify the best ladder for one marker candidate.
///
/// A ladder matching the observed band count exactly wins over any ladder
/// that requires missing or extra bands. Among remaining candidates choose
/// the most labelled anchors, then the highest fit R².
MarkerMatch? identifyMarker(
  List<double> centers,
  AnalysisParams p, {
  String assay = 'auto',
}) {
  final matches = <MarkerMatch>[];
  for (final ladder in builtinLaddersForAssay(assay)) {
    final match = matchLadder(centers, ladder, p);
    if (match != null) matches.add(match);
  }
  if (matches.isEmpty) return null;
  final exact = matches
      .where((match) => match.bandCenters.length == match.ladder.bandCount)
      .toList();
  final pool = exact.isNotEmpty ? exact : matches;
  pool.sort((a, b) {
    final byAnchors = b.anchorCount.compareTo(a.anchorCount);
    if (byAnchors != 0) return byAnchors;
    final byR2 = b.r2.compareTo(a.r2);
    if (byR2 != 0) return byR2;
    return a.ladder.id.compareTo(b.ladder.id);
  });
  return pool.first;
}
