import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/models/band.dart';
import 'package:gel_patrol/domain/models/calibration.dart';
import 'package:gel_patrol/domain/models/lane.dart';
import 'package:gel_patrol/domain/size_status_resolver.dart';

void main() {
  test('P5-2a 曲线：a 为截距、b 为负斜率，OLS 与 sizeAt 使用 log10(size)=a+b*rf', () {
    final points = <CalibrationPoint>[
      for (final (rf, log10Size) in <(double, double)>[
        (0.2, 2.6),
        (0.4, 2.2),
        (0.6, 1.8),
      ])
        CalibrationPoint(
          rf: rf,
          sizeValue: math.pow(10, log10Size).toDouble(),
          laneIndex: 1,
        ),
    ];
    final fitted = CalibrationCurve.fit(points, unit: 'bp')!;
    expect(fitted.fitStatus, FitStatus.valid);
    expect(fitted.a, closeTo(3.0, 1e-12), reason: 'a 是 Rf=0 的截距');
    expect(fitted.b, closeTo(-2.0, 1e-12), reason: 'b 是负斜率');
    expect(fitted.sizeAt(0.5), closeTo(100.0, 1e-9));
    expect(fitted.toJson()['curve_a_log10_size'], closeTo(3.0, 1e-12));
    expect(
      fitted.toJson()['curve_b_log10_size_per_rf'],
      closeTo(-2.0, 1e-12),
    );
    expect(fitted.unit, 'bp');
    expect(fitted.toJson().containsKey('unit'), isFalse);
  });

  test('P5-2a 曲线：b>=0 强制 fit_status=rejected，并可报告 CURVE_NON_MONOTONIC', () {
    final positive = CalibrationCurve.fit(
      const <CalibrationPoint>[
        CalibrationPoint(rf: 0.2, sizeValue: 100),
        CalibrationPoint(rf: 0.4, sizeValue: 200),
        CalibrationPoint(rf: 0.6, sizeValue: 400),
      ],
      unit: 'bp',
    )!;
    expect(positive.b, greaterThan(0));
    expect(positive.fitStatus, FitStatus.rejected);
    expect(positive.toJson()['fit_status'], 'rejected');
    expect(calibrationFitReasons(positive), <String>[
      kReasonCurveNonMonotonic,
    ]);

    final flat = CalibrationCurve.fit(
      const <CalibrationPoint>[
        CalibrationPoint(rf: 0.2, sizeValue: 100),
        CalibrationPoint(rf: 0.4, sizeValue: 100),
        CalibrationPoint(rf: 0.6, sizeValue: 100),
      ],
      unit: 'kda',
    )!;
    expect(flat.b, closeTo(0.0, 1e-12));
    expect(flat.fitStatus, FitStatus.rejected);
    expect(calibrationFitReasons(flat), contains(kReasonCurveNonMonotonic));

    final forgedValid = CalibrationCurve(
      a: 2.0,
      b: 0.25,
      r2: 0.99,
      nPoints: 5,
      unit: 'kDa',
      rfMin: 0.2,
      rfMax: 0.8,
      fitStatus: FitStatus.valid,
    );
    expect(forgedValid.b, greaterThan(0));
    expect(forgedValid.fitStatus, FitStatus.rejected);
    expect(forgedValid.unit, 'kda');

    final decision = SizeStatusResolver.resolveSizeStatusDetailed(
      isMarker: false,
      rf: 0.5,
      sizeValue: positive.sizeAt(0.5),
      curve: positive,
      frontSource: FrontSource.auto,
      rfBasisProvisional: false,
      r2Threshold: 0.95,
      extrapolationMarginRf: 0.05,
    );
    expect(decision.status, SizeStatus.notCalculable);
    expect(decision.reasons, contains(SizeStatusResolver.reasonFitInvalid));
  });

  test('P5-2a Band 分层：marker 带 marker_assigned/只写 marker_value_*；sample 带只写对应单位 size_*', () {
    Band marker({required String unit}) => Band(
      laneIndex: 1,
      yTop: 10,
      yBottom: 20,
      yCenter: 15,
      rf: 0.5,
      areaAu: 1000,
      peakHeight: 80,
      sizeValue: null,
      unit: unit,
      sizeStatus: SizeStatus.notApplicable,
      quantStatus: QuantStatus.notApplicable,
      relativePercent: null,
      markerKnownSize: 2000,
    );

    for (final unit in <String>['bp', 'kDa']) {
      final band = marker(unit: unit);
      expect(band.unit, anyOf('bp', 'kda'));
      expect(band.sizeStatus, SizeStatus.markerAssigned);
      expect(band.markerKnownSize, 2000);
      final json = band.toJson();
      expect(json['size_status'], 'marker_assigned');
      expect(json['size_bp'], isNull);
      expect(json['size_kda'], isNull);
      expect(json.containsKey('size_value'), isFalse);
      expect(json.containsKey('unit'), isFalse);
      expect(json.containsKey('marker_known_size'), isFalse);
      if (unit == 'bp') {
        expect(json['marker_value_bp'], 2000);
        expect(json['marker_value_kda'], isNull);
      } else {
        expect(json['marker_value_kda'], 2000);
        expect(json['marker_value_bp'], isNull);
        expect(sizeUnitForDisplay(band.unit), 'kDa');
      }
    }

    final sample = Band(
      laneIndex: 2,
      yTop: 10,
      yBottom: 20,
      yCenter: 15,
      rf: 0.5,
      areaAu: 2000,
      peakHeight: 90,
      sizeValue: 123.5,
      unit: 'kDa',
      sizeStatus: SizeStatus.provisional,
      quantStatus: QuantStatus.valid,
      relativePercent: 100,
    );
    expect(sample.unit, 'kda');
    expect(sample.sizeBp, isNull);
    expect(sample.sizeKda, 123.5);
    final json = sample.toJson();
    expect(json['size_bp'], isNull);
    expect(json['size_kda'], 123.5);
    expect(json['marker_value_bp'], isNull);
    expect(json['marker_value_kda'], isNull);
    expect(json['size_status'], 'provisional');
  });
}
