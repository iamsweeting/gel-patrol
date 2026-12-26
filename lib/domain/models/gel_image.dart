/// A small, framework-free rectangle in image pixel coordinates.
class Rect {
  const Rect({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });

  final double left;
  final double top;
  final double width;
  final double height;

  double get right => left + width;
  double get bottom => top + height;

  Map<String, Object?> toJson() => <String, Object?>{
    'left': left,
    'top': top,
    'width': width,
    'height': height,
  };

  factory Rect.fromJson(Map<String, Object?> json) => Rect(
    left: (json['left'] as num).toDouble(),
    top: (json['top'] as num).toDouble(),
    width: (json['width'] as num).toDouble(),
    height: (json['height'] as num).toDouble(),
  );
}

/// Lazy handle for a canonical RAW file. Stage 2 never decodes real pixels.
class GelImage {
  const GelImage({
    required this.path,
    this.widthPx,
    this.heightPx,
    this.metadata = const <String, Object?>{},
  });

  final String path;
  final int? widthPx;
  final int? heightPx;
  final Map<String, Object?> metadata;
}

/// Result of the geometry stage. The fake processor returns an identity ROI.
class RectifiedGel {
  const RectifiedGel({
    required this.source,
    required this.roi,
    this.identity = true,
    this.metadata = const <String, Object?>{},
  });

  final GelImage source;
  final Rect roi;
  final bool identity;
  final Map<String, Object?> metadata;
}
