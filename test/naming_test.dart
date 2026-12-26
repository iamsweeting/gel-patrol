import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/models/lane.dart';
import 'package:gel_patrol/domain/naming.dart';
import 'package:path/path.dart' as p;

import 'test_helpers.dart';

void main() {
  final capturedAt = DateTime(2026, 12, 27, 10, 15, 30);
  const base = 'P2026-01_S001_20261227_101530';

  test('RAW 文件名格式正确', () {
    final name = FileNaming.rawFileName(
      project: 'P2026-01',
      sampleId: 'S001',
      capturedAt: capturedAt,
    );
    expect(name, 'RAW_P2026-01_S001_20261227_101530.png');
    expect(
      FileNaming.baseName(
        project: 'P2026-01',
        sampleId: 'S001',
        capturedAt: capturedAt,
      ),
      base,
    );
  });

  test('project 含下划线时被替换为短横', () {
    expect(FileNaming.sanitizeSegment('P_2026'), 'P-2026');
    final name = FileNaming.rawFileName(
      project: 'P_2026',
      sampleId: 'S_001',
      capturedAt: capturedAt,
    );
    expect(name, 'RAW_P-2026_S-001_20261227_101530.png');
    expect(FileNaming.parse(name).project, 'P-2026');
  });

  test('sampleId 含空格与中文时被替换', () {
    expect(FileNaming.sanitizeSegment('样本 A（1）'), 'A-1');
    expect(FileNaming.sanitizeSegment('  S_001  '), 'S-001');
    final name = FileNaming.rawFileName(
      project: 'P2026-01',
      sampleId: '样本 A（1）',
      capturedAt: capturedAt,
    );
    expect(name, 'RAW_P2026-01_A-1_20261227_101530.png');
  });

  test('清洗后为空时抛 ArgumentError', () {
    expect(() => FileNaming.sanitizeSegment('  中文  '), throwsArgumentError);
    expect(() => FileNaming.sanitizeSegment('___'), throwsArgumentError);
    expect(() => FileNaming.sanitizeSegment('..'), throwsArgumentError);
  });

  test('ANNOT/DATA/REPORT 命名包含 v 与 r 字段', () {
    expect(
      FileNaming.annotatedFileName(base, major: 0, minor: 1, revision: 7),
      'ANNOT_${base}_v0.1_r0007.png',
    );
    expect(
      FileNaming.dataFileName(
        base,
        major: 0,
        minor: 1,
        revision: 7,
        extension: 'json',
      ),
      'DATA_${base}_v0.1_r0007.json',
    );
    expect(
      FileNaming.dataFileName(
        base,
        major: 0,
        minor: 1,
        revision: 7,
        extension: 'csv',
      ),
      'DATA_${base}_v0.1_r0007.csv',
    );
    expect(
      FileNaming.reportFileName(base, major: 0, minor: 1, revision: 7),
      'REPORT_${base}_v0.1_r0007.pdf',
    );
  });

  test('生成的每个名字都能被 parse 原样还原', () {
    final raw = FileNaming.rawFileName(
      project: 'P2026-01',
      sampleId: 'S001',
      capturedAt: capturedAt,
    );
    final parsedRaw = FileNaming.parse(raw);
    expect(parsedRaw.kind, ArtifactKind.raw);
    expect(parsedRaw.base, base);
    expect(parsedRaw.project, 'P2026-01');
    expect(parsedRaw.rawSampleId, 'S001');
    expect(parsedRaw.capturedAt, capturedAt);

    final names = <ArtifactKind, String>{
      ArtifactKind.annot: FileNaming.annotatedFileName(
        base,
        major: 0,
        minor: 1,
        revision: 12,
      ),
      ArtifactKind.dataJson: FileNaming.dataFileName(
        base,
        major: 0,
        minor: 1,
        revision: 12,
        extension: 'json',
      ),
      ArtifactKind.dataCsv: FileNaming.dataFileName(
        base,
        major: 0,
        minor: 1,
        revision: 12,
        extension: 'csv',
      ),
      ArtifactKind.report: FileNaming.reportFileName(
        base,
        major: 0,
        minor: 1,
        revision: 12,
      ),
    };
    for (final entry in names.entries) {
      final parsed = FileNaming.parse(entry.value);
      expect(parsed.kind, entry.key);
      expect(parsed.base, base);
      expect(parsed.major, 0);
      expect(parsed.minor, 1);
      expect(parsed.revision, 12);
      expect(parsed.project, 'P2026-01');
      expect(parsed.rawSampleId, 'S001');
      expect(parsed.capturedAt, capturedAt);
    }
  });

  test('parse 拒绝不符合格式的文件名', () {
    final bad = <String>[
      'RAW_P2026-01_S001_20261227_10153.png',
      'RAW_p2026-01_S001_20261227_101530.PNG',
      'DATA_${base}_v0.1_r001.json',
      'DATA_${base}_v0.1_r0001.txt',
      'ANNOT_${base}_v0.1_r0001.jpg',
      'REPORT_${base}_v0_1_r0001.pdf',
      'RAW_${base}_20261340_250000.png',
      'unknown.png',
    ];
    for (final name in bad) {
      expect(() => FileNaming.parse(name), throwsFormatException, reason: name);
      expect(FileNaming.tryParse(name), isNull, reason: name);
    }
  });

  test('revision 到 9999 后抛异常', () {
    expect(FileNaming.revisionLabel(9999), 'r9999');
    expect(() => FileNaming.revisionLabel(10000), throwsArgumentError);
    expect(() => FileNaming.revisionLabel(0), throwsArgumentError);
    expect(
      () => FileNaming.nextRevision(
        base: base,
        major: 0,
        minor: 1,
        existingFileNames: <String>[
          FileNaming.annotatedFileName(
            base,
            major: 0,
            minor: 1,
            revision: 9999,
          ),
        ],
      ),
      throwsArgumentError,
    );
  });

  test('RAW 已存在时拒绝写入', () async {
    final dir = Directory.systemTemp.createTempSync('gel_patrol_raw_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final name = FileNaming.rawFileName(
      project: 'P2026-01',
      sampleId: 'S001',
      capturedAt: capturedAt,
    );
    final raw = File(p.join(dir.path, name));
    await raw.writeAsString('original bytes');
    expect(
      () => FileNaming.ensureRawWritable(
        rawDirectory: dir.path,
        rawFileName: name,
      ),
      throwsA(isA<FileSystemException>()),
    );
    expect(await raw.readAsString(), 'original bytes');
  });

  test('ANNOT 已存在时 revision 自增到 r0001', () {
    // r0000 is treated as an existing reserved slot; the next generated
    // revision is r0001. A real existing r0001 advances to r0002.
    final r0 = 'ANNOT_${base}_v0.1_r0000.png';
    expect(
      FileNaming.nextRevisionedFileName(
        kind: ArtifactKind.annot,
        base: base,
        major: 0,
        minor: 1,
        existingFileNames: <String>[r0],
      ),
      'ANNOT_${base}_v0.1_r0001.png',
    );
    final r1 = 'ANNOT_${base}_v0.1_r0001.png';
    final data1 = FileNaming.dataFileName(
      base,
      major: 0,
      minor: 1,
      revision: 1,
      extension: 'json',
    );
    expect(
      FileNaming.nextRevision(
        base: base,
        major: 0,
        minor: 1,
        existingFileNames: <String>[r1, data1],
      ),
      2,
    );
    // Another algorithm version has an independent revision chain.
    expect(
      FileNaming.nextRevision(
        base: base,
        major: 0,
        minor: 2,
        existingFileNames: <String>[r1, data1],
      ),
      1,
    );
  });

  test('同一 sampleId 在同图内重复时 detectLanes 报错', () async {
    final appHome = await tempAppHome();
    final processor = fakeProcessor(appHome);
    final rawPath = rawPathForTest(appHome);
    final gel = await processor.load(rawPath);
    final rectified = await processor.rectify(gel);
    final invalid = LaneAssignment(
      roles: const <LaneRole>[
        LaneRole.marker,
        LaneRole.sample,
        LaneRole.sample,
      ],
      sampleIds: const <int, String>{2: 'SAME', 3: 'SAME'},
    );
    await expectLater(
      processor.detectLanes(rectified, invalid),
      throwsArgumentError,
    );
  });

  test('时间戳只接受 yyyyMMdd_HHmmss', () {
    expect(FileNaming.timestamp(capturedAt), '20261227_101530');
    expect(FileNaming.parseTimestamp('20261227_101530'), capturedAt);
    final bad = <String>[
      '2026-12-27_10-15-30',
      '20261227_1015',
      '20261227_250000',
      '20261327_120000',
      '20260230_120000',
    ];
    for (final value in bad) {
      expect(
        () => FileNaming.parseTimestamp(value),
        throwsFormatException,
        reason: value,
      );
    }
  });
}
