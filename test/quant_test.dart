import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/models/band.dart';
import 'package:gel_patrol/domain/models/lane.dart';
import 'package:gel_patrol/domain/quant.dart';

Band band({
  int laneIndex = 2,
  double? area = 100,
  double? peak = 100,
  double y = 200,
  double? centerS,
  String? bandId,
  SizeStatus sizeStatus = SizeStatus.interpolated,
  QuantStatus quantStatus = QuantStatus.valid,
}) => Band(
  laneIndex: laneIndex,
  bandId: bandId,
  yTop: y - 5,
  yBottom: y + 5,
  yCenter: y,
  centerSPx: centerS,
  rf: 0.5,
  areaAu: area,
  peakHeight: peak,
  sizeValue: 100,
  unit: 'bp',
  sizeStatus: sizeStatus,
  quantStatus: quantStatus,
  relativePercent: null,
);

Lane sampleLane({int index = 2}) => Lane(
  index: index,
  xLeft: 10,
  xRight: 20,
  xCenter: 15,
  role: LaneRole.sample,
  sampleId: 'S001',
  bandCount: 3,
  centerlinePx: <List<double>>[
    <double>[15, 0],
    <double>[15, 100],
  ],
);

void main() {
  test('area_au 整体相减：负偏差可抵扣正信号，结果下限为 0', () {
    final image = Gray8Image(<List<int>>[
      <int>[10, 5, 20, 10],
      <int>[10, 5, 20, 10],
      <int>[10, 5, 20, 10],
    ]);
    final area = areaAu(
      image: image,
      laneLeft: 1,
      laneRight: 3,
      bandTop: 0,
      bandBottom: 3,
      backgroundWindowPx: 1,
    );
    // Whole sum per row: (5-10)+(20-10)=5; total 3*5=15.
    // The old per-pixel clamp would have produced 3*(0+10)=30.
    expect(area, 15);
    expect(area, isNot(30));

    final negativeRows = Gray8Image(<List<int>>[
      <int>[50, 40, 45, 50],
      <int>[50, 40, 45, 50],
    ]);
    expect(
      areaAu(
        image: negativeRows,
        laneLeft: 1,
        laneRight: 3,
        bandTop: 0,
        bandBottom: 2,
        backgroundWindowPx: 1,
      ),
      0,
    );
  });

  test('background_window 变化不改变平坦区域的 area_au', () {
    final flat = Gray8Image(
      List<List<int>>.generate(6, (_) => List<int>.filled(8, 120)),
    );
    for (final window in <int>[1, 2, 3, 5]) {
      final area = areaAu(
        image: flat,
        laneLeft: 2,
        laneRight: 6,
        bandTop: 1,
        bandBottom: 5,
        backgroundWindowPx: window,
      );
      expect(area, 0, reason: 'window=$window');
    }
  });

  test('16-bit 输入线性映射到 0..255', () {
    expect(map16To8(0), 0);
    expect(map16To8(65535), 255);
    expect(map16To8(32768), 128);
    expect(map16To8(1000), 4); // low values are not auto-stretched
    final mapped = Gray8Image.from16Bit(<List<int>>[
      <int>[0, 32768, 65535],
    ]);
    expect(mapped.rows.single, <int>[0, 128, 255]);
    expect(() => map16To8(65536), throwsRangeError);
  });

  test('蛋白胶极性归一后 area_au 与亮带暗底一致', () {
    // Dark bands on a bright background (raw values), same shape as the
    // synthetic bright-on-dark reference below.
    final darkProtein = Gray8Image(<List<int>>[
      <int>[200, 200, 200, 200],
      <int>[200, 180, 180, 200],
      <int>[200, 180, 180, 200],
      <int>[200, 200, 200, 200],
    ]);
    final brightReference = Gray8Image(<List<int>>[
      <int>[10, 10, 10, 10],
      <int>[10, 30, 30, 10],
      <int>[10, 30, 30, 10],
      <int>[10, 10, 10, 10],
    ]);
    final normalized = applyPolarity(darkProtein, inverted: true);
    double measure(Gray8Image image) => areaAu(
      image: image,
      laneLeft: 1,
      laneRight: 3,
      bandTop: 1,
      bandBottom: 3,
      backgroundWindowPx: 1,
    );
    expect(measure(normalized), measure(brightReference));
    expect(measure(normalized), 80);
    expect(
      identical(
        applyPolarity(brightReference, inverted: false),
        brightReference,
      ),
      isTrue,
    );
  });

  test('相对百分比分母包含 below_loq 与 saturated，marker 不参与', () {
    final marker = Lane(
      index: 1,
      xLeft: 0,
      xRight: 10,
      xCenter: 5,
      role: LaneRole.marker,
      sampleId: null,
      bandCount: 1,
      centerlinePx: <List<double>>[
        <double>[5, 0],
        <double>[5, 100],
      ],
    );
    final sample = sampleLane();
    final bands = <Band>[
      band(
        laneIndex: 1,
        area: 999,
        sizeStatus: SizeStatus.markerAssigned,
        quantStatus: QuantStatus.notApplicable,
      ),
      band(laneIndex: 2, area: 50, quantStatus: QuantStatus.valid),
      band(laneIndex: 2, area: 30, quantStatus: QuantStatus.belowLoq),
      band(laneIndex: 2, area: 20, quantStatus: QuantStatus.saturated),
      band(
        laneIndex: 2,
        area: null,
        sizeStatus: SizeStatus.notCalculable,
        quantStatus: QuantStatus.invalid,
      ),
    ];
    final assigned = assignRelativePercentages(
      lanes: <Lane>[marker, sample],
      bands: bands,
    );
    expect(assigned[0].relativePercent, isNull);
    expect(assigned[1].relativePercent, closeTo(50, 1e-9));
    expect(assigned[2].relativePercent, closeTo(30, 1e-9));
    expect(assigned[3].relativePercent, closeTo(20, 1e-9));
    // invalid/null area is excluded from the denominator and gets no percent.
    expect(assigned[4].relativePercent, isNull);
    expect(
      assigned
          .where((b) => b.relativePercent != null)
          .fold<double>(0, (sum, b) => sum + b.relativePercent!),
      closeTo(100, 1e-9),
    );
    // No band in the sample lane => empty, never a fabricated zero.
    expect(
      relativePercentagesForLane(lane: sample, laneBands: const <Band>[]),
      isEmpty,
    );
    expect(
      relativePercentagesForLane(lane: marker, laneBands: <Band>[bands.first]),
      <double?>[null],
    );
  });

  test('主带并列时按峰高、center_s_px、band_id 字典序逐级决胜', () {
    final low = band(area: 100, peak: 90, y: 200);
    final tall = band(area: 100, peak: 100, y: 100);
    expect(mainBandIndex(<Band>[low, tall]), 1); // peak height wins

    // Peak height is compared only when both are non-null; otherwise skip.
    final noPeak = band(area: 100, peak: null, centerS: 100);
    final withPeak = band(area: 100, peak: 100, centerS: 200);
    expect(mainBandIndex(<Band>[withPeak, noPeak]), 1);

    final upper = band(area: 100, peak: 100, centerS: 100);
    final lower = band(area: 100, peak: 100, centerS: 200);
    // Third level: smaller center_s_px wins, regardless of y.
    expect(mainBandIndex(<Band>[lower, upper]), 1);
    expect(mainBandIndex(<Band>[upper, lower]), 0);

    expect(
      compareMainBandCandidates(
        band(area: 100, peak: 100, centerS: 200, bandId: 'L02_B02'),
        band(area: 100, peak: 100, centerS: 200, bandId: 'L02_B01'),
      ),
      greaterThan(0), // B01 ranks ahead of B02 on band_id dictionary order
    );
    expect(
      mainBandIndex(<Band>[
        band(area: 100, peak: 100, centerS: 200, bandId: 'L02_B02'),
        band(area: 100, peak: 100, centerS: 200, bandId: 'L02_B01'),
      ]),
      1,
    );
    expect(mainBandIndex(<Band>[band(area: 10), band(area: 20)]), 1);
    expect(
      mainBandIndex(<Band>[
        band(area: null, quantStatus: QuantStatus.invalid),
        band(area: 20),
      ]),
      1,
    );
    expect(mainBandIndex(const <Band>[]), isNull);
    expect(
      mainBandIndex(<Band>[band(area: null, quantStatus: QuantStatus.invalid)]),
      isNull,
    );
  });

  test('P5-2l lane.mainBandId 指向缺失 band 抛错；marker 道返回 null', () {
    final good = sampleLane().copyWith(mainBandId: 'L02_B01');
    final b = band(area: 100, bandId: 'L02_B01');
    expect(mainBandForLane(good, <Band>[b])?.bandId, 'L02_B01');
    final missing = good.copyWith(mainBandId: 'L02_B99');
    expect(
      () => mainBandForLane(missing, <Band>[b]),
      throwsFormatException,
    );
    final marker = Lane(
      index: 2,
      xLeft: 10,
      xRight: 20,
      xCenter: 15,
      role: LaneRole.marker,
      sampleId: null,
      bandCount: 0,
      centerlinePx: const <List<double>>[
        <double>[15, 0],
        <double>[15, 100],
      ],
      mainBandId: 'L02_B01',
    );
    expect(mainBandForLane(marker, <Band>[b]), isNull);
  });
}
