import 'package:flutter_test/flutter_test.dart';
import 'package:gel_patrol/domain/jcs.dart';
import 'package:gel_patrol/domain/params.dart';
import 'package:gel_patrol/domain/parameters_snapshot.dart';

void main() {
  test('P5-2k JCS：键按 UTF-8 字节排序、插入顺序无关', () {
    final a = <String, Object?>{
      '😀': 1,
      '\uE000': 2,
      'a': 3,
      'A': 4,
    };
    final b = <String, Object?>{'A': 4, 'a': 3, '\uE000': 2, '😀': 1};
    expect(canonicalizeJcs(a), '{"A":4,"a":3,"\uE000":2,"😀":1}');
    expect(canonicalizeJcs(a), canonicalizeJcs(b));
    expect(jcsSha256(a), jcsSha256(b));
  });

  test('P5-2o JCS：对象键按 UTF-8 字节排序（RFC 8785），区别于 UTF-16 码元序', () {
    final a = <String, Object?>{'😀': 1, '\uE000': 2};
    final b = <String, Object?>{'\uE000': 2, '😀': 1};
    expect(canonicalizeJcs(a), '{"\uE000":2,"😀":1}');
    expect(canonicalizeJcs(a), canonicalizeJcs(b));
    expect(jcsSha256(a), jcsSha256(b));
  });

  test('P5-2k JCS：ECMAScript number 表示（1.0/-0/指数/整数）', () {
    expect(
      canonicalizeJcs(<String, Object?>{
        'one': 1.0,
        'zero': -0.0,
        'small': 1e-7,
        'tiny': 1e-6,
        'big': 1e20,
        'huge': 1e21,
        'neg': -1.5e-7,
      }),
      '{"big":100000000000000000000,"huge":1e+21,"neg":-1.5e-7,'
      '"one":1,"small":1e-7,"tiny":0.000001,"zero":0}',
    );
    expect(() => canonicalizeJcs(double.nan), throwsFormatException);
    expect(() => canonicalizeJcs(double.infinity), throwsFormatException);
  });

  test('P5-2k JCS：字符串控制字符/引号/反斜杠/U+2028/U+2029', () {
    final value = <String, Object?>{
      'k': '\u0001"\\\u2028\u2029€',
    };
    expect(
      canonicalizeJcs(value),
      '{"k":"\\u0001\\"\\\\\\u2028\\u2029€"}',
    );
  });

  test('P5-2k config_sha256 是 parsed YAML JCS 的 64 位 SHA-256', () {
    final params = AnalysisParams.loadFromFile('config/algorithm.yaml');
    expect(params.configSha256, hasLength(64));
    expect(params.configSha256, matches(RegExp(r'^[0-9a-f]{64}$')));
    expect(params.configSha256, jcsSha256(params.toCanonicalMap()));
    expect(params.configSha256, isNot(contains('b500ae5f3b2e833d')));
  });

  test('P5-2k parameters_snapshot 与 parameters_snapshot_sha256 共享构造', () {
    final params = AnalysisParams.loadFromFile('config/algorithm.yaml');
    final snapshot = buildParametersSnapshot(params);
    expect(snapshot['algorithm_version'], params.algoVersion);
    expect(snapshot['config_sha256'], params.configSha256);
    expect(snapshot['ladder_library_sha256'], hasLength(64));
    expect((snapshot['parameters'] as Map).length, params.params.length);
    expect(parametersSnapshotSha256(snapshot), jcsSha256(snapshot));
    expect(parametersSnapshotSha256(snapshot), hasLength(64));
  });
}
