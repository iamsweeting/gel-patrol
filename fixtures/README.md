# 真实胶图测试集（阶段三灰度调试用）

5 张公开来源的真实电泳图，已按本项目 RAW 命名规则改名为
`RAW_{project}_{sampleId}_{yyyyMMdd}_{HHmmss}.jpg`，可直接丢进批次目录的 `raw/`。
project 统一用 `GT-LAB`，sampleId 从 `L01` 起，都在 `[A-Z0-9-]` 允许字符集内。

## 先说一个必须知道的前提

**这 5 张都不是自己拍的胶，全部缺少可靠的染料前沿（dye front）和加样孔起点。**
论文插图几乎都把胶的顶部和底部裁掉了，只能看到条带区域。后果：

- Rf 的分子 `(center_s − origin_s) / (front_s − origin_s)` 拿不到真实 `front_s`，只能走第 4 节的临时参考（ROI 下边界），所以 `rf_status = provisional`、`size_status = provisional`、`overall_status = provisional`。
- 因此这 5 张图**只能验证"流程跑通"和"相对关系正确"**（哪条带更大、同一条带在同一道内占比多少、双 marker 道是否给出同一根标曲），**不能作为 `config/algorithm.yaml` 的标定依据**。
- 标定必须用你自己拍的、能看到染料前沿的胶图。这批图的作用是把"接 OpenCV 之后管线是否通"这件事先钉死。

## 清单

| 文件名 | 胶类型 | 已知锚点（可作 marker 赋值） | 主要陷阱 | 用途 |
|---|---|---|---|---|
| `RAW_GT-LAB_L01_20261227_110000.jpg` | 琼脂糖，UV，亮带暗底 | Lane 1 = GeneRuler 50 bp ladder，图中左侧标注 50/100/150/200/250/300/400/500/600/700/800/900/1000 bp，共 13 档，500 与 250 为红标 | 顶部有白色表头表格压在胶上方，必须先裁 ROI；ladder 低分子量区（150–300）条带粘连；有大量亮噪点（荧光尘） | 主测：单 marker 道多锚点拟合、同图内双重带样本、噪点对条带检测的干扰 |
| `RAW_GT-LAB_L02_20261227_110500.jpg` | 琼脂糖，UV，亮带暗底 | Lane 1 = 100 bp ladder：100/250/500/750/1000/2000；Lane 7 = 1 kb ladder：250/500/1000/2000/4000/7000/10000 | 左右两侧都有印刷标注；上样孔（wells）可见，可当 `origin_s` 的近似起点 | 主测：双 marker 道各拟一根标曲后的一致性；宽范围（100 bp–10 kb）跨两个数量级 |
| `RAW_GT-LAB_L03_20261227_111000.jpg` | SDS-PAGE，考马斯亮蓝，暗带亮底 | Lane M 标注 25/37/50 kDa，但该道实际有约 10 条带，其余无标注 | **极性反转**（需 `dark_bands_on_bright` 取反）；marker 道多带但只有 3 个已知值；Lane 2/1 是密集条带区，容易并峰 | 主测：极性归一、部分锚点 marker（未标注带必须走 unmatched）、密集带的分解 |
| `RAW_GT-LAB_L04_20261227_111500.jpg` | 两张 ladder 产品图拼在一张 | 左 GBR104：100–3000 共 13 档；右 GBR204：250–10000 共 13 档 | 原图仅 400×300，是产品页配方图，不是真实跑胶；每板只有一条泳道；图上印刷数字紧贴条带 | 只做鲁棒性/门禁：低分辨率、每板单道、图上文字被误检成条带时质量分应降低 |
| `RAW_GT-LAB_L05_20261227_112000.jpg` | SDS-PAGE，预染彩色 marker，灰底 | Lane M 标注 10/15/25/35/55/70/100/150/250 kDa | **彩色输入**，须走配置规定的灰度化；标签斜排并压在胶上；背景为浅灰需正确估背景 | 主测：彩色→8-bit 灰度化与背景估计；预染带颜色不同、同一已知值不能按亮度排序 |

## 建议调试顺序

1. **L02** 先跑。双 marker、锚点清楚、条带干净，最容易判断"整条链路对不对"。
2. **L01** 再跑。同一套代码在单 marker + 噪点的图上是否稳。
3. **L03** 跑极性与暗带。这一步才第一次验证 `255 − G8` 是必需的。
4. **L05** 跑彩色输入。
5. **L04** 最后，用来验证质量门禁不是摆设——它应该被判为低质量，而不是硬给一堆结果。

每张都记录：检出泳道数、检出条带数、marker 匹配数、R²、`overall_status`、`params_calibration_status`。这六个数就是阶段三的验收数据。

## 下载（在 Windows 上还原到仓库）

```powershell
$dst = "C:\Agent\DAN-DNA\fixtures\raw"
New-Item -ItemType Directory -Force -Path $dst | Out-Null
$map = @{
  "RAW_GT-LAB_L01_20261227_110000.jpg" = "https://aka.doubaocdn.com/l/f2f8zRaumb"
  "RAW_GT-LAB_L02_20261227_110500.jpg" = "https://aka.doubaocdn.com/l/jHrVGieNyH"
  "RAW_GT-LAB_L03_20261227_111000.jpg" = "https://aka.doubaocdn.com/l/svCjGjD5uM"
  "RAW_GT-LAB_L04_20261227_111500.jpg" = "https://aka.doubaocdn.com/l/LuectK6w1w"
  "RAW_GT-LAB_L05_20261227_112000.jpg" = "https://aka.doubaocdn.com/l/48hIK9RnVV"
}
foreach ($k in $map.Keys) { curl.exe -sSL -o (Join-Path $dst $k) $map[$k]; }
Get-ChildItem $dst | Select-Object Name, Length
```

预期大小：157K / 38K / 25K / 11K / 28K。全部是 JPEG，扩展名必须是 `.jpg`，不要改成 `.png`。

## 出处与使用限制

| 文件 | 出处 |
|---|---|
| L01 | Frontiers in Microbiology, 10.3389/fmicb.2026.1770401, Figure 2（CC BY） |
| L02 | Frontiers in Microbiology, 10.3389/fmicb.2026.1708044, Figure 2（CC BY） |
| L03 | LabXchange, "How to Interpret Polyacrylamide Gels: The basics", Figure 3（CC BY-NC-SA，非商用） |
| L04 | 电商商品图（GBR104 / GBR204 DNA ladder），无明确许可 |
| L05 | yamaybio 产品页，预染蛋白 ladder 稳定性图，无明确许可 |

只用于本地算法调试与回归。**不得用作专利附图、不得在对外材料中作为实验证据**——专利要的是你自己拍的原图和自己跑出的数据。若要在论文/报告里引用 L01–L03，按对应的 CC 许可署名。

## 扩展夹具（2026-12-28 入库，不参与 CI 回归）

### Q01 `RAW_GT-LAB_Q01_20261228_090000.jpg`（696×1244）
- 来源：Biotium 技术页 `Overloaded Lanes`，https://biotium.com/tech-tips-protocols/eight-things-to-keep-in-mind-for-optimal-gel-staining-with-gelred-and-gelgreen/
- 处理：原图 870×1413，裁到凝胶区（x 172–868、y 58–1302），去掉左侧 Size(bp) 刻度、顶部标题、底部 µg/lane 标注；未调色未缩放
- 已知真值：1 kb DNA Ladder（Invitrogen），从左到右 2 / 1 / 0.5 / 0.2 / 0.1 µg 上样，装载量比 20:10:5:2:1
- 用途：跨道 area_au 线性度，只用 lane 3–5（5:2:1）；lane 1–2 饱和，不属线性区
- 陷阱：五道同一条 ladder，没有 sample 道，角色可能全判 marker，relative_percent 无意义；带集与内置 ladder_1kb 不一致，不得用于 size 精度

### N01 `RAW_GT-LAB_N01_20261228_090500.jpg`（800×625）
- 来源：小木虫帖「PCR后跑电泳，整个泳道都很亮」，http://mob.muchong.com/t-4814124-1-authorid-1337860
- 现象：整块胶板过曝发亮，中间两道冲成白条，ladder 极淡，胶体略旋转，左上角有板外高光斑
- 用途：压 exposure、contrast；预期 calibration 被拒、gate 落 reject 属正常结果
- 许可：论坛用户上传，无许可声明

### N02 `RAW_GT-LAB_N02_20261228_091000.jpg`（1914×1090）
- 来源：iGEM 2017 Calgary wiki Figure 4，http://2017.igem.org/wiki/index.php?oldid=385431&title=Team%3ACalgary%2FResults
- 现象：考马斯 SDS-PAGE，胶体不规则有撕裂与气泡，胶面两处明显白色镜面反光，底部极深前沿带
- 用途：压 glare、geometry；非矩形胶体允许 GEOMETRY_FALLBACK
- 陷阱：顶部白色标签框会被算进 glare_fraction，属标签污染而非胶面眩光，报告须单独说明
- 许可：iGEM wiki 通常 CC BY-SA 4.0，引用前确认页脚