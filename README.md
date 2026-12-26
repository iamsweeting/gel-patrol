# GelPatrol

手机端电泳图谱自动分析系统的阶段二工程地基。当前仅含 Android Flutter 工程骨架、纯 Dart 领域模型、命名/版本/参数规则、假处理器、结果落盘器与单元测试；**没有真实图像处理、OpenCV、相机采集或业务 UI**。

## 当前可验证内容

```powershell
flutter pub get
flutter analyze
flutter test
```

- 算法基线 `0.1`，应用版本 `0.1.0+1`；阈值唯一来源为 [config/algorithm.yaml](config/algorithm.yaml)。
- `lib/domain/` 不依赖 Flutter 或原生库；`lib/processor/` 定义 `GelProcessor`、`FakeGelProcessor`、`ResultWriter`，并以 `BlankAnnotator` 写入 80×60 纯白占位 PNG。
- `FakeGelProcessor` 读取 [test/fixtures/fake_analysis.json](test/fixtures/fake_analysis.json)，仍真实走完 Rf → 标曲 → 大小 → 相对百分比 → 状态 → 落盘的链路；不是真实胶图的分析结果。
- 任务书与更新后数据规范的口径差异及阶段二范围，见两份规范顶部的“阶段二实施口径”说明。
