import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../domain/models/analysis_run.dart';
import '../domain/arc_projection.dart';
import '../domain/models/band.dart';
import '../domain/models/calibration.dart';
import '../domain/models/gel_image.dart';
import '../domain/models/lane.dart';
import '../domain/models/quality.dart';
import '../domain/calibration_builder.dart';
import '../domain/ladders.dart';
import '../domain/naming.dart';
import '../domain/params.dart';
import '../domain/parameters_snapshot.dart';
import '../domain/quant.dart';
import '../domain/size_status_resolver.dart';
import '../domain/version.dart';
import 'annotator.dart';
import 'gel_processor.dart';
import 'result_writer.dart';

/// Stage-2 fake implementation. It never decodes real pixels: geometry,
/// quality, band positions and areas come from [fixturePath]. It does run the
/// real in-memory Rf -> fit -> size -> relative-percent -> status -> writer
/// chain, so the data flow and on-disk contract are exercised end to end.
class FakeGelProcessor implements GelProcessor {
  FakeGelProcessor({
    required String appHome,
    required this.fixturePath,
    Annotator? annotator,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now,
       writer = ResultWriter(
         appHome: appHome,
         annotator: annotator ?? const BlankAnnotator(),
       );

  final String fixturePath;
  final DateTime Function() _clock;
  final ResultWriter writer;

  Map<String, dynamic>? _fixtureCache;

  Map<String, dynamic> get _fixture {
    return _fixtureCache ??=
        jsonDecode(File(fixturePath).readAsStringSync())
            as Map<String, dynamic>;
  }

  @override
  Future<GelImage> load(String rawPath) async {
    if (!await File(rawPath).exists()) {
      throw FileSystemException('RAW file not found', rawPath);
    }
    final raw = _fixture['raw'] as Map<String, dynamic>;
    return GelImage(
      path: rawPath,
      widthPx: (raw['width_px'] as num).toInt(),
      heightPx: (raw['height_px'] as num).toInt(),
    );
  }

  @override
  Future<QualityReport> scoreQuality(GelImage image) async {
    final quality = _fixture['quality'] as Map<String, dynamic>;
    return QualityReport.fromJson(quality.cast<String, Object?>());
  }

  @override
  Future<RectifiedGel> rectify(GelImage image, {Rect? roi}) async {
    final raw = _fixture['raw'] as Map<String, dynamic>;
    return RectifiedGel(
      source: image,
      roi:
          roi ??
          Rect(
            left: 0,
            top: 0,
            width: (raw['width_px'] as num).toDouble(),
            height: (raw['height_px'] as num).toDouble(),
          ),
      identity: true,
    );
  }

  @override
  Future<List<Lane>> detectLanes(
    RectifiedGel gel,
    LaneAssignment assignment,
  ) async {
    assignment.validate();
    final fixtureLanes = _fixture['lanes'] as List<dynamic>;
    if (assignment.laneCount != fixtureLanes.length) {
      throw ArgumentError(
        'Assignment has ${assignment.laneCount} lanes, fixture has ${fixtureLanes.length}',
      );
    }
    final frontSource = frontSourceFromWire(
      (_fixture['front_source'] as String?) ?? 'auto',
    );
    final topRefY = (_fixture['top_ref_y_px'] as num?)?.toDouble();
    final dyeFrontY = (_fixture['dye_front_y_px'] as num?)?.toDouble();
    if (topRefY == null || dyeFrontY == null || dyeFrontY < topRefY) {
      throw const FormatException(
        'Fixture has no usable vertical geometry for a centerline',
      );
    }
    final lanes = <Lane>[];
    for (var i = 0; i < fixtureLanes.length; i++) {
      final fixtureLane = fixtureLanes[i] as Map<String, dynamic>;
      final fixtureBands = fixtureLane['bands'] as List<dynamic>;
      final role = assignment.roles[i];
      final sampleId = role == LaneRole.sample
          ? assignment.sampleIds[i + 1]
          : null;
      final xCenter = ((fixtureLane['left_x_px'] as num).toDouble() +
              (fixtureLane['right_x_px'] as num).toDouble()) /
          2.0;
      lanes.add(
        Lane(
          index: i + 1,
          xLeft: (fixtureLane['left_x_px'] as num).toDouble(),
          xRight: (fixtureLane['right_x_px'] as num).toDouble(),
          xCenter: xCenter,
          role: role,
          roleSource: assignment.roles.isEmpty ? RoleSource.auto : RoleSource.manual,
          sampleId: sampleId,
          bandCount: role == LaneRole.empty ? 0 : fixtureBands.length,
          frontSource: frontSource,
          topRefY: topRefY,
          dyeFrontY: dyeFrontY,
          centerlinePx: <List<double>>[
            <double>[xCenter, topRefY],
            <double>[xCenter, dyeFrontY],
          ],
        ),
      );
    }
    return lanes;
  }

  @override
  Future<List<Band>> detectBands(
    RectifiedGel gel,
    Lane lane,
    AnalysisParams params,
  ) async {
    final fixtureLanes = _fixture['lanes'] as List<dynamic>;
    if (lane.index < 1 || lane.index > fixtureLanes.length) {
      throw ArgumentError.value(lane.index, 'lane.index', 'not in fixture');
    }
    if (lane.role == LaneRole.empty) return <Band>[];
    final fixtureLane = fixtureLanes[lane.index - 1] as Map<String, dynamic>;
    final fixtureBands = fixtureLane['bands'] as List<dynamic>;
    final top = lane.topRefY;
    final front = lane.dyeFrontY;
    final out = <Band>[];
    for (final raw in fixtureBands) {
      final band = raw as Map<String, dynamic>;
      final yCenter = (band['y_center_px'] as num).toDouble();
      final rf = top != null && front != null && front > top
          ? (yCenter - top) / (front - top)
          : 0.0;
      final isMarker = lane.role == LaneRole.marker;
      final markerKnownSize = isMarker
          ? (band['marker_known_size'] as num?)?.toDouble()
          : null;
      final QuantStatus initialQuantStatus;
      if (isMarker) {
        initialQuantStatus = QuantStatus.notApplicable;
      } else if (band['area_au'] == null) {
        initialQuantStatus = QuantStatus.invalid;
      } else if (band['saturated'] == true) {
        initialQuantStatus = QuantStatus.saturated;
      } else if (band['below_loq'] == true) {
        initialQuantStatus = QuantStatus.belowLoq;
      } else {
        initialQuantStatus = QuantStatus.valid;
      }
      out.add(
        Band(
          laneIndex: lane.index,
          yTop: (band['y_top_px'] as num).toDouble(),
          yBottom: (band['y_bottom_px'] as num).toDouble(),
          yCenter: yCenter,
          rf: rf,
          areaAu: (band['area_au'] as num?)?.toDouble(),
          peakHeight: (band['peak_height'] as num).toDouble(),
          sizeValue: null,
          unit: params.sizeUnit,
          sizeStatus: SizeStatus.notApplicable,
          quantStatus: initialQuantStatus,
          relativePercent: null,
          markerKnownSize: markerKnownSize,
          markerMatchStatus: isMarker
              ? (markerKnownSize != null && markerKnownSize > 0
                    ? MarkerMatchStatus.matched
                    : MarkerMatchStatus.unmatched)
              : MarkerMatchStatus.notMarker,
        ),
      );
    }
    return out;
  }

  @override
  Future<AnalysisRun> analyze({
    required String rawPath,
    required AnalysisParams params,
    required LaneAssignment assignment,
    required SampleMeta meta,
  }) async {
    final parsedRaw = FileNaming.parse(p.basename(rawPath));
    if (parsedRaw.kind != ArtifactKind.raw) {
      throw ArgumentError.value(
        rawPath,
        'rawPath',
        'must use a managed RAW name',
      );
    }
    final image = await load(rawPath);
    final quality = await scoreQuality(image);
    final gel = await rectify(image);

    var lanes = await detectLanes(gel, assignment);
    lanes = SampleIdAssigner.assignMissing(batchId: meta.batch, lanes: lanes);

    var detected = <Band>[];
    for (final lane in lanes) {
      detected.addAll(await detectBands(gel, lane, params));
    }
    detected = assignStableBandIds(detected, lanes);
    detected = projectBandsArc(detected, lanes);

    final effectiveUnit = normalizeSizeUnit(params.sizeUnit);
    final ladderByMarkerLane = <int, LadderDefinition>{};
    for (final lane in lanes.where((lane) => lane.role == LaneRole.marker)) {
      final knownSizes = <double>{
        for (final band in detected)
          if (band.laneIndex == lane.index &&
              band.markerKnownSize != null &&
              band.markerKnownSize! > 0)
            band.markerKnownSize!,
      }.toList()..sort((a, b) => b.compareTo(a));
      if (knownSizes.isNotEmpty) {
        ladderByMarkerLane[lane.index] = LadderDefinition(
          id: 'fake_fixture_ladder_${lane.index}',
          name: 'Fake fixture ladder (lane ${lane.index})',
          unit: effectiveUnit,
          minAnchors: 1,
          bandsTopToBottom: knownSizes,
        );
      }
    }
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
    final rfBasisProvisional = curve?.rfBasisStatus == 'provisional';
    final lanesByIndex = <int, Lane>{
      for (final lane in lanes) lane.index: lane,
    };

    var bands = <Band>[];
    for (final band in detected) {
      final lane = lanesByIndex[band.laneIndex]!;
      if (lane.role == LaneRole.marker) {
        bands.add(
          band.copyWith(
            sizeValue: null,
            unit: params.sizeUnit,
            sizeStatus: SizeStatus.notApplicable,
            quantStatus: QuantStatus.notApplicable,
            relativePercent: null,
            statusReasons: const <String>[],
          ),
        );
        continue;
      }
      if (lane.role == LaneRole.empty) continue;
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
        ...decision.reasons,
        ...quantDecision.reasons,
      }.toList(growable: false);
      bands.add(
        band.copyWith(
          sizeValue: sizeValue,
          unit: params.sizeUnit,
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

    final laneStatuses = <LaneStatus>[];
    final reasons = <String>{};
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
    final overallStatus = SizeStatusResolver.resolveRunStatus(laneStatuses);

    final analyzedAt = formatIso8601WithOffset(_clock());
    final rawInfo = _fixture['raw'] as Map<String, dynamic>;
    final revisionLabel = FileNaming.revisionLabel(1);
    final version = AlgorithmVersion.parse(params.algoVersion);
    final parametersSnapshot = buildParametersSnapshot(params);
    final snapshotSha = parametersSnapshotSha256(parametersSnapshot);
    final draft = AnalysisRun(
      analysisId:
          '${parsedRaw.base}_${FileNaming.versionLabel(version.major, version.minor)}_$revisionLabel',
      baseName: parsedRaw.base,
      analyzedAt: analyzedAt,
      project: parsedRaw.project!,
      batch: meta.batch,
      operator: meta.operator,
      paramsCalibrationStatus: params.calibrationStatus,
      assayType: params.sizeUnit == 'kDa'
          ? 'protein_sds_page'
          : 'nucleic_acid_agarose',
      algoVersion: params.algoVersion,
      revision: 1,
      paramsSnapshotSha256: snapshotSha,
      rawFile: parsedRaw.fileName,
      rawSha25612: rawInfo['sha256_12'] as String,
      unit: params.sizeUnit,
      lanes: lanes,
      bands: bands,
      calibration: curve,
      overallStatus: overallStatus,
      statusReasons: reasons.toList(growable: false),
      mainBandIndexByLane: mainBandIndexes,
      quality: quality,
      v04Extras: <String, Object?>{
        'parameters_snapshot': parametersSnapshot,
        'parameters_snapshot_sha256': snapshotSha,
      },
    );

    final report = await writer.write(run: draft, gelForAnnotation: gel);
    return draft.copyWith(
      revision: report.revision,
      parentRevision: report.revision > 1 ? report.revision - 1 : null,
      analysisId:
          '${parsedRaw.base}_${FileNaming.versionLabel(version.major, version.minor)}_${FileNaming.revisionLabel(report.revision)}',
    );
  }
}
