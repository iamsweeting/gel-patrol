import '../domain/models/analysis_run.dart';
import '../domain/models/band.dart';
import '../domain/models/gel_image.dart';
import '../domain/models/lane.dart';
import '../domain/models/quality.dart';
import '../domain/params.dart';

/// Immutable metadata for an analysis request.
class SampleMeta {
  SampleMeta({
    required this.project,
    required this.operator,
    required this.batch,
    this.assay = 'auto',
  }) {
    if (project.trim().isEmpty) {
      throw ArgumentError.value(project, 'project', 'must not be empty');
    }
    if (operator.trim().isEmpty) {
      throw ArgumentError.value(operator, 'operator', 'must not be empty');
    }
    // Delegates batch format validation to the single auto-id authority.
    SampleIdAssigner.batchCode(batch);
    if (assay != 'dna' && assay != 'protein' && assay != 'auto') {
      throw ArgumentError.value(
        assay,
        'assay',
        'must be dna, protein or auto',
      );
    }
  }

  final String project;
  final String operator;

  /// `yyyyMMdd_{batch}`, e.g. `20261227_B001`.
  final String batch;
  /// Input assay family: dna / protein / auto (default auto).
  final String assay;

  String get batchCode => SampleIdAssigner.batchCode(batch);
}

/// Stage-2 algorithm contract. No real image-processing implementation is
/// included; [FakeGelProcessor] returns deterministic fixture data.
abstract class GelProcessor {
  Future<GelImage> load(String rawPath);

  Future<QualityReport> scoreQuality(GelImage image);

  Future<RectifiedGel> rectify(GelImage image, {Rect? roi});

  Future<List<Lane>> detectLanes(RectifiedGel gel, LaneAssignment assignment);

  Future<List<Band>> detectBands(
    RectifiedGel gel,
    Lane lane,
    AnalysisParams params,
  );

  Future<AnalysisRun> analyze({
    required String rawPath,
    required AnalysisParams params,
    required LaneAssignment assignment,
    required SampleMeta meta,
  });
}
