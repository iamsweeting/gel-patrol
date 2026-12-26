import 'dart:convert';
import 'dart:io';

import '../domain/models/analysis_run.dart';
import '../domain/models/gel_image.dart';

/// Interface for the presentation-only annotated image.
abstract class Annotator {
  Future<void> write({
    required String outputPath,
    required AnalysisRun run,
    RectifiedGel? gelForAnnotation,
  });
}

/// Stage-2 placeholder: writes a valid 80×60 pure-white RGB PNG.
///
/// It deliberately does not draw annotations yet; this is a known stage-2
/// limitation recorded in the delivery receipt. A real annotator receives the
/// complete run and must render provisional / reason marks.
class BlankAnnotator implements Annotator {
  const BlankAnnotator();

  static const String base64Png =
      'iVBORw0KGgoAAAANSUhEUgAAAFAAAAA8CAIAAAB+RarbAAAAVElEQVR42u3PQQEAAAQEMPTvfDJ42xqsk9QnU88ICwsLCwsLCwsLCwsLCwsLCwsLCwsLCwsLCwsLCwsLCwsLCwsLCwsLCwsLCwsLCwsLCwsLCwvfLETIA3VhkqxSAAAAAElFTkSuQmCC';

  @override
  Future<void> write({
    required String outputPath,
    required AnalysisRun run,
    RectifiedGel? gelForAnnotation,
  }) async {
    final file = File(outputPath);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(base64Decode(base64Png), flush: true);
  }
}
