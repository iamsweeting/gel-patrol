# 阶段四 DATA 字段缺口清单

> 生成日期：2026-12-28（Asia/Shanghai）　｜　唯一交付物：本文件；生成过程只读，未修改 `lib/`、`config/`、`test/`、schema、枚举或 manifest 列。

## 0. 依据、底本与判定口径

- 权威：`docs/数据规范.md` **v0.4**（GP-DATA-001）；`docs/阶段三结项与阶段四基线.md` **v3.4** §21 必修清单与 §13.2 基线表仅作核对，不作为字段形状依据。
- 比对底本：当前 HEAD 工作树用真实 `DartGelProcessor` 生成的 L02 DATA JSON（`tools/metrics/out/batch/GT-LAB/20261227_B001/data/DATA_GT-LAB_L02_20261227_110500_v0.1_r0001.json`，26,155 字节，1,010 行，SHA-256 `06627678bf3678272e6a8b5c5674add4efe8ab28671420e4dc3e23dc9d8539ff`）。完整原文见附录 A。
- 现状判定：**有** = 规范字段名存在且类型/形状/枚举/范围在该底本中符合；**无** = 规范字段名缺失（含仅存在旧名、或父对象/数组缺失导致无法出现）；**形状不符** = 同名存在但类型/枚举/范围/语义错位，或容器键集合不符。条件元素字段另列，不计入缺口合计。

### 0.1 计数口径

- 主表覆盖：根层 5.2（含点名根对象 + `quality` 补充，因 `quality` 是 5.2 根必需字段）、5.6 `lanes[]`、5.7 `bands[]`、5.8 `calibration{}`（含 `anchors[]` 元素）、`geometry`、`raw_image`、`parameters_snapshot`、`quantification`、`warnings[]` 元素。
- `parameters_snapshot.parameters.<key>.*` 按 3 个字段槽位计，不按 53 个键展开；`warnings[]` 按 6 个元素字段计；`calibration.anchors[]` 按 8 个元素字段计（L02 `fit_status=valid`、`n_anchors=12`，规范要求 12 个锚点对象，因此计为缺口）。
- **不计入缺口合计**：① `corrections[]` 元素字段（初值 `[]` 是 v0.4 允许的合法空数组，未实例化无法观测）；② `bands[].fit_parameters` 的模型子键（仅 `fit_model≠none` 时必需，当前无拟合）；③ `quality.checks[]` 元素字段（`checks` 可为空，但容器缺失已计 1 行）；④ 实际存在而 v0.4 未定义的额外/旧字段（附录 C 单列，不计入缺口字段数，但属于迁移风险）。

### 0.2 缺口总览（按上表行数统计）

| 范围 | 有 | 无 | 形状不符 | 小计 | 缺口（无+形状不符） |
|---|---:|---:|---:|---:|---:|
| 根层 5.2 | 25 | 0 | 2 | 27 | 2 |
| geometry | 6 | 0 | 1 | 7 | 1 |
| raw_image | 11 | 0 | 1 | 12 | 1 |
| parameters_snapshot | 6 | 0 | 1 | 7 | 1 |
| quality 补充 | 1 | 16 | 1 | 18 | 17 |
| lanes[] | 6 | 20 | 0 | 26 | 20 |
| bands[] | 5 | 23 | 1 | 29 | 24 |
| calibration{} + anchors[] | 1 | 23 | 0 | 24 | 23 |
| quantification | 6 | 0 | 0 | 6 | 0 |
| warnings[] 元素 | 6 | 0 | 0 | 6 | 0 |
| **合计（主表）** | **73** | **82** | **7** | **162** | **89** |

- **主表规范字段槽位共 162 个：有 73、无 82、形状不符 7；缺口合计 89 个（其中“无” 82、“形状不符” 7）。**
- 另有条件/未实例化字段 **23** 行（不计入缺口）；实际存在而 v0.4 未定义的额外/旧字段 **34** 行（附录 C，不计入缺口字段数）。
- 关键限定：上表是**字段形状缺口**；即使标为“有”的字段，仍可能有语义/口径偏差（如哈希算法、统计口径、量化门禁未标定等），详见各行“缺失或差异”和疑义。


## 1. 根层 5.2 标量/对象字段

| 字段路径 | v0.4 出处 | 现状 | 当前实际形状 | 应为什么形状 | 缺失或差异 | 消费者 | 改动风险 |
|---|---|---|---|---|---|---|---|
| schema_version | 5.2 | 有 | `"2.0"`（字符串） | string 固定 `"2.0"` | 一致 | 报告、CSV | 低 |
| analysis_id | 5.2、2.1 | 形状不符 | `"GT-LAB_L02_20261227_110500_v0.1_r0001"`（文件命名风格，无 `RAW_` 前缀、无冒号） | `<RAW 文件基名>:<V>:r<至少4位>`，如 `RAW_GT-LAB_L02_20261227_110500:0.1:r0001`，≤180 字符；与文件名/manifest 一致 | 格式不符：缺 `RAW_` 前缀且分隔符错；manifest 与文件名沿用旧风格；改格式影响全链路 ID | UI、报告、CSV、标定 | 高 |
| revision | 5.2 | 有 | `1`（integer） | integer ≥1 | 一致 | UI、报告、CSV | 低 |
| parent_revision | 5.2 | 有 | `null`（r0001） | integer 或 null；r0001 为 null | 一致（L02 为 r0001） | 报告、CSV | 低 |
| revision_kind | 5.2 | 有 | `"analysis"` | `analysis` / `manual_revision` | 一致 | 报告、CSV | 低 |
| created_at | 5.2 | 有 | `"2026-12-27T12:00:00.000+08:00"` | RFC 3339 带偏移，等于 manifest analysis_time | 一致；与旧字段 `analyzed_at` 值相同 | 报告、CSV | 低 |
| operator | 5.2 | 有 | `"op001"` | operator 正则 | 一致 | 报告 | 低 |
| app_version | 5.2 | 有 | `"0.1.0+1"` | 语义化构建号 | 一致 | 报告、UI | 低 |
| algorithm_version | 5.2 | 有 | `"0.1"` | `主.次` 正则 | 一致；与旧字段 `algo_version` 重复 | 报告、标定、CSV | 中 |
| assay_type | 5.2 | 有 | `"nucleic_acid_agarose"`（L02） | `nucleic_acid_agarose` / `protein_sds_page` | L02 一致；由 ladder 推断，蛋白图为 `protein_sds_page` | 报告、UI、标定 | 低 |
| size_unit | 5.2 | 形状不符 | L02=`"bp"`；L03/L05=`"kDa"`；旧字段 `unit` 同值 | 枚举 `bp` / `kda`（小写） | L02 合规；蛋白图输出驼峰 `kDa` 不在枚举内，影响 size_unit/unit/manifest 单位投影 | 报告、CSV、标定、UI | 高 |
| project_code | 5.2 | 有 | `"GT-LAB"` | 项目代码正则 | 一致；与旧字段 `project` 重复 | 报告、CSV | 中 |
| batch_id | 5.2 | 有 | `"20261227_B001"` | `<yyyyMMdd>_<批次代码>` | 一致；与旧字段 `batch` 重复 | 报告、CSV | 中 |
| raw_sample_id | 5.2 | 有 | `"L02"` | 同项目代码正则；只是登记标签 | 一致；与泳道 sample_id 分离 | 报告 | 低 |
| parameters_snapshot | 5.2、3.1 | 有 | object（4 键：algorithm_version/config_sha256/ladder_library_sha256/parameters） | object，见 3.1/6.6 | 容器存在；内容/哈希/键集合差异见参数快照明细 | 报告、标定、UI | 高 |
| parameters_snapshot_sha256 | 5.2、3.1 | 有 | `"49f4f3d04afa2696bce07cc33da2a76727a66292ecfb35eb1bf64ccf1e0d5d10"`（64 hex） | 对完整 parameters_snapshot 做 RFC 8785 JCS + SHA-256，64 hex，等于 manifest run 列 | 形状存在；实现用自定义排序 JSON 而非经验证的 RFC 8785 JCS；manifest `params_snapshot_sha256` 仍写 16 位 config hash（另见旧字段表） | 报告、标定、CSV | 高 |
| params_calibration_status | 5.2 | 有 | `"uncalibrated"` | `uncalibrated` / `partial` / `calibrated`，只由 snapshot 状态派生 | 一致；不得参与 size/quant/overall 判定 | UI、报告、CSV | 低 |
| overall_status | 5.2、4.4 | 有 | `"provisional"` | `ok` / `provisional` / `unassigned` / `provisional_unassigned` | 一致（L02 临时前沿基准）；旧合法性问题见 baseline §6.9 | UI、报告、CSV | 低 |
| raw_image | 5.2、5.3 | 有 | object（12 键） | object，见 5.3 | 容器存在；细节见 raw_image 表 | 报告、CSV | 中 |
| quality | 5.2、5.4 | 有 | object（6 键：blur/contrast/gate_status/overexposed_fraction/score/tilt_angle_deg） | object，见 5.4（score/gate_status/warnings_acknowledged/components/metrics/checks） | 容器存在但子形状是阶段二简化形状；缺口见 quality 补充表 | UI、报告、标定 | 高 |
| geometry | 5.2、5.5 | 有 | object（7 键） | object，见 5.5 | 容器存在；细节见 geometry 表 | 报告、标定、UI | 中 |
| lanes | 5.2、5.6 | 有 | array（8 个 object） | array<object>，N≥1；元素见 5.6 | 容器/长度存在；元素大面积缺字段，见 lanes 表 | UI、报告、标定、CSV | 高 |
| bands | 5.2、5.7 | 有 | array（26 个 object） | array<object>，可为空；元素见 5.7 | 容器/长度存在；元素大面积缺字段，见 bands 表 | UI、报告、标定、CSV | 高 |
| calibration | 5.2、5.8 | 有 | object（8 键：a/b/fit_status/n_points/r2/rf_max/rf_min/unit）或 L04=null | object，见 5.8；适合 formal 提交必有 | L02 容器存在但形状严重不符；L04 直接 null（见疑义 Q2） | UI、报告、标定、CSV | 高 |
| quantification | 5.2、5.9 | 有 | object（7 键，含额外 ladder_id） | object，见 5.9（6 键） | 容器存在；字段见 quantification 表；额外 ladder_id 见额外字段表 | 报告、标定 | 中 |
| corrections | 5.2、5.11 | 有 | `[]`（空数组） | array<object>；初始 `[]` | 容器形状符合初始值；元素字段本底本无可观测实例（见条件表），不计入缺口 | 报告、UI | 中 |
| warnings | 5.2、5.12 | 有 | array（2 个 object） | array<object>，可为空 | 容器存在；元素形状见 warnings 表 | 报告、UI | 低 |


## 2. 根层 `geometry`（5.5）

| 字段路径 | v0.4 出处 | 现状 | 当前实际形状 | 应为什么形状 | 缺失或差异 | 消费者 | 改动风险 |
|---|---|---|---|---|---|---|---|
| geometry.method | 5.5 | 形状不符 | L02=`"auto"`；L04 回退时=`"fallback_full_frame"` | `auto` / `manual` | L02 合规；回退分支值不在枚举内；baseline §4 又写 fallback_full_frame（口径冲突，见疑义 Q9） | 报告、UI | 中 |
| geometry.confidence | 5.5 | 有 | `1.0`（number） | number 0–1；回退 0 | 一致（L02 auto；回退 0.0） | 报告、UI | 低 |
| geometry.gel_polygon_src_px | 5.5 | 有 | 4 点数组：`[[161.0,57.0],[669.0,57.0],[669.0,482.0],[161.0,482.0]]` | array<[number,number]> 4 点，顺时针、无自交、位于原图内（左上/右上/右下/左下） | 一致（L02）；RAW 坐标唯一允许位置 | 报告、标定 | 低 |
| geometry.rectified_width_px | 5.5 | 有 | `850`（integer） | integer 1–65535 | 一致 | 报告、UI | 低 |
| geometry.rectified_height_px | 5.5 | 有 | `711`（integer） | integer 1–65535 | 一致 | 报告、UI | 低 |
| geometry.homography_px | 5.5 | 有 | 长度 9 的 number 数组（行优先，最后元素 1.0，可逆；样例近似对角缩放+平移） | array<number> 长度 9，有限、可逆、最后元素非 0；RAW→rectified 齐次映射 | 一致（L02：约 1.6713/-269.07 等） | 报告、标定 | 低 |
| geometry.rotation_correction_deg | 5.5 | 有 | `0.0`（number） | number −180–180 | 一致（L02 未旋转） | 报告 | 低 |


## 3. 根层 `raw_image`（5.3）

| 字段路径 | v0.4 出处 | 现状 | 当前实际形状 | 应为什么形状 | 缺失或差异 | 消费者 | 改动风险 |
|---|---|---|---|---|---|---|---|
| raw_image.file_name | 5.3 | 形状不符 | `"RAW_GT-LAB_L02_20261227_110500.jpg"` | `RAW_{项目代码}_{raw_sample_id}_{时间戳}.png`（位于 raw/，规范 PNG） | 扩展名 .jpg 不符；直接用测试夹具 JPEG 原名，未转 PNG 规范 RAW；旧字段 raw_file 同值 | 报告、CSV | 高 |
| raw_image.sha256 | 5.3 | 有 | `"4c3d1654d858f3796135984d4b341c8510addebdd7f54c021d037b74d10b4503"`（64 hex） | 最终 RAW 文件字节的 SHA-256，每次读入复核 | 形状/格式有；语义是 JPEG 原字节哈希，不是规范 PNG 哈希（随 file_name 问题） | 报告、标定、CSV | 中 |
| raw_image.byte_size_bytes | 5.3 | 有 | `37916`（integer） | 最终 PNG 字节数 ≥1 | 形状有；语义是 JPEG 原字节数（随规范 RAW 缺失） | 报告、CSV | 中 |
| raw_image.width_px | 5.3 | 有 | `850`（integer） | integer 1–65535 | 一致 | 报告、UI | 低 |
| raw_image.height_px | 5.3 | 有 | `483`（integer） | integer 1–65535 | 一致 | 报告、UI | 低 |
| raw_image.bit_depth | 5.3 | 有 | `8`（integer） | 8 或 16 | 一致（L02） | 报告、标定 | 低 |
| raw_image.channels | 5.3 | 有 | `3`（integer） | 1 / 3 / 4 | 一致（L02 RGB） | 报告、标定 | 低 |
| raw_image.color_encoding | 5.3 | 有 | `"srgb"` | `srgb` / `linear` / `gray` / `unknown` | 一致（L02） | 报告、标定 | 低 |
| raw_image.source | 5.3 | 有 | `"saf_import"` | `camera` / `saf_import` | 一致（按导入夹具默认值，不是实际 SAF 流程证据） | 报告 | 低 |
| raw_image.source_format | 5.3 | 有 | `"jpeg"` | `png` / `jpeg` / `webp` / `bmp` / `tiff` / `heif` / `other` | 一致（源格式 JPEG） | 报告 | 低 |
| raw_image.captured_at | 5.3 | 有 | `"2026-12-27T11:05:00.000+08:00"` | RFC 3339 带 UTC 偏移 | 形状一致；值取文件名时间并当设备本地墙上时间加当前偏移（stub），非真实 EXIF | 报告、标定 | 低 |
| raw_image.capture_time_source | 5.3 | 有 | `"shutter_clock"` | `shutter_clock` / `exif` / `import_clock` | 一致（枚举内；实际是文件名推定） | 报告 | 低 |


## 4. 根层 `parameters_snapshot`（3.1 / 5.2 / 6.6）

| 字段路径 | v0.4 出处 | 现状 | 当前实际形状 | 应为什么形状 | 缺失或差异 | 消费者 | 改动风险 |
|---|---|---|---|---|---|---|---|
| parameters_snapshot.algorithm_version | 3.1 | 有 | `"0.1"` | 算法版本字符串 | 一致 | 报告、标定 | 低 |
| parameters_snapshot.config_sha256 | 3.1 | 有 | `"cb6b622073bdc453c5c340ed592a9c1aad720f6b3ab4e2470f9435876da5268a"`（64 hex） | 完整解析 YAML 配置按 RFC 8785 JCS 规范化后 SHA-256（64 位小写 hex） | 形状有；当前值=SHA256(`canonicalText()` 规范化 YAML 文本)，不是 JCS；需按 3.1 重算并更新 manifest | 报告、标定 | 高 |
| parameters_snapshot.ladder_library_sha256 | 3.1、5.8 | 有 | `"486e3efbf416f276eef8627da03fd0d54c80fce26721e2d52c9c6960074f5d0c"`（64 hex） | 内置启用阶梯库全部语义记录规范化哈希（ID、profile 版本、单位、从大到小已知值；不含显示名/排序） | 形状有；当前对自定义 ladder JSON 排序数组做 SHA-256，缺 profile 版本且含 null 可见带槽位，JCS/语义记录需核定（见疑义 Q3） | 报告、标定 | 高 |
| parameters_snapshot.parameters | 3.1、6.6 | 形状不符 | object，53 个键，全部 `{value,status,calibration_gel_ids}`；53 项均 `uncalibrated`、ids=[] | object；键集合应为算法版本注册表/6.6 必需参数族；每项严格三字段 | 形状字段齐全；键集合仍是阶段三 53 键：含 4 个阶段二遗留死键，缺 6.6 多族必需键（如 geometry.rectified_width_px/geometry.max_upscale_ratio/geometry.min_roi_*、quality 六分项权重、quality.pass_score/reject_score、band.fit_*、calibration.min_anchor_count 等）且命名族不同；见疑义 Q11 | 报告、标定、UI | 高 |
| parameters_snapshot.parameters.<key>.value | 3.1、2.6 | 有 | number/string/null/array 混合（如 `0.03`、`"auto"`、`null`、`[0.299,0.587,0.114]`） | 该参数的合法生效值；有限数/字符串/数组/null | 类型形状有；具体键值是否严格符合 6.6 类型/范围需随键集合重建校验；当前 53 键全占位 | 报告、标定 | 中 |
| parameters_snapshot.parameters.<key>.status | 3.1、2.6 | 有 | 全部 `"uncalibrated"` | 只能 `uncalibrated` / `calibrated`；初始均 uncalibrated | 一致（全部未标定如实记录） | UI、报告、标定 | 低 |
| parameters_snapshot.parameters.<key>.calibration_gel_ids | 3.1、2.6 | 有 | 全部 `[]` | array<string>；uncalibrated 必须为空数组 | 一致 | 报告、标定 | 低 |


## 5. 根层 `quality` 补充（5.4；虽不在点名根对象内，但为 5.2 必需根对象）

| 字段路径 | v0.4 出处 | 现状 | 当前实际形状 | 应为什么形状 | 缺失或差异 | 消费者 | 改动风险 |
|---|---|---|---|---|---|---|---|
| quality.score | 5.4 | 形状不符 | `0.7044754507187878`（number，实际 0–1） | number 0–100 分 | 数值尺度不符：实际加权分 0–1，应乘 100 或算法输出改 0–100；影响 UI/报告阈值显示 | UI、报告、标定 | 高 |
| quality.gate_status | 5.4 | 有 | `"warn"` | `pass` / `warn` / `reject` | 枚举一致；门禁判别力/标定欠账见 baseline §9.2 | UI、报告、CSV | 中 |
| quality.warnings_acknowledged | 5.4 | 无 | 无此键 | boolean；warn 提交 true，pass false | 缺失；当前 warn 结果无确认字段 | 报告、UI | 中 |
| quality.components.sharpness | 5.4 | 无 | 无 `components` 对象（仅有旧字段 blur） | number 0–100 分项分 | 缺失；旧 blur 是 Laplacian 原值不是 0–100 分项 | 报告、UI | 中 |
| quality.components.exposure | 5.4 | 无 | 无 `components` 对象 | number 0–100 分项分 | 缺失 | 报告、UI | 中 |
| quality.components.glare | 5.4 | 无 | 无 `components` 对象 | number 0–100 分项分 | 缺失 | 报告、UI | 中 |
| quality.components.geometry | 5.4 | 无 | 无 `components` 对象 | number 0–100 分项分 | 缺失 | 报告、UI | 中 |
| quality.components.contrast | 5.4 | 无 | 无 `components` 对象（仅有旧顶层 contrast≈0.1257） | number 0–100 分项分 | 缺失；旧 contrast 不是分项对象 | 报告、UI | 中 |
| quality.components.resolution | 5.4 | 无 | 无 `components` 对象 | number 0–100 分项分 | 缺失 | 报告、UI | 中 |
| quality.metrics.laplacian_variance | 5.4 | 无 | DATA quality 无 metrics 对象（内存 QualityReport.metrics 有，但 toJson 未写出） | number ≥0 | 缺失：内存→DATA 投影未实现 | 报告、标定 | 中 |
| quality.metrics.clipped_high_fraction | 5.4 | 无 | DATA quality 无 metrics（仅有旧 overexposed_fraction） | number 0–1 | 缺失；旧 overexposed_fraction 语义相近但不是规范路径 | 报告、标定 | 中 |
| quality.metrics.clipped_low_fraction | 5.4 | 无 | 无 metrics | number 0–1 | 缺失 | 报告、标定 | 中 |
| quality.metrics.glare_fraction | 5.4 | 无 | 无 metrics | number 0–1 | 缺失 | 报告、标定 | 中 |
| quality.metrics.snr_db | 5.4 | 无 | 无 metrics | number dB 有限数 | 缺失；当前未计算全图质量 SNR | 报告、标定 | 中 |
| quality.metrics.gel_area_fraction | 5.4 | 无 | 无 metrics | number 0–1 | 缺失 | 报告、标定 | 中 |
| quality.metrics.gel_short_side_px | 5.4 | 无 | 无 metrics | integer ≥0 px | 缺失 | 报告、标定 | 中 |
| quality.metrics.front_detectability | 5.4 | 无 | DATA quality 无 metrics（内存 QualityReport.metrics 有 `absent`） | `clear` / `faint` / `absent` | 缺失投影；当前内存恒 absent，无真实前沿检测（baseline §9.2 欠账） | 报告、标定、UI | 高 |
| quality.checks | 5.4 | 无 | 无此键 | array<object>；可为空但必须存在 | 缺失容器；元素字段未实例化（见条件表） | 报告、UI | 中 |


## 6. `lanes[]` 每个对象（5.6，共 26 个规范字段）

| 字段路径 | v0.4 出处 | 现状 | 当前实际形状 | 应为什么形状 | 缺失或差异 | 消费者 | 改动风险 |
|---|---|---|---|---|---|---|---|
| lanes[].lane_id | 5.6 | 无 | 无此键；仅 `index`:number（1..8） | string `^L[0-9]{2,}$`，修订内唯一，稳定 ID | 缺失；当前仅按 index 临时推导（代码 getter），未入 DATA；band_id/anchors/manifest 外键都依赖它 | UI、报告、标定、CSV | 高 |
| lanes[].lane_index | 5.6 | 无 | 无此键；旧键 `index`:integer（1..8，连续） | integer 1..N，连续且等于数组顺序 | 字段名不符（index→lane_index）；值域已满足 | UI、报告、CSV、标定 | 高 |
| lanes[].role | 5.6 | 有 | `"marker"` / `"sample"`（字符串） | `sample` / `marker` | 一致（L02：lane1、7=marker，其余 sample） | UI、报告、标定、CSV | 低 |
| lanes[].role_source | 5.6 | 无 | 无此键 | `auto` / `manual` | 缺失；自动/人工角色来源未落盘 | 报告、UI | 中 |
| lanes[].sample_id | 5.6 | 有 | sample 道 `"B001-L02"` 等；marker 道 `null` | string 正则或 null；marker/unassigned=null | 一致（L02 sample 道自动编号，marker null） | UI、报告、CSV、标定 | 低 |
| lanes[].sample_id_source | 5.6 | 有 | sample 道 `"auto"`；marker 道 `"none"` | `manual` / `auto` / `none` | 一致（L02 自动编号 source=auto） | 报告、CSV、标定 | 低 |
| lanes[].sample_id_status | 5.6 | 有 | sample 道 `"assigned"`；marker 道 `"not_applicable"` | `assigned` / `unassigned` / `not_applicable` | 一致 | UI、报告、CSV | 低 |
| lanes[].marker_match_score | 5.6 | 无 | 无此键（内存 MarkerMatch 有 r2/anchorCount，但为 fit R² 非 match score） | number\|null 0–1；非 marker/人工无分=null | 缺失；无兼容的既有字段；需定义 marker 自动匹配分口径 | 标定、报告、UI | 中 |
| lanes[].left_x_px | 5.6 | 无 | 无此键；旧键 `x_left_px`:number（如 lane1=14.5） | number px ≥0 且 < right_x_px ≤ 校正图宽 | 字段名不符（x_left_px→left_x_px）；数值/单位已有 | 报告、UI | 中 |
| lanes[].right_x_px | 5.6 | 无 | 无此键；旧键 `x_right_px`:number（如 lane1=91.5） | number px > left_x_px ≤ 校正图宽 | 字段名不符（x_right_px→right_x_px） | 报告、UI | 中 |
| lanes[].centerline_px | 5.6 | 无 | 无此键；仅有旧标量 `x_center_px`:number（如51.7175） | array<[number,number]> ≥2 点，在 ROI/图内，y 单调不减；从上到下中心线，累计弧长为 s | 缺失；标量中心 x 不是中心线；标定/Rf/积分坐标全部依赖它；见疑义 Q6 | UI、报告、标定 | 高 |
| lanes[].origin_s_px | 5.6 | 无 | 无此键；旧键 `top_ref_y_px`:number=0.0（y 像素，不是弧长） | number\|null px 0–总弧长；未找到 null | 缺失且旧值语义是 y 像素不是 centerline 弧长 s | 标定、报告、CSV、UI | 高 |
| lanes[].front_s_px | 5.6 | 无 | 无此键；旧键 `dye_front_y_px`:number=710.0（y 像素，不是弧长） | number\|null px > origin_s_px ≤ 总弧长；临时参考=ROI 下边界弧长 | 缺失且旧值语义是 y 像素不是弧长；provisional_bottom 无正式 front_s_px | 标定、报告、CSV、UI | 高 |
| lanes[].origin_source | 5.6 | 无 | 无此键 | `auto` / `manual` / `none`；origin_s_px=null 时必须 none | 缺失；当前隐式 top y=0，无来源审计 | 报告、标定 | 中 |
| lanes[].front_source | 5.6 | 有 | 全部 8 道 `"provisional_bottom"` | `auto` / `manual` / `provisional_bottom` / `manual_provisional` / `none` | 一致（L02 临时下边界；与 baseline 实测一致） | UI、报告、CSV、标定 | 低 |
| lanes[].rf_status | 5.6 | 无 | 无此键（无对应旧字段；只能从 front_source 推导） | `valid` / `provisional` / `not_calculable` | 缺失；DATA CSV 需要投影 lane rf_status；当前 writer 由 frontSource 现算 | CSV、UI、报告、标定 | 高 |
| lanes[].profile_s0_px | 5.6 | 无 | 无此键 | number px ≥0，第一采样点弧长 | 缺失；轮廓采样元数据未落盘（见疑义 Q6） | 报告 | 中 |
| lanes[].profile_step_px | 5.6 | 无 | 无此键 | number px >0，等弧长步长 | 缺失；轮廓采样元数据未落盘 | 报告 | 中 |
| lanes[].profile_gray8_mean | 5.6 | 无 | 无此键 | array<number> 0–255，与另两数组等长且长度≥1；极性归一后核心区每采样点均值（扣背景前） | 缺失；未计算/未落盘轮廓数组 | 报告、UI | 中 |
| lanes[].profile_background_gray8_mean | 5.6 | 无 | 无此键 | array<number> 0–255，等长；道局部背景估计均值 | 缺失 | 报告、UI | 中 |
| lanes[].profile_net_gray8_mean | 5.6 | 无 | 无此键 | array<number> 有限可为负，等长；灰度均值−背景均值（诊断，不替二维面积） | 缺失 | 报告、UI | 中 |
| lanes[].band_count | 5.6 | 有 | integer（L02：6,2,2,2,3,2,7,2），等于 bands 同 lane 条数 | integer ≥0，等于 bands 中同 lane 数 | 一致（L02 合计26） | UI、报告、CSV | 低 |
| lanes[].area_au | 5.6 | 无 | 无此键（仅在 writer 的 DATA CSV/manifest lane 行现算投影） | number AU ≥0；该道全部有数值面积条带合计；无带 0 | 缺失；未落在 DATA JSON lanes 元素；需与 bands.area_au 合计一致 | CSV、UI、报告、标定 | 高 |
| lanes[].main_band_id | 5.6 | 无 | 无此键；根层另有旧 `main_band_index`:[{lane_index,band_index}]，不是 lane 字段也不是字符串 ID | string\|null，本道 sample 主带 band_id 或 null；marker/无面积=null | 缺失；旧根数组用零基 lane 内下标无法与 band_id 互验；主带平局/CSV/manifest 投影依赖 | CSV、UI、报告、标定 | 高 |
| lanes[].rf_start | 5.6 | 无 | 无此键（仅 writer 在 CSV/manifest 行从 bands 现算 min） | number\|null 0–1，所有 rf_status=valid/provisional 条带最小 Rf；无则 null | 缺失；未落 DATA JSON；与 bands.rf/rf_status 一致性无法从 JSON 自校验 | CSV、报告、标定 | 高 |
| lanes[].rf_end | 5.6 | 无 | 无此键（仅 writer 现算 max） | number\|null 0–1 ≥ rf_start；无则 null | 缺失；同上 | CSV、报告、标定 | 高 |


## 7. `bands[]` 每个对象（5.7，共 29 个规范字段）

| 字段路径 | v0.4 出处 | 现状 | 当前实际形状 | 应为什么形状 | 缺失或差异 | 消费者 | 改动风险 |
|---|---|---|---|---|---|---|---|
| bands[].band_id | 5.7 | 无 | 无此键；仅按数组顺序/旧 lane_index 隐含位置 | string `^L[0-9]{2,}_B[0-9]{2,}$`，修订内唯一，前缀与 lane 一致 | 缺失；anchors[].band_id、lanes[].main_band_id、报告定位都依赖；当前 DATA 无稳定带 ID | UI、报告、标定、CSV | 高 |
| bands[].lane_id | 5.7 | 无 | 无此键；只有旧 `lane_index`:integer（如1） | string 已存在 lanes[].lane_id | 缺失；外键仍是数字下标而非稳定 lane_id | 报告、标定、CSV | 高 |
| bands[].source | 5.7 | 无 | 无此键 | `auto` / `manual` | 缺失；自动/人工来源未落盘 | 报告、UI | 中 |
| bands[].center_s_px | 5.7 | 无 | 无此键；有旧 `y_center_px`:number（如416.0），是 y 像素 | number px 0–该道总弧长；峰中心弧长 | 缺失/语义不同：没有 centerline 弧长 s，只有 y 像素；直线中心线时需确认 s 与 y 的映射（见疑义 Q6/Q7） | 标定、报告、UI | 高 |
| bands[].migration_distance_px | 5.7 | 无 | 无此键；仅可由 y_center_px 减 top_ref_y_px 近似 | number\|null px，center_s_px−origin_s_px；无起点 null，可在起点前为负 | 缺失；未按弧长/起点计算或落盘 | 标定、报告 | 高 |
| bands[].rf | 5.7 | 有 | number（L02 marker 0.5859/0.6972/…；sample 0.1113/0.3085/…；无 null） | number\|null；rf_status=valid/provisional 时 0–1，否则 null，不钳位 | 数值形状有；因无 rf_status 无法判断何时应 null；L02 marker 0.5859…、sample 0.1113/0.3085 等 | 标定、报告、CSV、UI | 中 |
| bands[].rf_status | 5.7 | 无 | 无此键 | `valid` / `provisional` / `before_origin` / `beyond_front` / `not_calculable`；数值状态才能投影 rf_start/end | 缺失；所有 band 状态只能从 lane front_source 猜；provisional 来源不可审计 | 标定、报告、CSV、UI | 高 |
| bands[].integration_start_s_px | 5.7 | 无 | 无此键；旧 `y_top_px`:number（如391.0）是积分上界 y 像素 | number px 0 ≤ start < end ≤ 总弧长 | 缺失/语义不同：旧积分窗是 y 像素，规范要弧长 s；当前 FWHM 以像素定义，需映射规则（疑义 Q7） | 报告、标定 | 高 |
| bands[].integration_end_s_px | 5.7 | 无 | 无此键；旧 `y_bottom_px`:number（如442.0）是积分下界 y 像素（半开 floor/ceil 取整） | number px > start ≤ 总弧长 | 缺失/语义不同 | 报告、标定 | 高 |
| bands[].gross_gray_sum | 5.7 | 无 | 无此键；仅最终净面积 `area_au` | number\|null ≥0 有限；二维区域极性归一后 8-bit 毛和；无有效面积 null | 缺失；`area_au` 不可分解复核（毛和/背景和）；应来自 quant 积分内部 | 报告、标定、CSV | 中 |
| bands[].background_gray_sum | 5.7 | 无 | 无此键；仅最终净面积 `area_au` | number\|null ≥0 有限；同区域背景估计积分和，同量纲 | 缺失；无法审计整体相减口径 | 报告、标定 | 中 |
| bands[].area_au | 5.7 | 有 | number\|null（如 marker 75500.0/162820.5/…；sample 413806.0/…；无 null） | number\|null ≥0；max(0,gross−background)；null 仅 invalid/无有效面积，不进合计 | 形状有；但当前有 area_au=0.0 仍 valid 的口径缺陷（baseline §6.9，P5 必修），不是形状缺口 | UI、报告、CSV、标定 | 中 |
| bands[].peak_height_gray8 | 5.7 | 无 | 无此键；旧 `peak_height`:number（如81.4） | number\|null 0–255；峰中心相对背景净高度；无有效拟合中心 null | 字段名不符（peak_height→peak_height_gray8）；当前显著度是 prominence 并非峰中心相对背景净高，语义需确认 | 报告、UI、标定 | 中 |
| bands[].snr | 5.7 | 无 | 无此键（计算时局部 `snr` 用于 quant_status，但未落盘） | number ≥0 有限；峰高相对局部噪声标准差倍数 | 缺失；LOQ 判定不可复核 | 报告、标定 | 中 |
| bands[].saturated_fraction | 5.7 | 无 | 无此键（仅用峰区 maxGray 布尔判 saturated） | number 0–1；峰区内达到饱和阈值采样比例 | 缺失；当前只存布尔结论，未按比例/采样口径落盘 | 报告、标定 | 中 |
| bands[].fit_model | 5.7 | 无 | 无此键 | `gaussian` / `emg` / `none`（未拟合/合并=none） | 缺失；阶段三无峰形拟合，应至少显式 none | 报告、标定、UI | 中 |
| bands[].fit_r2 | 5.7 | 无 | 无此键 | number\|null 0–1；none 时 null | 缺失；同上 | 报告、标定 | 中 |
| bands[].fit_parameters | 5.7 | 无 | 无此键 | object\|null；none 为 null，否则模型键见 5.7 | 缺失；同上；模型键见条件表 | 报告、标定 | 中 |
| bands[].overlap_group_id | 5.7 | 无 | 无此键 | string\|null `^O[0-9]{3,}$`；独立峰 null | 缺失；重叠分解组 ID 未落盘 | 报告、标定 | 中 |
| bands[].size_status | 5.7 | 形状不符 | string：sample 用 interpolated/extrapolated/provisional/out_of_range/not_calculable；marker 用 `"not_applicable"`（L02 marker 6 条带全为此值） | 枚举 interpolated / extrapolated / provisional / out_of_range / not_calculable / `marker_assigned`；marker 已赋值应 marker_assigned | 枚举不符：marker 带写了 `not_applicable`（这是 quant/lane 用值），不在 5.7 枚举；应改 `marker_assigned`；sample 值域合法 | UI、报告、CSV、标定 | 高 |
| bands[].size_extrapolated | 5.7 | 有 | boolean（false/true；L02 样例均 false） | boolean；无大小=false；可与 provisional 并用 | 一致（L02 false） | 报告、CSV | 低 |
| bands[].size_bp | 5.7 | 无 | 无此键；旧统一字段 `size_value`:number\|null + `unit`（如 "bp"）；L02 sample 为 null（out_of_range），marker null | number\|null bp >0；interpolated/extrapolated/provisional 时有值；蛋白或其余 null | 缺失：统一 size_value/unit 不能替代两个单位专用字段；无法靠字段名保证单位绑定 | UI、报告、CSV、标定 | 高 |
| bands[].size_kda | 5.7 | 无 | 无此键；蛋白图同样写 `size_value`+`unit:"kDa"`（旧字段） | number\|null kDa >0；规则同 size_bp；核酸 null | 缺失：无 kDa 专用字段；跨单位值放在同一旧字段 | UI、报告、CSV、标定 | 高 |
| bands[].marker_band_index | 5.7 | 无 | 无此键；只有旧 `marker_known_size`:number（仅部分 marker 锚点带，如 lane1 前5个：2000/1000/750/500/250） | integer\|null 1..该 ladder 已知值个数；matched 或 excluded 非空，按定义从大到小1起 | 缺失；ladder 带序号未落盘；稀疏 ladder 的计数语义见疑义 Q4 | 标定、报告 | 中 |
| bands[].marker_value_bp | 5.7 | 无 | 无此键；旧通用 `marker_known_size` 对 bp 数值（如2000.0） | number\|null bp >0；匹配/excluded 且核酸 ladder 非空 | 缺失：旧字段单位通用、无 marker 状态；应拆分 bp/kDa | 标定、报告、CSV、UI | 高 |
| bands[].marker_value_kda | 5.7 | 无 | 无此键；旧通用 `marker_known_size`（蛋白图同样放 kDa 数值） | number\|null kDa >0；规则同 marker_value_bp；核酸 null | 缺失：无 kDa 专用字段 | 标定、报告、CSV、UI | 高 |
| bands[].marker_match_status | 5.7、5.10 | 无 | 无此键；旧 `marker_known_size` 为 null 的 marker 带无法区分 unmatched/excluded，sample 带也没有显式 `not_marker` | `matched` / `unmatched` / `excluded` / `not_marker`；sample 全 not_marker | 缺失；剪枝掉的锚点与未匹配带混在 marker_known_size=null；状态不可审计 | 标定、报告、UI | 高 |
| bands[].quant_status | 5.7 | 有 | string：sample `valid`/`saturated`/`below_loq`/`invalid`；marker `not_applicable` | `valid` / `below_loq` / `saturated` / `invalid` / `not_applicable` | 枚举一致（L02 lane2 第1带 valid、第2带 saturated；lane8 `valid`+area 0 属口径缺陷非形状） | UI、报告、CSV、标定 | 低 |
| bands[].relative_percent | 5.7 | 有 | number\|null（如 lane2 [0.0,100.0]；lane3 [1.0979274486128712,98.90207255138714]；marker null） | number\|null 0–100；仅 sample 有数值 area_au 的带按同 lane 全部有数值面积条带和分母计算；marker null | 形状/值域一致（L02）；分母含 below_loq/saturated；area 为0仍算 0.0 属面积口径问题 | UI、报告、CSV、标定 | 低 |


## 8. `calibration{}` 及 `anchors[]`（5.8）

| 字段路径 | v0.4 出处 | 现状 | 当前实际形状 | 应为什么形状 | 缺失或差异 | 消费者 | 改动风险 |
|---|---|---|---|---|---|---|---|
| calibration.fit_status | 5.8 | 有 | `"valid"`（L02；L04 calibration=null） | string `valid` / `rejected`；正式提交只能 valid；草稿诊断可 rejected | L02 一致；无标曲/无 marker 时对象为 null 不在字段形状内（疑义 Q2） | 标定、报告、UI、CSV | 高 |
| calibration.fit_method | 5.8 | 无 | 无此键 | string 固定 `ols` | 缺失；算法 OLS 但未写入；无方法审计 | 标定、报告 | 中 |
| calibration.ladder_id | 5.8 | 无 | calibration 内无此键；额外键 `quantification.ladder_id="ladder_100bp"` 放错对象且只记了一根 ladder | string ladder profile ID `^[A-Za-z0-9][A-Za-z0-9._-]{0,31}$` | 缺失于 calibration；L02 实际两根 ladder（100bp lane1 + 1kb lane7），单值字段如何表达见疑义 Q1 | 标定、报告、UI | 高 |
| calibration.ladder_name | 5.8 | 无 | 无此键 | string 1–64 字符显示名；不参与语义哈希 | 缺失；多 ladder 情况同 Q1 | 报告 | 中 |
| calibration.ladder_definition_sha256 | 5.8 | 无 | 无此键 | string 64 hex；ladder 语义定义（ID、版本、单位、已知值）JCS+SHA-256；不含显示名/排序 | 缺失；多 ladder/稀疏 ladder 语义见 Q1/Q3 | 标定、报告 | 高 |
| calibration.marker_lane_ids | 5.8 | 无 | 无此键（可从 root lanes role=marker 反向推导 lane1/lane7，但无稳定 lane_id） | array<string> 非空，均为 role=marker 的 lane_id，无重复；不占 sample_id | 缺失；无 marker 的 L04 下“非空”要求如何满足见 Q2 | 标定、报告、CSV | 高 |
| calibration.curve_a_log10_size | 5.8 | 无 | 无此键；旧 `a`:number=-3.1249120504038843（实际语义是斜率） | number\|null log10(bp/kDa) 截距 a；valid 必有值 | 名称与语义都错位：现有 a 是 log10(size)=a·Rf+b 的斜率（负）；v0.4 要截距 a（按现有 b≈5.1412）；需重命名+交换语义，并核对 manifest curve_a 列 | 标定、报告、CSV、UI | 高 |
| calibration.curve_b_log10_size_per_rf | 5.8 | 无 | 无此键；旧 `b`:number=5.141239366318153（实际语义是截距） | number\|null log10(大小)/Rf 斜率 b；valid 时必须 <0 | 名称与语义都错位：现有 b 是截距（正）；v0.4 要斜率 b（按现有 a≈-3.1249） | 标定、报告、CSV、UI | 高 |
| calibration.curve_r2 | 5.8 | 无 | 无此键；旧 `r2`:number=0.9975155146646997 | number\|null 0–1；valid 时 ≥配置阈值 | 字段名不符（r2→curve_r2）；数值形状在范围 | 标定、报告、CSV、UI | 中 |
| calibration.n_anchors | 5.8 | 无 | 无此键；旧 `n_points`:integer=12 | integer ≥0；valid 时满足配置下限；等于 anchors.length | 字段名不符（n_points→n_anchors）；数值12与已知锚点数一致 | 标定、报告、CSV、UI | 中 |
| calibration.rf_basis_status | 5.8 | 无 | 无此键 | `valid` / `provisional`；按参与锚点 rf_status 汇总（任一 provisional→provisional） | 缺失；无法从 calibration 自身审计 provisional 依据；L02 全临时前沿应 provisional | 标定、报告、CSV、UI | 高 |
| calibration.rf_min_anchor | 5.8 | 无 | 无此键；旧 `rf_min`:number=0.37183098591549296 | number\|null 0–1；valid 时必有，<rf_max_anchor | 字段名不符（rf_min→rf_min_anchor） | 标定、报告 | 中 |
| calibration.rf_max_anchor | 5.8 | 无 | 无此键；旧 `rf_max`:number=0.8676056338028169 | number\|null 0–1；valid 时必有，>rf_min_anchor | 字段名不符（rf_max→rf_max_anchor） | 标定、报告 | 中 |
| calibration.rmse_log10_size | 5.8 | 无 | 无此键（未计算/未落盘） | number\|null log10大小；valid 时必有；锚点残差均方根 | 缺失；拟合残差审计缺失 | 标定、报告 | 中 |
| calibration.extrapolation_margin_rf | 5.8 | 无 | 无此键（参数在 parameters_snapshot rf.extrapolation_margin=0.05） | number ≥0；生效数值见快照；calibration 内必须写 | 缺失；需从快照投影写入并保持同值 | 标定、报告、CSV | 中 |
| calibration.anchors | 5.8 | 无 | 无此键；仅 bands 上 marker_known_size 透露部分锚点，无 band_id/lane_id 关联对象 | array<object>；通过门禁且未人工排除的拟合锚点；可为空；长度=n_anchors，按 lane_index、center_s_px 排序 | 缺失；L02 fit_status=valid/n_anchors=12 时应有12个对象；字段见下表 | 标定、报告、CSV、UI | 高 |
| calibration.anchors[].band_id | 5.8 | 无 | 无 anchors 数组，无法出现此键 | string，marker 道 marker_match_status=matched 的 band_id | 缺失（依赖 bands[].band_id） | 报告、标定 | 高 |
| calibration.anchors[].lane_id | 5.8 | 无 | 无 anchors 数组，无法出现此键 | string，marker 道 lane_id | 缺失（依赖 lanes[].lane_id） | 报告、标定 | 高 |
| calibration.anchors[].assigned_size_bp | 5.8 | 无 | 无 anchors 数组；bands 上旧 marker_known_size 含 bp 数值 | number\|null bp >0；核酸已知值；蛋白 null | 缺失；应和 marker_value_bp 一致但拆为锚点视图 | 报告、标定 | 高 |
| calibration.anchors[].assigned_size_kda | 5.8 | 无 | 无 anchors 数组；蛋白图旧 marker_known_size 含 kDa 数值 | number\|null kDa >0；蛋白已知值；核酸 null | 缺失 | 报告、标定 | 高 |
| calibration.anchors[].rf | 5.8 | 无 | 无 anchors 数组；bands[].rf 有对应数值 | number 0–1；该 marker 带 Rf，可来自 provisional | 缺失；无法从 calibration 自审计锚点 rf | 报告、标定 | 高 |
| calibration.anchors[].rf_status | 5.8 | 无 | 无 anchors 数组 | `valid` / `provisional`；由该锚点基准决定 | 缺失；无法汇总 rf_basis_status | 报告、标定 | 高 |
| calibration.anchors[].log10_size | 5.8 | 无 | 无 anchors 数组 | number 有限，等于 log10(赋值数值) | 缺失 | 报告、标定 | 中 |
| calibration.anchors[].residual_log10_size | 5.8 | 无 | 无 anchors 数组 | number 有限；y_observed−(a+b·rf)；正=高于拟合线 | 缺失；拟合残差不可审计 | 报告、标定 | 中 |


## 9. 根层 `quantification`（5.9）

| 字段路径 | v0.4 出处 | 现状 | 当前实际形状 | 应为什么形状 | 缺失或差异 | 消费者 | 改动风险 |
|---|---|---|---|---|---|---|---|
| quantification.area_unit | 5.9 | 有 | `"gray8_px"` | 固定 `gray8_px` | 一致 | 报告、CSV、标定 | 低 |
| quantification.bit_depth_mapping | 5.9 | 有 | `"linear_full_scale_to_8bit"` | 固定 `linear_full_scale_to_8bit` | 字符串一致；实现16-bit仍抛 UnsupportedBitDepth（语义口径未落地，已知限制） | 报告、标定 | 中 |
| quantification.gray8_conversion | 5.9 | 有 | `"bt601_luma_weighted_round"` | string 生效方法标识（如 native_gray / bt601_luma / configured_other；应配置确定） | 形状有；值不在列举示例内，且快照无 quantification.gray8_method 对应键；是否允许自定义见疑义 Q10 | 报告、标定 | 中 |
| quantification.band_polarity | 5.9 | 有 | `"bright_bands_on_dark"`（L02） | `bright_bands_on_dark` / `dark_bands_on_bright`；同修订不混用 | 一致（L02 未取反；L03/L05 dark_bands_on_bright） | 报告、标定 | 低 |
| quantification.percent_basis | 5.9 | 有 | `"within_lane_all_sample_bands"` | 固定 `within_lane_all_sample_bands` | 一致 | 报告、CSV、标定 | 低 |
| quantification.main_band_rule | 5.9 | 有 | `"largest_area"` | 固定 `largest_area`；平局见5.10 | 一致 | 报告、CSV、标定 | 低 |


## 10. 根层 `warnings[]` 元素（5.12）

| 字段路径 | v0.4 出处 | 现状 | 当前实际形状 | 应为什么形状 | 缺失或差异 | 消费者 | 改动风险 |
|---|---|---|---|---|---|---|---|
| warnings[].code | 5.12 | 有 | L02 两项：`"FRONT_NOT_FOUND"`、`"RF_PROVISIONAL"` | string ^[A-Z][A-Z0-9_]+$；稳定代码 | 格式一致；RF_PROVISIONAL 非规范示例但符合正则；需登记为稳定代码 | 报告、UI | 低 |
| warnings[].severity | 5.12 | 有 | 两项均 `"warning"` | `info` / `warning` / `error`；正式 error 只可单带隔离 | 一致 | 报告、UI | 低 |
| warnings[].module | 5.12 | 有 | 两项均 `"rf"` | `quality`/`geometry`/`lane`/`band`/`rf`/`calibration`/`quantification`/`edit` | 一致 | 报告、UI | 低 |
| warnings[].lane_id | 5.12 | 有 | 两项均 `null` | 已存在 lane_id 或 null | 形状一致（全局告警 lane_id=null）；但无法定位具体道，且无稳定 lane_id 字段可引用 | 报告、UI | 中 |
| warnings[].band_id | 5.12 | 有 | 两项均 `null` | 已存在 band_id 或 null | 形状一致；无稳定 band_id 字段可引用 | 报告、UI | 中 |
| warnings[].message | 5.12 | 有 | `"no reliable dye front; provisional_bottom is the ROI lower boundary"` / `"Rf basis is provisional (front_source=provisional_bottom)"` | 1–500 字符可读说明，不代替状态/数值 | 一致（两条均短字符串） | 报告、UI | 低 |


## 11. 条件/未实例化字段（不计入缺口合计）

| 字段路径 | v0.4 出处 | 现状 | 当前实际形状 | 应为什么形状 | 缺失或差异 | 消费者 | 改动风险 |
|---|---|---|---|---|---|---|---|
| corrections[].edit_id | 5.11 | 无（空数组未实例化） | `corrections=[]`，无元素 | string ^E[0-9]{4,}$，同一修订链唯一 | 初始空数组合法；元素形状未观测，不计入缺口 | 报告、UI | 高 |
| corrections[].edited_at | 5.11 | 无（空数组未实例化） | `corrections=[]` | RFC3339 带偏移事件时间 | 同上 | 报告、UI | 高 |
| corrections[].operator | 5.11 | 无（空数组未实例化） | `corrections=[]` | operator 正则 | 同上 | 报告 | 高 |
| corrections[].target_type | 5.11 | 无（空数组未实例化） | `corrections=[]` | `geometry`/`lane`/`anchor`/`band`/`ladder`/`calibration` | 同上 | 报告、标定 | 高 |
| corrections[].target_id | 5.11 | 无（空数组未实例化） | `corrections=[]` | string\\|null 目标 ID | 同上 | 报告 | 高 |
| corrections[].action | 5.11 | 无（空数组未实例化） | `corrections=[]` | 按 target_type 的动作枚举 | 同上 | 报告 | 高 |
| corrections[].before | 5.11 | 无（空数组未实例化） | `corrections=[]` | 合法 JSON 值；可 null | 同上 | 报告 | 高 |
| corrections[].after | 5.11 | 无（空数组未实例化） | `corrections=[]` | 合法 JSON 值；可 null | 同上 | 报告 | 高 |
| corrections[].reason | 5.11 | 无（空数组未实例化） | `corrections=[]` | 去空白后1–500字符，必填 | 同上 | 报告 | 高 |
| corrections[].base_revision | 5.11 | 无（空数组未实例化） | `corrections=[]` | integer ≥1 且 <当前修订号 | 同上 | 报告 | 高 |
| bands[].fit_parameters.amplitude_gray8 | 5.7 | 无（条件未触发） | fit_model/fit_parameters 均缺，无拟合 | number >0；gaussian/emg 拟合峰幅度 8-bit灰度 | 条件字段（fit_model≠none 才必须）；当前未实现拟合，不计入强制缺口 | 报告、标定 | 中 |
| bands[].fit_parameters.center_s_px | 5.7 | 无（条件未触发） | 无拟合 | number px；gaussian 必须等于 band.center_s_px 且在积分区间内 | 条件字段；且 center_s_px 本身缺失 | 报告、标定 | 中 |
| bands[].fit_parameters.sigma_px | 5.7 | 无（条件未触发） | 无拟合 | number px >0；gaussian 宽度参数 | 条件字段 | 报告、标定 | 中 |
| bands[].fit_parameters.mu_s_px | 5.7 | 无（条件未触发） | 无拟合 | number px；emg 位置参数，位于积分区间内 | 条件字段 | 报告、标定 | 中 |
| bands[].fit_parameters.tau_px | 5.7 | 无（条件未触发） | 无拟合 | number px >0；emg 指数衰减参数 | 条件字段 | 报告、标定 | 中 |
| bands[].fit_parameters.amplitude_gray8（emg） | 5.7 | 无（条件未触发） | 无拟合 | number >0；emg 峰幅度 | 条件字段；emg 与 gaussian 共用键名 amplitude_gray8 | 报告、标定 | 中 |
| bands[].fit_parameters.sigma_px（emg） | 5.7 | 无（条件未触发） | 无拟合 | number px >0；emg 高斯部分宽度 | 条件字段 | 报告、标定 | 中 |
| quality.checks[].code | 5.4 | 无（checks缺失，元素未实例化） | 无 checks 数组 | string ^[A-Z][A-Z0-9_]+$ | 条件元素字段（checks 可为空但容器必须存在）；容器缺失已计；元素未实例化不计 | 报告、UI | 中 |
| quality.checks[].severity | 5.4 | 无（checks缺失，元素未实例化） | 无 checks 数组 | `info` / `warning` / `error` | 条件元素字段；同上 | 报告、UI | 中 |
| quality.checks[].passed | 5.4 | 无（checks缺失，元素未实例化） | 无 checks 数组 | boolean 是否通过该检查 | 条件元素字段；同上 | 报告、UI | 中 |
| quality.checks[].value_number | 5.4 | 无（checks缺失，元素未实例化） | 无 checks 数组 | number\|null 实测值 | 条件元素字段；同上 | 报告、UI | 中 |
| quality.checks[].threshold_number | 5.4 | 无（checks缺失，元素未实例化） | 无 checks 数组 | number\|null 生效阈值（来自快照） | 条件元素字段；同上 | 报告、UI | 中 |
| quality.checks[].message | 5.4 | 无（checks缺失，元素未实例化） | 无 checks 数组 | string 1–500 字符可读说明 | 条件元素字段；同上 | 报告、UI | 中 |


## 附录 C. 实际存在但 v0.4 未定义的字段（额外/旧形状，不计入缺口合计）

| 字段路径 | v0.4 出处 | 现状 | 当前实际形状 | 应为什么形状 | 缺失或差异 | 消费者 | 改动风险 |
|---|---|---|---|---|---|---|---|
| `root `algo_version`` | —（v0.4无） | 额外（规范无此字段） | `"0.1"` | 不存在此规范字段 | 阶段二旧名；与新 `algorithm_version` 重复；双写来源歧义 | 迁移/清理决策 | 风险：中 |
| `root `analyzed_at`` | —（v0.4无） | 额外（规范无此字段） | `"2026-12-27T12:00:00.000+08:00"` | 不存在此规范字段 | 阶段二旧名；与新 `created_at` 同值；任务/测试仍用 analyzed_at | 迁移/清理决策 | 风险：中 |
| `root `batch`` | —（v0.4无） | 额外（规范无此字段） | `"20261227_B001"` | 不存在此规范字段 | 阶段二旧名；与 `batch_id` 重复 | 迁移/清理决策 | 风险：中 |
| `root `main_band_index`` | —（v0.4无） | 额外（规范无此字段） | array<{lane_index:integer, band_index:integer\|null}>（L02 8项） | 不存在此规范字段 | 旧根数组用零基 lane 内下标定位主带；v0.4 要 lanes[].main_band_id 字符串；且无法与 band_id 互验 | 迁移/清理决策 | 风险：高 |
| `root `params_snapshot_sha256`` | —（v0.4无） | 额外（规范无此字段） | `"cb6b622073bdc453"`（16 hex） | 不存在此规范字段 | 旧字段仅 16 位 config hash；v0.4 要 64 位完整 snapshot SHA，并与 manifest run 列一致；manifest 当前也投影此16位值 | 迁移/清理决策 | 风险：高 |
| `root `project`` | —（v0.4无） | 额外（规范无此字段） | `"GT-LAB"` | 不存在此规范字段 | 阶段二旧名；与 project_code 重复 | 迁移/清理决策 | 风险：中 |
| `root `raw_file`` | —（v0.4无） | 额外（规范无此字段） | `"RAW_GT-LAB_L02_20261227_110500.jpg"` | 不存在此规范字段 | 阶段二旧名；与 raw_image.file_name 重复且扩展名 .jpg | 迁移/清理决策 | 风险：中 |
| `root `raw_sha256_12`` | —（v0.4无） | 额外（规范无此字段） | `"4c3d1654d858"`（12 hex） | 不存在此规范字段 | 旧简写；完整 hash在 raw_image.sha256；仅 manifest 列允许12位 | 迁移/清理决策 | 风险：低 |
| `root `status_reasons`` | —（v0.4无） | 额外（规范无此字段） | array<string>（L02 4项） | 不存在此规范字段 | 旧诊断字符串数组；v0.4 用 warnings[] 结构化对象；应与 warnings 去重/归档 | 迁移/清理决策 | 风险：中 |
| `root `unit`` | —（v0.4无） | 额外（规范无此字段） | `"bp"`（L02）/`"kDa"`（L03/L05） | 不存在此规范字段 | 阶段二旧名/旧单位字符串；与 size_unit 重复且蛋白图大写枚举不合规 | 迁移/清理决策 | 风险：高 |
| `lanes[].index` | —（v0.4无） | 额外（规范无此字段） | integer（1..8） | 不存在此规范字段 | 旧 lane_index 名 | 迁移/清理决策 | 风险：高 |
| `lanes[].x_left_px / lanes[].x_right_px` | —（v0.4无） | 额外（规范无此字段） | number（如14.5/91.5） | 不存在此规范字段 | v0.4 字段名是 left_x_px / right_x_px | 迁移/清理决策 | 风险：中 |
| `lanes[].x_center_px` | —（v0.4无） | 额外（规范无此字段） | number（如51.717534284401694） | 不存在此规范字段 | 标量中心；非规范 centerline_px，易被误当中心线 | 迁移/清理决策 | 风险：中 |
| `lanes[].top_ref_y_px` | —（v0.4无） | 额外（规范无此字段） | number（0.0） | 不存在此规范字段 | 旧 y 像素起点；非 origin_s_px 弧长 | 迁移/清理决策 | 风险：高 |
| `lanes[].dye_front_y_px` | —（v0.4无） | 额外（规范无此字段） | number（710.0） | 不存在此规范字段 | 旧 y 像素前沿参考；非 front_s_px 弧长 | 迁移/清理决策 | 风险：高 |
| `lanes[].status_reasons` | —（v0.4无） | 额外（规范无此字段） | array<string>（L02 各道 []） | 不存在此规范字段 | 旧 lane 诊断字符串；v0.4 用 warnings；非规范字段 | 迁移/清理决策 | 风险：低 |
| `bands[].lane_index` | —（v0.4无） | 额外（规范无此字段） | integer（1..8） | 不存在此规范字段 | 旧数字外键；v0.4 要 lane_id 字符串 | 迁移/清理决策 | 风险：高 |
| `bands[].marker_known_size` | —（v0.4无） | 额外（规范无此字段） | number（部分 marker 锚点为已知大小；其余缺省） | 不存在此规范字段 | 旧通用已知大小字段；v0.4 拆 marker_value_bp/marker_value_kda + marker_match_status + marker_band_index；无法表达 unmatched/excluded/not_marker | 迁移/清理决策 | 风险：高 |
| `bands[].peak_height` | —（v0.4无） | 额外（规范无此字段） | number（如81.4） | 不存在此规范字段 | 旧名/旧量；v0.4 要 peak_height_gray8 且语义为峰中心相对背景净高 | 迁移/清理决策 | 风险：中 |
| `bands[].size_value` | —（v0.4无） | 额外（规范无此字段） | number\|null | 不存在此规范字段 | 旧统一大小值；v0.4 要 size_bp 与 size_kda 分列；当前与 `unit` 成对 | 迁移/清理决策 | 风险：高 |
| `bands[].unit` | —（v0.4无） | 额外（规范无此字段） | string（`bp` / `kDa`） | 不存在此规范字段 | 旧伴随单位；v0.4 band 无 unit 字段（单位由 size_bp/size_kda 字段名表达）；蛋白值大写 | 迁移/清理决策 | 风险：高 |
| `bands[].y_top_px / y_bottom_px / y_center_px` | —（v0.4无） | 额外（规范无此字段） | number（L02 例391.0/442.0/416.0） | 不存在此规范字段 | 旧 rectified y 像素/积分行界；v0.4 要 center_s_px/integration_start_s_px/integration_end_s_px 弧长 | 迁移/清理决策 | 风险：高 |
| `bands[].status_reasons` | —（v0.4无） | 额外（规范无此字段） | array<string>（部分带如 ["MERGED_PEAK"]） | 不存在此规范字段 | 旧带级诊断字符串；v0.4 用 warnings[]，且仅部分带出现导致带对象键集合不统一 | 迁移/清理决策 | 风险：中 |
| `calibration.a` | —（v0.4无） | 额外（规范无此字段） | number（-3.1249120504038843） | 不存在此规范字段 | 实际是斜率；v0.4 curve_a_log10_size 是截距（语义错位） | 迁移/清理决策 | 风险：高 |
| `calibration.b` | —（v0.4无） | 额外（规范无此字段） | number（5.141239366318153） | 不存在此规范字段 | 实际是截距；v0.4 curve_b_log10_size_per_rf 是斜率（语义错位） | 迁移/清理决策 | 风险：高 |
| `calibration.r2` | —（v0.4无） | 额外（规范无此字段） | number（0.9975155146646997） | 不存在此规范字段 | 旧名；v0.4 用 curve_r2 | 迁移/清理决策 | 风险：中 |
| `calibration.n_points` | —（v0.4无） | 额外（规范无此字段） | integer（12） | 不存在此规范字段 | 旧名；v0.4 用 n_anchors | 迁移/清理决策 | 风险：中 |
| `calibration.rf_min / calibration.rf_max` | —（v0.4无） | 额外（规范无此字段） | number（0.37183098591549296 / 0.8676056338028169） | 不存在此规范字段 | 旧名；v0.4 用 rf_min_anchor / rf_max_anchor | 迁移/清理决策 | 风险：中 |
| `calibration.unit` | —（v0.4无） | 额外（规范无此字段） | string（`bp` / `kDa`） | 不存在此规范字段 | 旧伴随单位；v0.4 calibration 无 unit 字段（由 root.size_unit/assay_type 与 size_* 字段绑定） | 迁移/清理决策 | 风险：中 |
| `quality.blur` | —（v0.4无） | 额外（规范无此字段） | number（38.01146234601342） | 不存在此规范字段 | 旧名，值为 Laplacian 方差原值；v0.4 用 metrics.laplacian_variance 且要求 metrics 对象 | 迁移/清理决策 | 风险：中 |
| `quality.contrast` | —（v0.4无） | 额外（规范无此字段） | number（0.12568906690127907） | 不存在此规范字段 | 旧标量对比度；v0.4 用 components.contrast 0–100 | 迁移/清理决策 | 风险：中 |
| `quality.overexposed_fraction` | —（v0.4无） | 额外（规范无此字段） | number（0.005144369984280632） | 不存在此规范字段 | 旧名；v0.4 用 metrics.clipped_high_fraction / glare_fraction 等细分 | 迁移/清理决策 | 风险：中 |
| `quality.tilt_angle_deg` | —（v0.4无） | 额外（规范无此字段） | number（0.0） | 不存在此规范字段 | 旧质量诊断字段；v0.4 quality 无此字段（几何旋转在 geometry.rotation_correction_deg） | 迁移/清理决策 | 风险：低 |
| `quantification.ladder_id` | —（v0.4无） | 额外（规范无此字段） | `"ladder_100bp"` | 不存在此规范字段 | v0.4 quantification 无此字段；ladder 标识应在 calibration.ladder_id；L02双ladder只记第一根 | 迁移/清理决策 | 风险：高 |

## 12. 关键结论

1. **缺多少**：按字段槽位计，主表 162 个规范字段中只有 73 个形状通过；89 个有缺口，其中 82 个字段完全缺失、7 个同名存在但形状/枚举不符。最集中的是三组元素对象：`lanes[]` 26 个字段只 6 个通过；`bands[]` 29 个字段只 5 个通过；`calibration{}`+`anchors[]` 24 个字段只 `fit_status` 1 个通过。
2. **结构现状**：根层 `geometry`、`raw_image`、`parameters_snapshot`、`quantification`、`warnings` 的容器/多数叶子已由阶段三 `v04Extras` 写入；真正的空白在 `lanes[]`、`bands[]`、`calibration{}` 与 `quality`，它们仍是阶段二简化模型，不是 v0.4。
3. **高风险字段（必须优先决策/投影，不能只做改名）**：
   - **`calibration.curve_a_log10_size` / `curve_b_log10_size_per_rf` 语义错位**：现有 `a=-3.124912…` 是斜率、`b=5.141239…` 是截距；v0.4 要 `a` 截距、`b` 负斜率。直接重命名会把所有标定与 manifest `curve_a/curve_b` 写反；必须先定义迁移/新算法版本。
   - **ID 与外键链断裂**：`lanes[].lane_id`、`bands[].band_id`、`bands[].lane_id`、`calibration.anchors[].band_id/lane_id`、`lanes[].main_band_id`、`calibration.marker_lane_ids` 全部缺失/旧形状；当前只有数字 `index/lane_index` 和根 `main_band_index` 下标，无法组成 v0.4 自洽校验外键。
   - **坐标/弧长链断裂**：`lanes[].centerline_px/origin_s_px/front_s_px/origin_source/rf_status/profile_*` 与 `bands[].center_s_px/migration_distance_px/integration_start_s_px/integration_end_s_px/rf_status` 缺失；现有 `y_*`、`top_ref_y_px`、`dye_front_y_px` 是 rectified y 像素，不是沿中心线累计弧长 s；影响标定、报告、CSV 的 Rf/积分语义。
   - **`bands[].size_status` 枚举错值**：marker 带写成 `not_applicable`，v0.4 5.7/5.10 要 `marker_assigned`；sample 的 size 值都挤在旧 `size_value`+`unit`，缺 `size_bp/size_kda` 与 marker_value_* 分列，且缺 `marker_match_status/marker_band_index`，会直接影响 manifest/CSV 状态投影与报告。
   - **`calibration` 无 anchor 明细且 `rf_basis_status/rf_min_anchor/rf_max_anchor/rmse_log10_size/extrapolation_margin_rf/fit_method` 缺失**：L02 虽 `fit_status=valid,n_points=12`，JSON 并不能复算/审计锚点；`rf_basis_status` 缺失使 provisional 依据不可从 calibration 读出。
   - **`analysis_id` 格式不符**：实际是文件名式 `GT-LAB_L02_…_v0.1_r0001`，非 `<RAW 基名>:<V>:r<4+位>`；改格式会同时影响文件名/manifest/目录/测试。
   - **根 `quality` 仍是阶段二简化结构**：`score` 0–1 而非 0–100，缺 `warnings_acknowledged`、六个 `components.*`、八个 `metrics.*`、`checks`；`score` 分数尺度不符是 UI/报告/重标定的硬风险。
   - **哈希口径**：`parameters_snapshot.config_sha256`/`ladder_library_sha256`/根 `parameters_snapshot_sha256` 形状是 64 hex，但当前生成算法分别是 canonical YAML text / 自建排序 JSON，不是已证实的 RFC 8785 JCS；manifest 还写 16 位旧 `params_snapshot_sha256`。若不重算，标定快照不可信。
   - **单位/枚举**：蛋白图根 `size_unit/unit="kDa"`，v0.4 5.2 写 `bp`/`kda` 小写；`geometry.method` 回退分支 `fallback_full_frame` 不在 5.5 `auto/manual`；`quantification.gray8_conversion="bt601_luma_weighted_round"` 不在示例值，是否允许自定义要问。
4. **中低风险（可批量投影但需保持一致性）**：`geometry` 7 字段基本齐全（除 method 枚举跨图）；`raw_image` 12 键齐全但 `file_name` 是 `.jpg` 夹具原名而非规范 PNG；`warnings[]` 形状合规（2 条 L02）；`quantification` 6 规范键齐全但多出 `ladder_id`；旧字段 `algo_version/analyzed_at/...` 与规范新名双写，清理前需兼容读取。

## 13. 疑义（v0.4 不清楚处，提问；未自行解释）

以下问题影响字段投影实现，需规范方/负责人裁决后才能动手改代码；本清单未把疑义当已决口径：

1. **Q1 多 ladder 与单 `calibration` 对象**：5.8 的 `ladder_id`/`ladder_name`/`ladder_definition_sha256` 是单值，但 L02 左侧 marker 是 100 bp ladder、右侧 marker 是 1 kb ladder（baseline §5.7 已确认首末两道独立 marker）。同一 `calibration{}` 应如何表达两根不同 ladder？是否允许一个校准对象只描述合并曲线而 ladder 字段取某一根？还是要新增每 anchor/每 lane 的 ladder 引用（这属于 schema 变更，需指示）？
2. **Q2 无 marker/无标曲时的 `calibration` 形状**：5.2 规定根 `calibration` 为必需 object；5.8 `fit_status` 只有 `valid`/`rejected` 且“已提交正式修订只能 valid”；`marker_lane_ids` 要求非空且均为 marker 道。L04 无 marker、当前实际写 `calibration: null`；应写 `rejected` 对象的哪些字段（系数/锚点/rmse 空值？`marker_lane_ids: []` 是否允许）还是 null 合法？
3. **Q3 ladder 语义哈希的输入边界**：3.1/5.8 要求 `ladder_definition_sha256` 覆盖 ID、profile 版本、单位、已知值，不含显示名/排序；实际 ladder 定义有可见但未标注的 `null` 槽位（LabXchange 10 个可见带仅 3 个已知值）、且当前定义无 profile 版本字段。`null` 可见带位/轮廓位置是否进入语义记录？profile 版本从哪里取？`kDa` 与 `kda` 哪个进入哈希？
4. **Q4 `marker_band_index` 的“已知值个数”与稀疏 ladder**：5.7 写 `1..该 ladder 已知值个数` 且“按定义从大到小 1 起”，但 L03 的 ladder 有 10 个可见带、仅 3 个标注值（50/37/25）。索引是对“已知值序列”还是“全部可见带位”编号？未标注槽位（null）是否有编号？剔除离群锚点后该带的 `marker_band_index`/`marker_value_*` 是否保留？
5. **Q5 `marker_match_status` 的自动剪枝对应哪种状态**：5.10 只定义 matched/unmatched/excluded/not_marker，其中 `excluded` 是“人工排除 matched 带”；当前阶段三自动拟合为达 R² 门槛会剪掉残差最大锚点（例如 L02 lane1 的 100 bp 带从 anchor 中剔除）。被自动剪掉的候选带应写 `unmatched` 还是 `excluded`？`matched` 是否必须唯一对应一个已知尺寸、多个检测带对应同一 ladder 值如何处理？
6. **Q6 中心线/弧长采样定义**：5.6 的 `centerline_px` 要求“≥2 点、在 ROI/图内、y 单调不减”，但没有规定如何从自动检出的左右边界得到中心线（直线竖直？需要骨架/曲线？），`center_s_px`/`origin_s_px`/`front_s_px` 的弧长 s 从中心线哪一点起算、首点 s 是否恒 0？`profile_s0_px`、`profile_step_px` 与“道核心区”的采样宽度（6.6 提 `lane.core_width_fraction`，v0.4 5.6 未定义算法）如何取？
7. **Q7 积分端点从像素/FWHM 到弧长 s**：6.6/5.10 的 `integration_start_s_px/end_s_px` 是沿中心线弧长；阶段三在 rectified y 像素上用 `centerY±k·FWHM` 定义积分窗。若中心线为竖直直线，是否允许 `s = y`（以及 `center_s_px = y_center_px`）直接投影？弯曲中心线时积分窗在 s 上如何取（同一 y 横截面还是法向窗）？
8. **Q8 `fit_parameters`/EMG 模型定义**：5.7 说模型公式由“算法版本注册表”定义，但 v0.4 未给出公式/注册表；EMG 的 `mu_s_px` 与 `center_s_px` 关系（center 是 mu、mode 还是均值）、`amplitude_gray8` 是幅度还是峰高、拟合失败时 `fit_model` 应写 `none` 还是保留模型名？在钉死前无法实现这些条件字段。
9. **Q9 `geometry.method` 回退取值**：v0.4 5.5 只允许 `auto`/`manual`，但 baseline §4（v3.4）又写回退用 `fallback_full_frame`/`confidence=0`。两者冲突时以 v0.4 为权威时回退应写什么值？`fallback_full_frame` 是否应登记为规范枚举（需改 v0.4）还是回退写 `auto` 并在 warnings 记 `GEOMETRY_FALLBACK`？
10. **Q10 `quantification.gray8_conversion` 闭集还是开放标识**：5.9 取值范围写“生效方法标识，如 `native_gray` / `bt601_luma` / `configured_other`”，用“如”而非严格枚举；实际输出 `bt601_luma_weighted_round`。此值是否合法？若允许自定义，是否必须同时有快照键 `quantification.gray8_method`（6.6）与之逐字对应？
11. **Q11 `parameters_snapshot.parameters` 键集合与“同族键”**：6.6 表写“必含参数键（或同族键）”，示例键为 `geometry.rectified_width_px`、`quality.weights.exposure/glare/geometry/contrast/resolution`（六项）、`quality.pass_score/reject_score`、`quantification.*` 等；实际仅 53 键且用 `image.rectified_max_width_px`、`quality.weights.background/front/saturation`（四项）、`band.*` 等不同族，并含 4 个阶段二死键。快照必须逐字包含 6.6 表键名，还是允许注册表里的“同族键”替代？YAML 死键是否也必须保留在快照中？
12. **Q12 JCS 哈希的精确输入对象**：3.1 说 `config_sha256` 是“解析后的完整 YAML 配置（含所有叶子 value/status/calibration_gel_ids）按 RFC 8785 JCS 规范化”；YAML 顶层是 `algo_version/schema_version/params`，`parameters_snapshot` 顶层却是 `algorithm_version/config_sha256/ladder_library_sha256/parameters`。`config_sha256` 的 JCS 对象是否就是 YAML 原结构（键 `algo_version/schema_version/params`），还是快照的子对象？`parameters_snapshot_sha256` 是否包含 `config_sha256` 自身（非自指的 JSON 对象哈希）？
13. **Q13 quality 四分项还是六分项/尺度**：v0.4 5.4 要求六个 `components.*`（sharpness/exposure/glare/geometry/contrast/resolution）且分值 0–100；6.6 也列六个 `quality.weights.*`；baseline §9/§9.2（v3.4）的阶段三实现是四个权重（sharpness/background/front/saturation）、score 0–1。虽有权威顺序（v0.4 > baseline），但两者字段名/维度不同：投影 v0.4 时 `background/front/saturation` 分数如何映射到五个 v0.4 components？是否必须先按 5.4 重写算法/重标，不能只用旧四个值改名？
14. **Q14 `quality.score` 0–100 与门禁阈值**：v0.4 5.4 `score` 0–100，6.6 有 `quality.pass_score/reject_score` 0–100；实际 config 用 `min_score/warn_score` 0–1。是输出时×100，还是算法内部改为0–100并重命名阈值？`gate_status` pass/warn/reject 与 `warnings_acknowledged` 在 reject 时如何写（5.4 说 reject 不提交）？

## 附录 A：L02 完整 DATA JSON（比对底本，原样）

- 文件：`tools/metrics/out/batch/GT-LAB/20261227_B001/data/DATA_GT-LAB_L02_20261227_110500_v0.1_r0001.json`
- 字节数：26155
- 行数：1010（末尾换行按文本行计）
- SHA-256：`06627678bf3678272e6a8b5c5674add4efe8ab28671420e4dc3e23dc9d8539ff`
- 该批 DATA 是阶段三 debug-only 产物（baseline §21 第1条：仅调试、不合规，不得当历史基线）；原文如下，未格式化/未增删任何字符：

```json
{
  "algo_version": "0.1",
  "algorithm_version": "0.1",
  "analysis_id": "GT-LAB_L02_20261227_110500_v0.1_r0001",
  "analyzed_at": "2026-12-27T12:00:00.000+08:00",
  "app_version": "0.1.0+1",
  "assay_type": "nucleic_acid_agarose",
  "bands": [
    {
      "area_au": 75500.0,
      "lane_index": 1,
      "marker_known_size": 2000.0,
      "peak_height": 81.4,
      "quant_status": "not_applicable",
      "relative_percent": null,
      "rf": 0.5859154929577465,
      "size_extrapolated": false,
      "size_status": "not_applicable",
      "size_value": null,
      "unit": "bp",
      "y_bottom_px": 442.0,
      "y_center_px": 416.0,
      "y_top_px": 391.0
    },
    {
      "area_au": 162820.5,
      "lane_index": 1,
      "marker_known_size": 1000.0,
      "peak_height": 31.700000000000003,
      "quant_status": "not_applicable",
      "relative_percent": null,
      "rf": 0.6971830985915493,
      "size_extrapolated": false,
      "size_status": "not_applicable",
      "size_value": null,
      "unit": "bp",
      "y_bottom_px": 512.0,
      "y_center_px": 495.0,
      "y_top_px": 479.0
    },
    {
      "area_au": 351658.5,
      "lane_index": 1,
      "marker_known_size": 750.0,
      "peak_height": 208.6,
      "quant_status": "not_applicable",
      "relative_percent": null,
      "rf": 0.7380281690140845,
      "size_extrapolated": false,
      "size_status": "not_applicable",
      "size_value": null,
      "unit": "bp",
      "y_bottom_px": 554.0,
      "y_center_px": 524.0,
      "y_top_px": 494.0
    },
    {
      "area_au": 160857.5,
      "lane_index": 1,
      "marker_known_size": 500.0,
      "peak_height": 117.3,
      "quant_status": "not_applicable",
      "relative_percent": null,
      "rf": 0.7873239436619718,
      "size_extrapolated": false,
      "size_status": "not_applicable",
      "size_value": null,
      "unit": "bp",
      "y_bottom_px": 583.0,
      "y_center_px": 559.0,
      "y_top_px": 535.0
    },
    {
      "area_au": 142015.5,
      "lane_index": 1,
      "marker_known_size": 250.0,
      "peak_height": 95.4,
      "quant_status": "not_applicable",
      "relative_percent": null,
      "rf": 0.8676056338028169,
      "size_extrapolated": false,
      "size_status": "not_applicable",
      "size_value": null,
      "unit": "bp",
      "y_bottom_px": 640.0,
      "y_center_px": 616.0,
      "y_top_px": 592.0
    },
    {
      "area_au": 213013.0,
      "lane_index": 1,
      "peak_height": 127.0,
      "quant_status": "not_applicable",
      "relative_percent": null,
      "rf": 0.9267605633802817,
      "size_extrapolated": false,
      "size_status": "not_applicable",
      "size_value": null,
      "unit": "bp",
      "y_bottom_px": 693.0,
      "y_center_px": 658.0,
      "y_top_px": 624.0
    },
    {
      "area_au": 0.0,
      "lane_index": 2,
      "peak_height": 17.6,
      "quant_status": "valid",
      "relative_percent": 0.0,
      "rf": 0.11126760563380282,
      "size_extrapolated": false,
      "size_status": "out_of_range",
      "size_value": null,
      "status_reasons": [
        "rf_out_of_range"
      ],
      "unit": "bp",
      "y_bottom_px": 90.0,
      "y_center_px": 79.0,
      "y_top_px": 69.0
    },
    {
      "area_au": 413806.0,
      "lane_index": 2,
      "peak_height": 218.29999999999998,
      "quant_status": "saturated",
      "relative_percent": 100.0,
      "rf": 0.3084507042253521,
      "size_extrapolated": false,
      "size_status": "out_of_range",
      "size_value": null,
      "status_reasons": [
        "rf_out_of_range",
        "saturated"
      ],
      "unit": "bp",
      "y_bottom_px": 270.0,
      "y_center_px": 219.0,
      "y_top_px": 168.0
    },
    {
      "area_au": 3860.0,
      "lane_index": 3,
      "peak_height": 20.5,
      "quant_status": "valid",
      "relative_percent": 1.0979274486128712,
      "rf": 0.10915492957746478,
      "size_extrapolated": false,
      "size_status": "out_of_range",
      "size_value": null,
      "status_reasons": [
        "rf_out_of_range"
      ],
      "unit": "bp",
      "y_bottom_px": 91.0,
      "y_center_px": 77.5,
      "y_top_px": 64.0
    },
    {
      "area_au": 347711.5,
      "lane_index": 3,
      "peak_height": 206.7,
      "quant_status": "saturated",
      "relative_percent": 98.90207255138714,
      "rf": 0.3183098591549296,
      "size_extrapolated": false,
      "size_status": "out_of_range",
      "size_value": null,
      "status_reasons": [
        "rf_out_of_range",
        "saturated"
      ],
      "unit": "bp",
      "y_bottom_px": 279.0,
      "y_center_px": 226.0,
      "y_top_px": 174.0
    },
    {
      "area_au": 35023.5,
      "lane_index": 4,
      "peak_height": 135.7,
      "quant_status": "saturated",
      "relative_percent": 6.799161352319386,
      "rf": 0.10985915492957747,
      "size_extrapolated": false,
      "size_status": "out_of_range",
      "size_value": null,
      "status_reasons": [
        "rf_out_of_range",
        "saturated"
      ],
      "unit": "bp",
      "y_bottom_px": 89.0,
      "y_center_px": 78.0,
      "y_top_px": 68.0
    },
    {
      "area_au": 480091.5,
      "lane_index": 4,
      "peak_height": 204.60000000000002,
      "quant_status": "saturated",
      "relative_percent": 93.20083864768061,
      "rf": 0.3084507042253521,
      "size_extrapolated": false,
      "size_status": "out_of_range",
      "size_value": null,
      "status_reasons": [
        "rf_out_of_range",
        "saturated"
      ],
      "unit": "bp",
      "y_bottom_px": 288.0,
      "y_center_px": 219.0,
      "y_top_px": 150.0
    },
    {
      "area_au": 0.0,
      "lane_index": 5,
      "peak_height": 10.8,
      "quant_status": "valid",
      "relative_percent": 0.0,
      "rf": 0.07183098591549296,
      "size_extrapolated": false,
      "size_status": "out_of_range",
      "size_value": null,
      "status_reasons": [
        "rf_out_of_range"
      ],
      "unit": "bp",
      "y_bottom_px": 65.0,
      "y_center_px": 51.0,
      "y_top_px": 38.0
    },
    {
      "area_au": 6492.0,
      "lane_index": 5,
      "peak_height": 29.3,
      "quant_status": "valid",
      "relative_percent": 1.5539985781343877,
      "rf": 0.11126760563380282,
      "size_extrapolated": false,
      "size_status": "out_of_range",
      "size_value": null,
      "status_reasons": [
        "rf_out_of_range"
      ],
      "unit": "bp",
      "y_bottom_px": 90.0,
      "y_center_px": 79.0,
      "y_top_px": 69.0
    },
    {
      "area_au": 411269.0,
      "lane_index": 5,
      "peak_height": 205.5,
      "quant_status": "saturated",
      "relative_percent": 98.44600142186562,
      "rf": 0.31408450704225355,
      "size_extrapolated": false,
      "size_status": "out_of_range",
      "size_value": null,
      "status_reasons": [
        "rf_out_of_range",
        "saturated"
      ],
      "unit": "bp",
      "y_bottom_px": 277.0,
      "y_center_px": 223.0,
      "y_top_px": 169.0
    },
    {
      "area_au": 7718.0,
      "lane_index": 6,
      "peak_height": 27.0,
      "quant_status": "valid",
      "relative_percent": 1.6408341934708914,
      "rf": 0.1119718309859155,
      "size_extrapolated": false,
      "size_status": "out_of_range",
      "size_value": null,
      "status_reasons": [
        "rf_out_of_range"
      ],
      "unit": "bp",
      "y_bottom_px": 89.0,
      "y_center_px": 79.5,
      "y_top_px": 71.0
    },
    {
      "area_au": 462652.5,
      "lane_index": 6,
      "peak_height": 205.0,
      "quant_status": "saturated",
      "relative_percent": 98.3591658065291,
      "rf": 0.31338028169014087,
      "size_extrapolated": false,
      "size_status": "out_of_range",
      "size_value": null,
      "status_reasons": [
        "rf_out_of_range",
        "saturated"
      ],
      "unit": "bp",
      "y_bottom_px": 290.0,
      "y_center_px": 222.5,
      "y_top_px": 155.0
    },
    {
      "area_au": 140196.5,
      "lane_index": 7,
      "marker_known_size": 10000.0,
      "peak_height": 125.50000000000001,
      "quant_status": "not_applicable",
      "relative_percent": null,
      "rf": 0.37183098591549296,
      "size_extrapolated": false,
      "size_status": "not_applicable",
      "size_value": null,
      "unit": "bp",
      "y_bottom_px": 287.0,
      "y_center_px": 264.0,
      "y_top_px": 242.0
    },
    {
      "area_au": 84777.0,
      "lane_index": 7,
      "marker_known_size": 7000.0,
      "peak_height": 76.19999999999999,
      "quant_status": "not_applicable",
      "relative_percent": null,
      "rf": 0.4070422535211268,
      "size_extrapolated": false,
      "size_status": "not_applicable",
      "size_value": null,
      "unit": "bp",
      "y_bottom_px": 307.0,
      "y_center_px": 289.0,
      "y_top_px": 271.0
    },
    {
      "area_au": 93139.0,
      "lane_index": 7,
      "marker_known_size": 4000.0,
      "peak_height": 115.39999999999999,
      "quant_status": "not_applicable",
      "relative_percent": null,
      "rf": 0.48450704225352115,
      "size_extrapolated": false,
      "size_status": "not_applicable",
      "size_value": null,
      "unit": "bp",
      "y_bottom_px": 368.0,
      "y_center_px": 344.0,
      "y_top_px": 320.0
    },
    {
      "area_au": 430020.5,
      "lane_index": 7,
      "marker_known_size": 2000.0,
      "peak_height": 211.1,
      "quant_status": "not_applicable",
      "relative_percent": null,
      "rf": 0.5873239436619718,
      "size_extrapolated": false,
      "size_status": "not_applicable",
      "size_value": null,
      "unit": "bp",
      "y_bottom_px": 465.0,
      "y_center_px": 417.0,
      "y_top_px": 369.0
    },
    {
      "area_au": 168106.0,
      "lane_index": 7,
      "marker_known_size": 1000.0,
      "peak_height": 151.9,
      "quant_status": "not_applicable",
      "relative_percent": null,
      "rf": 0.6859154929577465,
      "size_extrapolated": false,
      "size_status": "not_applicable",
      "size_value": null,
      "unit": "bp",
      "y_bottom_px": 513.0,
      "y_center_px": 487.0,
      "y_top_px": 462.0
    },
    {
      "area_au": 144534.5,
      "lane_index": 7,
      "marker_known_size": 500.0,
      "peak_height": 138.5,
      "quant_status": "not_applicable",
      "relative_percent": null,
      "rf": 0.7859154929577464,
      "size_extrapolated": false,
      "size_status": "not_applicable",
      "size_value": null,
      "unit": "bp",
      "y_bottom_px": 582.0,
      "y_center_px": 558.0,
      "y_top_px": 534.0
    },
    {
      "area_au": 191602.0,
      "lane_index": 7,
      "marker_known_size": 250.0,
      "peak_height": 155.5,
      "quant_status": "not_applicable",
      "relative_percent": null,
      "rf": 0.8661971830985915,
      "size_extrapolated": false,
      "size_status": "not_applicable",
      "size_value": null,
      "unit": "bp",
      "y_bottom_px": 644.0,
      "y_center_px": 615.0,
      "y_top_px": 587.0
    },
    {
      "area_au": 0.0,
      "lane_index": 8,
      "peak_height": 17.0,
      "quant_status": "valid",
      "relative_percent": null,
      "rf": 0.03380281690140845,
      "size_extrapolated": false,
      "size_status": "out_of_range",
      "size_value": null,
      "status_reasons": [
        "rf_out_of_range"
      ],
      "unit": "bp",
      "y_bottom_px": 35.0,
      "y_center_px": 24.0,
      "y_top_px": 14.0
    },
    {
      "area_au": 0.0,
      "lane_index": 8,
      "peak_height": 13.0,
      "quant_status": "valid",
      "relative_percent": null,
      "rf": 0.09436619718309859,
      "size_extrapolated": false,
      "size_status": "out_of_range",
      "size_value": null,
      "status_reasons": [
        "rf_out_of_range"
      ],
      "unit": "bp",
      "y_bottom_px": 108.0,
      "y_center_px": 67.0,
      "y_top_px": 27.0
    }
  ],
  "batch": "20261227_B001",
  "batch_id": "20261227_B001",
  "calibration": {
    "a": -3.1249120504038843,
    "b": 5.141239366318153,
    "fit_status": "valid",
    "n_points": 12,
    "r2": 0.9975155146646997,
    "rf_max": 0.8676056338028169,
    "rf_min": 0.37183098591549296,
    "unit": "bp"
  },
  "corrections": [],
  "created_at": "2026-12-27T12:00:00.000+08:00",
  "geometry": {
    "confidence": 1.0,
    "gel_polygon_src_px": [
      [
        161.0,
        57.0
      ],
      [
        669.0,
        57.0
      ],
      [
        669.0,
        482.0
      ],
      [
        161.0,
        482.0
      ]
    ],
    "homography_px": [
      1.671259842519685,
      -4.147523763369245e-17,
      -269.0728346456693,
      -3.874660357884426e-17,
      1.6705882352941177,
      -95.2235294117647,
      -3.291073347661418e-20,
      -1.3164293390645674e-19,
      1.0
    ],
    "method": "auto",
    "rectified_height_px": 711,
    "rectified_width_px": 850,
    "rotation_correction_deg": 0.0
  },
  "lanes": [
    {
      "band_count": 6,
      "dye_front_y_px": 710.0,
      "front_source": "provisional_bottom",
      "index": 1,
      "role": "marker",
      "sample_id": null,
      "sample_id_source": "none",
      "sample_id_status": "not_applicable",
      "status_reasons": [],
      "top_ref_y_px": 0.0,
      "x_center_px": 51.717534284401694,
      "x_left_px": 14.5,
      "x_right_px": 91.5
    },
    {
      "band_count": 2,
      "dye_front_y_px": 710.0,
      "front_source": "provisional_bottom",
      "index": 2,
      "role": "sample",
      "sample_id": "B001-L02",
      "sample_id_source": "auto",
      "sample_id_status": "assigned",
      "status_reasons": [],
      "top_ref_y_px": 0.0,
      "x_center_px": 164.30174225711752,
      "x_left_px": 119.7,
      "x_right_px": 206.3
    },
    {
      "band_count": 2,
      "dye_front_y_px": 710.0,
      "front_source": "provisional_bottom",
      "index": 3,
      "role": "sample",
      "sample_id": "B001-L03",
      "sample_id_source": "auto",
      "sample_id_status": "assigned",
      "status_reasons": [],
      "top_ref_y_px": 0.0,
      "x_center_px": 271.98636255082175,
      "x_left_px": 224.8,
      "x_right_px": 310.2
    },
    {
      "band_count": 2,
      "dye_front_y_px": 710.0,
      "front_source": "provisional_bottom",
      "index": 4,
      "role": "sample",
      "sample_id": "B001-L04",
      "sample_id_source": "auto",
      "sample_id_status": "assigned",
      "status_reasons": [],
      "top_ref_y_px": 0.0,
      "x_center_px": 380.9792637874516,
      "x_left_px": 327.6,
      "x_right_px": 415.4
    },
    {
      "band_count": 3,
      "dye_front_y_px": 710.0,
      "front_source": "provisional_bottom",
      "index": 5,
      "role": "sample",
      "sample_id": "B001-L05",
      "sample_id_source": "auto",
      "sample_id_status": "assigned",
      "status_reasons": [],
      "top_ref_y_px": 0.0,
      "x_center_px": 473.8062080592744,
      "x_left_px": 433.1,
      "x_right_px": 514.9
    },
    {
      "band_count": 2,
      "dye_front_y_px": 710.0,
      "front_source": "provisional_bottom",
      "index": 6,
      "role": "sample",
      "sample_id": "B001-L06",
      "sample_id_source": "auto",
      "sample_id_status": "assigned",
      "status_reasons": [],
      "top_ref_y_px": 0.0,
      "x_center_px": 579.0734911800524,
      "x_left_px": 539.0,
      "x_right_px": 622.0
    },
    {
      "band_count": 7,
      "dye_front_y_px": 710.0,
      "front_source": "provisional_bottom",
      "index": 7,
      "role": "marker",
      "sample_id": null,
      "sample_id_source": "none",
      "sample_id_status": "not_applicable",
      "status_reasons": [],
      "top_ref_y_px": 0.0,
      "x_center_px": 695.4183013268253,
      "x_left_px": 642.5,
      "x_right_px": 719.5
    },
    {
      "band_count": 2,
      "dye_front_y_px": 710.0,
      "front_source": "provisional_bottom",
      "index": 8,
      "role": "sample",
      "sample_id": "B001-L08",
      "sample_id_source": "auto",
      "sample_id_status": "assigned",
      "status_reasons": [],
      "top_ref_y_px": 0.0,
      "x_center_px": 793.9895686437934,
      "x_left_px": 723.5,
      "x_right_px": 849.0
    }
  ],
  "main_band_index": [
    {
      "band_index": null,
      "lane_index": 1
    },
    {
      "band_index": 1,
      "lane_index": 2
    },
    {
      "band_index": 1,
      "lane_index": 3
    },
    {
      "band_index": 1,
      "lane_index": 4
    },
    {
      "band_index": 2,
      "lane_index": 5
    },
    {
      "band_index": 1,
      "lane_index": 6
    },
    {
      "band_index": null,
      "lane_index": 7
    },
    {
      "band_index": 0,
      "lane_index": 8
    }
  ],
  "operator": "op001",
  "overall_status": "provisional",
  "parameters_snapshot": {
    "algorithm_version": "0.1",
    "config_sha256": "cb6b622073bdc453c5c340ed592a9c1aad720f6b3ab4e2470f9435876da5268a",
    "ladder_library_sha256": "486e3efbf416f276eef8627da03fd0d54c80fce26721e2d52c9c6960074f5d0c",
    "parameters": {
      "background_window_px": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 5
      },
      "band.integration_halfwidth_fwhm": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 1.5
      },
      "band.loq_snr": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 10.0
      },
      "band.merge_gap_px": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 2
      },
      "band.min_height_px": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 3
      },
      "band.min_prominence_gray8": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 10
      },
      "band.noise_window_px": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 25
      },
      "band.profile_quantile": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 0.9
      },
      "band.profile_smooth_px": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 5
      },
      "band.saturation_gray8": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 250
      },
      "band.threshold_sigma": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 3.0
      },
      "band_threshold_sigma": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 3.0
      },
      "calibration.marker_fit_r2_min": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 0.98
      },
      "geometry.max_gap_fraction": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 0.02
      },
      "geometry.min_area_ratio": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 0.25
      },
      "geometry.min_col_fraction": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 0.35
      },
      "geometry.min_row_fraction": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 0.35
      },
      "geometry.page_deviation_gray8": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 6
      },
      "geometry.page_patch_px": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 20
      },
      "image.gray8.weights_rgb": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": [
          0.299,
          0.587,
          0.114
        ]
      },
      "image.polarity": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": "auto"
      },
      "image.rectified_max_width_px": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 1200
      },
      "lane.boundary_expand_ratio": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 0.1
      },
      "lane.count_hint": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": null
      },
      "lane.edge_min_prominence_ratio": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 0.25
      },
      "lane.min_peak_ratio": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 0.05
      },
      "lane.min_width_ratio": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 0.03
      },
      "lane.profile_smooth_px": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 3
      },
      "lane.separation_ratio": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 0.4
      },
      "marker.min_band_count": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 3
      },
      "marker.min_ladder_coverage": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 0.6
      },
      "min_band_height_px": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 3
      },
      "min_band_width_ratio": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 40
      },
      "polarity.ambiguous_ratio_max": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 1.25
      },
      "polarity.ambiguous_ratio_min": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 0.8
      },
      "polarity.crop_height_fraction": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 0.8
      },
      "polarity.crop_width_fraction": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 0.9
      },
      "polarity.mass_sigma_k": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 3.0
      },
      "quality.background_cv_max": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 1.0
      },
      "quality.background_quantile": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 0.5
      },
      "quality.blur_laplacian_full": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 3.5
      },
      "quality.blur_laplacian_min": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 0.5
      },
      "quality.min_score": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 0.55
      },
      "quality.saturation_fraction_max": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 0.02
      },
      "quality.warn_score": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 0.75
      },
      "quality.weights.background": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 0.3
      },
      "quality.weights.front": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 0.2
      },
      "quality.weights.saturation": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 0.2
      },
      "quality.weights.sharpness": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 0.3
      },
      "r2_threshold": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 0.95
      },
      "rf.extrapolation_margin": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 0.05
      },
      "rf.min_span_px": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": 20
      },
      "size_unit": {
        "calibration_gel_ids": [],
        "status": "uncalibrated",
        "value": "bp"
      }
    }
  },
  "parameters_snapshot_sha256": "49f4f3d04afa2696bce07cc33da2a76727a66292ecfb35eb1bf64ccf1e0d5d10",
  "params_calibration_status": "uncalibrated",
  "params_snapshot_sha256": "cb6b622073bdc453",
  "parent_revision": null,
  "project": "GT-LAB",
  "project_code": "GT-LAB",
  "quality": {
    "blur": 38.01146234601342,
    "contrast": 0.12568906690127907,
    "gate_status": "warn",
    "overexposed_fraction": 0.005144369984280632,
    "score": 0.7044754507187878,
    "tilt_angle_deg": 0.0
  },
  "quantification": {
    "area_unit": "gray8_px",
    "band_polarity": "bright_bands_on_dark",
    "bit_depth_mapping": "linear_full_scale_to_8bit",
    "gray8_conversion": "bt601_luma_weighted_round",
    "ladder_id": "ladder_100bp",
    "main_band_rule": "largest_area",
    "percent_basis": "within_lane_all_sample_bands"
  },
  "raw_file": "RAW_GT-LAB_L02_20261227_110500.jpg",
  "raw_image": {
    "bit_depth": 8,
    "byte_size_bytes": 37916,
    "capture_time_source": "shutter_clock",
    "captured_at": "2026-12-27T11:05:00.000+08:00",
    "channels": 3,
    "color_encoding": "srgb",
    "file_name": "RAW_GT-LAB_L02_20261227_110500.jpg",
    "height_px": 483,
    "sha256": "4c3d1654d858f3796135984d4b341c8510addebdd7f54c021d037b74d10b4503",
    "source": "saf_import",
    "source_format": "jpeg",
    "width_px": 850
  },
  "raw_sample_id": "L02",
  "raw_sha256_12": "4c3d1654d858",
  "revision": 1,
  "revision_kind": "analysis",
  "schema_version": "2.0",
  "size_unit": "bp",
  "status_reasons": [
    "front_provisional",
    "rf_basis_provisional",
    "rf_out_of_range",
    "saturated"
  ],
  "unit": "bp",
  "warnings": [
    {
      "band_id": null,
      "code": "FRONT_NOT_FOUND",
      "lane_id": null,
      "message": "no reliable dye front; provisional_bottom is the ROI lower boundary",
      "module": "rf",
      "severity": "warning"
    },
    {
      "band_id": null,
      "code": "RF_PROVISIONAL",
      "lane_id": null,
      "message": "Rf basis is provisional (front_source=provisional_bottom)",
      "module": "rf",
      "severity": "warning"
    }
  ]
}
```

## 附录 B：核对备注

- 本文件的计数/字段判断来自对附录 A 的 JSON 自动按键统计 + 对 v0.4 5.2/5.3/5.4/5.5/5.6/5.7/5.8/5.9/5.12/5.11 表的逐行对照；未改任何代码。
- 其他 4 张图的 DATA（只作交叉核对，不作底本）：L01 29,593 字节；L03 33,434；L04 14,697（`calibration=null`）；L05 17,509；全部 rootkeys=37、snapshot parameters=53、全 uncalibrated、quality 6 键旧形状；L03/L05 `size_unit/unit="kDa"`，L01/L02/L04 `"bp"`。
- 阶段三基线 143 条测试的 fixture_regression 仍按旧形状/值断言（baseline §13.2）；本清单不改测试/断言。P5 动手前请先就 Q1–Q14 定口径。

