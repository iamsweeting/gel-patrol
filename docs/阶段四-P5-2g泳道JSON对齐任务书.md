# 阶段四 P5-2g：`lanes[]` 与数据规范 §5.6 对齐（第一部分）

- 版本：v1.1（2026-12-29）
- 基线：`4eb33ca`（P5-2f-2 已推送，CI #29 SUCCESS，199 tests 全绿、analyze 0）
- 性质：**schema 对齐批次**，不改算法、不改阈值、不改权重、不改 manifest/CSV 列结构
- 本批范围：`lanes[]` 的 3 处改名、5 处新增、3 处删除、1 处迁移 + 数据规范 v0.6 + 5 个 `lanes` canonical hash 更新
- 明确排除：`profile_s0_px` / `profile_step_px` / `profile_gray8_mean` / `profile_background_gray8_mean` / `profile_net_gray8_mean` 五个字段**不在本批**，见 §8；band 级 `status_reasons` 也不在本批，见 §8.2

## v1.1 变更（三条，均由 §1 实测结果触发）

1. **§1 回填**：四项只读核查已在 `4eb33ca` 上执行完毕，0-A 与 0-B 全通过、无停下条件，结论与实测数字已写入 §1，不再重复执行；若后续代码改动导致这些前提变化，须重跑 0-A/0-B 并报我。
2. **§6 改测试落位**：v1.0 让新建独立文件 `test/p5_2g_lane_json_test.dart` 逐图断言，这会**再跑一遍 9 次图像分析**（与 `p5_2f_extended_fixture_test.dart` 的 9 次重复），直接把全量测试并行负载翻倍并诱发既有用例超时。改为：T2–T9 并入 `test/p5_2f_extended_fixture_test.dart`，复用其顶层 `_runs` 缓存与既有 9 次分析；只有 T1（`LaneAggregates` 单测）和 T10（`id_conflict`）进新建的纯 Dart 轻量文件 `test/p5_2g_lane_aggregates_test.dart`，该文件不得分析任何图片。
3. **§10 允许并发度收敛**：全量 `flutter test` 若因并行负载把既有用例推向超时，允许在 CI 与验证命令中固定 `--concurrency=2`，回执须给三组实测（默认并发 / `--concurrency=2` / 单文件），并说明这是并行度过高而非算法变慢。**仍禁止** `@Timeout` / `skip` / `retry`。

---

## 0. 背景与动因（为什么必须做）

`docs/数据规范.md` v0.5 §5.6 逐字段规定了 `lanes[]` 元素，共 **26 个必需字段**；§6.4 自洽校验明文要求 "`lanes[].area_au` 与各带合计一致"。当前实现（`4eb33ca`）的 `lanes[]` 只有 20 个键，与规范的差距是：

| 类别 | 数量 | 明细 |
|---|---|---|
| 键名不符 | 3 | `index`→`lane_index`、`x_left_px`→`left_x_px`、`x_right_px`→`right_x_px` |
| 规范要求但缺失 | 10 | `role_source`、`marker_match_score`、`area_au`、`rf_start`、`rf_end`、`profile_*` 5 个 |
| 规范外多余 | 4 | `x_center_px`、`top_ref_y_px`、`dye_front_y_px`、`status_reasons` |

后果不是"文档不同步"，而是**规范里的硬性条款无法被验证**：`lanes[].area_au`（§6.4 自洽校验）在 DATA 里根本不存在，P5-2f-1 只能退化为用 manifest lane 行做等价断言。这是既有实现与规范的实质违约，必须修正实现向规范收敛（规范是唯一口径）。

---

## 1. 前置只读核查（**已在 `4eb33ca` 上执行完毕，结论生效，不再重做**）

范围：八图（`allFixtureRawNames` + `extendedFixtureRawNames`，N02 用 `protein`）= 39 条 lane、257 个 band。

**0-A 中心线形状 —— 通过（39/39，312 项全中，反例 0）**

`centerlinePx.length == 2`、两端 `x` 相同、`centerlinePx[0][0] == xCenter`、`centerlinePx[0][1] == topRefY == 0.0`、`centerlinePx[1][1] == dyeFrontY == rectified_height_px − 1`、`frontSource` 全 `provisionalBottom`，各图道数 7/8/4/2/3/3/8/4。
→ §4.1 的"三字段可由 `centerline_px` 反推"成立，删除无损。

**0-B `status_reasons` 冗余度 —— 通过（39/39，49 条 lane 级 code 零缺失，反例 0）**

每条 lane 的 `statusReasons` 均被 `{同 lane_id 的 warnings code} ∪ {根 status_reasons}` 覆盖。
→ §4.2 删除 lane 级 `status_reasons` 不丢信息，`id_conflict` 补齐 warning 后闭环。

**0-C band 级 `status_reasons` —— 存在，本批不处理（见 §8.2）**

257 个 band 中 180 个带 `status_reasons`，共 359 条 code、9 种组合：`fit_status_invalid`(+`below_loq`/`saturated`)、`front_provisional|rf_basis_provisional`(+`saturated`/`below_loq`)、`rf_out_of_range`(+`below_loq`/`saturated`)。

**0-D DATA JSON 体积基线（N02 = protein）**

| 图 | L01 | L02 | L03 | L04 | L05 | N01 | N02 | Q01 |
|---|---|---|---|---|---|---|---|---|
| 字节 | 50767 | 45992 | 55309 | 21443 | 29548 | 33499 | 80275 | 66584 |

min 21443 / median 48379.5 / max 80275，合计 383417 字节。供 §8.1 的 `profile_*` 决策使用。

**重启条件**：若 §2 之后发现 `_buildLanes` 的中心线构造或 `warnings` 生成逻辑被改动，0-A/0-B 的结论失效，必须重跑并把结果报我。

---

## 2. 改名（3 处，纯键名，不兼容旧名）

| 旧键 | 新键（§5.6） |
|---|---|
| `index` | `lane_index` |
| `x_left_px` | `left_x_px` |
| `x_right_px` | `right_x_px` |

要求：

- `Lane.toJson` 只写新键；`Lane.fromJson` 只认新键，**不保留旧键兼容、不双写**。缺新键时报 `FormatException('Lane.lane_index is required')`（三个键分别报自己的名字）。
- `test/fixtures/fake_analysis.json` 的 `lanes[]` 同步改名为 `left_x_px` / `right_x_px`（它只是 fake 处理器的输入夹具，但键名要跟上，避免同一仓库两套命名）。
- `lib/processor/fake_gel_processor.dart` 读取处同步改键名。
- 语义不变：`lane_index` 仍等于数组下标 + 1，仍等于 CSV 第 11 列。

---

## 3. 新增（5 处；`lane_index` 见 §2）

### 3.1 `role_source`（`auto` / `manual`）

- 判定口径：`LaneAssignment.roles` 为空 → 全部 `auto`（自动识别）；非空 → 全部 `manual`（用户显式声明）。
- 实现：`Lane` 新增字段 `final RoleSource roleSource;`（`enum RoleSource { auto, manual }`，`wireName` 映射 `auto` / `manual`），默认 `RoleSource.auto`，纳入 `copyWith` / `fromJson`。
- 传递路径：`DartGelProcessor._resolveRoles` 已能区分两种情况，`_buildLanes` 增加 `required RoleSource roleSource` 参数并写入每条 lane。`FakeGelProcessor` 同规则。
- **不新增 CSV 列**（manifest 仍是 26 列，列序不动）。

### 3.2 `marker_match_score`（本批固定 `null`）

- §5.6 类型为 `number|null` 且"必需（可空）"，所以键必须在、值可为 `null`。
- 本批**不造匹配算法**：所有 lane 写 `"marker_match_score": null`，代码处写注释 `// GAP(P5-2c): marker auto-match score not computed yet; key is emitted as null per §5.6.`
- 回执中必须明写：这条属于**已知语义缺口**（§5.6 说"marker 自动匹配分"，自动匹配的 marker 道理应有分值，当前为 `null`），已登记在 P5-2c 未完成清单，本批不静默升级为"合规"。

### 3.3 `area_au` / 3.4 `rf_start` / 3.5 `rf_end`（派生字段）

三个字段由**该 lane 的 `bands`** 聚合而得，规则与现有 `manifest.dart:109-119`、`result_writer.dart:245-255` **完全一致**：

- `area_au`：本道全部 band 的 `areaAu`，`null` 视作不计入，求和；无带为 `0.0`。
- `rf_start` / `rf_end`：仅取 `band.rf` 有限且 `rfStatus ∈ {valid, provisional}` 的 band，取 `min` / `max`；一个都没有则两者均为 `null`。

实现要求（关键）：

- **抽一份实现，三处共用**。新建 `lib/domain/lane_aggregates.dart`：
  ```dart
  class LaneAggregates {
    const LaneAggregates({required this.areaAu, required this.rfStart, required this.rfEnd});
    final double areaAu;
    final double? rfStart;
    final double? rfEnd;
    static LaneAggregates of(Iterable<Band> bands);
  }
  ```
  `manifest.dart`、`result_writer.dart`、`AnalysisRun.toJson` 的 lanes 投影全部改为调用它，删除两处重复的 `for` 循环。
- 在 `AnalysisRun.toJson` 的 `'lanes'` 投影处注入这三个键（`lane.toJson()` 结果与 `LaneAggregates.of(bandsForLane(lane.index))` 合并），**不要**从 `Lane` 读；`Lane.fromJson` **忽略**这三个键（重载时不依赖它们，因为可重算）。
- §6.4 的 `relative_percent` 分母不变（仍是同道 sample 带面积合计），不得借本批改动定量口径。

---

## 4. 删除 3 个规范外字段 + 迁移 `status_reasons`

### 4.1 删除 `x_center_px` / `top_ref_y_px` / `dye_front_y_px`

§5.6 无这三个字段，且**信息完全可由 `centerline_px` 反推**：当前 `_buildLanes` 构造的两点竖直中心线为 `[[xCenter, 0.0], [xCenter, h−1]]`，因此
`xCenter = centerline_px[0][0]`、`topRefY = centerline_px[0][1]`、`dyeFrontY = centerline_px[last][1]`。

- `Lane.fromJson` 用上述反推填 `xCenter` / `topRefY` / `dyeFrontY`；若 `centerlinePx.length < 2` 或两端点 `x` 不等，抛 `FormatException('Lane.centerline_px must be a vertical two-point line for reload')`。
- `Lane` 的三个 Dart 字段**保留**（算法内部仍在用），只是不进 JSON。
- 回执必须给出无损证明：八图逐道 `fromJson(toJson(lane))` 后 `xCenter / topRefY / dyeFrontY` 与原对象逐位相等（`1e-12`），且 `toJson` 再序列化字节相同。

### 4.2 删除 lane 级 `status_reasons`，原因码走 `warnings[]`

- 依据（用 §1 的 0-B 数据支撑）：lane 级原因码当前与 `warnings[]` 重复——`ORIGIN_ASSUMED_TOP_EDGE` 已经按 lane 写入 `warnings[]`（`module='rf'`、`lane_id` 齐备，见 `test/fixture_regression_test.dart:642` 段）；两套容器并存会让"原因码"被误当状态来源（`lane.dart` 自己都要注释 `never used as a status source`）。
- 删除 `Lane.toJson` 的 `'status_reasons'` 键；`Lane` 的 `statusReasons` Dart 字段保留（内部审计用），`fromJson` 缺失时按空列表处理。
- **补齐唯一会丢的信息**：`SampleIdAssigner` 的 `id_conflict` 分支目前只写 lane 级 `status_reasons`，改为额外 `addWarning('ID_CONFLICT', 'warning', 'lane', <message 含 sample_id>, laneId: lane.laneId)`。新增**纯 Dart 单测**（不依赖夹具图片）覆盖：构造冲突 → 该道 `unassigned`、`sample_id=null`、JSON 无 `status_reasons`、`warnings` 含且仅含一条 `ID_CONFLICT` 且 `lane_id` 正确。
- 八图 `warnings[]` 的 **code 集合必须不变**（0-B 通过即保证）；条目数允许不变，若因上述原因发生变化，回执必须逐图列出增量。

---

## 5. 数据规范升 v0.6（只加不删，不许改已有条款语义）

`docs/数据规范.md`：

1. §5.6 表格后追加一段：
   > `lanes[]` 不承载原因码数组。泳道级原因一律经 `warnings[]` 表达，并以 `lane_id` 定位；读取方不得从 `lanes[]` 推断状态来源。
2. §7 版本演进新增一行：
   > 0.6 结构对齐：`lanes[]` 键名改为 `lane_index` / `left_x_px` / `right_x_px`；新增 `role_source`、`marker_match_score`、`area_au`、`rf_start`、`rf_end`；删除 `x_center_px`、`top_ref_y_px`、`dye_front_y_px`、`status_reasons`（后三者的像素信息由 `centerline_px` 与弧长字段反推，`status_reasons` 的语义由带 `lane_id` 的 `warnings[]` 承担）。`schema_version` 仍为 2.0：上述字段从未进入规范、未被任何已发布结果依赖，且无历史数据（应用未发布）。
3. **不改** `schema_version`（仍 `2.0`），不改 §6.1 CSV 26 列，不改 manifest 列序。

---

## 6. 断言清单（必须新增/改写并全绿）

**测试落位（v1.1 修正，重要）**：八图相关断言（T2–T9）**并入现有 `test/p5_2f_extended_fixture_test.dart`**，作为该文件里的一个新 `test('P5-2g 八图 lanes[] 规范对齐')`，复用其顶层 `_runs` 缓存和既有的 9 次分析；该用例结束时仍须断言 `_analysisCallCount == 9`（即**不得**新增任何一次图像分析）。只有 T1 与 T10 进新建的纯 Dart 轻量文件 `test/p5_2g_lane_aggregates_test.dart`，该文件禁止 import `DartGelProcessor`、禁止读取任何 `gel-fixtures` 图片。

若已按 v1.0 写了独立的 `test/p5_2g_lane_json_test.dart`（内含 9 次分析），删除它，内容搬进 `p5_2f` 文件。

八图（N02 用 `protein`）逐图断言：

| 编号 | 断言 |
|---|---|
| T1 | `LaneAggregates.of` 三分支单测：空集合 → `0.0 / null / null`；含 `areaAu=null` 的带 → 不计入；`rfStatus` 为 `beforeOrigin`/`beyondFront`/`notCalculable` 的带 → 不入 `rf_start`/`rf_end` |
| T2 | 每图每条 lane 的 JSON 键集合 **严格等于** `specLaneKeys − deferredLaneKeys`（`setEquals` + 长度相等），无多余无缺失 |
| T3 | `lanes[].area_au` 与该道 `bands[].area_au`（非 `null` 者）合计一致（`1e-9`）；且等于 CSV 同 `lane_id` 行的 `area_au`（`1e-9`）——**`lanes[]` 与 manifest 双向自洽** |
| T4 | `lanes[].rf_start` / `rf_end` 与 CSV 行逐值一致（`1e-9`）；无带满足条件时为 `null` |
| T5 | `lanes[].lane_index` 连续 1..N、等于数组下标 + 1、等于 CSV `lane_index` |
| T6 | `role_source` ∈ {`auto`,`manual`}；八图全 `auto`（夹具分析走 `LaneAssignment(roles: const [])`） |
| T7 | `marker_match_score` 全为 `null`，断言旁注明 `GAP(P5-2c)` |
| T8 | 逐道 round-trip：`fromJson(toJson(lane))` 的 `xCenter/topRefY/dyeFrontY` 与原对象 `1e-12` 相等，二次 `toJson` 字节相同 |
| T9 | `lanes[]` 无 `x_center_px` / `top_ref_y_px` / `dye_front_y_px` / `status_reasons` / `index` / `x_left_px` / `x_right_px`（七个旧键 `isNot(containsKey)`） |
| T10 | `id_conflict` 纯 Dart 单测（§4.2） |

`specLaneKeys` 常量写法（26 项）与 `deferredLaneKeys`（5 项）：

```dart
const Set<String> specLaneKeys = <String>{
  'lane_id', 'lane_index', 'role', 'role_source', 'sample_id',
  'sample_id_source', 'sample_id_status', 'marker_match_score',
  'left_x_px', 'right_x_px', 'centerline_px', 'origin_s_px', 'front_s_px',
  'origin_source', 'front_source', 'rf_status',
  'profile_s0_px', 'profile_step_px', 'profile_gray8_mean',
  'profile_background_gray8_mean', 'profile_net_gray8_mean',
  'band_count', 'area_au', 'main_band_id', 'rf_start', 'rf_end',
};
const Set<String> deferredLaneKeys = <String>{
  'profile_s0_px', 'profile_step_px', 'profile_gray8_mean',
  'profile_background_gray8_mean', 'profile_net_gray8_mean',
};
```

T2 用 `specLaneKeys.difference(deferredLaneKeys)`（21 项）。这样 §8 的五个字段不会被静默遗忘。

**既有断言的改法**：`test/fixture_regression_test.dart:642` 那段里对 `laneJson['status_reasons']` 的断言删除，保留 `lane.statusReasons`（Dart 侧）与 `warnings` 侧断言不变——即"同样的信息仍然被断言，只是走 warnings 通道"。

---

## 7. Canonical hash：只许动 5 个 `lanes`

- 现状：`test/p1_helpers.dart` 冻结 20 个块级 canonical hash（五图 × lanes/bands/calibration/quality）。
- 本批只允许 **5 个 `lanes` hash 变化**；`bands` / `calibration` / `quality` 共 **15 个必须逐字节不变**。
- 回执给出 old → new 五行对照表（完整 64 位十六进制），并说明：`lanes` 变化来自改名 + 新增键 + 删键，`lane_id` / `role` / 采样几何数值不变。
- **禁止**为过测试把 hash 断言改宽、改成 `skip`、改成 `@Timeout`，或把 15 个未变的值一并"顺手刷新"。

---

## 8. 明确排除项

### 8.1 `profile_*` 五个字段（P5-2g-2 才做）

理由：这五个字段是**轮廓采样向量**（`profile_gray8_mean` 等三数组 ＋ 起点/步长），属于处理器内部数据，当前 `Lane` 完全不持有；写入 DATA 会带来两件事必须先用数据决定：

1. **体积**：每道采样点数 × 3 数组 × 40 余道，单份 DATA 可能增大一个数量级。0-D 基线为 min 21443 / median 48379.5 / max 80275 字节，g-2 开工前要求实测出"写入后 N02/Q01 的字节数增幅"，再决定是否接受。
2. **hash 稳定性**：若 `profile_*` 进入 `lanes[]` 并参与 canonical hash，则以后任何检测算法微调都会改变基线 hash，使"基线不许动"这条护栏失效。要么不写入 DATA（改规范降级为诊断可选），要么写入但把 `profile_*` 排除出 hash 计算口径——**这是规范级决策，需要我先裁决，不能由执行侧自行选择**。

所以本批不碰。

### 8.2 band 级 `status_reasons`（另立 P5-2h，本批不碰）

0-C 实测：257 个 band 中 180 个带 `status_reasons`（359 条 code、9 种组合）。它同样是 §5.7 之外的字段，但**本批不能动**，原因有二：

1. 它位于 `bands` 块内，删除会改变 **5 个 `bands` canonical hash**，直接违反 §7"只许动 5 个 `lanes` hash"。
2. 删之前必须先做冗余度核查（我的判断待你验证）：`below_loq` / `saturated` ↔ `quant_status`，`rf_out_of_range` ↔ `size_status = out_of_range` / `size_extrapolated`，`front_provisional` / `rf_basis_provisional` ↔ band 级 `rf_status = provisional`，`fit_status_invalid` ↔ `fit_model = none`。若四类都能由既有枚举推出，则该字段可删、信息不丢；只要有一类推不出，就必须保留并补进规范 v0.7。

本批**只记录、只登记**，不得顺手处理，也不得先把 band 模型改掉一半。

---

## 9. 禁止事项（违反任一条即视为不合格）

- 不改 `lib/processor/` 里任何检测 / 评分 / 标定 / 定量算法的数值逻辑（本批只有 `ID_CONFLICT` warning 一处新增行为）。
- 不改阈值常量、不改 quality 权重、不改 80/55 门禁。
- 不改 `allFixtureRawNames` 与 `extendedFixtureRawNames` 的成员；不改 2f 的 `_runs` 缓存结构。
- 不改 manifest 26 列与 CSV 列序；不改 `schema_version`。
- 不加 `@Timeout` / `skip` / `retry`；不引入任何原生依赖或 Isolate。
- 发现任务书与实际代码不符（尤其 §1 的 0-A/0-B）→ **停下汇报**，不许顺手改、不许放宽断言。
- 不许用 fake DATA 的测试替代八图真实断言（E0 的教训：fake `warnings` 为 `null` 时空循环放过了 `module='lanes'` 的错误）。

---

## 10. 提交与验证

分五步，每步独立 commit、独立全量验证：

**step 0a（文档 v1.0 原件入库）**：`docs/阶段四-P5-2g泳道JSON对齐任务书.md`（v1.0 原文，即已通过 `012415d7…c9fe` 校验的那份）。commit message：`docs: 阶段四-P5-2g 泳道 JSON 对齐任务书 v1.0`。
**step 0b（文档 v1.1 覆盖）**：用本次下发的 v1.1 覆盖同一文件，commit message：`docs: P5-2g 任务书 v1.1（测试落位并入 2f 复用 9 次分析、允许并发收敛）`。两个文档 commit 必须分开，保留"先出 v1.0、后因实测改口径"的审计痕迹。

**step 1（重构，零行为变化）**：新增 `lib/domain/lane_aggregates.dart`，`manifest.dart` 与 `result_writer.dart` 改用它。
验收：`flutter test` 全绿；八图 `manifest.csv` 与 DATA `CSV` 的 sha256 **前后逐字节不变**（回执给 16 个值）；20 个 canonical hash 一个不动。

**step 2（字段对齐）**：`lane.dart` / `analysis_run.dart` / `dart_gel_processor.dart` / `fake_gel_processor.dart` / `fake_analysis.json` / `docs/数据规范.md` v0.6 / `test/p5_2f_extended_fixture_test.dart`（并入 T2–T9 + 保持 `_analysisCallCount == 9`）/ 新增 `test/p5_2g_lane_aggregates_test.dart`（T1、T10，纯 Dart）/ 改写 `fixture_regression_test.dart` 中对 lane 级 `status_reasons` 的旧断言 / 更新 `p1_helpers.dart` 的 5 个 `lanes` hash。
验收：`flutter test` 全绿（201+ tests）、`flutter analyze` 0 issues；T1–T10 全绿；15 个未变 hash 逐字节不变；`p5_2f` 文件内 `_analysisCallCount` 仍为 9。

**step 3（回执留档）**：`docs/阶段四-P5-2g回执.md`。

验证命令（PowerShell）：

```powershell
Set-Location C:\Agent\DAN-DNA
$env:Path='C:\Program Files\Git\cmd;'+$env:Path
flutter analyze
flutter test --reporter compact                    # 第 1 组：默认并发
flutter test --reporter compact --concurrency=2    # 第 2 组：并发 2
flutter test test/p5_2f_extended_fixture_test.dart --reporter expanded   # 第 3 组：单文件
flutter test test/p5_2g_lane_aggregates_test.dart --reporter expanded
```

若第 1 组因并行负载出现既有用例超时、第 2 组与第 3 组全绿，则把 `--concurrency=2` 写进 `.github/workflows/` 的测试步骤并单独说明，回执给三组实测耗时对比；**不得**改 `@Timeout`、不得加 `skip`、不得把慢用例删掉。

推送（每步单独推）：

```powershell
git -c http.version=HTTP/1.1 push origin main
```

---

## 11. 回执格式（四项，逐条）

1. **改动文件清单**（新增 / 修改 / 删除，逐文件），外加 §1 的四项核查结果（0-A / 0-B / 0-C / 0-D，带数字与反例）。
2. **关键函数签名与常量原文**：`LaneAggregates.of`、`Lane` 新增字段与 `toJson` 的 21 个键、`specLaneKeys` 与 `deferredLaneKeys` 原文、`RoleSource` 枚举。
3. **可运行验证方式与实测**：全量测试条数、analyze 结论、T1–T10 逐条通过证据、5 个 `lanes` hash 的 old→new 五行表、15 个未变 hash 的核对、16 个 CSV/manifest sha256 的前后对照、八图逐道 round-trip 无损、`p5_2f` 文件内 `_analysisCallCount == 9` 的证据、三组耗时实测（默认并发 / `--concurrency=2` / 单文件）及哪一组出现了超时与具体用例名。每个 commit 的 hash 与推送结果（附本地/远端 HEAD）。
4. **已知限制**：`marker_match_score` 全 `null` 的语义缺口（P5-2c）、`profile_*` 五个字段仍缺（P5-2g-2）、band 级 `status_reasons` 仍输出（P5-2h，已按 §8.2 登记不动）、以及 §1 发现的任何规范/实现不符。
5. **规范偏离登记**：本批结束时 `lanes[]` 与 §5.6 的差距只剩 `profile_*` 五项；`bands[]` 与 §5.7 的差距为 `status_reasons` 一项。回执须给出这个"剩余差距表"，供我排下一批。
