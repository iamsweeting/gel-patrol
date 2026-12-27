@Timeout(Duration(minutes: 2))
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/processor/image_io.dart';
import 'package:image/image.dart' as img;

import 'p1_helpers.dart';

Future<String> writeRawBytes(Directory dir, String name, List<int> bytes) async {
  final file = File('${dir.path}${Platform.pathSeparator}$name');
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}

Future<Directory> tempDir() async {
  final dir = await Directory.systemTemp.createTemp('gel_patrol_p1_');
  addTearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });
  return dir;
}

void main() {
  final params = fixtureParams();

  group('5 张真实图 loadRaw / toGray8', () {
    const expectedSizes = <String, List<int>>{
      l01: <int>[1455, 1738],
      l02: <int>[850, 483],
      l03: <int>[574, 626],
      l04: <int>[400, 300],
      l05: <int>[594, 755],
    };

    for (final name in allFixtureRawNames) {
      test('$name：解码尺寸、SHA-256 与原始字节一致', () async {
        final raw = await loadRaw(rawFixturePath(name));
        final original = await File(rawFixturePath(name)).readAsBytes();
        expect(raw.width, expectedSizes[name]![0]);
        expect(raw.height, expectedSizes[name]![1]);
        expect(raw.channels, anyOf(1, 3, 4));
        expect(raw.bitsPerChannel, 8);
        expect(raw.sha256, sha256.convert(original).toString());
        expect(raw.sha256, matches(RegExp(r'^[0-9a-f]{64}$')));
        expect(raw.bytes, original);

        final gray = toGray8(raw, params);
        expect(gray.width, raw.width);
        expect(gray.height, raw.height);
        expect(gray.rows.length, raw.height);
        for (final row in gray.rows) {
          expect(row.length, raw.width);
        }
        expect(gray.sourceRgb, isNotNull);
        expect(gray.sourceRgb!.width, raw.width);
        expect(gray.sourceRgb!.bytes.length, raw.width * raw.height * 3);
        // RAW is read-only: analyzing never changes a byte of the fixture.
        expect(await File(rawFixturePath(name)).readAsBytes(), original);
      });
    }
  });

  test('灰度化按 yaml 权重加权并 round', () async {
    final dir = await tempDir();
    final image = img.Image(width: 4, height: 1, numChannels: 3);
    image.setPixelRgb(0, 0, 255, 0, 0);
    image.setPixelRgb(1, 0, 0, 255, 0);
    image.setPixelRgb(2, 0, 0, 0, 255);
    image.setPixelRgb(3, 0, 255, 255, 255);
    final path = await writeRawBytes(
      dir,
      'RAW_GT-LAB_T01_20261227_110000.png',
      img.encodePng(image),
    );
    final raw = await loadRaw(path);
    final gray = toGray8(raw, params);
    // 0.299*255=76.245 -> 76; 0.587*255=149.685 -> 150;
    // 0.114*255=29.07 -> 29; white -> 255.
    expect(gray.rows[0], <int>[76, 150, 29, 255]);
  });

  test('灰度化权重来自配置而非代码常量', () async {
    final dir = await tempDir();
    final image = img.Image(width: 2, height: 1, numChannels: 3);
    image.setPixelRgb(0, 0, 200, 100, 0);
    image.setPixelRgb(1, 0, 10, 20, 30);
    final path = await writeRawBytes(
      dir,
      'RAW_GT-LAB_T02_20261227_110000.png',
      img.encodePng(image),
    );
    final custom = paramsWithReplacement(
      'value: [0.299, 0.587, 0.114]',
      'value: [0.5, 0.25, 0.25]',
    );
    final gray = toGray8(await loadRaw(path), custom);
    // 0.5*10 + 0.25*20 + 0.25*30 = 17.5 -> round half away from zero = 18.
    expect(gray.rows[0], <int>[125, 18]);
  });

  test('alpha 先丢弃，只对 RGB 加权', () async {
    final dir = await tempDir();
    final image = img.Image(width: 2, height: 1, numChannels: 4);
    image.setPixelRgba(0, 0, 255, 0, 0, 0);
    image.setPixelRgba(1, 0, 0, 0, 255, 255);
    final path = await writeRawBytes(
      dir,
      'RAW_GT-LAB_T03_20261227_110000.png',
      img.encodePng(image),
    );
    final raw = await loadRaw(path);
    expect(raw.channels, 4);
    final gray = toGray8(raw, params);
    // Alpha (0 in the first pixel) must not premultiply or darken RGB.
    expect(gray.rows[0], <int>[76, 29]);
  });

  test('单通道灰度图直接使用，不重复加权', () async {
    final dir = await tempDir();
    final image = img.Image(width: 3, height: 1, numChannels: 1);
    image.setPixelR(0, 0, 0);
    image.setPixelR(1, 0, 128);
    image.setPixelR(2, 0, 255);
    final path = await writeRawBytes(
      dir,
      'RAW_GT-LAB_T04_20261227_110000.png',
      img.encodePng(image),
    );
    final raw = await loadRaw(path);
    expect(raw.channels, 1);
    final gray = toGray8(raw, params);
    expect(gray.rows[0], <int>[0, 128, 255]);
  });

  test('16-bit PNG：loadRaw 报告 16 位，toGray8 抛 UnsupportedBitDepth', () async {
    final dir = await tempDir();
    final image = img.Image(
      width: 2,
      height: 1,
      numChannels: 1,
      format: img.Format.uint16,
    );
    image.setPixelR(0, 0, 0);
    image.setPixelR(1, 0, 65535);
    final path = await writeRawBytes(
      dir,
      'RAW_GT-LAB_T05_20261227_110000.png',
      img.encodePng(image),
    );
    final raw = await loadRaw(path);
    expect(raw.bitsPerChannel, 16);
    expect(() => toGray8(raw, params), throwsA(isA<UnsupportedBitDepth>()));
  });

  test('解码失败抛 ImageDecodeError 且不产生任何产物文件', () async {
    final dir = await tempDir();
    final path = await writeRawBytes(
      dir,
      'RAW_GT-LAB_T06_20261227_110000.png',
      <int>[1, 2, 3, 4, 5, 6, 7, 8],
    );
    final before = await dir.list().map((e) => e.path).toList();
    await expectLater(loadRaw(path), throwsA(isA<ImageDecodeError>()));
    final after = await dir.list().map((e) => e.path).toList();
    expect(after, before);
    expect(after, hasLength(1));
  });

  test('非 RAW 前缀或非法时间戳/扩展名被拒绝', () async {
    final dir = await tempDir();
    final png = img.encodePng(img.Image(width: 1, height: 1, numChannels: 3));
    for (final name in <String>[
      'NOTRAW_GT-LAB_T07_20261227_110000.png',
      'RAW_GT-LAB_T07_20261399_110000.png',
      'RAW_GT-LAB_T07_notatimestamp.png',
      'RAW_GT-LAB_T07_20261227_110000.bmp',
    ]) {
      final path = await writeRawBytes(dir, name, png);
      await expectLater(
        loadRaw(path),
        throwsA(isA<ImageDecodeError>()),
        reason: name,
      );
    }
    await expectLater(
      loadRaw('${dir.path}${Platform.pathSeparator}missing.png'),
      throwsA(isA<ImageDecodeError>()),
    );
  });

  test('LoadedRaw 解密结果未修改调用方传入的字节缓冲', () async {
    final raw = await loadRaw(rawFixturePath(l02));
    final snapshot = Uint8List.fromList(raw.bytes);
    toGray8(raw, params);
    expect(raw.bytes, snapshot);
  });
}
