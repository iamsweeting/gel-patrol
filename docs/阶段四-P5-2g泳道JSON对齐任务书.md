# 阶段四 P5-2g：`lanes[]` 与数据规范 §5.6 对齐（第一部分）

- 版本：v1.0（2026-12-29）
- 基线：`4eb33ca`（P5-2f-2 已推送，CI #29 SUCCESS，199 tests 全绿、analyze 0）
- 性质：**schema 对齐批次**，不改算法、不改阈值、不改权重、不改 manifest/CSV 列结构
- 本批范围：`lanes[]` 的 3 处改名、5 处新增、3 处删除、1 处迁移 + 数据规范 v0.6 + 5 个 `lanes` canonical hash 更新
- 明确排除：`profile_s0_px` / `profile_step_px` / `profile_gray8_mean` / `profile_background_gray8_mean` / `profile_net_gray8_mean` 五个字段**不在本批**，见 §8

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

## 1. 前置只读核查（**不改代码，先报，任一不满足即停下**）

在 `4eb33ca` 上写一次性探针（可用 `flutter test` 单文件或 `dart run`），对**八图**（`allFixtureRawNames` + `extendedFixtureRawNames`，N02 用 `protein`）逐道取证，回执中给出数字与反例清单：

1. **0-A 中心线形状**：每条 lane 的 `centerlinePx.length == 2` 且两点 `x` 相同；`centerlinePx[0][0] == lane.xCenter`；`centerlinePx[0][1] == lane.topRefY == 0.0`；`centerlinePx[1][1] == lane.dyeFrontY == (校正图高 − 1)`；`frontSource` 全为 `provisionalBottom`。
2. **0-B `status_reasons` 与 warnings 的冗余度**：对每条 lane，验证 `lane.statusReasons ⊆ { 同 lane_id 的 warnings 的 code } ∪ { 根 status_reasons }`。有反例则列出 `图名 / lane_id / 缺失的 code`。
3. **0-C band 级 `status_reasons`**：`bands[]` 在 `statusReasons` 非空时才输出该键（`lib/domain/models/band.dart:305`），这同样是规范外字段。八图上逐带统计是否存在；有则列出 `band_id` 与内容。
4. **0-D 体积基线**：八图单份 DATA JSON 的字节数（min / median / max），供 §8 决策。

**停下条件**：0-A 或 0-B 任一不符 → 停止，只交 §1 报告，不得继续 §2 及之后。0-C / 0-D 只记录，不阻塞。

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

新增 `test/p5_2g_lane_json_test.dart`，八图（N02 用 `protein`）逐图断言：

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

## 8. 明确排除项：`profile_*` 五个字段（P5-2g-2 才做）

理由：这五个字段是**轮廓采样向量**（`profile_gray8_mean` 等三数组 ＋ 起点/步长），属于处理器内部数据，当前 `Lane` 完全不持有；写入 DATA 会带来两件事必须先用数据决定：

1. **体积**：每道采样点数 × 3 数组 × 40 余道，单份 DATA 可能增大一个数量级（§1 的 0-D 给了基线）。
2. **hash 稳定性**：若 `profile_*` 进入 `lanes[]` 并参与 canonical hash，则以后任何检测算法微调都会改变基线 hash，使"基线不许动"这条护栏失效。要么不写入 DATA（改规范降级为诊断可选），要么写入但把 `profile_*` 排除出 hash 计算口径——**这是规范级决策，需要我先裁决，不能由执行侧自行选择**。

所以本批不碰。§1 的 0-D 数据 + 下一批开工前我会给出口径。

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

分三步，每步独立 commit、独立全量验证：

**step 1（重构，零行为变化）**：新增 `lib/domain/lane_aggregates.dart`，`manifest.dart` 与 `result_writer.dart` 改用它。
验收：`flutter test` 全绿；八图 `manifest.csv` 与 DATA `CSV` 的 sha256 **前后逐字节不变**（回执给 16 个值）；20 个 canonical hash 一个不动。

**step 2（字段对齐）**：`lane.dart` / `analysis_run.dart` / `dart_gel_processor.dart` / `fake_gel_processor.dart` / `fake_analysis.json` / `docs/数据规范.md` v0.6 / 新增 `test/p5_2g_lane_json_test.dart` / 改写 `fixture_regression_test.dart` 中对 `status_reasons` 的旧断言 / 更新 `p1_helpers.dart` 的 5 个 `lanes` hash。
验收：`flutter test` 全绿（202+ tests）、`flutter analyze` 0 issues；T1–T10 全绿；15 个未变 hash 逐字节不变。

**step 3（回执留档）**：`docs/阶段四-P5-2g回执.md`。

验证命令（PowerShell）：

```powershell
Set-Location C:\Agent\DAN-DNA
$env:Path='C:\Program Files\Git\cmd;'+$env:Path
flutter analyze
flutter test --reporter compact
flutter test test/p5_2g_lane_json_test.dart --reporter expanded
```

推送：

```powershell
git -c http.version=HTTP/1.1 push origin main
```

---

## 11. 回执格式（四项，逐条）

1. **改动文件清单**（新增 / 修改 / 删除，逐文件），外加 §1 的四项核查结果（0-A / 0-B / 0-C / 0-D，带数字与反例）。
2. **关键函数签名与常量原文**：`LaneAggregates.of`、`Lane` 新增字段与 `toJson` 的 21 个键、`specLaneKeys` 与 `deferredLaneKeys` 原文、`RoleSource` 枚举。
3. **可运行验证方式与实测**：全量测试条数、analyze 结论、T1–T10 逐条通过证据、5 个 `lanes` hash 的 old→new 五行表、15 个未变 hash 的核对、16 个 CSV/manifest sha256 的前后对照、八图逐道 round-trip 无损。每个 commit 的 hash 与推送结果（附本地/远端 HEAD）。
4. **已知限制**：`marker_match_score` 全 `null` 的语义缺口（P5-2c）、`profile_*` 五个字段仍缺（P5-2g-2）、以及 §1 发现的任何规范/实现不符。
