import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../domain/ladders.dart';
import '../domain/arc_projection.dart';
import '../domain/calibration_builder.dart';
import '../domain/models/analysis_run.dart';
import '../domain/models/band.dart';
import '../domain/models/calibration.dart';
import '../domain/models/gel_image.dart';
import '../domain/models/lane.dart';
import '../domain/models/quality.dart';
import '../domain/naming.dart';
import '../domain/params.dart';
import '../domain/quant.dart';
import '../domain/size_status_resolver.dart';
import '../domain/version.dart';
import 'annotator.dart';
import 'bands.dart' as band_detection;
import 'gel_processor.dart';
import 'geometry.dart' as geo;
import 'geometry.dart' show GelQuad, RectifiedImage;
import 'image_io.dart' as image_io;
import 'image_io.dart' show LoadedRaw;
import 'lanes.dart' as lane_detection;
import 'lanes.dart'
    show LaneBounds, LaneDetection, LaneRoleDecision, LaneWidthWarning;
import 'lane_diagnostic_profile_sampler.dart';
import 'polarity.dart' as pol;
import 'polarity.dart' show PolarityDecision;
import 'quality_gate.dart' as quality_gate;
import 'result_writer.dart';

/// Cached pure-Dart pixel pipeline for one `(RAW path, config hash)`.
class _GelSession {
  _GelSession({
    required this.raw,
    required this.gray,
    required this.quad,
    required this.rectified,
    required this.polarity,
    required this.normalized,
    required this.quality,
    required this.detection,
    required this.roles,
    required this.laneWidthWarnings,
  });

  final LoadedRaw raw;
  final Gray8Image gray;
  final GelQuad? quad;
  final RectifiedImage rectified;
  final PolarityDecision polarity;
  final RectifiedImage normalized;
  final QualityReport quality;
  final LaneDetection detection;
  final LaneRoleDecision roles;
  final List<LaneWidthWarning> laneWidthWarnings;
}

/// Stage-3 real image processor. Implements the same [GelProcessor] contract
/// as FakeGelProcessor, using only pure Dart (`package:image`), the single
/// `quant.areaAu` integrator and the stage-2 `ResultWriter`.
class DartGelProcessor implements GelProcessor {
  DartGelProcessor({
    required this.appHome,
    Annotator? annotator,
    DateTime Function()? clock,
    AnalysisParams? params,
  }) : _clock = clock ?? DateTime.now,
       _defaultParams = params,
       writer = ResultWriter(
         appHome: appHome,
         annotator: annotator ?? const BlankAnnotator(),
       );

  final String appHome;
  final DateTime Function() _clock;
  final AnalysisParams? _defaultParams;
  AnalysisParams? _lastParams;
  final ResultWriter writer;
  final Map<String, _GelSession> _sessions = <String, _GelSession>{};

  AnalysisParams _paramsForDirect() {
    final params =
        _lastParams ??
        _defaultParams ??
        AnalysisParams.loadFromFile('config/algorithm.yaml');
    return params;
  }

  String _key(String rawPath, AnalysisParams params, {String assay = 'auto'}) =>
      '$rawPath|${params.algoVersion}|${params.configSha256}|$assay';

  Future<_GelSession> _sessionFor(
    String rawPath,
    AnalysisParams params, {
    String assay = 'auto',
  }) async {
    final key = _key(rawPath, params, assay: assay);
    final existing = _sessions[key];
    if (existing != null) return existing;
    final raw = await image_io.loadRaw(rawPath);
    final gray = image_io.toGray8(raw, params);
    final quad = geo.detectGelQuad(gray, params);
    final rectified = geo.rectify(gray, quad, params);
    final polarity = pol.decidePolarityWithRoiFallback(rectified, params);
    final normalized = pol.applyPolarityGray(rectified, polarity);
    final quality = pol.attachPolarityMetrics(
      quality_gate.scoreQuality(normalized, params),
      polarity,
    );
    final rawDetection = lane_detection.detectLanes(normalized, params);
    final widthResult = lane_detection.applyLaneWidthPostprocess(
      rawDetection,
      normalized,
      params,
    );
    var detection = widthResult.detection;
    var roles = lane_detection.assignRoles(detection, params, assay: assay);
    var laneWidthWarnings = List<LaneWidthWarning>.from(widthResult.warnings);
    if (widthResult.changed && !roles.roles.contains(LaneRole.marker)) {
      detection = rawDetection;
      roles = lane_detection.assignRoles(rawDetection, params, assay: assay);
      laneWidthWarnings = <LaneWidthWarning>[
        const LaneWidthWarning(
          code: lane_detection.kLaneSetNoMarker,
          message:
              'post-processed lane set had no identifiable marker; '
              'reverted to the raw lane set',
        ),
      ];
    }
    final session = _GelSession(
      raw: raw,
      gray: gray,
      quad: quad,
      rectified: rectified,
      polarity: polarity,
      normalized: normalized,
      quality: quality,
      detection: detection,
      roles: roles,
      laneWidthWarnings: laneWidthWarnings,
    );
    _sessions[key] = session;
    return session;
  }

  RectifiedImage _normalizedFromGel(RectifiedGel gel, AnalysisParams params) {
    final cached = gel.metadata['rectified'];
    if (cached is RectifiedImage) return cached;
    final key = _key(gel.source.path, params);
    final session = _sessions[key];
    if (session == null) {
      throw StateError('rectify() must be called before lane/band detection');
    }
    return session.normalized;
  }

  @override
  Future<GelImage> load(String rawPath) async {
    final params = _paramsForDirect();
    final session = await _sessionFor(rawPath, params);
    final raw = session.raw;
    return GelImage(
      path: rawPath,
      widthPx: raw.width,
      heightPx: raw.height,
      metadata: <String, Object?>{
        'sha256': raw.sha256,
        'channels': raw.channels,
        'bitsPerChannel': raw.bitsPerChannel,
        'baseName': raw.baseName,
        'project': raw.project,
        'rawSampleId': raw.rawSampleId,
        'fileName': raw.fileName,
      },
    );
  }

  @override
  Future<QualityReport> scoreQuality(GelImage image) async {
    final params = _paramsForDirect();
    final session = await _sessionFor(image.path, params);
    return session.quality;
  }

  @override
  Future<RectifiedGel> rectify(GelImage image, {Rect? roi}) async {
    final params = _paramsForDirect();
    final session = await _sessionFor(image.path, params);
    // Stage 3 auto geometry is preferred; the minimal entry does not pass a
    // manual ROI. A supplied roi is echoed as provenance only.
    return RectifiedGel(
      source: image,
      roi: roi ?? session.rectified.roi,
      identity: session.rectified.isFallback,
      metadata: <String, Object?>{
        'rectified': session.normalized,
        'sourceRectified': session.rectified,
        'polarity': session.polarity,
        'quad': session.quad,
        'quality': session.quality,
        'geomMethod': session.rectified.isFallback
            ? 'auto'
            : session.rectified.method,
      },
    );
  }

  List<Lane> _buildLanes({
    required _GelSession session,
    required List<LaneRole> roles,
    required LaneAssignment assignment,
    required List<int> bandCounts,
    required RoleSource roleSource,
  }) {
    final lanes = <Lane>[];
    for (var i = 0; i < session.detection.bounds.length; i++) {
      final b = session.detection.bounds[i];
      final role = roles[i];
      final topRefY = 0.0;
      final dyeFrontY = (session.normalized.height - 1).toDouble();
      final manualId = role == LaneRole.sample
          ? assignment.sampleIds[i + 1]
          : null;
      lanes.add(
        Lane(
          index: b.index,
          xLeft: b.xLeft,
          xRight: b.xRight,
          xCenter: b.xCenter,
          role: role,
          roleSource: roleSource,
          sampleId: manualId,
          bandCount: bandCounts[i],
          frontSource: FrontSource.provisionalBottom,
          topRefY: topRefY,
          dyeFrontY: dyeFrontY,
          centerlinePx: <List<double>>[
            <double>[b.xCenter, topRefY],
            <double>[b.xCenter, dyeFrontY],
          ],
          statusReasons: <String>{
            ...session.roles.reasons,
            kOriginAssumedTopEdge,
          }.toList(growable: false),
        ),
      );
    }
    return lanes;
  }

  List<LaneRole> _resolveRoles(
    LaneAssignment assignment,
    LaneRoleDecision autoRoles,
  ) {
    if (assignment.roles.isEmpty) return List<LaneRole>.from(autoRoles.roles);
    if (assignment.roles.length != autoRoles.roles.length) {
      throw ArgumentError(
        'Assignment has ${assignment.roles.length} roles, detected '
        '${autoRoles.roles.length} lanes',
      );
    }
    return List<LaneRole>.from(assignment.roles);
  }

  @override
  Future<List<Lane>> detectLanes(
    RectifiedGel gel,
    LaneAssignment assignment,
  ) async {
    final params = _paramsForDirect();
    assignment.validate();
    final session = await _sessionFor(gel.source.path, params);
    final roles = _resolveRoles(assignment, session.roles);
    final counts = <int>[
      for (final evidence in session.detection.bandEvidenceByLane)
        evidence.length,
    ];
    return _buildLanes(
      session: session,
      roles: roles,
      assignment: assignment,
      bandCounts: counts,
      roleSource: assignment.roles.isEmpty ? RoleSource.auto : RoleSource.manual,
    );
  }

  @override
  Future<List<Band>> detectBands(
    RectifiedGel gel,
    Lane lane,
    AnalysisParams params,
  ) async {
    final normalized = _normalizedFromGel(gel, params);
    final bounds = LaneBounds(
      index: lane.index,
      xLeft: lane.xLeft,
      xRight: lane.xRight,
      xCenter: lane.xCenter,
      peakHeight: 0,
      peakWidthPx: lane.xRight - lane.xLeft,
    );
    var bands = band_detection.detectBands(normalized, bounds, params);
    final top = lane.topRefY;
    final front = lane.dyeFrontY;
    if (top != null && front != null && front > top) {
      bands = <Band>[
        for (final band in bands)
          band.copyWith(rf: (band.yCenter - top) / (front - top)),
      ];
    }
    if (lane.role == LaneRole.marker) {
      bands = <Band>[
        for (final band in bands)
          band.copyWith(
            quantStatus: QuantStatus.notApplicable,
            sizeStatus: SizeStatus.markerAssigned,
            relativePercent: null,
            sizeValue: null,
          ),
      ];
    }
    return bands;
  }

  Map<String, Object?> _buildV04Extras({
    required _GelSession session,
    required AnalysisParams params,
    required List<Lane> lanes,
    required List<Band> bands,
    required String assayType,
    required String effectiveUnit,
    required String? ladderId,
    required List<IgnoredLadderCandidate> ignoredLadders,
    required bool assayInferredFromLadder,
    required List<String> calibrationGateWarnings,
    required bool calibrationRejected,
    required List<String> calibrationRejectionCodes,
    required String batchId,
    required String analyzedAt,
    required List<String> runReasons,
  }) {
    final raw = session.raw;
    final rect = session.rectified;
    final normalized = session.normalized;
    final quad = session.quad;
    final canonicalParams = params.canonicalText();
    final configFullSha = sha256.convert(utf8.encode(canonicalParams)).toString();
    final ladderCanonical = jsonEncode(<Object?>[
      for (final ladder in kBuiltinLadders)
        <String, Object?>{
          'bands_top_to_bottom': ladder.bandsTopToBottom,
          'id': ladder.id,
          'unit': ladder.unit,
        },
    ]);
    final ladderSha = sha256.convert(utf8.encode(ladderCanonical)).toString();
    final sortedKeys = params.params.keys.toList()..sort();
    final snapshot = <String, Object?>{
      'algorithm_version': params.algoVersion,
      'config_sha256': configFullSha,
      'ladder_library_sha256': ladderSha,
      'parameters': <String, Object?>{
        for (final key in sortedKeys)
          key: <String, Object?>{
            'calibration_gel_ids': params.params[key]!.calibrationGelIds,
            'status': params.params[key]!.status.wireName,
            'value': params.params[key]!.value,
          },
      },
    };
    final snapshotSha = sha256
        .convert(utf8.encode(_canonicalJson(snapshot)))
        .toString();
    final polygon = quad == null
        ? <List<double>>[
            <double>[0, 0],
            <double>[(raw.width - 1).toDouble(), 0],
            <double>[(raw.width - 1).toDouble(), (raw.height - 1).toDouble()],
            <double>[0, (raw.height - 1).toDouble()],
          ]
        : <List<double>>[
            for (final point in quad.points) <double>[point.x, point.y],
          ];
    final warnings = <Map<String, Object?>>[];
    void addWarning(
      String code,
      String severity,
      String module,
      String message,
      {String? laneId}
    ) {
      warnings.add(<String, Object?>{
        'band_id': null,
        'code': code,
        'lane_id': laneId,
        'message': message,
        'module': module,
        'severity': severity,
      });
    }

    if (rect.isFallback) {
      addWarning(
        'GEOMETRY_FALLBACK',
        'warning',
        'geometry',
        'detectGelQuad returned null; whole frame used with confidence 0',
      );
    }
    for (final code in session.polarity.warnings) {
      addWarning(
        code,
        code == 'POLARITY_AMBIGUOUS' ? 'warning' : 'info',
        'quantification',
        session.polarity.reason,
      );
    }
    for (final code in session.roles.reasons) {
      addWarning(code, 'info', 'lane', 'marker role evidence did not pass');
    }
    for (final warning in session.laneWidthWarnings) {
      addWarning(
        warning.code,
        'warning',
        'lane',
        warning.message,
        laneId: warning.laneId,
      );
    }
    if (assayInferredFromLadder) {
      addWarning(
        'ASSAY_INFERRED_FROM_LADDER',
        'warning',
        'calibration',
        'assay_type=$assayType was inferred from the matched ladder '
            '(assay=auto); pass --assay dna|protein to declare the family',
      );
    }
    for (final warning in idConflictWarnings(lanes)) {
      addWarning(
        warning['code'] as String,
        warning['severity'] as String,
        warning['module'] as String,
        warning['message'] as String,
        laneId: warning['lane_id'] as String?,
      );
    }
    if (assayType == 'unknown') {
      addWarning(
        'ASSAY_UNRESOLVED',
        'warning',
        'calibration',
        'assay=auto found no ladder match; assay_type and size_unit are '
            'unknown and no size conversion is applied',
      );
    }
    for (final lane in lanes) {
      if (lane.statusReasons.contains(kOriginAssumedTopEdge)) {
        addWarning(
          kOriginAssumedTopEdge,
          'warning',
          'rf',
          kOriginAssumedTopEdgeMessage,
          laneId: lane.laneId,
        );
      }
    }
    for (final ignored in ignoredLadders) {
      addWarning(
        'MULTI_LADDER_IGNORED',
        'warning',
        'calibration',
        'marker lane ${ignored.laneId} ladder ${ignored.ladderId} was not '
            'selected for the single image calibration',
        laneId: ignored.laneId,
      );
    }
    for (final code in calibrationGateWarnings) {
      addWarning(
        code,
        'warning',
        'calibration',
        code == kLadderTopBandsMissing
            ? 'calibration ladder has more than one leading known rung missing'
            : 'calibration anchor Rf span is narrower than 0.40',
      );
    }
    if (calibrationRejected) {
      addWarning(
        'CALIBRATION_UNAVAILABLE',
        'warning',
        'calibration',
        'calibration fit_status=rejected; reason_codes='
            '${calibrationRejectionCodes.join(',')}; '
            'size conversion is unavailable',
      );
    }
    if (lanes.any((lane) => lane.frontSource.isProvisional)) {
      addWarning(
        'FRONT_NOT_FOUND',
        'warning',
        'rf',
        'no reliable dye front; provisional_bottom is the ROI lower boundary',
      );
    }
    final reasonSet = <String>{...runReasons};
    if (reasonSet.any(
      (reason) =>
          reason == 'front_provisional' || reason == 'rf_basis_provisional',
    )) {
      addWarning(
        'RF_PROVISIONAL',
        'warning',
        'rf',
        'Rf basis is provisional (front_source=provisional_bottom)',
      );
    }
    return <String, Object?>{
      'algorithm_version': params.algoVersion,
      'app_version': '0.1.0+1',
      'assay_type': assayType,
      'batch_id': batchId,
      'corrections': const <Object?>[],
      'created_at': analyzedAt,
      'geometry': <String, Object?>{
        'confidence': rect.isFallback ? 0.0 : rect.confidence,
        'gel_polygon_src_px': polygon,
        'homography_px': normalized.homographyPx,
        'method': rect.isFallback ? 'auto' : rect.method,
        'rectified_height_px': normalized.height,
        'rectified_width_px': normalized.width,
        'rotation_correction_deg': 0.0,
      },
      'parameters_snapshot': snapshot,
      'parameters_snapshot_sha256': snapshotSha,
      'project_code': raw.project,
      'quantification': <String, Object?>{
        'area_unit': 'gray8_px',
        'band_polarity': session.polarity.polarity,
        'bit_depth_mapping': 'linear_full_scale_to_8bit',
        'gray8_conversion': raw.channels == 1
            ? 'native_gray'
            : 'bt601_luma_weighted_round',
        'main_band_rule': 'largest_area',
        'percent_basis': 'within_lane_all_sample_bands',
        'ladder_id': ladderId,
      },
      'raw_image': <String, Object?>{
        'bit_depth': raw.bitsPerChannel,
        'byte_size_bytes': raw.bytes.length,
        'capture_time_source': 'shutter_clock',
        'captured_at': formatIso8601WithOffset(raw.parsedName.capturedAt!),
        'channels': raw.channels,
        'color_encoding': raw.channels == 1 ? 'gray' : 'srgb',
        'file_name': raw.fileName,
        'height_px': raw.height,
        'sha256': raw.sha256,
        'source': 'saf_import',
        'source_format': raw.fileName.toLowerCase().endsWith('.png')
            ? 'png'
            : 'jpeg',
        'width_px': raw.width,
      },
      'raw_sample_id': raw.rawSampleId,
      'revision_kind': 'analysis',
      'size_unit': effectiveUnit,
      'warnings': warnings,
    };
  }

  @override
  Future<AnalysisRun> analyze({
    required String rawPath,
    required AnalysisParams params,
    required LaneAssignment assignment,
    required SampleMeta meta,
  }) async {
    _lastParams = params;
    assignment.validate();
    final session = await _sessionFor(rawPath, params, assay: meta.assay);
    final auto = session.roles;
    final roles = _resolveRoles(assignment, auto);
    final normalized = session.normalized;
    final detection = session.detection;
    final bounds = detection.bounds;

    // Explicit dna/protein comes from the input. Only auto may infer its
    // family from the matched ladder, and then it must record a warning.
    String? ladderUnit;
    for (var i = 0; i < bounds.length; i++) {
      if (roles[i] != LaneRole.marker) continue;
      final match = auto.markerMatches[i];
      if (match != null) {
        ladderUnit ??= match.unit;
      }
    }
    final String effectiveUnit;
    final String assayType;
    var assayInferredFromLadder = false;
    if (meta.assay == 'protein') {
      effectiveUnit = 'kda';
      assayType = 'protein_sds_page';
    } else if (meta.assay == 'dna') {
      effectiveUnit = 'bp';
      assayType = 'nucleic_acid_agarose';
    } else if (ladderUnit != null) {
      effectiveUnit = normalizeSizeUnit(ladderUnit);
      assayType = effectiveUnit == 'kda'
          ? 'protein_sds_page'
          : 'nucleic_acid_agarose';
      assayInferredFromLadder = true;
    } else {
      effectiveUnit = 'unknown';
      assayType = 'unknown';
    }

    // Build preliminary bands for every lane, including marker assignments
    // from the ladder match (only pruned anchors receive a known size).
    final rawBandsByLane = <int, List<Band>>{};
    final bandCounts = <int>[];
    for (var i = 0; i < bounds.length; i++) {
      var laneBands = band_detection.detectBands(normalized, bounds[i], params);
      final match = roles[i] == LaneRole.marker ? auto.markerMatches[i] : null;
      for (var j = 0; j < laneBands.length; j++) {
        double? known;
        if (match != null && j < match.assignedSizeByBand.length) {
          known = match.assignedSizeByBand[j];
        }
        laneBands[j] = laneBands[j].copyWith(
          unit: effectiveUnit,
          markerKnownSize: known,
          markerMatchStatus: roles[i] == LaneRole.marker
              ? (known != null && known > 0
                    ? MarkerMatchStatus.matched
                    : MarkerMatchStatus.unmatched)
              : MarkerMatchStatus.notMarker,
        );
      }
      rawBandsByLane[i] = laneBands;
      bandCounts.add(laneBands.length);
    }

    var lanes = _buildLanes(
      session: session,
      roles: roles,
      assignment: assignment,
      bandCounts: bandCounts,
      roleSource: assignment.roles.isEmpty ? RoleSource.auto : RoleSource.manual,
    );
    lanes = SampleIdAssigner.assignMissing(batchId: meta.batch, lanes: lanes);
    final lanesByIndex = <int, Lane>{
      for (final lane in lanes) lane.index: lane,
    };

    var detected = <Band>[
      for (var i = 0; i < bounds.length; i++) ...rawBandsByLane[i]!,
    ];
    detected = assignStableBandIds(detected, lanes);
    detected = projectBandsArc(detected, lanes);

    // Each marker lane is fitted independently; exactly one ladder is chosen
    // as the single image calibration (v0.4 5.8).
    final ladderByMarkerLane = <int, LadderDefinition>{
      for (var i = 0; i < bounds.length; i++)
        if (roles[i] == LaneRole.marker && auto.markerMatches[i] != null)
          bounds[i].index: auto.markerMatches[i]!.ladder,
    };
    final calibrationResult = buildSingleLadderCalibration(
      lanes: lanes,
      bands: detected,
      ladderByMarkerLane: ladderByMarkerLane,
      unit: effectiveUnit,
      r2Threshold: params.r2Threshold,
      extrapolationMarginRf: params.rfExtrapolationMargin,
    );
    final curve = calibrationResult.curve;
    final fitValid = curve != null && curve.fitStatus == FitStatus.valid;
    final calibrationRejected =
        curve != null && curve.fitStatus == FitStatus.rejected;
    final calibrationRejectionCodes = <String>[
      ...calibrationResult.gateWarnings,
      ...calibrationFitReasons(curve),
    ];
    final rfBasisProvisional = curve?.rfBasisStatus == 'provisional';

    var bands = <Band>[];
    for (final band in detected) {
      final lane = lanesByIndex[band.laneIndex]!;
      if (lane.role == LaneRole.marker) {
        bands.add(
          band.copyWith(
            sizeValue: null,
            unit: effectiveUnit,
            sizeStatus: SizeStatus.markerAssigned,
            quantStatus: QuantStatus.notApplicable,
            relativePercent: null,
            statusReasons: <String>[
              if (band.statusReasons.contains('MERGED_PEAK')) 'MERGED_PEAK',
            ],
          ),
        );
        continue;
      }
      final belowLoq = band.quantStatus == QuantStatus.belowLoq;
      final saturated = band.quantStatus == QuantStatus.saturated;
      final rf = band.rf;
      final candidateSize = rf != null && rf >= 0 && rf <= 1 && fitValid
          ? curve.sizeAt(rf)
          : null;
      final decision = SizeStatusResolver.resolveSizeStatusDetailed(
        isMarker: false,
        rf: rf,
        sizeValue: candidateSize,
        curve: curve,
        frontSource: lane.frontSource,
        rfBasisProvisional: rfBasisProvisional,
        r2Threshold: params.r2Threshold,
        extrapolationMarginRf: params.rfExtrapolationMargin,
      );
      final sizeIsUsable =
          decision.status == SizeStatus.interpolated ||
          decision.status == SizeStatus.extrapolated ||
          decision.status == SizeStatus.provisional;
      final sizeValue = sizeIsUsable ? candidateSize : null;
      final quantDecision = SizeStatusResolver.resolveQuantStatusDetailed(
        isMarker: false,
        areaAu: band.areaAu,
        belowLoq: belowLoq,
        saturated: saturated,
      );
      final reasons = <String>{
        ...band.statusReasons,
        ...decision.reasons,
        ...quantDecision.reasons,
      }.toList(growable: false);
      bands.add(
        band.copyWith(
          sizeValue: sizeValue,
          unit: effectiveUnit,
          sizeStatus: decision.status,
          sizeExtrapolated: decision.sizeExtrapolated,
          quantStatus: quantDecision.status,
          relativePercent: null,
          statusReasons: reasons,
        ),
      );
    }
    bands = assignRelativePercentages(lanes: lanes, bands: bands);

    final mainBandIndexes = <int, int?>{};
    final mainBandIds = <int, String?>{};
    for (final lane in lanes) {
      final laneBands = bands
          .where((band) => band.laneIndex == lane.index)
          .toList();
      if (lane.role == LaneRole.sample) {
        final index = mainBandIndex(
          laneBands,
          sampleId: lane.sampleId,
        );
        mainBandIndexes[lane.index] = index;
        mainBandIds[lane.index] = index == null
            ? null
            : laneBands[index].bandId;
      } else {
        mainBandIndexes[lane.index] = null;
        mainBandIds[lane.index] = null;
      }
    }
    lanes = <Lane>[
      for (final lane in lanes)
        lane.copyWith(mainBandId: mainBandIds[lane.index]),
    ];
    lanes = <Lane>[
      for (final lane in lanes)
        lane.copyWith(
          diagnosticProfile: sampleLaneDiagnosticProfile(
            session.normalized.gray8,
            xLeft: lane.xLeft,
            xRight: lane.xRight,
            centerlinePx: lane.centerlinePx,
            stepPx: params.laneProfileStepPx,
            coreWidthFraction: params.laneCoreWidthFraction,
            backgroundWindowPx: params.backgroundWindowPx,
            s0Px: 0.0,
          ),
        ),
    ];

    final laneStatuses = <LaneStatus>[];
    final reasons = <String>{};
    reasons.addAll(calibrationFitReasons(curve));
    for (final lane in lanes) {
      final laneBands = bands
          .where((band) => band.laneIndex == lane.index)
          .toList();
      laneStatuses.add(
        SizeStatusResolver.resolveLaneStatus(
          lane: lane,
          laneBands: laneBands,
          rfBasisProvisional: rfBasisProvisional,
        ),
      );
      reasons.addAll(
        SizeStatusResolver.laneReasons(
          lane,
          laneBands,
          rfBasisProvisional: rfBasisProvisional,
        ),
      );
    }
    var overallStatus = SizeStatusResolver.resolveRunStatus(laneStatuses);
    final quality = session.quality;
    if (quality.gateStatus == 'reject') {
      // Rejected quality still writes traceable DATA, but overall_status must
      // be provisional (task book v3.3 §9).
      if (overallStatus == LaneStatus.ok) {
        overallStatus = LaneStatus.provisional;
      } else if (overallStatus == LaneStatus.unassigned) {
        overallStatus = LaneStatus.provisionalUnassigned;
      }
    }

    final analyzedAt = formatIso8601WithOffset(_clock());
    final version = AlgorithmVersion.parse(params.algoVersion);
    final draft = AnalysisRun(
      analysisId:
          '${session.raw.baseName}_${FileNaming.versionLabel(version.major, version.minor)}_r0001',
      baseName: session.raw.baseName,
      analyzedAt: analyzedAt,
      project: session.raw.project,
      batch: meta.batch,
      operator: meta.operator,
      paramsCalibrationStatus: params.calibrationStatus,
      assayType: assayType,
      assayInput: meta.assay,
      algoVersion: params.algoVersion,
      revision: 1,
      paramsSnapshotSha256: params.configSha256,
      rawFile: session.raw.fileName,
      rawSha25612: session.raw.sha256.substring(0, 12),
      unit: effectiveUnit,
      lanes: lanes,
      bands: bands,
      calibration: curve,
      overallStatus: overallStatus,
      statusReasons: reasons.toList(growable: false),
      mainBandIndexByLane: mainBandIndexes,
      quality: quality,
      v04Extras: _buildV04Extras(
        session: session,
        params: params,
        lanes: lanes,
        bands: bands,
        assayType: assayType,
        effectiveUnit: effectiveUnit,
        ladderId: curve?.ladderId,
        ignoredLadders: calibrationResult.ignored,
        assayInferredFromLadder: assayInferredFromLadder,
        calibrationGateWarnings: calibrationResult.gateWarnings,
        calibrationRejected: calibrationRejected,
        calibrationRejectionCodes: calibrationRejectionCodes,
        batchId: meta.batch,
        analyzedAt: analyzedAt,
        runReasons: reasons.toList(growable: false),
      ),
    );
    final report = await writer.write(run: draft, gelForAnnotation: null);
    return draft.copyWith(
      revision: report.revision,
      parentRevision: report.revision > 1 ? report.revision - 1 : null,
      analysisId:
          '${session.raw.baseName}_${FileNaming.versionLabel(version.major, version.minor)}_${FileNaming.revisionLabel(report.revision)}',
    );
  }
}

String _canonicalJson(Object? value) {
  if (value is Map) {
    final keys = value.keys.map((key) => key.toString()).toList()..sort();
    final sorted = <String, Object?>{};
    for (final key in keys) {
      sorted[key] = value[key];
    }
    final buffer = StringBuffer('{');
    for (var i = 0; i < keys.length; i++) {
      if (i > 0) buffer.write(',');
      buffer
        ..write(jsonEncode(keys[i]))
        ..write(':')
        ..write(_canonicalJson(sorted[keys[i]]));
    }
    buffer.write('}');
    return buffer.toString();
  }
  if (value is List) {
    return '[${value.map(_canonicalJson).join(',')}]';
  }
  return jsonEncode(value);
}
