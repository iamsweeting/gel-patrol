import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/models/lane.dart';
import 'package:gel_patrol/domain/quant.dart';
import 'package:gel_patrol/processor/lane_diagnostic_profile_sampler.dart';

void main() {
  test('P5-2g-2 背景均值按左右窗口列手算，越界跳过', () {
    final image = Gray8Image(<List<int>>[
      <int>[0, 2, 4, 6, 10, 20, 30, 40, 8, 10, 12, 14],
    ]);
    final mean = laneBackgroundMeanAt(
      image,
      y: 0,
      laneLeft: 4,
      laneRight: 8,
      backgroundWindowPx: 2,
    );
    // window columns: [2,4)=4,6 and [8,10)=8,10 -> (4+6+8+10)/4 = 7.
    expect(mean, 7.0);
  });

  test('P5-2g-2 step 采样点数、s 序列含端点、f=1 整道、net 可负', () {
    final rows = <List<int>>[
      for (var y = 0; y < 11; y++)
        <int>[100, 100, 100, 100, 100, 100, 100, 100, 100, 100],
    ];
    rows[0] = <int>[100, 100, 10, 10, 10, 10, 10, 10, 100, 100];
    rows[4] = <int>[100, 100, 20, 20, 20, 20, 20, 20, 100, 100];
    rows[8] = <int>[100, 100, 30, 30, 30, 30, 30, 30, 100, 100];
    final gray = Gray8Image(rows);
    final profile = sampleLaneDiagnosticProfile(
      gray,
      xLeft: 2,
      xRight: 8,
      centerlinePx: const <List<double>>[
        <double>[5, 0],
        <double>[5, 10],
      ],
      stepPx: 4,
      coreWidthFraction: 1.0,
      backgroundWindowPx: 1,
    );
    // arc=10, step=4 -> s=0,4,8 (endpoint 8 <= 10), 3 points.
    expect(profile.gray8Mean, <double>[10, 20, 30]);
    expect(profile.backgroundGray8Mean, <double>[100, 100, 100]);
    expect(profile.netGray8Mean, <double>[-90, -80, -70]);
    expect(profile.s0Px, 0.0);
    expect(profile.stepPx, 4.0);

    final exactEndpoint = sampleLaneDiagnosticProfile(
      gray,
      xLeft: 2,
      xRight: 8,
      centerlinePx: const <List<double>>[
        <double>[5, 0],
        <double>[5, 8],
      ],
      stepPx: 4,
      coreWidthFraction: 1.0,
      backgroundWindowPx: 1,
    );
    expect(exactEndpoint.gray8Mean.length, 3); // s=0,4,8 includes endpoint
    expect(exactEndpoint.netGray8Mean.last, -70);
  });

  test('P5-2g-2 f<1 以 xCenter 居中裁剪到核心列', () {
    final rows = <List<int>>[
      for (var y = 0; y < 11; y++)
        <int>[0, 100, 100, 20, 20, 20, 20, 100, 100, 100],
    ];
    final gray = Gray8Image(rows);
    final core = sampleLaneDiagnosticProfile(
      gray,
      xLeft: 0,
      xRight: 8,
      centerlinePx: const <List<double>>[
        <double>[4, 0],
        <double>[4, 10],
      ],
      stepPx: 4,
      coreWidthFraction: 0.5,
      backgroundWindowPx: 1,
    );
    // f*(right-left)=4, centered at 4 -> columns [2,6)=
    // 100,20,20,20 -> mean 40.
    expect(core.gray8Mean.first, 40.0);

    final full = sampleLaneDiagnosticProfile(
      gray,
      xLeft: 0,
      xRight: 8,
      centerlinePx: const <List<double>>[
        <double>[4, 0],
        <double>[4, 10],
      ],
      stepPx: 4,
      coreWidthFraction: 1.0,
      backgroundWindowPx: 1,
    );
    // full lane [0,8) = 0,100,100,20,20,20,20,100 -> mean 47.5.
    expect(full.gray8Mean.first, 47.5);
  });

  test('P5-2g-2 非法 step/fraction/空弧长抛错', () {
    final gray = Gray8Image(<List<int>>[
      List<int>.filled(10, 100),
    ]);
    const centerline = <List<double>>[
      <double>[5, 0],
      <double>[5, 10],
    ];
    expect(
      () => sampleLaneDiagnosticProfile(
        gray,
        xLeft: 2,
        xRight: 8,
        centerlinePx: centerline,
        stepPx: 0,
        coreWidthFraction: 1.0,
        backgroundWindowPx: 1,
      ),
      throwsArgumentError,
    );
    expect(
      () => sampleLaneDiagnosticProfile(
        gray,
        xLeft: 2,
        xRight: 8,
        centerlinePx: centerline,
        stepPx: 4,
        coreWidthFraction: 0,
        backgroundWindowPx: 1,
      ),
      throwsArgumentError,
    );
    expect(
      () => sampleLaneDiagnosticProfile(
        gray,
        xLeft: 2,
        xRight: 8,
        centerlinePx: const <List<double>>[
          <double>[5, 0],
          <double>[5, 0],
        ],
        stepPx: 4,
        coreWidthFraction: 1.0,
        backgroundWindowPx: 1,
      ),
      throwsArgumentError,
    );
    expect(
      () => sampleLaneDiagnosticProfile(
        gray,
        xLeft: 2,
        xRight: 8,
        centerlinePx: const <List<double>>[],
        stepPx: 4,
        coreWidthFraction: 1.0,
        backgroundWindowPx: 1,
      ),
      throwsArgumentError,
    );
  });

  test('P5-2g-2 Lane.fromJson：profile 齐全解析、全缺/null 兼容、部分缺失抛错', () {
    final lane = Lane(
      index: 1,
      xLeft: 0,
      xRight: 8,
      xCenter: 4,
      role: LaneRole.sample,
      sampleId: null,
      bandCount: 0,
      centerlinePx: const <List<double>>[
        <double>[4, 0],
        <double>[4, 8],
      ],
    );
    final nullJson = lane.toJson();
    expect(Lane.fromJson(nullJson).diagnosticProfile, isNull);
    final oldJson = Map<String, Object?>.from(nullJson)
      ..removeWhere((key, value) => key.startsWith('profile_'));
    expect(oldJson.length, 18);
    expect(Lane.fromJson(oldJson).diagnosticProfile, isNull);
    final partial = Map<String, Object?>.from(oldJson)
      ..['profile_s0_px'] = 0.0;
    expect(() => Lane.fromJson(partial), throwsFormatException);

    final withProfile = Lane.fromJson(<String, Object?>{
      ...oldJson,
      'profile_s0_px': 0.0,
      'profile_step_px': 4.0,
      'profile_gray8_mean': <double>[10, 20],
      'profile_background_gray8_mean': <double>[15, 25],
      'profile_net_gray8_mean': <double>[-5, -5],
    });
    expect(withProfile.diagnosticProfile, isNotNull);
    expect(withProfile.diagnosticProfile!.gray8Mean, <double>[10, 20]);
  });

  test('P5-2g-2 整数倍弧长包含末点且不越界', () {
    final gray = Gray8Image(<List<int>>[
      <int>[128, 128, 128, 128],
    ]);
    final profile = sampleLaneDiagnosticProfile(
      gray,
      xLeft: 0,
      xRight: 4,
      centerlinePx: const <List<double>>[
        <double>[2, 0],
        <double>[2, 0.3],
      ],
      stepPx: 0.1,
      coreWidthFraction: 1.0,
      backgroundWindowPx: 1,
    );
    // 0.3 / 0.1 在二进制浮点下可能略小于 3；必须得到 s=0,0.1,0.2,0.3 四点。
    expect(profile.gray8Mean, hasLength(4));
    expect(profile.stepPx, 0.1);
    expect((profile.gray8Mean.length - 1) * profile.stepPx, closeTo(0.3, 1e-12));
    expect(profile.gray8Mean.length * profile.stepPx, greaterThan(0.3));
  });

}
