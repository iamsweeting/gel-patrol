import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/manifest.dart';
import 'package:gel_patrol/domain/models/lane.dart';
import 'package:gel_patrol/processor/gel_processor.dart';

import 'test_helpers.dart';

const String batchId = '20261227_B001';

Lane laneAt(int index, {required LaneRole role, String? sampleId}) => Lane(
  index: index,
  xLeft: index * 100.0,
  xRight: index * 100.0 + 80,
  xCenter: index * 100.0 + 40,
  role: role,
  sampleId: sampleId,
  bandCount: 0,
  centerlinePx: <List<double>>[
    <double>[index * 100.0 + 40, 0],
    <double>[index * 100.0 + 40, 100],
  ],
);

void main() {
  test('自动编号形如 B001-L02', () {
    expect(
      SampleIdAssigner.autoSampleId(batchId: batchId, laneIndex: 2),
      'B001-L02',
    );
    expect(
      SampleIdAssigner.autoSampleId(batchId: batchId, laneIndex: 100),
      'B001-L100',
    );
    expect(
      () => SampleIdAssigner.autoSampleId(batchId: batchId, laneIndex: 0),
      throwsArgumentError,
    );
  });

  test('marker 道不生成编号且 status 为 not_applicable', () {
    final lanes = <Lane>[
      laneAt(1, role: LaneRole.marker),
      laneAt(2, role: LaneRole.sample),
    ];
    final assigned = SampleIdAssigner.assignMissing(
      batchId: batchId,
      lanes: lanes,
    );
    final marker = assigned.first;
    expect(marker.role, LaneRole.marker);
    expect(marker.sampleId, isNull);
    expect(marker.sampleIdSource, SampleIdSource.none);
    expect(marker.sampleIdStatus, SampleIdStatus.notApplicable);
    expect(assigned[1].sampleId, 'B001-L02');
  });

  test('序号按全图含 marker 道从左到右计数', () {
    final lanes = <Lane>[
      laneAt(1, role: LaneRole.marker),
      laneAt(2, role: LaneRole.sample),
      laneAt(3, role: LaneRole.marker),
      laneAt(4, role: LaneRole.sample),
    ];
    final assigned = SampleIdAssigner.assignMissing(
      batchId: batchId,
      lanes: lanes,
    );
    expect(assigned[1].sampleId, 'B001-L02');
    expect(assigned[3].sampleId, 'B001-L04');
    expect(assigned[0].sampleId, isNull);
    expect(assigned[2].sampleId, isNull);
    expect(assigned[1].sampleIdSource, SampleIdSource.auto);
    expect(assigned[1].sampleIdStatus, SampleIdStatus.assigned);
  });

  test('同一张图重复分析编号不变（幂等）', () {
    final lanes = <Lane>[
      laneAt(1, role: LaneRole.marker),
      laneAt(2, role: LaneRole.sample),
      laneAt(3, role: LaneRole.sample),
    ];
    final first = SampleIdAssigner.assignMissing(
      batchId: batchId,
      lanes: lanes,
    );
    final second = SampleIdAssigner.assignMissing(
      batchId: batchId,
      lanes: lanes,
    );
    final again = SampleIdAssigner.assignMissing(
      batchId: batchId,
      lanes: first,
    );
    expect(first.map((lane) => lane.sampleId).toList(), <String?>[
      null,
      'B001-L02',
      'B001-L03',
    ]);
    expect(
      second.map((lane) => lane.sampleId).toList(),
      first.map((lane) => lane.sampleId).toList(),
    );
    expect(
      again.map((lane) => lane.sampleId).toList(),
      first.map((lane) => lane.sampleId).toList(),
    );
    expect(again[1].sampleIdSource, SampleIdSource.auto);
  });

  test('编号冲突时保持 unassigned 且不覆盖已有绑定', () {
    final manualHolder = laneAt(2, role: LaneRole.sample, sampleId: 'B001-L03');
    final lanes = <Lane>[
      laneAt(1, role: LaneRole.marker),
      manualHolder,
      laneAt(3, role: LaneRole.sample),
    ];
    final assigned = SampleIdAssigner.assignMissing(
      batchId: batchId,
      lanes: lanes,
    );
    expect(assigned[1].sampleId, 'B001-L03');
    expect(assigned[1].sampleIdSource, SampleIdSource.manual);
    expect(assigned[2].sampleId, isNull);
    expect(assigned[2].sampleIdStatus, SampleIdStatus.unassigned);
    expect(assigned[2].sampleIdSource, SampleIdSource.none);
    expect(assigned[2].statusReasons, contains('id_conflict'));
    expect(assigned[2].sampleId, isNot('B001-L04'));
  });

  test('自动编号来源只记 DATA JSON 的 sample_id_source，manifest 不再有 notes', () async {
    final appHome = await tempAppHome();
    final rawPath = rawPathForTest(appHome);
    final processor = fakeProcessor(appHome);
    final run = await processor.analyze(
      rawPath: rawPath,
      params: calibratedParams(),
      assignment: LaneAssignment(
        roles: const <LaneRole>[
          LaneRole.marker,
          LaneRole.sample,
          LaneRole.sample,
        ],
      ),
      meta: SampleMeta(project: 'P2026-01', operator: 'op001', batch: batchId),
    );
    expect(run.lanes.map((lane) => lane.sampleId).toList(), <String?>[
      null,
      'B001-L02',
      'B001-L03',
    ]);
    expect(run.lanes[1].sampleIdSource, SampleIdSource.auto);
    expect(run.lanes[2].sampleIdSource, SampleIdSource.auto);
    final jsonLanes = (run.toJson()['lanes'] as List<Object?>)
        .cast<Map<String, Object?>>();
    expect(jsonLanes[1]['sample_id_source'], 'auto');
    expect(jsonLanes[2]['sample_id_source'], 'auto');
    expect(jsonLanes[0]['sample_id_source'], 'none');
    final rows = ManifestProjector.rowsFor(run);
    expect(rows.length, 1 + 3); // run + lane rows (header is not a row object)
    expect(kManifestColumns, isNot(contains('notes')));
    final manifest = await File(
      '${appHome.path}/P2026-01/$batchId/manifest.csv',
    ).readAsString();
    expect(manifest, isNot(contains('id_src')));
    expect(manifest, isNot(contains('notes')));
  });

  test('统计默认排除 unassigned', () {
    final unassigned = laneAt(2, role: LaneRole.sample);
    final manual = laneAt(3, role: LaneRole.sample, sampleId: 'S-MANUAL');
    final auto = SampleIdAssigner.assignMissing(
      batchId: batchId,
      lanes: <Lane>[
        laneAt(1, role: LaneRole.marker),
        laneAt(2, role: LaneRole.sample),
      ],
    )[1];
    expect(SampleIdAssigner.eligibleForDefaultStatistics(unassigned), isFalse);
    // Updated data spec: auto ids are excluded from default aggregation too.
    expect(SampleIdAssigner.eligibleForDefaultStatistics(auto), isFalse);
    expect(
      SampleIdAssigner.eligibleForStatistics(auto, includeAuto: true),
      isTrue,
    );
    expect(SampleIdAssigner.eligibleForDefaultStatistics(manual), isTrue);
    final confirmedAuto = SampleIdAssigner.confirmAutoId(auto);
    expect(confirmedAuto.sampleId, auto.sampleId);
    expect(confirmedAuto.sampleIdSource, SampleIdSource.manual);
    expect(
      SampleIdAssigner.eligibleForDefaultStatistics(confirmedAuto),
      isTrue,
    );
  });

  test('批次代码非法字符时加载抛异常', () {
    expect(
      () =>
          SampleIdAssigner.autoSampleId(batchId: '20261227_B-01', laneIndex: 2),
      throwsArgumentError,
    );
    expect(
      () => SampleIdAssigner.batchCode('20261227_B001999999'),
      throwsArgumentError,
    );
    expect(() => SampleIdAssigner.batchCode('bad'), throwsArgumentError);
    expect(
      () => SampleMeta(project: 'P', operator: 'op', batch: '20261227_B-01'),
      throwsArgumentError,
    );
  });
}
