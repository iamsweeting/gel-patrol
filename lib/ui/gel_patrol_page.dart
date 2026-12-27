import 'package:flutter/material.dart';

import '../domain/models/analysis_run.dart';
import '../domain/models/lane.dart';
import '../domain/params.dart';
import '../processor/geometry.dart';
import '../processor/image_io.dart';
import 'analysis_gateway.dart';

/// Minimal stage-3 entry page (task book v3.3 §11).
///
/// Only four visible areas: the "选择图片" button, a progress indicator, the
/// result text and the artifact-path text. No preview overlay, no editing and
/// no undo. The annotation is explicitly labelled as a placeholder.
class GelPatrolPage extends StatefulWidget {
  const GelPatrolPage({super.key, this.pickImagePath, this.runAnalysis});

  /// Injectable for widget tests; defaults to the gallery picker.
  final PickImagePath? pickImagePath;

  /// Injectable for widget tests; defaults to the real DartGelProcessor.
  final AnalyzeImagePath? runAnalysis;

  @override
  State<GelPatrolPage> createState() => _GelPatrolPageState();
}

class _GelPatrolPageState extends State<GelPatrolPage> {
  bool _busy = false;
  String? _error;
  AnalysisOutcome? _outcome;

  Future<void> _chooseAndAnalyze() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _outcome = null;
    });
    try {
      final picked = await (widget.pickImagePath ?? pickGalleryImagePath)();
      if (picked == null) return;
      final outcome = await (widget.runAnalysis ?? analyzePickedImagePath)(picked);
      if (!mounted) return;
      setState(() {
        _outcome = outcome;
      });
    } on ImageDecodeError catch (error) {
      if (mounted) {
        setState(() {
          _error = 'IMAGE_DECODE_FAILED: ${error.message}';
        });
      }
    } on GeometryFailed catch (error) {
      if (mounted) {
        setState(() {
          _error = 'GEOMETRY_FAILED: ${error.message}';
        });
      }
    } on UnsupportedBitDepth catch (error) {
      if (mounted) {
        setState(() {
          _error = 'UNSUPPORTED_BIT_DEPTH: ${error.bits}';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = 'ANALYSIS_FAILED: $error';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  String _resultText(AnalysisRun run) {
    final r2 = run.calibration?.r2;
    final r2Text = r2 == null ? '不可计算' : r2.toString();
    final markerMatches =
        run.calibration?.nPoints ??
        run.bands.where((band) => band.markerKnownSize != null).length;
    return <String>[
      '泳道数：${run.laneCount}',
      '条带数：${run.bandCount}',
      'marker 匹配数：$markerMatches',
      'R²：$r2Text',
      'overall_status：${run.overallStatus.wireName}',
      'params_calibration_status：${run.paramsCalibrationStatus.wireName}',
      'gate_status：${run.quality?.gateStatus ?? '—'}',
    ].join('\n');
  }

  String _pathsText(AnalysisOutcome outcome) {
    final buffer = StringBuffer('标注图为占位（BlankAnnotator，未绘制真实标注）\n');
    buffer.writeln('产物路径（可长按复制）：');
    outcome.artifactPaths.forEach((label, path) {
      buffer.writeln('$label: $path');
    });
    return buffer.toString();
  }

  @override
  Widget build(BuildContext context) {
    final outcome = _outcome;
    return Scaffold(
      appBar: AppBar(title: const Text('GelPatrol')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: <Widget>[
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                key: const Key('pick-image-button'),
                onPressed: _busy ? null : _chooseAndAnalyze,
                icon: const Icon(Icons.image_outlined),
                label: const Text('选择图片'),
              ),
            ),
            const SizedBox(height: 16),
            if (_busy)
              const LinearProgressIndicator(key: Key('analysis-progress'))
            else
              const SizedBox.shrink(),
            if (_error != null) ...<Widget>[
              const SizedBox(height: 16),
              SelectableText(
                _error!,
                key: const Key('error-text'),
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
            if (outcome == null && !_busy && _error == null)
              const Padding(
                padding: EdgeInsets.only(top: 24),
                child: Text('尚未分析。选择一张胶图后运行阶段三管线。'),
              ),
            if (outcome != null) ...<Widget>[
              const SizedBox(height: 20),
              SelectableText(
                _resultText(outcome.run),
                key: const Key('result-text'),
                style: const TextStyle(fontSize: 16, height: 1.6),
              ),
              const SizedBox(height: 20),
              SelectableText(
                _pathsText(outcome),
                key: const Key('artifact-paths-text'),
                style: const TextStyle(fontSize: 13, height: 1.5),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
