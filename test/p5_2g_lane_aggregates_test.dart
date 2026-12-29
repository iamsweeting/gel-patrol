import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/lane_aggregates.dart';
import 'package:gel_patrol/domain/models/band.dart';
import 'package:gel_patrol/domain/models/lane.dart';

Band _band({
  double? areaAu,
  double? rf = 0.5,
  RfStatus rfStatus = RfStatus.provisional,
}) => Band(
  laneIndex: 1,
  yTop: 0,
  yBottom: 1,
  yCenter: 0.5,
  rf: rf,
  rfStatus: rfStatus,
  areaAu: areaAu,
  peakHeight: 1,
  sizeValue: null,
  unit: 'bp',
  sizeStatus: SizeStatus.notCalculable,
  quantStatus: QuantStatus.valid,
  relativePercent: null,
);

Lane _lane({required int index, String? sampleId}) => Lane(
  index: index,
  xLeft: 0,
  xRight: 10,
  xCenter: 5,
  role: LaneRole.sample,
  sampleId: sampleId,
  bandCount: 0,
  centerlinePx: const <List<double>>[
    <double>[5, 0],
    <double>[5, 10],
  ],
);

void main() {
  test('P5-2g T1 LaneAggregates.of 空集/null/无效Rf 三分支', () {
    final empty = LaneAggregates.of(const <Band>[]);
    expect(empty.areaAu, 0.0);
    expect(empty.rfStart, isNull);
    expect(empty.rfEnd, isNull);

    final mixed = LaneAggregates.of(<Band>[
      _band(areaAu: 2.5, rf: 0.3, rfStatus: RfStatus.valid),
      _band(areaAu: null, rf: 0.7, rfStatus: RfStatus.provisional),
      _band(areaAu: 1.5, rf: 0.9, rfStatus: RfStatus.beforeOrigin),
    ]);
    expect(mixed.areaAu, 4.0);
    expect(mixed.rfStart, 0.3);
    expect(mixed.rfEnd, 0.7);

    final invalid = LaneAggregates.of(<Band>[
      _band(areaAu: null, rf: 0.2, rfStatus: RfStatus.beforeOrigin),
      _band(areaAu: null, rf: 0.8, rfStatus: RfStatus.beyondFront),
      _band(areaAu: null, rf: null, rfStatus: RfStatus.notCalculable),
    ]);
    expect(invalid.areaAu, 0.0);
    expect(invalid.rfStart, isNull);
    expect(invalid.rfEnd, isNull);
  });

  test('P5-2g T10 id_conflict：unassigned/sample_id=null、lane JSON 无 status_reasons、仅一条 ID_CONFLICT', () {
    final assigned = SampleIdAssigner.assignMissing(
      batchId: '20261228_B001',
      lanes: <Lane>[
        _lane(index: 1),
        _lane(index: 2, sampleId: 'B001-L01'),
      ],
    );
    final conflict = assigned[0];
    expect(conflict.sampleId, isNull);
    expect(conflict.sampleIdStatus, SampleIdStatus.unassigned);
    expect(conflict.statusReasons, contains('id_conflict'));
    expect(conflict.toJson().containsKey('status_reasons'), isFalse);

    final warnings = idConflictWarnings(assigned);
    expect(warnings, hasLength(1));
    expect(warnings.single['code'], 'ID_CONFLICT');
    expect(warnings.single['module'], 'lane');
    expect(warnings.single['severity'], 'warning');
    expect(warnings.single['lane_id'], conflict.laneId);
    expect(warnings.single['message'], contains('sample_id'));
  });
}
