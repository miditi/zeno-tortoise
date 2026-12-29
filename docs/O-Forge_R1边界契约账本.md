# O-Forge · R1 边界契约与验收账本（deriveDiffPure 边界先行优化实录）

日期：2026-12-23（本机 Windows，`F:\O\zeno-tortoise`）
方法论来源：用户指令「**最好的方式还是把这个边界画出来，因为边界画出来，它的功能自然而然就出来了**」。
执行方式：**先画边界 → 用独立规范裁判在旧二进制上实证边界 == 旧外延 → 按边界分阶段推导实现 → 每一步全量差分对拍与回归**。

---

## 一、一句话定义与死结论（交接只发指针 + 一句话，全文定义体留本地）

- **交付指针（本地路径）**：`F:\O\zeno-tortoise\docs\O-Forge_R1边界契约账本.md`（本定义体）。
- **一句话定义**：`haskell\src\OModel.hs` 的 `deriveDiffPure` 是在无界整数域上执行差值约束 `pot(b) − pot(a) = k` 的 FIFO-BFS 标定与首冲突边指认算子，其内部表示已换为「`IntMap` 邻接索引（原始边下标升序）+ `IntMap Integer` 势表 + `Seq` 严格 FIFO 队列」，而输入准入域、四态状态码、`aux` 四态复用语义、`outVal` 哨兵不动规则、FFI 导出 ABI 与外部裁判校验链**逐字节不变**。

**死结论**：

1. **功能零漂移（不是抽样像，是 16,384 例逐字段全等）**：`16 = 2^4` 个边界类 × `1024 = 2^10` 例 = **`16,384 = 2^14`** 条确定性用例上，优化后的两个 Haskell DLL 导出函数输出与**优化前旧 DLL 冻结输出**以及**独立 Rust 规范裁判**三方 **SHA256 逐字节相等**（`forge` 三方同哈希 `EFDA2B5F…025A72`，`omodel` 三方同哈希 `8BB7D94E…361C04`）。
2. **性能硬提升（不靠跳校验偷速度）**：`scale 10`（`k=10`，1024 格）Haskell `derive` 段中位数由 **`1,563,351 µs` 降至 `34,641 ~ 35,768 µs`（加速 `43.71× ~ 45.13×`）**，优于外部稿给出的「强目标 `<200,000 µs`」约 5.6 倍；同期 Rust 外部裁判耗时稳定在 `~93 ms` **未减少一步**，Haskell 现在反而比 Rust 裁判快。
3. **外部边界一个没碰**：`model.o`（SHA256 `10F1CF43…0DFBDC34`）、`today_bridge.oledger`（`4A456BFB…DA9895F`）、v1/Genesis-II 两套 1:1 旧账本、所有 `.rs` 文件、`Cargo.toml`、`OForgeEngine.hs` 全部哈希未变；`o-forge.exe` 链接的 Haskell DLL 依然只有 `oforge_haskell.dll` 一个（单 RTS）。
4. **全量回归全绿**：`test-genesis2.ps1`（16/16）、`test-forge.ps1`（11/11）、`run-omodel.ps1`（含 `J12` witness 边 #3 指认）、`test-omodel-negative.ps1`（8+1）、`run.ps1`、`test-negative.ps1`（6/6）**六套全部 exit 0**；新建常驻验收脚本 `test-r1-boundary.ps1` 实测 **14/14 PASS，exit 0**。
5. **未测/未实现一律 `n/a`**：第八节列 8 = 2³ 项 `n/a`，第九节新保留位未触发指标全部标 `n/a`，不拿估算值、外部稿目标值或旧稿值冒充已测。

---

## 二、`deriveDiffPure` 六条形式化边界（B1–B6，全部先经旧 DLL 实证）

设输入为 `(n, m, es, qs, qt)`，其中 `es = [DEdge a₀ b₀ k₀, …]` 长度为 `m`，每个 `DEdge a b k` 端点 `a, b` 为机器整数标签、边权 `k` 为**无界 `Integer`**；状态码 `sEmpty=0, sReal=1, sDeferred=2, sFail=3`（与 Idris 同源，`Deferred` 在 `deriveDiffPure` 内不产生，由外层 `selfish` 租金门产生）。

### B1 · 输入准入与 FFI 哨兵写入边界

- 纯函数准入条件：`n ≥ 1 ∧ m = length es ∧ 0 ≤ qs < n ∧ 0 ≤ qt < n`。不满足时纯函数给 `DiffResult sFail Nothing (-2)`。
- **边端点标签不做 `0..n` 范围过滤（旧实现真实外延，经 K12 实测确认）**：边里的 `a` 或 `b` 可以是负数或 `≥ n` 的整数标签；若该标签从 `qs` 出发经边可达，它**照样作为普通顶点标签进入 `pots`、入队、并计入 `visitedCnt`**。`0..n` 边界只卡 `qs` 与 `qt`。
- FFI 包装层（两个入口实测等价于域外给 `rc=0`）：
  - `om_fe_derive`（`OForgeEngine.hs` → `oforge_haskell.dll`，服务 `o-forge.exe`）：`out` 是 `[i64; 3]`，调用方初值全为 `SENTINEL = 0xDEAD_BEEF`。域外返回 `rc=0` 时**只写 `out[2] = -2`**，`out[0]`、`out[1]` 保持 `0xDEAD_BEEF` 不动。
  - `om_hs_derive_diff`（`OModel.hs` → `omodel_haskell.dll`，服务 `omodel.exe`）：`outStatus`/`outAux` 为 `CInt`（初值 `-1`），`outVal` 为 `CLongLong`（初值 `0xDEAD_BEEF`）。域外返回 `rc=0` 时**只写 `outAux = -2`**，`outStatus`、`outVal` 保持初值不动。

### B2 · 关系语义与展开顺序边界（`val(b) - val(a) = k` 是双向差值约束，不是单向边）

- 边 `DEdge a b k`（原始下标 `idx`）断言 `pot(b) − pot(a) = k`。当从已标定顶点 `u`（当前势值 `pu`）展开时：
  - 若 `a = u`（含 `a = b = u` 自环）：贡献对端 `v = b`、增量 `w = k`；
  - 否则若 `b = u`（且 `a ≠ b`）：贡献对端 `v = a`、增量 `w = −k`（在无界 `Integer` 域取负，`i64::MIN` 取负不溢出）；
  - 若 `a ≠ u` 且 `b ≠ u`：对 `u` 不贡献任何访问。
- **唯一合法的展开史顺序 = 外层严格 FIFO 出队序 × 内层原始边下标 `idx` 严格递增序**。这不是可随意替换的实现细节，而是决定 `witness` 指认哪条边的**外部可观测契约**。

### B3 · 状态演化与 `pots` 不变量（边界直接长出来的结构）

维护四元组状态 `(bad, wit, pots, q)`，初值 `(False, Nothing, {qs ↦ 0}, [qs])`：

- **不变量 I1（键唯一）**：`pots` 是**顶点标签 ↦ `Integer` 势值**的有限映射，每个键最多插入一次；因此 `|pots|` 就是「已入表的不同顶点标签数」。`lookup` 结果只由键值映射决定，与插入先后无关。
- **不变量 I2（队列成员资格）**：`q` 是严格 FIFO 队列；每个顶点标签在整个推演中**至多入队一次、至多入 `pots` 一次**（入队与入表同生）。
- 对按 B2 顺序到达的每个 `(u, idx, v, w)`，令 `want = pu + w`（`Integer` 域无界精确加）：
  - `v ∉ dom(pots)` → `pots := pots ∪ {v ↦ want}`，`v` 入 `q` 队尾（`bad`、`wit` 不变；**即使 `bad` 已经为 `True` 也照样插入并入队**——不短路！）；
  - `v ∈ dom(pots)` 且 `pots[v] = want` → 状态不变；
  - `v ∈ dom(pots)` 且 `pots[v] ≠ want` → `bad := True`；若 `wit = Nothing` 则 `wit := Just idx`（**记录全局展开序中首个触发冲突的原始边下标**，之后不覆盖）；**不改写 `pots[v]`，不把 `v` 入队**。

### B4 · 终局裁决优先级与 `aux` 四态复用表（队列耗尽后严格按此优先级）

| 优先级 | 条件 | `drStatus` | `drVal`（FFI 写 `outVal` 否） | `drAux` |
|---|---|---|---|---|
| 1（最高） | `bad = True`（存在可达环/自环/平行边/多路径势差矛盾） | `3` (`sFail`) | `Nothing`（**不写**，保持哨兵） | `wit` 指定的原始冲突边下标 `idx`（`0` 基，因 `bad=True` 必存在首冲突边） |
| 2 | `bad = False` 且 `qt ∉ dom(pots)`（目标不可达，含 `qs` 仅自循环自洽到不了 `qt`） | `0` (`sEmpty`) | `Nothing`（**不写**，保持哨兵） | **`qt`（目标坐标本身，不是 `-1`）** |
| 3 | `bad = False` 且 `qt ∈ dom(pots)` 且 `pots[qt] ∉ [i64::MIN, i64::MAX]` | `3` (`sFail`) | `Nothing`（**不写**，保持哨兵） | **`-99`**（Int64 溢出哨兵；中间节点超 `i64` 不受罚，**只在终点 `qt` 判 `fitsI64`**） |
| 4 | `bad = False` 且 `qt ∈ dom(pots)` 且 `i64::MIN ≤ pots[qt] ≤ i64::MAX`（含 `0`、`i64::MAX`、`i64::MIN` 精确等号） | `1` (`sReal`) | `Just (fromInteger pots[qt])`（写 `outVal`；真 `0` 合法给 `Just 0`） | **`IM.size pots`**（入表顶点标签数，含 `qs` 本身） |

FFI 出口统一规则：`rc = 1` 时 `outStatus`（或 `out[0]`）与 `outAux`（或 `out[2]`）必写；`outVal`（或 `out[1]`）**仅当 `drVal = Just v` 时写入**。这条规则保证 `∅` 与 `⊥` 绝不填 `0` 冒充真值，`Just 0` 与 `∅` 严格分离。

### B5 · 复杂度与纯性边界

- 新实现单次推演复杂度：`buildAdj` 建表 `O(m log V)` + BFS 每个顶点 `u` 只查一次 `IM.findWithDefault u adj`（`O(log V)`）并只扫自己的邻边（全部邻边项总数 `≤ 2m`），每次邻边处理 `IM.lookup`/`IM.insert` 为 `O(log V)`，队列操作 `O(1)` 摊还 → **总计 `O((m + V) log V)` 时间、`O(m + V)` 空间**。对比旧实现 `O(V·m + V² + V²)`（每点扫全 `m` 边 + 列表线性 `lookup` + 尾部 `++`），树形图上由 `O(N²)` 降为近线性对数因子。
- 无 IO、无随机、无浮点（`loss` 为结构对齐误差非概率，本算子为确定性关系推演，不预测下一字符）、无全局可变状态，纯函数天然线程安全可重入；`BangPatterns` 强制状态参数 WHNF，尾递归不积累 thunk 链。

### B6 · 外围不动边界

- 函数签名 `deriveDiffPure :: Int -> Int -> [DEdge] -> Int -> Int -> DiffResult` 与导出 C ABI `om_hs_derive_diff` / `om_fe_derive` 不变；`OForgeEngine.hs`、`reconcilePure`、`meetPure`、`applyRulesPure`、`structLossPure` 不动。
- `model.o`、8 字段坐标系指纹、`.oledger` FNV-1a 64 格式与双册重审规则、`selfish` 四门租金守恒、Zig/Idris 壳、`scale` 三元对账逻辑、Rust `external_judge` 不动。为把 `Data.IntMap.Strict` 与 `Data.Sequence` 所在的 Haskell 自带库 `containers` 静态链入两个 Haskell DLL，唯一构建接线改动是 `build.rs` 四处 GHC 调用加 `-package containers`（纯 Haskell 静态库，不新增任何外部动态库依赖，已由 `LINK_ISOLATION` 与 `objdump` 双验证）。

---

## 三、边界画出来后，功能是怎么「自然出来」的（含对外部 R1 草稿的勘误）

用户上传两份外部稿作为参考（原件已归档，SHA256 与上传原文件逐字节全等）：

- `docs\参考\参考04_外部对Genesis-II审计与R1顺序建议.md`（SHA256 `0916E6A8F2FDC45462270579BDECD5A26702AF8D72031ACF5DF65B485DBD2648`）
- `docs\参考\参考05_外部R1优化方案稿.md`（SHA256 `099DEE2DC10EA5AD90D2C67BCA08BEBA699151C32BAEBA21B7B72B640BEB2430`）

审计原则：**对的吸收，没画准边界的部分由边界公理直接裁决，不盲从也不全盘否定。**

### 3.1 参考稿采纳与勘误对照（4 = 2² 条硬伤勘误 + 采纳项）

| 项目 | 外部参考稿说法 | 边界公理裁决与实证结果 |
|---|---|---|
| 参考04 总体节奏与 4 风险点 | 先冻结基准快照 → 只改 `OModel.hs` 内部实现 → 全量回归与 `scale`/溢出验收；风险为 selfish 阈值未标定、FNV 非抗伪造、指纹即坐标系边界、改 BFS 须保哨兵与 `aux` | **全部采纳**（stage 0 快照、staged 推进、7 套测试、哈希与链接卫生全部照此执行，并超额加上 16,384 例差分器直接打 DLL） |
| 勘误 E1：`pots` 与 `potsOrder` | 参考05 写「若 `pots` 有插入顺序语义需保留 `potsOrder`」，并建议用 `Builder` 维护差列表 | **由 B3 不变量 I1 直接证伪并实测证伪**：`pots` 键唯一，外部观测只有 `lookup qt` 与 `size(pots)`，与插入顺序无关。Stage 1 只把 `pots` 换成 `IM.IntMap`、不加任何 `potsOrder` 或 `Builder`，16,384 例即与旧快照 100% 全等 → **外部稿多加的 `potsOrder` 属于冗余状态，删除** |
| 勘误 E2：`type Adj = IntMap [(Node, Weight)]` | 参考05 邻接元组只存 `(对端, 权)`，丢了原始边下标 `idx`，并写「若需方向再加 `addEdge to from w`」猜测单向/双向 | **由 B2/B3 证伪**：① `omodel.rs` 的 `J12` 硬断言冲突返回 `witness_edge == 坏边原始下标`，`aux` 就是原始 `idx`，丢 `idx` 直接毁 `J12`；② `DEdge a b k` 是无向差值约束 `pot(b)-pot(a)=k`，不是需猜的单向边——节点 `a` 收 `(b, k, idx)`、`b≠a` 时 `b` 收 `(a, -k, idx)`，自环只挂一次。本实现邻接元组改为 **`(v, w, idx)` 三元组** |
| 勘误 E3：`insertWith (++)` / `foldr` 邻接顺序 | 参考05 写「分阶段先 pots → 再 Builder → 再邻接索引」未规定邻接列表内的相对顺序 | **由 B2 顺序公理直接钉死**：若用 `insertWith (++)` 正序遍历 prepend，会把节点邻边变成原始 `idx` **降序**，导致同一节点多条边同时冲突时先撞大 `idx`、指错 `witness`（`J12` 与 K06 专杀此错）。本实现用 **`foldr` 自高 `idx` 向低 `idx` prepend 单元素列表**（单元素 `[item] ++ old` 恒为 O(1) 头插，且 `foldr` 归纳保证列表内严格 `idx` 升序），O(m log V) 建表、零比较排序、零二次方拼接 |
| 勘误 E4：队列与短路 | 参考05 未规定队列严格 FIFO，也未规定冲突后是否继续插入 | **由 B3 不变量 I2 与冲突不短路条款钉死**：旧代码 `q ++ [v]` 是严格尾进头出；若图省事改成列表头插 `v : q` 当栈用就变 DFS/LIFO，访问顺序改变 → 首冲突 `idx` 漂移；若遇冲突 `break` 跳出则会漏掉后续冲突且不改变 `pots` 终态但改变遍历行为语义。本实现用 **`Data.Sequence` 的 `Seq.|>` 尾进、`viewl` 头出严格 FIFO**，且冲突后不短路 |

### 3.2 为什么 Stage 2 可以一次把「邻接索引 + FIFO 队列」一起换掉（而不机械拆三次）

参考05 建议机械地「先 `pots` → 再 `Builder` → 再邻接索引」分三次改。边界画清后可以看到：**「`pots` 存储结构」与「推演顺序」在边界上是正交解耦的两件事**——`pots` 因键唯一而与顺序无关（Stage 1 单独验证通过，证明 `O(V)` lookup + O(V²) `++` 消失贡献约 2.1× 加速，且零顺序风险）；而邻接表与队列共同决定的是同一个对象——**B2/B3 的展开顺序 `(FIFO 出队序, idx 升序)`**。只要把邻接表证明为「`idx` 升序」（`foldr` prepend 归纳保证）且队列证明为「严格 FIFO」（`Seq` 语义保证），两者就是同一个顺序契约的一体两面，一次替换由 16,384 例差分器兜底验证，既干净又省掉中间无意义的 `Builder` 过渡态。

---

## 四、证明链：先证明「边界 == 旧实现」，再证明「新实现 == 旧实现」

独立差分基准器 `bench/r1_diff_harness.rs`（不占 Cargo 三个 bin 名额，用 `rustc --edition=2021 -O` 独立编译）：

1. **进程隔离（严守单 RTS 纪律）**：差分器通过 Win32 `LoadLibraryW` + `GetProcAddress` 动态装载，**每次进程只加载一个 Haskell DLL**（测 `oforge_haskell.dll` 与测 `omodel_haskell.dll` 分两次独立进程跑），先调该 DLL 自己的 `hs_init` 再调导出函数，绝不把两个 Haskell RTS 装进同一进程。
2. **规范裁判独立实现**：Rust 侧按 B1–B4 用 `BTreeMap`（邻接表按 `idx` 顺序 `push` 追加，非 Haskell 的 `foldr` prepend）、`VecDeque` FIFO 队列、`i128` 严格累加（带 `checked_add` 守卫：边权为 `i64`，语料路径长度 `≤ 1024`，单点势值绝对值上界 `< 1024 × 2⁶³ ≈ 9.5×10²¹`，远小于 `i128::MAX ≈ 1.7×10³⁸`，**数学上不可能溢出**）独立编写，不抄 Haskell 循环结构。
3. **哨兵按真实调用方初值**：`forge` 模式初值 `[0xDEAD_BEEF; 3]`（对齐 `o-forge.rs:244`），`omodel` 模式初值 `st=-1, val=0xDEAD_BEEF, aux=-1`（对齐 `omodel.rs:404–406`）。差分结果文件记录 `(rc, out0原始槽, out1原始槽, out2原始槽)` 四元组——非 Real 时 `out1` 若被误写成 `0` 会立刻改变 SHA256 被抓出来。

### 4.1 分阶段实测结果（同一份 16,384 例 corpus 文件驱动）

| 阶段 | 改动内容 | `forge` (`om_fe_derive`) 与旧快照比对 | `omodel` (`om_hs_derive_diff`) 与旧快照比对 | 16,384 例 FFI 总耗时（单次实测） |
|---|---|---|---|---|
| **Stage 0（旧版）** | `OModel.hs` 原始字节（SHA256 `57DF360A…`）先跑规范裁判对拍 | **PASS**，`oracle == 旧Haskell`，SHA256 `EFDA2B5FCAD0D4CBE083FB59662796BD78DE71BE2DA15BFC772D6AB45B025A72` | **PASS**，`oracle == 旧Haskell`，SHA256 `8BB7D94E68C42584E3C722FCF8D54A86B3209A82AC4FF93BDCAFD65802361C04` | forge `17,448,647 µs`（17.45 s）；omodel `17,145,126 µs`（17.15 s） |
| **Stage 1** | 仅 `pots` 换 `IM.IntMap Integer`，队列仍 `q++[v]`、仍全扫 `es`；`build.rs` 加 `-package containers` | **PASS**，SHA256 与 Stage 0 完全相等 | **PASS**，SHA256 与 Stage 0 完全相等 | forge `8,231,629 µs`（2.12×）；omodel `7,439,506 µs`（2.30×） |
| **Stage 2（终版）** | `buildAdj`（`foldr` 保 `idx` 升序）+ `Seq` 严格 FIFO + 严格尾递归，去掉全边扫描与列表 `++` | **PASS**，SHA256 与 Stage 0 完全相等 | **PASS**，SHA256 与 Stage 0 完全相等 | forge 首测 `702,393 µs`、负例全回归后终验 `692,795 µs`（**25.19×**）；omodel 首测 `654,166 µs`、终验 `644,029 µs`（**26.62×**） |

`16 = 2⁴` 个边界用例类（每类 `1024` 例）覆盖清单：

| 类号 | 边界类名称 | 主要打击的错误 |
|---|---|---|
| K01 | 参数域外（`n≤0`、`qs/qt` 负或越 `n`、`m_arg<0`） | 域外误写 `outStatus`/`outVal`、`rc` 返回错、`m<0` 未拦 |
| K02 | 空边表与零权自环 `DEdge u u 0` | 自环被错误当第二次入队、`qs==qt` 误判非 `Real(0)` |
| K03 | 非零自环冲突与 `bad` 优先级（含 `qs==qt`） | `qs==qt` 先查 `qt` 误返 `Real(0)` 而漏判 `bad=True` 的 `⊥` |
| K04 | 平行重边（同值、反向等价、异值冲突） | 把反向等价边误判冲突、重边重复入队 |
| K05 | 方向混写无冲突图（`DEdge u v w` 与 `DEdge v u (-w)` 随机混排） | 把双向差值约束当单向有向图造成不可达 `∅` 或假冲突 |
| K06 | **witness 展开序敏感对抗图**（小 `idx` 与 大 `idx` 同节点双冲突邻边 + 深层独立冲突边） | **专杀邻接表 `insertWith(++)` 逆序、LIFO 队列替代 FIFO、`min idx` 排序误当首冲突** |
| K07 | 奇偶环与负权环 | 负权方向取反错、负环震荡不终止（B3 保证入队一次必然停机） |
| K08 | 终点超 `i64::MAX` 上溢（含 `qt` 落在合法中间点对照） | 用 `Int64` 算 `pots` 导致上溢回绕误返 `Real` |
| K09 | 终点破 `i64::MIN` 下溢 | 下溢截断、未给 `aux=-99` |
| K10 | 中间节点势值超 `i64` 但终点精确回落（落点含 `i64::MAX-1`、`7`、`0`） | 提前对中间节点做 `fitsI64` 误杀、把真 `0` 写成 `Nothing` |
| K11 | 多连通分量不可达 `∅` 与同分量可达对照 | `Empty` 的 `aux` 误写 `-1` 而非 `qt`、数值槽被写成 `0` |
| K12 | **越界顶点标签外延**（边端点含 `<0` 或 `≥n` 标签且从 `qs` 可达） | 优化者自作主张加「过滤越界 `v`」导致 `visitedCnt` 与后续冲突判定偏离旧实现 |
| K13 | 中等规模嵌入势函数无冲突随机图（`n∈64..256`） | 多路径汇合误判、浮点或截断误差 |
| K14 | 全随机对抗小图（自环/重边/多冲突高频） | 随机 witness 漂移、`aux` 非首冲突 |
| K15 | 极端 `i64` 权重与精确等号边界（`MAX`/`MIN` 本身合法、多 1 即 `⊥`；超 `i64` 两路径相等不伪冲突） | 闭区间 `fitsI64` 边界写错、`Integer` 域外提前比较误报冲突 |
| K16 | 大 `n`（`256..1024`）深链/宽星/乱序生成树 | 尾递归栈溢出或 thunk 泄漏爆栈、大图邻接建错 |

---

## 五、32 = 2⁵ 行契约条目与检验点逐行 1:1 总表（32/32 实跑 PASS，无保留位混入本表）

| 行 | 坐标 / 契约条目（约束） | 对应检验点与实测结果（检验点 1:1） | 状态 |
|---|---|---|---|
| L01 | `OModel.hs` 输入域 `n≥1, m=length es, 0≤qs,qt<n` 外给 `(sFail,Nothing,-2)` | K01 1,024 例 + `test-r1-boundary.ps1` R03/R04 三方全等 | PASS |
| L02 | `qs, qt` 必须在 `0..n` 内（FFI 域外 `rc=0` 只写 `aux=-2`） | K01 实测 `om_fe_derive` 与 `om_hs_derive_diff` 域外四元组全等 | PASS |
| L03 | 边端点标签 `a,b` 在纯函数内不做 `0..n` 过滤（越界可达标签计入 `visited`） | K12 1,024 例专门探针，`haskell_before == oracle == after` | PASS |
| L04 | `DEdge a b k` 语义为 `pot(b)−pot(a)=k` 双向差值约束 | K05 方向混写无冲突 1,024 例与规范裁判一致 | PASS |
| L05 | 自环 `a=b` 在邻接展开中只贡献一次访问（`k=0` 不增 `visitedCnt`） | K02 零权自环 1,024 例、`J12`/`T16` 实测通过 | PASS |
| L06 | 非零自环 `k≠0` 判冲突且边下标为自环所在原始 `idx` | K03 1,024 例 + 规范裁判逐例全等 | PASS |
| L07 | 平行重边同值/反向等价不冲突、异值冲突给首触发下标 | K04 重边 1,024 例与 Stage 0 快照哈希全等 | PASS |
| L08 | 外层出队严格 FIFO（尾进头出，不取 LIFO） | K06 + K14 + `J12` 实测全等（若变 LIFO 则首冲突下标漂移） | PASS |
| L09 | 内层邻边展开严格按原始 `idx` 升序（自环不重复） | `foldr` prepend 归纳 + K06 双冲突邻边对抗 1,024 例验证 | PASS |
| L10 | 顶点标签在整个 BFS 生命周期至多入队一次、入 `pots` 一次 | B3 不变量 I1/I2 代码路径（仅 `Nothing` 分支入队）+ 16,384 例零超时全终止 | PASS |
| L11 | `pots` 存无界 `Integer` 势值（不用 `Int64` 截断中间值） | K08/K09/K10/K15 超 `i64` 累加/抵消用例全部与 `Integer` 旧实现一致 | PASS |
| L12 | 反向边增量权在 `Integer` 域取 `negate k`（`i64::MIN` 取负不溢） | K15 极端权重池含 `i64::MIN` 的 1,024 例全等 | PASS |
| L13 | `pots` 键唯一 ⇒ 无需 `potsOrder` 快照（外部稿冗余状态删除） | Stage 1 仅换 `IM.IntMap` 实测 16,384 例 SHA256 全等 | PASS |
| L14 | 冲突置 `bad=True` 且 `wit` 只记展开序首个冲突边下标，不覆盖 | K06/K14/Stage 0–2 快照全等 + `J12` witness #3 指认绿 | PASS |
| L15 | 冲突后不短路：仍把新发现顶点入 `pots` 并入 `q` | `stepOne` 的 `Nothing` 分支传递 `b` 不中断；K14 随机多冲突对拍一致 | PASS |
| L16 | 冲突时不改写已标定的 `pots[v]`，不把冲突目标 `v` 入队 | B3 `otherwise` 分支返回原 `ps, qq`；差分全等实证 | PASS |
| L17 | 终局裁决 `bad=True` 优先于查询 `qt`（含 `qs==qt` 场景） | `finish` 第一分支 `bad` 守卫优先；K03 `qs==qt` 用例实测 | PASS |
| L18 | `Empty` 态：`status=0, drVal=Nothing, aux=qt`（目标坐标本身非 `-1`） | K11 1,024 例 + `o-forge` 自检 `B07`/`B11` 全绿 | PASS |
| L19 | `fitsI64` 闭区间 `[minBound Int64, maxBound Int64]` 含等号 | K15 固定前 8 条精确 `i64::MAX`/`i64::MIN` 用例实测判 `Real` | PASS |
| L20 | 溢出判 `Fail` 时 `aux=-99` 且不写数值槽（哨兵不动） | `overflow` ① 实测 `aux=-99`、`val=⊥(冲突)`、`哨兵未动=true`（`T16` PASS） | PASS |
| L21 | 中间节点超 `i64` 不影响展开，只在终点 `qt` 判 `fitsI64` | `overflow` ② 实测 `Real val=9223372036854775806 = i64::MAX-1` | PASS |
| L22 | `Real` 时 `aux = 已标定顶点标签数`（含 `qs`）且 `drVal=Just pv` | `ask 0→3 = 12 (aux=4)`、`K13`/`K16` 全等，桥后 `B12` 全绿 | PASS |
| L23 | 真数值 `0` 返回 `Just 0`（`o.val` 非哨兵），绝不与 `∅` 混同 | K10 落点 `target_val=0` 组与 K15 `q=4` `Real(0)` 组差分全等 | PASS |
| L24 | FFI ABI 签名与导出符号名不变（`om_fe_derive` / `om_hs_derive_diff`） | `OForgeEngine.hs` SHA 未变；`o-forge` 与 `omodel` 链接运行 exit 0 | PASS |
| L25 | 复杂度降为 `O((V+m) log V)`，`scale k=10` Haskell 段加速 > 10× | `scale 10` 三次中位数由 `1,563,351 µs` 降至 `34,641` / `35,768 µs`（43.7×–45.1×） | PASS |
| L26 | 提速不靠跳过 Rust 外部裁判（裁判复核次数不变、耗时不降） | `scale` 仍报「64=2⁶ 组三元对账 通过 ✓」；裁判段中位数仍 `~93 ms` 未减 | PASS |
| L27 | 双程序共享 `OModel.hs` 均无回归：`o-forge.exe` 自检 16 格全绿 | `test-forge.ps1` BASE/ISO/RESTORE 与批自检 `绿 = 16，红 = 0`（`test-r1-boundary.ps1` R05） | PASS |
| L28 | `omodel.exe` 共享核 `J01–J16` 台账契约不变（`K14` 黄相探针保留位照旧） | `run-omodel.ps1` exit 0，`O MODEL 停机结果：ACCEPT · exit code = 0` | PASS |
| L29 | `J12_witness_edge_audit_no_pollution` 原主账不污染且指认坏边下标 | `omodel.exe` 输出 `[绿] J12_witness_edge_audit_no_pollution`（`test-r1-boundary.ps1` R06） | PASS |
| L30 | 编译期负例墙（Idris LTE/mapTag/budget、Zig comptime、Rust 类型律）不被绕过 | `test-forge.ps1` FN1–FN4/S1/S2 全 PASS；`test-omodel-negative.ps1` 8+1 PASS；`test-negative.ps1` 6/6 PASS | PASS |
| L31 | Genesis-II 繁衍契约（`selfish` 三门/租金守恒、`.oledger` 五门、FNV、原子回滚、坐标系指纹）不变 | `test-genesis2.ps1` **16/16 PASS**（T01–T16 全绿），`model.o` SHA 不变 | PASS |
| L32 | 单 RTS 链接卫生与 `model.o`/账本哈希隔离 | `LINK_ISOLATION` PASS；`objdump` 证实 `o-forge.exe` 仅链 `oforge_haskell.dll`；`model.o`/`today_bridge.oledger`/旧账本 SHA 全等 | PASS |

**1:1 表自检**：约束行数 `32 = 2⁵`（符合 `2^k` 完备正交格要求），检验点行数 `32 = 2⁵`，逐行同编号 1:1 对应，全部为本轮实跑 PASS；未测项与保留位一律不放进本表凑绿，单列于第七、八节。

---

## 六、性能验收实测明细（同机 Windows i5 级运行环境，干净独立进程）

### 6.1 `scale k ∈ {4, 6, 8, 10}`（合法域 `k ∈ 2..10`，沙盒固定跑 `64 = 2⁶` 组抽样三元对账）

每个数均为独立干净进程 `o-forge.exe repl` 顺序执行 `scale 4 → 6 → 8 → 10` 的 Haskell `derive` 段微秒耗时。优化前冻结 3 次，优化后测两组各 3 次（A 组为 Stage 2 首测，B 组为六套回归跑完恢复后的终验测）：

| k | 格数 `N=2^k` | 优化前三次 Haskell µs（中位数） | 优化后 A 组三次 µs（中位数） | 优化后 B 组（终验）中位数 µs | 加速倍数（A / B） | Rust 外部裁判中位数 µs（优化前 → 优化后 A 组） |
|---|---|---|---|---|---|---|
| `4` | 16 | `953, 966, 1547`（**966**） | `683, 743, 786`（**743**） | **751** | `1.30×` / `1.29×`（FFI 固定开销占主导） | `397` → `411`（正常调度噪声内持平，未减少） |
| `6` | 64 | `7354, 7702, 7946`（**7,702**） | `2116, 2144, 2275`（**2,144**） | **2,273** | `3.59×` / `3.39×` | `2,247` → `2,262`（未减少） |
| `8` | 256 | `103023, 107851, 112300`（**107,851**） | `7075, 7142, 7270`（**7,142**） | **7,377** | `15.10×` / `14.62×` | `13,954` → `13,869`（未减少） |
| `10` | 1024 | `1515458, 1563351, 1595238`（**1,563,351**） | `33367, 34641, 36556`（**34,641**） | **35,768** | **`45.13×` / `43.71×`** | `93,416` → **`88,529`**（裁判照跑，反而占新总耗时的约 71%） |

- **k=10 含裁判总耗时**：优化前中位数 `1,656,767 µs` → 优化后 A 组中位数 `124,983 µs`（整体端到端也提速 **`13.26×`**）。
- **对照外部参考05 目标线**：外部稿写的「参考值（非硬契约）：1024 格 derive 降到 `<500,000 µs`（保守）/ `<200,000 µs`（强）」，实测中位数 `34,641 ~ 35,768 µs`（约 35 ms），比其强目标线还低约 **82%**。
- **为什么 `k=4` 只加速约 1.3 倍**：16 节点图上算法只做几十次整数比较，单次 FFI 调用与 Haskell 闭包装配固定开销占大头；随 `N` 从 16 增到 1024（×64），旧实现总耗时涨 **1,619 倍**（`966 → 1,563,351`），新实现只涨 **46 倍**（`751 → 34,641`），正好对应 `O(N²)` 与 `O(N log N)` 的斜率差。

### 6.2 16,384 例混合对抗语料与 `N=1024` 完全稠密图实测

- **16,384 例总 FFI 耗时**（不含进程启动，纯循环计时）：`forge` `17.45 s → 0.693 s`（**25.19×**）；`omodel` `17.15 s → 0.644 s`（**26.62×**）。
- **`N=1024` 完全稠密无冲突图**（`M = N(N−1)/2 = 523,776` 条边，权取 `w = v−u` 使 `pot(x)=x`，`0→1023` 预期值 `1023`）：优化后单次 `om_fe_derive` 预热后 3 次计时为 `[842588, 860499, 880453] µs`，**中位数 `860,499 µs`**，`pot(0→1023)=1023`、`visited=1024` 精确无误。注意：这是**特定权重函数的一张稠密图单次实测**，不是对抗稠密图最坏时间上界，Rust `external_judge` 的稠密最坏轮数继续标 `n/a`（见下节 N/A-03）。

---

## 七、六套全量回归与外围不动核验（负例脚本全恢复后再复验）

### 7.1 六套串行全量回归（独立 `pwsh` 子进程 + `cmd` 级重定向，完整日志在 `bench\R1_after\`）

| 回归脚本 | 子进程 exit | 实测耗时 | 实测核心结论 |
|---|---|---|---|
| `test-genesis2.ps1` | `0` | `198.04 s` | **16/16 PASS**：`selfish` 四负例拒锻、租金守恒、底线 `Deferred`、自保池不被越界污染、跨进程账本交换与双证落账、FNV 篡改拒、跨坐标系拒、整批原子回滚、路径穿越拒、`scale` k4/6/8/10 与域守卫（`scale 1`/`11`/`3.5` 拒）、溢出两案 |
| `test-forge.ps1` | `0` | `211.41 s` | **11/11 PASS**：BASE 16 绿、FN1–FN4 编译拒（LTE / mapTag Refl / budget=0 / 浮点 `3.5`）、S1 非 `2^k` 拒、S2 `vocab_k=3` 运行期 exit=2 干净拒、P1 只改 `model.o` 四语联动、RESTORE 字节级恢复、ISO 空目录无工具链跑通、LINK_ISOLATION 单 RTS |
| `run-omodel.ps1` | `0` | `1.85 s` | `omodel.exe` 16 格相位台账，`J12` 绿，停机 `ACCEPT · exit code = 0` |
| `test-omodel-negative.ps1` | `0` | `55.5 s` | `OMODEL NEGATIVE SUITE PASS`（8/8 编译期违约全拒 + 1/1 运行期域外拒绝 + 默认恢复 exit 0） |
| `run.ps1` | `0` | `4.28 s` | v1「芝诺的龟」旧工作台全流程跑通 exit 0（含第 101 刀预算门拒绝） |
| `test-negative.ps1` | `0` | `30.31 s` | `NEGATIVE SUITE PASS`（6/6 编译期违约全拒，默认构建恢复 exit 0） |

非零退出脚本数 = **0**。所有负例测试结束后再次核验 `model.o` SHA256 复原为 `10F1CF43FDFC831B222AF0577DC24109188C40DACB181A87CAE775B10DFBDC34`。

### 7.2 受保护文件前后 SHA256 比对（15 项）

**完全未变（13 项）**：`model.o`、`Cargo.toml`、`src\bin\o-forge.rs`、`src\bin\omodel.rs`、`src\main.rs`、`src\ffi.rs`、`haskell\src\OForgeEngine.hs`、`today_bridge.oledger`（`4A456BFB…`）、`docs\O-Forge_四锤归一账本.md`（`95138EFE…`）、`docs\O-Forge_创世繁衍账本.md`（`96B13C73…`）、`docs\O模型_约束与检验账本.md`（`E66108F3…`）、`test-forge.ps1`、`test-genesis2.ps1`。

**预期内仅改的 2 个文件**：
- `haskell\src\OModel.hs`：`57DF360A52524427612E0B8D37E9572C59B601AA6F0C1F434F274D4C17F9EE54`（12,740 B）→ `002B59E11DC1F650063A22C27F6F363D886F16D4C31BE95D61F790291D9C062B`（14,122 B）。改动范围严格限于 `deriveDiffPure` 内部实现与其所需的 `BangPatterns` / `IntMap` / `Seq` 导入；其余函数逐字未动。
- `build.rs`：`73CA2DB30B5F8A95A77DD82E231729F3978378DEB099A9C3F17E744F906CB21B`（53,373 B）→ `2077CA476676B19F89BD3DCD80C3F22BFE24B61DBAF2A41F13AB3C931DE3A563`（53,521 B）。改动仅是在 `OModel.hs` 编译、`omodel_haskell.dll` 链接、`OForgeEngine.hs`（含 `OModel.hs`）编译、`oforge_haskell.dll` 链接共 4 处 GHC 参数里加 `"-package", "containers"`。

### 7.3 常驻验收脚本 `test-r1-boundary.ps1`

- 不带参数：实跑 14 项硬门，实测 **14/14 PASS，exit 0**（日志 `bench\R1_after\test-r1-boundary.log`）。
- 带 `-Full`：在 14 项之外再串行跑上述六套完整回归与 `model.o` 复原核验（本轮六套已按同样命令在 `bench\R1_after\*.log` 实测全 exit 0；`-Full` 组合开关本身未整跑一遍，如实说明不重复吹测）。

---

## 八、`n/a` 未测 / 未实现清单（8 = 2³ 项，绝不填 0 冒充已测）

| 编号 | 未测 / 未实现事项 | 状态 | 为什么标 `n/a` 而不是 0 |
|---|---|---|---|
| N/A-01 | O12 原档「基底自私性」训练回路（参数如何因自保压力被更新、阈值与收敛律） | **未实现，`n/a`** | **原域声明**：`#0-010` 原属 **O12**（模型活在 C++ 物理世界、类型=土地、编译器=重力、立场核心为基底自私性；O11 双膜架构降为其数据库层）。本项目 `selfish` 仅做 O12 的整数租金同构契约，**R1 只优化差值推演算子速度，不做任何参数训练**；引用只限同构，不宣称训练已实现 |
| N/A-02 | 多个 `o-forge.exe` **并发同时写同一 `.oledger` 文件**的 OS 锁与事务仲裁（Genesis-II 保留位 R2） | **未实现未测，`n/a`** | R1 边界冻结 `model.o` 与账本层不动，并发同写未做压测；`deriveDiffPure` 纯函数内部可重入不等于多进程文件写互斥已实现 |
| N/A-03 | Rust `external_judge` 在 `N=1024` 稠密图（含最坏冲突/长链不动点）下的最坏迭代轮数与耗时上界 | **未测，`n/a`** | 第六节点测了 Haskell 在特定权重完全图上的 `860,499 µs`；Rust `external_judge` 是不动点松弛，最坏轮数随权重分布变化，未做对抗稠密界测量，不拿 Haskell 数字冒充 Rust 裁判上界 |
| N/A-04 | `scale` 交互沙盒在 `k > 10`（如 `k=20` 百万格）下的端到端耗时与内存 | **超域未测，`n/a`** | `T15` 实测 `scale` 的合法交互域硬钉死为 `k∈2..10`（`scale 11` 被域门干净拒绝）。底层 `deriveDiffPure` 支持 `n>1024`（K16 测过 `n=1024` 深链/生成树），但 `scale` 命令本身拒绝 `k>10` |
| N/A-05 | `.oledger` 的密码学非对称签名 / PKI 来源认证 | **未实现，`n/a`** | FNV-1a 64 是防误改校验码而非抗恶意伪造签名；R1 未改账本认证层 |
| N/A-06 | `selfish` 的 `base_cost`/`step_cost` 与真实物理 CPU 微秒、内存峰值、能耗之间的标定公式 | **未标定，`n/a`** | R1 后 Haskell 推演速度提升约 44 倍，更证明租金参数不等于墙钟微秒；未做回归拟合，不拿速度倍数去换算租金 |
| N/A-07 | 超立方体正交格图 `Q_k` 多路径闭环沙盒 `scale_q`（Genesis-II 保留位 R4） | **未实现，`n/a`** | 属 `o-forge.rs` 沙盒生成器扩展，不在 R1「只动 Haskell 内部实现」边界内；底层对含环多路径图的正确性已由 K05/K07/K13 覆盖，但 `scale_q` 指令未实现 |
| N/A-08 | 优化器在「对抗性精心构造以退化 `IntMap` 树高」输入下的实测最坏常数（Patricia trie 按位分支无哈希碰撞退化，但机器缓存常数未穷举对抗证） | **未穷举对抗实测，`n/a`** | `IntMap` 是大端位 Patricia 字典树（`Int` 键深度有界 ≤ 64 层），理论上不退化成 O(n) 链表；但具体缓存 miss 最坏常数未做专项对抗 profiling，不编数字 |

---

## 九、保留位闭环与新保留位

### 9.1 Genesis-II 保留位 R1 正式关闭声明（不改动 Genesis-II 历史账本文件，关闭记录写在本账本）

Genesis-II 账本（SHA256 `96B13C73…`）第八节原保留位 **R1（`b=0,l=0`）** 状态：**已于本轮闭环交付**。逐条对照原契约核验：

| 原 R1 契约项 | 原要求 | 本轮实测兑现 |
|---|---|---|
| 坐标 | `OModel.hs` 的 `deriveDiffPure` / `bfs` 内部实现，同时影响 `omodel.exe` 与 `o-forge.exe` | 精确落点：仅改 `deriveDiffPure` 内部（`OModel.hs` 第 52–110 行）与 `build.rs` 4 处 `-package containers`，两个 exe 共享新核均全绿 |
| 预言 | 换邻接表 + `IntMap` 势表 + 队列优化后，`scale 10` Haskell 耗时从 `1.55×10⁶ µs` 显著下降（原稿具体值标 `n/a` 待测）且结果与旧版完全一致 | 原「`n/a` 待测」由 Genesis-II 的 **N/A-04** 一并关闭：实测中位数 **`34,641 ~ 35,768 µs`**，下降 **`43.71× ~ 45.13×`**；`OStatus`、数值、`aux` 与旧版 16,384 例逐字段全等 |
| 校验① | 同 REPL `scale 4/6/8/10` 对比 Haskell 微秒与 64 组对账一致性 | 已测：四档对账全 PASS、压缩倍数 8/32/128/512 不变，Haskell 微秒见第 6.1 节 |
| 校验② | `test-forge.ps1`、`test-genesis2.ps1`、`test-omodel-negative.ps1` 全 exit 0 | 三套全 exit 0（另超额加跑 `run-omodel.ps1`、`run.ps1`、`test-negative.ps1` 亦全 exit 0） |
| 校验③ | `overflow` 仍 PASS、`witness` 冲突下标逐案核对不漂移 | `overflow` PASS（`-99` 与 `9223372036854775806`）；`J12` 指认边 #3 绿；K06/K14 专门验证首冲突下标零漂移 |

### 9.2 新保留位（4 = 2² 格，按 `2²` 双轴四分 `(b, l) ∈ {0,1}²` 取格）

主矛盾迁移实测依据：R1 之后，`k=10` 的 64 组抽样中 Haskell `derive` 累计中位数约 `34,641 ~ 35,768 µs`，而 Rust 独立不动点裁判 `external_judge` 累计中位数为 `88,529 µs`（优化前为 `93,416 µs`），裁判耗时已达 Haskell 的约 2.5 倍。因此新主矛盾边界自然落在「裁判不动点效率」与「同图重复查询的索引复用」上，而不是继续抠已经毫秒级的 Haskell BFS。

#### 9.2.1 四格总表（Where / What / If / How）

| 保留位坐标 | Where（挂接位置 / 管辖边界） | What（保留的开放功能与预言方向） | If（触发开工条件） | How（验收校验方法与硬门） |
|---|---|---|---|---|
| **NR1**（`b=0,l=0`） | `src\bin\o-forge.rs` 的 `external_judge`（约 365 行起，Rust 独立不动点松弛裁判；不 import Haskell 逻辑） | 降低独立裁判在环多/稠密图上的重复松弛轮数（如按拓扑/势差域做工作表队列增量松弛），同时**保持裁判独立性与所有拒绝语义** | `scale` 或跨桥推演中裁判耗时连续成为端到端瓶颈（占比 > 50%）时 | ① 16,384 例差分裁判集扩展为同时调 `external_judge` 结果，新裁判与旧裁判结论逐案一致（Real/Empty/Fail 与数值一致，`∅` 绝不给 `0`）；② `scale` 四档三元对账仍 64/64 一致；③ 六套回归全 exit 0。预期加速值当前 **`n/a` 待测** |
| **NR2**（`b=0,l=1`） | `haskell\src\OModel.hs` 上层（新增纯函数批量查询入口如 `deriveBatchPure`，**不改**现有 `deriveDiffPure` 与 C ABI） | 对同一静态图 `es` 连续做多次不同 `(qs,qt)` 查询时，把 `adj` 构建从每次查询内提到批处理入口外只做一次，摊销 `O(m log V)` 建表开销 | 实际业务出现对同一不变图单次会话连续 `≥ 2^8` 次查询的需求，且不要求换图（注意 REPL 每次 `ask` 的图可能因落桥改变，只有纯批查询才适用） | ① 同图随机 `1024` 组 `(qs,qt)` 批查询结果与逐次调用旧 `deriveDiffPure` 逐字节全等（哈希对拍）；② 不引入全局可变状态（纯参数传递 `adj`）；③ 六套回归 exit 0。摊销加速比 **`n/a` 待测** |
| **NR3**（`b=1,l=0`） | `src\bin\o-forge.rs` 的 `export_ledger` / `import_ledger` 与共享 `.oledger` 文件路径（原 Genesis-II R2 坐标承接） | 多实例并发写同一账本文件的 OS 排他文件锁与原子重命名/合并事务 | 确实出现 `≥ 2` 个 `o-forge.exe` 进程配置写同一 `.oledger` 文件名（当前各写各的文件名不触发） | 同时启动 `8 = 2³` 进程写同一目标文件：① 独立外部脚本逐行解析与重算 FNV 100% 通过；② 无半行/截断行；③ 最终账与串行重放双册裁决一致或显式记录全部冲突拒绝 |
| **NR4**（`b=1,l=1`） | `src\bin\o-forge.rs` 的 `run_scale_sandbox` 生成器扩展（原 Genesis-II R4 坐标承接） | 新增 `scale_q <k>` 超立方体正交格图 `Q_k`（`N=2^k` 节点、`k·2^(k-1)` 边）沙盒，检验多路径环闭合势差无关性 | 用户要求把 `2^k` 沙盒从生成树升级为高维超立方体环格拓扑 | ① `Haskell derive == external_judge == 对称差位权和` 在 `2^k` 或 64 组抽样上 100% 成立；② 篡改任一超立方体边权 `+1` 必报 `⊥` 并给出有效 witness；③ 旧 `scale` 输出与域不变 |

#### 9.2.2 新保留位「坐标、预言、校验」三段（逐格独立成段）

- **NR1 三段**
  - **坐标**：`src\bin\o-forge.rs` 中 `fn external_judge(...)`（`src/bin/o-forge.rs:365` 注释段「3. Rust 独立外部裁判」起）内部松弛循环，保持函数签名 `&[(i64,i64,i64)]` 输入与 `(OStatus, Option<i64>)` 类返回契约不变。
  - **预言**：在保持与旧不动点裁判完全相同的收敛语义下减少无效重复扫描；`scale 10` 的裁判段耗时预计从当前实测中位数 `88,529 µs`（约 `8.85×10⁴ µs`）下降，但**具体下降微秒数未测，标 `n/a`**（不预先填目标值冒充预言已证）。
  - **校验**：编写独立语料（含环、负权差值矛盾、孤证不连通、超 `i64` 权重）先对拍旧 `external_judge` 与新工作表版 `external_judge` 的 `OStatus` 与 `Option<i64>` 100% 全等（尤其 `Fail` 与 `Empty` 不混同、`None` 不填 `Some(0)`），再跑 `scale 4/6/8/10` 与六套回归全 exit 0。
- **NR2 三段**
  - **坐标**：`haskell\src\OModel.hs` 新增纯函数（如 `deriveBatchPure :: Int -> [DEdge] -> [(Int, Int)] -> [DiffResult]`），内部 `let adj = buildAdj es` 只做一次后调用纯 `go adj`；现有 `deriveDiffPure` 保持原签名并作为单次调用特例。
  - **预言**：同一图连续 `Q` 次查询的总耗时相比逐次调用 `deriveDiffPure` 下降（省去 `Q−1` 次 `buildAdj`）；具体加速倍数**未测，`n/a`**；返回的每个 `DiffResult` 与逐次调用完全相等。
  - **校验**：用固定种子生成 `m=4095` 条边、`Q=256` 组查询，比对批处理结果列表与 `[deriveDiffPure n m es q s q t | (q s, q t) <- qs]`（编译期 Haskell 直测 + 差分器对拍双路），要求逐元素 `(drStatus, drVal, drAux)` 100% 相等，并用 `objdump` 确认 DLL 导入卫生不变。
- **NR3 三段**
  - **坐标**：`src\bin\o-forge.rs` 的 `export_ledger` 临时文件写入与重命名段、共享目录锁文件（`.oledger.lock` 或 OS `LockFileEx`）路径，与本地双册重审函数 `import_ledger`。
  - **预言**：`≥2` 进程并发写同一目标文件时，外部观察者读到的任意时刻文件内容要么是完整版本 A，要么是完整版本 B，绝不会出现两个版本各半行拼接导致的 FNV 不匹配文件；预测文字描述如上，未测并发吞吐数字标 **`n/a`**。
  - **校验**：并发脚本同时起 `8 = 2³` 个 `o-forge.exe` 写同一文件，跑完后用独立脚本按 `.oledger` 格式逐行解析、独立重算 FNV-1a 64（不用 `o-forge.exe` 自证），100% 解析合法且边集属于某一次原子提交版本。
- **NR4 三段**
  - **坐标**：`src\bin\o-forge.rs` 的 `run_scale_sandbox` 中生成 `tree` 边的函数段（与旧 `scale` 并存，新指令名 `scale_q`），超立方体边取 `{u, u xor (1<<bit)}` 且 `u < (u xor (1<<bit))`，权取 `w_bit = 2^bit`（非零互异整数）。
  - **预言**：在 `Q_5`（`32` 点、`80` 条边）上任意 `u,v` 的差值势严格等于 `Σ_{bit ∈ u xor v} 2^bit`（对称差各位权和），不同路径多路汇合无冲突；翻转任一边权 `+1` 必使环不闭合而报 `⊥`。性能微秒值未测标 **`n/a`**。
  - **校验**：先用 `2^k` 或 64 组抽样对账 Haskell、Rust 裁判与解析位权和公式三方一致，再循环篡改 4 条超立方体边权断言 `derive` 返回 `Fail` 且 `aux` 指向有效原始边下标（`0 ≤ aux < m`），旧 `scale` 回归不变。

---

## 十、复现、回滚与交接指针

### 10.1 一键复验命令（在 `F:\O\zeno-tortoise` 下）

```powershell
# 快速硬门（约 1 分钟内：16,384 例差分三方全等 + 自检 + scale/overflow + 哈希/链接卫生）
pwsh -NoProfile -ExecutionPolicy Bypass -File .\test-r1-boundary.ps1

# 完整门（快速硬门 + 串行六套全量回归含编译负例重编，约 8~12 分钟）
pwsh -NoProfile -ExecutionPolicy Bypass -File .\test-r1-boundary.ps1 -Full
```

### 10.2 字节级回滚路径（已备份，哈希已核对）

- 优化前 `OModel.hs` 原始字节完整备份于：`bench\R1_before\OModel.hs.orig`（12,740 B，SHA256 `57DF360A52524427612E0B8D37E9572C59B601AA6F0C1F434F274D4C17F9EE54`）。
- 若需回滚 `OModel.hs`：把 `OModel.hs.orig` 原字节覆盖回 `haskell\src\OModel.hs`；`build.rs` 里的 `-package containers` 留着也完全兼容无 `IntMap` 的旧 `OModel.hs`（显式引入一个未使用的包不改变程序行为），执行 `cargo build --release --offline` 即自动重编两个 Haskell DLL 回到旧实现（`bench\R1_before\scale_before_summary.txt` 与 `haskell_*_before.txt` 为回滚对照基准）。
- 本轮基线与差分实录存放目录：`bench\R1_before\`（冻结快照与三次基线）、`bench\R1_after\`（六套回归完整日志、`test-r1-boundary.log`、`dense_k10_derive.txt`）。

### 10.3 关键源码与脚本指纹（交接核验用）

| 文件 | 大小 (B) | SHA256 |
|---|---|---|
| `haskell/src/OModel.hs`（R1 优化终版） | 14122 | `002B59E11DC1F650063A22C27F6F363D886F16D4C31BE95D61F790291D9C062B` |
| `build.rs`（加 `-package containers` 后） | 53521 | `2077CA476676B19F89BD3DCD80C3F22BFE24B61DBAF2A41F13AB3C931DE3A563` |
| `bench/r1_diff_harness.rs`（差分基准器源码） | 32453 | `E783550E5BC642217B93E304D307288618FA47133A4CBDE45EE4AB44D0C14FCD` |
| `test-r1-boundary.ps1`（UTF-8 BOM 常驻验收脚本） | 10816 | `B888323F3ECE8A556FAF59034F6FA4970B19B7B656A35CC60CEA2DFA71FFD717` |
