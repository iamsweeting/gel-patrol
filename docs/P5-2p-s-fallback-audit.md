# P5-2p s_* 缺省回退到 rectified y 像素审计（只读）

- 基线：`9131829c7e10726d4ecf2fada141bbaffbba5227`（P5-2o）
- 日期：2026-01-02
- 性质：只读核查；未修改代码、测试、YAML、CSV、manifest 或 schema。
- 关联任务：P5-2p 准备；本报告是否入库需用户批准。

## 1. 结论摘要

正常 `analyze` 路径（真实 `DartGelProcessor` 与 `FakeGelProcessor`）都会在检测后调用
`projectBandsArc`，把 `centerSPx`、`integrationStartSPx`、`integrationEndSPx`、
`migrationDistancePx` 写成中心线累计弧长投影。但以下路径仍会绕过投影：

- `Band` 构造函数缺省 `centerSPx` / `integrationStartSPx` / `integrationEndSPx` 时直接使用
  `yCenter` / `yTop` / `yBottom`；
- `Band.fromJson` 缺少对应 `*_s_px` 字段时把 null 交给构造函数，从而得到上述 y 回退；
- 公开 `DartGelProcessor.detectBands` / `FakeGelProcessor.detectBands` 与底层
  `lib/processor/bands.dart:22` 的 `detectBands` 不调用 `projectBandsArc`；
- 直接构造 `Band` 的调用方（含测试）同样会使用 y 回退。

`migrationDistancePx` 没有 y 回退：它是可空字段，缺省/旧 JSON 缺失时为 `null`。
当前八图正常流程中四个 s 字段均已被 `projectBandsArc` 覆盖，所以本批既有 CSV、manifest、
DATA JSON、canonical hash、Rf 与 stdout 不受该回退影响。风险集中在旧 JSON 重新序列化、
公开检测 API、手动构造 Band 以及未来新增下游。

## 2. 代码证据

### 2.1 Band 构造函数的 s 缺省

`lib/domain/models/band.dart`：

- `:139` `centerSPx = centerSPx ?? yCenter`
- `:144` `integrationStartSPx = integrationStartSPx ?? yTop`
- `:145` `integrationEndSPx = integrationEndSPx ?? yBottom`
- `:178` `final double? migrationDistancePx;`（无 y 回退；缺省/旧 JSON 缺失时为 null）
- `:294-299` `toJson()` 写出 `center_s_px`、`migration_distance_px`、
  `integration_start_s_px`、`integration_end_s_px`。

`centerSPx`、`integrationStartSPx`、`integrationEndSPx` 当前都是非空 `double`，所以
构造函数没有 null 状态可直接表达“缺弧长”。

### 2.2 Band.fromJson 的旧 JSON 路径

`lib/domain/models/band.dart:371-378`：

```dart
centerSPx: (json['center_s_px'] as num?)?.toDouble(),
migrationDistancePx: (json['migration_distance_px'] as num?)?.toDouble(),
...
integrationStartSPx: (json['integration_start_s_px'] as num?)?.toDouble(),
integrationEndSPx: (json['integration_end_s_px'] as num?)?.toDouble(),
```

缺键时这些表达式得到 null，随后 `Band` 构造函数按 2.1 回退到 y 像素；没有来源标记，
没有缺键告警或 `FormatException`。`AnalysisRun.fromJson` 在
`lib/domain/models/analysis_run.dart:256` 直接 `rawBands.map(Band.fromJson)`，之后不调用
`projectBandsArc`，因此旧 JSON 读入内存后会带上 y 回退值；若再次 `toJson`，会把这些 y 值
作为 `*_s_px` 字段写回（旧 JSON 中原本没有的 s 键被补出，值等于 y）。

### 2.3 projectBandsArc 的调用与绕过路径

- `lib/domain/arc_projection.dart:59` `Band projectBandArc(Band band, Lane lane)`；
  `:66` `centerS = arcAtY(band.yCenter)`；`:69` `migrationDistance`；`:89-90` start/end；
  `:103-109` `copyWith` 写回四个字段。
- 真实分析：`lib/processor/dart_gel_processor.dart:635` 在 `assignStableBandIds` 之后、
  标定/最终 bands 之前调用 `projectBandsArc`。
- fake 分析：`lib/processor/fake_gel_processor.dart:236` 同样调用。
- 绕过路径：
  - `DartGelProcessor.detectBands`（`dart_gel_processor.dart:290`）返回检测阶段 Band，
    没有调用 `projectBandsArc`；
  - `FakeGelProcessor.detectBands`（`fake_gel_processor.dart:146`）同样不投影；
  - `lib/processor/bands.dart:22` 底层 `detectBands` 返回的 Band 未设置 s 字段；
  - `Band(...)` 直接构造、`Band.fromJson` 读取无 s 字段的旧 JSON；
  - `AnalysisRun.fromJson` 读入旧 bands 后不投影。

### 2.4 下游 s_* 消费者（`git grep` 全仓 lib 结果）

- `centerSPx`：
  - `lib/domain/calibration_builder.dart:151`：锚点排序的第二键（lane 之后、
    `bandId` 之前）。
  - `lib/domain/quant.dart:296`：`compareMainBandCandidates` 的第三级决胜（面积、
    peakHeight 之后，`bandId` 之前）。
  - `Band.toJson`（`band.dart:294`）导出。
- `integrationStartSPx` / `integrationEndSPx`：仅 `Band.toJson` 导出与测试引用；当前
  lib 中没有其它算法消费（`quant.areaAu` 使用 y 像素积分区间，不用 s）。
- `migrationDistancePx`：仅 `Band.toJson` 导出；当前 lib 中无其它消费者。
- `profile.dart`：不直接读这四个 s 字段；使用 y 行剖面。
- `result_writer.dart` / manifest：不读 s 字段；DATA CSV 无 s 列。
- PDF / ANNOT：当前 lib 中无直接读取这四个字段的代码；若未来显示，需自行决定缺失提示。
- Rf：`projectBandArc` 内用 `centerS` 与 origin/front 计算并写回 `Band.rf`；`Band.rf`
  本身是独立存储字段。旧 JSON 缺 s 时，`Band.fromJson` 不会重算已有 `rf`，但公开
  `DartGelProcessor.detectBands` 的 y-only `rf` 赋值是另一条绕过风险（`:316-322`），
  本次未改。若下游以 y 回退的 `centerSPx` 排序，可能影响校准锚点顺序或主带平局，
  但不会直接改写已存的 Rf 数值。

### 2.5 现有测试覆盖

- 已有：`test/p5_2b1_arc_ids_test.dart:117-139` 用非竖直中心线验证 `centerSPx`/
  `migrationDistancePx`/`integrationStartSPx`/`integrationEndSPx` 来自弧长投影而非
  y 直减（`:121` 注释）；`test/fixture_regression_test.dart:599-613` 验证八图 JSON
  字段等于内存 Band；`test/schema_test.dart:494-497` 只断言数值类型。
- **缺口**：全仓测试中没有删除 `center_s_px`/`integration_start_s_px`/
  `integration_end_s_px`/`migration_distance_px` 后用 `Band.fromJson` 读取的用例；
  没有测试“旧 JSON 无 s 字段”的回退/来源行为，也没有测试重新 `toJson` 的字段补齐。
- `test/p5_2b2_calibration_test.dart:208-210` 等构造测试显式给了 s 值；`quant_test.dart`
  的 Band helper 显式给 `centerSPx`。这些不能覆盖缺字段路径。

### 2.6 对现有输出/哈希/CSV/manifest/Rf 的影响

- 真实/fake `analyze` 的八个夹具：投影在序列化前已覆盖四个字段，因此本批未改的
  现有 CSV、manifest、DATA JSON、五图四块 canonical hash、Rf、stdout 不受影响。
- 旧 JSON 缺 s 字段：`Band.fromJson` 回退后再次 `toJson` 会补出 s 字段（值为 y）；
  该旧文档的 DATA JSON 字节/bands hash 会改变。`AnalysisRun.fromJson` 不会自动
  `projectBandsArc`，因此这种内存模型中的 `centerSPx` 也可能参与排序/平局。
- 直接构造/公开 `detectBands` 返回的 Band：当前 s 字段回退为 y；若下游把它当弧长，
  锚点排序、主带平局或导出显示可能误用。当前八图正常 analyze 路径不会发生。
- CSV/manifest 没有 s 列，因此即使 s 回退变化也不会直接改这两类文件；Rf/area 数值
  只在调用方重新用 `centerSPx` 或 y-only `rf` 路径时才可能受影响。

## 3. 两种候选方案影响评估（均未实施）

### 方案一：保留像素回退，但显式标记来源

例如新增 `ArcValueSource`（`projected` / `legacyPixelFallback` / `missing`）或
`arcValuesFromPixels` 诊断字段，在构造/反序列化/`projectBandArc` 中设置。

- **若仅内存字段、不序列化**：DATA JSON 键集合不变、schema 2.0 不变、CSV/manifest
  不变、五图 T5 hash 不变；UI/日志/未来 PDF/ANNOT 可提示来源，但旧 DATA 文件本身
  无法审计来源（只能读取时推断）。
- **若写入 DATA JSON**：新增 band 字段会改变五图 `bands` canonical hash（以及八图
  bands 块；当前 T5 五图需重算/更新，按规范通常要单独批准黄金值），也会触碰
  §5.7 键集合/schema 审查；CSV/manifest 列序仍不变（无 s 列），但 schema_version
  是否仍 2.0 需用户裁决。需同步修改 `Band` 构造/fromJson/copyWith、T5 五图 bands
  golden、fixture_regression 的 band 字段/键集合断言、O4 类型测试，并全量重跑。
  现有 229 tests 中至少 T5 五图 bands 断言会受影响；不能在本批自行更新。
- 优点：不丢旧数据、行为数值不变；缺点：若只内存则不能持久审计，若序列化则改变
  hash/schema。

### 方案二：缺弧长时不回退为像素，改为 null 或不可用状态

- 当前 `centerSPx`、`integrationStartSPx`、`integrationEndSPx` 是非空 `double`；改为
  null/不可用需要可空化字段（或抛错/显式状态），并调整：
  - `calibration_builder.dart:151` 锚点排序的 null 处理；
  - `quant.dart:296` 主带平局第三级的 null 处理（可能改变平局结果/主带）；
  - `Band.toJson` 与 `Band.fromJson`、copyWith、所有 `Band(...)` 调用方及测试；
  - `test/p5_2b1_arc_ids_test.dart`、`test/fixture_regression_test.dart`、
    `test/schema_test.dart` 中 s 字段非空/类型断言。
- 规范 §5.7 的 `center_s_px` 是必需 `number`（不是可空）；若在 DATA JSON 输出 null，
  需要 schema_version/字段语义变更、状态枚举或迁移策略，不能在本批直接做。
- Rf/定量：当前 `area_au` 使用 y 积分区间，不直接读 s；已有 `rf` 字段也不由
  `Band.fromJson` 重算。若把缺 s 的模型视为不可用，可能需将相关 Rf/大小/状态降为
  provisional/不可用，并决定是否重算 anchor；这需要新的算法口径/迁移规则，不能由
  兼容层静默决定。`migrationDistancePx` 已是 nullable，无需类型变更。
- 正常八图投影路径仍会填满 s 字段，预期当前 stdout/CSV/manifest/四块 hash 不变；
  但旧 JSON 缺字段的 bands hash/序列化会变化，且直接构造/公开 detectBands 调用方
  可能看到 null。需要新增旧 JSON 缺字段用例并全量重算/核对；当前没有这样的测试。
- 优点：不把 y 像素伪装成弧长，语义正确；缺点：schema/状态/排序/导出/迁移影响大，
  需独立裁决和可能的新 schema 版本。

## 4. 建议

1. **本批（P5-2p）只补只读审计/回归测试与注释，不改行为**：优先新增“旧 JSON 缺
   `*_s_px` 字段”的回归用例，锁定当前回退事实与测试缺口；不改 Band 构造、fromJson、
   Rf、导出、状态枚举、schema、CSV/manifest 或任何算法。
2. 将“是否显式标记来源”与“缺 s 时置 null/不可用”列为待用户裁决的 P5-2p 入口决策；
   未裁决前不实施任何来源字段或 null 化。
3. 行为迁移建议单独作为**数据兼容/迁移批次**，并与 P5-3 弧长/前沿检测批次协调：
   P5-3 负责保证所有真实生产路径都会投影；数据兼容批次负责旧 JSON 的来源标记、
   schema/状态/导出迁移与黄金值重算。不要在本批顺带改阈值、Rf 口径或黄金 hash。

## 5. 仍待用户裁决

- 旧 JSON 缺 s 字段时，是保留 y 回退并仅在内存标记来源，还是将字段置 null/不可用？
- 若新增来源字段，是否允许改变 DATA JSON 键集合/bands 黄金 hash/schema 说明？
- 缺 s 时 Rf/校准/主带平局应如何降级，是否需要新状态枚举或 schema_version 变更？
- 该迁移是并入 P5-3 还是单独立项？本报告仅提出选项，不替用户选择。
