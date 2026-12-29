# O-Forge · R3 边界契约账本：全域势快照、共享索引批收敛与显式 1-极小冲突核引擎

- 日期：2026-12-23（Windows 本机 `CHINAMI-MMN4AII`，仓库根目录 `F:\O\zeno-tortoise`）
- 阶段定位：R1 把单步算子 `deriveDiffPure` 练成快手指（45× 提速且逐字节全等）；R2 把单点收敛连成「确认没有反例才攥拳」的反射弧（`convergeDiffPure`，只给一个查询点 `qt` 一个答案）；**R3 把这一根神经末梢扩展成完整推理器官：一次同图 CSR 连续答一整批查询（共享索引批收敛）、一次交出整张可达相对势快照（直接可审计落账的原子映射）、遇矛盾交出可独立穷举验算的显式 1-极小冲突核（照亮矛盾坐标，绝不把 `⊥` 洗成 `Real`）**。
- 方向决策来源：R2 交付后用户指令「下一步方向由你定」「不问要不要，做完给确定结果」，R3 由本助手自行拍板方向、自行定边界、自行编码验收。

---

## 零、域声明、度量纪律与格纪律（先于一切结论）

1. **模型定位（非概率模型）**：O 模型是**确定性关系推演引擎**，不是概率模型，不是预测下一个 token 的统计语言模型。本文所述「展开手掌」「压回手指」「攥拳」全部对应差值约束系统 `P(b) - P(a) = w` 上的确定性状态传播、候选值域压缩与不动点判定；`loss` 在 O 模型原义中是结构对齐误差，本文 R3 推理核连概率损失函数都没有，只有整数势等式是否成立与不动点是否到达。
2. **`#0-010` 引用原域声明**：凡涉及「基底自私性、类型=土地、编译器=重力」的 `#0-010` 叙事，其**原域是 O12 项目**（模型活在 C++ 物理世界：类型=土地、编译器=重力，核心立场是基底自私性，O11 双膜架构降格为 O12 的数据库层，定义体常驻 `#0-010`）。当前 `zeno-tortoise` 的 Rust 宿主 + Haskell 推理层 + Zig/Idris 契约门只是**同构整数原型层**，**R3 没有迁移到 O12 C++ 物理本体，也没有接入 O12 训练回路**（在 `NA-07` 与保留位 `RR3-04` 如实挂账，绝不冒充已落地）。
3. **`0`、`∅`、`n/a` 三不相混纪律**：
   - `0` 是**合法整数真值**（例如锚点自身相对势 `P(qs)-P(qs)=0`，是 `sReal` 的真实解）；
   - `∅` 是**没有确定值**（点查询返回 `sEmpty` 表示目标顶点不可达、`sDeferred` 表示预算耗尽未证不动点，接口层 `drVal = Nothing` / FFI 层 `outVal` 槽保持调用方传入的 `0xDEADBEEF` 哨兵**不被写入**）。接口内存层绝不把 `∅` 写成 `0`；第 6.1 节落盘文本规范列的第 3 列在非 `sReal` 行用固定占位字符 `0` 只是为了列定宽规范比对，**由第 2 列 `b0_st` 标明非 `Real` 才允许比较，且其对应的内存哨兵未被污染已在写盘前逐行硬断言**（下文逐列规则原样列出，不藏掩码细节）。
   - `n/a` 是**未测量 / 未实现 / 未标定**，本文与脚本**一律写 `n/a`，绝不填 `0` 冒充已测，也绝不填估算值**。
4. **结构格纪律**：主硬门固定 **`32 = 2^5`** 格；`n/a` 清单固定 **`8 = 2^3`** 项；公理区固定 **`8 = 2^3`** 条；保留位按 **`2^k` 完备正交格双轴四分**取 **`4 = 2^2`** 格（排斥非 `2` 幂的三分法）；附加回归 `F01..F07` 不挤占 32 主格（加 `1` 项闭合门 `F07` 后附加恰好 7 项，主 32 + 附 7 = **39** 总执行项，与 R2 `-Full` 的总格数纪律同构）。约束表条目 `RC01..RC32` 与脚本检验点 `L01..L32` **逐行 1:1**，保留位每条带 **「坐标、预言、校验」** 三段。

---

## 一、死结论（结论先行，全部有落盘日志与哈希背书）

**R3 这一仗打成了，没有靠改旧代码或删测试过关：在单一干净进程执行 `test-r3-boundary.ps1 -Full`，实测 `PASS = 39，FAIL = 0`，耗时 `533.50 s`，退出码 `exit = 0`（外层原生退出码 `OUTER_NATIVE_EXIT=0`）。**

- **32 = 2⁵ 主硬门 `L01..L32` 全过（32 PASS / 0 FAIL）**，1:1 对应第十一节 `RC01..RC32`。
- **附加 `F01..F07` 全过（7 PASS / 0 FAIL）**：R3 三个新接口链进既有 `build\omodel_haskell.dll` 后，**字节未改的 R2 验收脚本 `test-r2-boundary.ps1` 原样复跑 `32 PASS / 0 FAIL`（`exit = 0`）**，**字节未改的 R1 验收脚本 `test-r1-boundary.ps1` 原样复跑 `14 PASS`（`exit = 0`）**；`test-forge.ps1`（11/11 PASS，含单 RTS 链接隔离）、`run-omodel.ps1`、`test-omodel-negative.ps1`（8/8 编译期 + 1/1 运行期 + 恢复）、`test-negative.ps1`（6/6 违约拒绝 + 恢复）全部 `exit = 0`；跑完后 `model.o`、`OModel.hs`、`OConverge.hs`、`o-forge.rs`、`Cargo.toml` 五个哈希全部复原到 R1/R2 基线真值。
- **三代算子同库共存、零改旧文件**：`OModel.hs`（R1）14,122 B SHA256 `002B59E1…` 与 `OConverge.hs`（R2）14,558 B SHA256 `B69449E0…` 原字节未动；R1、R2 已交付的账本、脚本、对拍器（共 8 件）哈希全部与历史交付记录逐位一致。R3 增量修改的既有文件**只有 `build.rs`（1 个构建脚本）和本地追加第十一节的 `README.md`**。
- **性能拳头（11 轮进程内中位 × 3 个独立进程再取中位，`Q=256` 共享一次 CSR 批查询 vs R2 逐次重建 CSR 单查）**：`scale` 与 `cyclic` 两族 `k=4,6,8,10` 共 **8 档全部更快**（中位耗时比 `batch_med / solo_med` 介于 **0.620–0.778** 之间，全部 `< 1.0`），且批耗时对裁判耗时的比值中位在全部 8 档介于 **0.098–0.267** 之间（硬门 `< 0.5`）。一次导出全表势快照 vs 逐顶点查 `n` 次再拼表：比 R2 单查组装快 **4.40×–656.34×**，比裁判 `external_judge` 逐顶点查组装快 **9.94×–1646.17×**（全 8 档硬门 `>= 2.0×` 大幅超过）。
- **诚实披露（不藏过程失败）**：正式 39/0 是修复验收脚本自身外层匹配逻辑后的**从零完整干净重跑**结果。此前两轮试跑各暴露了一个**测试/包装层缺陷（不是 `OInfer.hs` 推理核缺陷）**：第一轮 `zero-discipline` 测试断言误写了快照域外应写 `outStatus`（实现边界本来就是 `rc=0` 不写 `outStatus`）；第一轮 `-Full` 外层脚本用 `-notmatch '\[FAIL\]'` 扫 R2 日志时，误匹配了 R2 一条 `[PASS]` 说明文字里的字面量 ``[FAIL]=0``，导致 R2 明明 `32 PASS / 0 FAIL` 且 `exit=0` 却被外层判成假 `FAIL`（当轮成绩为 `38 PASS / 1 FAIL`）。两处缺陷的原始现象、定位证据与修正方式全部如实记入第七节勘误区，绝不把历史试跑改写成「一次没失败过」。

---

## 二、交付物、增量文件与精确哈希清单

### 2.1 本次交付给用户的 4 件 R3 全新产物（仅这 4 件走 `present_files`，历史已交付件一律不重复交付）

| # | 文件（仓库相对路径） | 角色 | 字节数 | SHA256（交付态磁盘实测） |
|---|---|---|---|---|
| 1 | `docs\O-Forge_R3边界契约账本.md` | R3 完整边界契约账本（本文件） | 落盘后实测 | **不在文件内部自指**（避免哈希自举悖论），交付前在磁盘上现算并核 |
| 2 | `test-r3-boundary.ps1` | R3 验收脚本（UTF-8 BOM，33,574 B，兼容 pwsh 7 与 Windows PowerShell 5.1） | 33,574 B | `C2DD227CF5D648BF702F3FEB49F00EF84C4B9A05327F16C1A9E5E23540510B07` |
| 3 | `bench\r3_diff_harness.rs` | R3 独立差分/裁判/冲突核 1-极小/性能对拍器（1996 行，rustc `-O` 零警告） | 94,858 B | `49A8F7D23A2AAF9F2FDDD706982D574BF53841438D6AD86E3737398C31F4115B` |
| 4 | `haskell\src\OInfer.hs` | R3 Haskell 核心模块（3 纯函数 + 3 FFI，被 `L30` 哈希锚锁定） | 23,236 B | `78BACDED005884E16384A44B071A8509C1DC49D170C39F7619C12E06285640B6` |

> 行数与字节口径说明：行数按 .NET `ReadAllLines` 实测计数，字节数与 SHA256 按文件磁盘字节实测，均与落盘原件一致。

### 2.2 本地修改但未作为新产物重复交付的既有文件（R2/R1 历史已交付件不重复 `present_files`）

| 文件 | 修改性质 | 字节数 | SHA256 | 说明 |
|---|---|---|---|---|
| `build.rs` | 纯增量追加（`OModel.hs` / `OConverge.hs` 原编译块一字未改） | 56,718 B | `4E032372A167D43A70DD7029ADA06920F5567415BB1E9BCF40D180E1BD0ED1F9` | 第 274 行加 `rerun-if-changed`；第 446–452 行加 `OInfer.hs` 新鲜度判断；第 464–549 行新增 `build/o_inf_obj` 独立目录 `-c` 编译 `OInfer.hs`（复用 `OModel.hi`，不带 `--make`）并连同 `OModel.o`、`OModel_stub.o`、`OConverge.o`、OConverge 存根、`OInfer.o`、OInfer 存根链接为同一 `build\omodel_haskell.dll`（并复制到 `target\release\omodel_haskell.dll`）。SHA 被 `L30` 钉死。 |
| `README.md` | 本地追加第十一节（前 309 行 R1/R2 内容原字节保留） | 57,445 B | `870D4AD544033E2A9AFCDFF8827D6AA6B854501F10E8D1B892692EF21A084C2B` | 追加前为 `48,734 B`（SHA `9520F982…`，完整备份在 `bench\R3_before\README.md.r2`）。 |
| `bench\r3_judge_verbatim.rs` | 每次 `L02` 自动从 `o-forge.rs` 第 367–433 行机械重抽取覆盖 | 2,188 B | `39C55872BEED3CA208D17F8B01DD0515E69C80C86060E5E0153078FFEF6E892F` | 与 R2 的机械抽取裁判体哈希逐位相同，证明外部裁判源代码一行未改。 |

### 2.3 未改动锚点（`L06`、`L07`、`L08` 逐一验哈希通过）

| 文件 | 字节数 | SHA256 |
|---|---|---|
| `haskell\src\OModel.hs`（R1） | 14,122 B | `002B59E11DC1F650063A22C27F6F363D886F16D4C31BE95D61F790291D9C062B` |
| `haskell\src\OConverge.hs`（R2） | 14,558 B | `B69449E0C62D21F65CD600EE471447F6CBA73FDC2A0DF5CB260068D0A87B194C` |
| `docs\O-Forge_R2边界契约账本.md` | 117,940 B | `88FA57EE1B8D5575637ECC80562D7854431BE1E2FB677765DD1EEB99D36F68E4` |
| `test-r2-boundary.ps1` | 29,610 B | `D30830F3E5363D37BC7957F73263E199710E4CECF6AF5358EDBF1161E620D11F` |
| `bench\r2_diff_harness.rs` | 51,185 B | `E8B73AF8558960A525422D82A8E27A43F05ACF86B6D4E1B4CAD356B1253D90FB` |
| `docs\O-Forge_R1边界契约账本.md` | 45,250 B | `A5829D25FC7E6CB81570ABED956954B9C963B5F5E9AA7E540C05A3A768C94E43` |
| `test-r1-boundary.ps1` | 10,816 B | `B888323F3ECE8A556FAF59034F6FA4970B19B7B656A35CC60CEA2DFA71FFD717` |
| `bench\r1_diff_harness.rs` | 32,453 B | `E783550E5BC642217B93E304D307288618FA47133A4CBDE45EE4AB44D0C14FCD` |
| `src\bin\o-forge.rs` | 92,164 B | `72CCA5012194E06F0FA36CA8279F5F9BCE8C4849B812EC1EEEE07C96439C25E7` |
| `src\bin\omodel.rs` | 50,335 B | `E2EC053D05A69AEAC25765FA7C40FB393061CF5803A490B18551AF0CCE7EF00D` |
| `haskell\src\OForgeEngine.hs` | 6,233 B | `7210DD002450AAB0F2E1521CC5E8B022FED7C6F6B6CBA59D708C6119F29B62E9` |
| `model.o` | 3,551 B | `10F1CF43FDFC831B222AF0577DC24109188C40DACB181A87CAE775B10DFBDC34` |
| `Cargo.toml` | 882 B | `875F7AD8F2217F6B10EAFCBD4CBFDB1959CCAD9CE7F12728FF64B84049B0B5E0` |
| `today_bridge.oledger` | 242 B | `4A456BFB9BCAC500F997D2974970A9030CB5435743527E6875914E616DA9895F` |

---

## 三、R3 接口与 FFI 契约（纯函数 3 个 + C ABI 3 个，共 6 个入口）

`OInfer.hs` 只从 `OModel` 导入 `DEdge(..), DiffResult(..), sEmpty, sReal, sDeferred, sFail`（`OInfer.hs` 顶部精确导入行，由 `L27` 正则审计），状态码与 R1/R2 完全共用同一组常量：
`sEmpty = 0`（空/不可达，无可标定值）、`sReal = 1`（有真值/快照就绪）、`sDeferred = 2`（预算耗尽未确认不动点，值为 `∅`）、`sFail = 3`（`⊥`：冲突、域外或溢出哨兵失败）。导入 `DEdge` 的字段为 `(a, b, w)`（差值方程 `P(b) - P(a) = w`），纯计算内部用无界 `Integer`，输出边界严格核 `fitsI64`。

### 3.1 三个 Haskell 纯函数（无 `unsafePerformIO`、无浮点 `Float/Double`）

| 纯函数签名 | 源码位置 | 参数与返回值精确契约 |
|---|---|---|
| `batchConvergePure :: Bool -> Int -> [DEdge] -> [(Int, Int, Int)] -> [DiffResult]` | `OInfer.hs:294` | 参数 `(prune, n, es, queries)`，`queries` 中每个三元组是 `(qs, qt, maxSteps)`。返回 `[DiffResult]`，**长度与 `queries` 严格相等、顺序与输入一一对应**。`prune` 控制与 R2 相同的脏前沿去重扫描（`True` 剪冗余重展开、`False` 全扫，一致性检查均不省略）。`n < 1` 时纯函数层对每行返回 `DiffResult sFail Nothing (-2)`；正常时一次 `buildCsr n (inGridQuads n es)`，逐查询调 `queryCsr`（每查询独立 `runST` 新建 `epoch/potVal/dirtyE`）。 |
| `snapshotDiffPure :: Bool -> Int -> [DEdge] -> Int -> Int -> SnapshotResult` | `OInfer.hs:314` | 参数 `(prune, n, es, qs, maxSteps)`，返回 `SnapshotResult { spStatus, spPairs, spAux, spRounds }`（定义于 `OInfer.hs:307`）。`spStatus` **永不取 `sEmpty(0)`**。域外（`n<1`、`qs∉[0,n)`、`maxSteps` 非正 `2^k`）：`(sFail, [], -2, 0)`。预算耗尽未不动点：`(sDeferred, [], 已用轮数, rounds)`。冲突：`(sFail, [], 冲突原边下标 ix, rounds)`。不动点到达但任一已标定势超出 `i64`：`(sFail, [], -99, rounds)`。就绪：`(sReal, 升序(v,势)表, domCount, rounds)`，其中 `spPairs` 按顶点号 `v` 严格升序、包含锚点 `(qs, 0)`、`length spPairs == spAux == domCount`，`spRounds` 为到达不动点轮数。 |
| `conflictCorePure :: Int -> [DEdge] -> Int -> Int -> ConflictCoreResult` | `OInfer.hs:404` | 参数 `(n, es, qs, maxChecks)`（**无 `prune` 参数**，贪心极小核结果与扫描剪枝模式无关），返回 `ConflictCoreResult { ccStatus, ccCore, ccChecks }`（定义于 `OInfer.hs:337`）。作用域为 `qs` 在无向格内边下可达分量 `R(qs)` 诱导的格内原边集 `s0`（`OInfer.hs:416-418`）。域外：`(sFail, [], -2)`。`s0` 可满足：`ccStatus=sEmpty(0)`、`ccCore=[]`、`ccChecks=1`（对应 FFI `outAux=1`、`outCount=0`）。找到 1-极小核：`ccStatus=sFail(3)`、`ccCore` 为严格升序原边下标列表（非空，`ix ∈ [0,m)`）、`ccChecks ∈ [1, maxChecks]`。预算耗尽未证极小：`ccStatus=sDeferred(2)`、`ccCore=[]`、`ccChecks=maxChecks`。 |

### 3.2 三个 C ABI 导出（全部静态链入既有 `omodel_haskell.dll`，`foreign export ccall` 恰 3 个）

| FFI 导出（`OInfer.hs` 行号） | 参数列表（从左到右） | `rc` 返回值与输出数组写入纪律（比「只写非零」更严格：只写契约允许写的槽） |
|---|---|---|
| `om_hs_converge_batch`（`:459`） | `n, m :: CInt`；`aPtr, bPtr :: Ptr CInt`；`kPtr :: Ptr CLLong`；`qCount :: CInt`；`qsArr, qtArr, msArr :: Ptr CInt`；`pruneFlag :: CInt`；`outStatusArr :: Ptr CInt, outValArr :: Ptr CLLong, outAuxArr :: Ptr CInt, outRoundsArr :: Ptr CLLong` | 返回 `IO CInt`（`rc`）。**批级域外**（`n<1 \|\| m<0 \|\| qCount<0 \|\| pruneFlag∉{0,1}`）：`rc=0`，四个输出数组**一个元素都不写**。**合法空批**（`qCount=0`）：`rc=1`，不写数组。正常（`rc=1`）：对第 `i` 行写 `outStatusArr[i]`、`outAuxArr[i]`、`outRoundsArr[i]`；**仅当 `drVal = Just v` 才写 `outValArr[i]`**；批内第 `i` 行自身域外（`qs/qt` 越界或 `ms` 非正 `2^k`）写 `outStatus=3, outAux=-2, outRounds=0` 且**不写 `outValArr[i]`**。 |
| `om_hs_snapshot_diff`（`:491`） | `n, m :: CInt`；`aPtr, bPtr :: Ptr CInt`；`kPtr :: Ptr CLLong`；`qs, maxSteps, pruneFlag :: CInt`；`outStatus, outCount :: Ptr CInt`；`outVertices :: Ptr CInt`；`outVals :: Ptr CLLong`；`outAux :: Ptr CInt`；`outRounds :: Ptr CLLong` | **域外**（含 `pruneFlag∉{0,1}`、`qs∉[0,n)`、`maxSteps` 非正 `2^k`）：`rc=0`，**只 `poke outAux (-2)`**，`outStatus/outCount/outVertices/outVals/outRounds` 全部保持调用方原值不动。**域内 `rc=1`**：写 `outStatus/outAux/outRounds`；就绪（`outStatus=1`）写 `outCount=N` 并填 `outVertices/outVals` 前 `N` 槽（`N ≤ n`，调用方分配 `n` 槽足够）；非就绪写 `outCount=0`，**绝不往 `outVertices/outVals` 写任何数据**。 |
| `om_hs_conflict_core`（`:528`） | `n, m :: CInt`；`aPtr, bPtr :: Ptr CInt`；`kPtr :: Ptr CLLong`；`qs, maxChecks :: CInt`；`outStatus, outCount, outCoreIxs, outAux :: Ptr CInt` | **域外**：`rc=0`，**只写 `outAux=-2`**，`outStatus/outCount/outCoreIxs` 全不动。**域内 `rc=1`**：写 `outStatus`、`outCount`（核边数）、`outAux`（即 `ccChecks`，消耗的一致性检查次数）；**仅当 `ccStatus = sFail` 且核非空**时往 `outCoreIxs` 前 `outCount` 槽写严格升序原边下标；`sEmpty/sDeferred` 一概不写 `outCoreIxs`（调用方缓冲给 `m` 槽足够）。 |

---

## 四、公理区（8 = 2³ 条，`RB1..RB8`；第 1 条直接写入加/减法定义与「先展开再收回」）

### `RB1`（第一条公理 · 加法与减法定义 + 先展开再收回）

- **加法逻辑（生成式）**：从攥紧的拳头出发，一根一根向外伸出手指，每伸一根就多长出一个可能性；最后得到一只摊开的手掌——可能性越来越多，却没有一个是被唯一确定的。这就是概率式逐 token 生成的外部 LLM 工作方式（在 O 模型内被明确排除，不作为 O 模型的定义）。
- **减法逻辑（收敛式）**：从摊开的手掌出发——先拥有完整约束全集（对 R3 即锚点 `P(qs)=0` 与全部格内差值方程 `P(b)-P(a)=w` 所允许的全部整数势映射候选，绝不是「默认都是 `0`」）——再一根一根把不满足约束的候选压回去（Jacobi 逐轮标定与一致性检查），直到候选域再也压不动、约束零矛盾，最后攥成唯一确定的拳头（不动点相对势映射）。
- **先展开再收回铁律**：**减法必须先有全集（先展开手掌），才能做减法（压手指）。** 没有全集的剪枝是无源之水；`prune=1` 只是剪掉「已经被证明冗余的前沿重展开」，绝不在全集之外另立一个把矛盾边直接扔掉的私剪表。
- **先展开到位才攥拳**：在整轮 Jacobi 展开结束后本轮新增标定数 `np = 0`（手掌彻底摊尽）且零约束冲突之前，任何局部顶点的势值都还是「尚未经全局不动点确认的候选」——哪怕 `pot[qt]` 已经是真值，也必须继续展开到 `np=0`（或交给预算硬上限判 `sDeferred`）。快照与批收敛共用这一个内核 `queryCsr`（`OInfer.hs:159`），谁都不许提前交卷。

### `RB2`（共享索引与状态隔离公理）

同一批内所有查询共享**同一个只读不可变 `Csr` 结构**（`OInfer.hs:69-80`，一次 `buildCsr` 同时构建邻接表 `cOff/cAdjTo/cAdjW/cAdjIx` 与原边正反向扁平表 `cFa/cFb/cFw/cFix`）；但**绝不在查询之间共享任何可变状态**：每个查询在自己的 `runST` 作用域内全新分配 `epoch`、`potVal`、`dirtyE` 三个可变数组（`OInfer.hs:164-166`）。因此批内前一行出现域外、冲突、`sDeferred` 或极深传播，对后一行的正确性影响恒为 `∅`（零污染）；输出第 `i` 个结果严格对应第 `i` 个输入三元组。

### `RB3`（格内过滤与原边下标保真公理）

传播与冲突核只作用于**端点均落在 `[0, n)` 内的格内边**。`inGridQuads n es`（`OInfer.hs:60-65`）枚举 `(ix, DEdge a b w) <- zip [0..] es` 中满足 `0 ≤ a < n ∧ 0 ≤ b < n` 的项，产出 `(a, b, w, ix)`——**每条格内原边（包括自环）恰好产生一条记录并携带它在原始 `es` 数组中的真实下标 `ix`**。越界边被过滤掉但其原始槽位仍占据 `es` 中的位置，因此后续格内边的 `ix` 不会被压缩重编号（`L14` 实测置换 12,514 个越界槽位载荷后，批结果、快照与冲突核原下标列表完全零漂移）。

### `RB4`（域外分层隔离与只写契约槽公理）

1. **批级域外**（整张图的参数非法，如 `n<1, m<0, qCount<0, pruneFlag∉{0,1}`）：拒绝启动，`rc=0`，四个输出数组零写入；`qCount=0` 是合法的空批而非错误，`rc=1` 零写入。
2. **批内行级域外**（仅第 `i` 行查询参数非法，如图合法而该行 `qs/qt` 越界或 `maxSteps` 非正 `2^k`）：图本身合法、CSR 可建，该行独立判 `sFail`（`outStatus=3, outAux=-2, outRounds=0`），**不动该行 `outVal`**，且**绝不拖累同批其他合法行**（第 `i+1` 行照常出 `Real/Empty/Deferred`）。
3. **快照与冲突核接口域外**：整体返回 `rc=0`，仅写 `outAux=-2`（因为纯函数返回值与 FFI 状态写槽分离，FFI 域外根本不调纯函数求解），其余所有输出槽保持调用方传入初值。域内非 `sReal` 快照不写顶点/势数组，非 `sFail` 冲突核不写核下标数组。

### `RB5`（快照四态归三态与全域 `i64` 严格性公理）

快照是「锚点自身（含）在内的整个可达分量的完整势映射」，不是某一个点的查询，因此：
- **`sEmpty` 永不出现**：锚点 `qs` 的相对势恒为自身定义的 `0`（`epoch[qs]=0, pot[qs]=0`），故域内不动点快照至少含一个元素 `(qs, 0)`；域内快照状态只可能是 `sReal(1)`、`sDeferred(2)`、`sFail(3)` 三态。`sEmpty` 属于点查询里「`qt` 不可达」的概念，在整张快照里没有位置，绝不用 `sEmpty` 或空表 `0` 冒充。
- **快照的就绪等价于 `wantMap=True` 的不动点 + 全域 `i64` 检查**（`OInfer.hs:314-327`）：只有 `queryCsr` 返回非 `Deferred` 且非 `Fail`，并且 `spPairs` 中**每一个已标定势都满足 `fitsI64`**，才返回 `sReal`。若任一可达点标定势超出 `i64`，整张快照判 `sFail` 且 `aux=-99`。
- **刻意的契约差异声明**：R2 点查询只看目标点 `qt` 的势是否在 `i64` 内（别的点超 `i64` 不影响 `qt` 的答案）；R3 快照交付的是**整张表**，表内任何一个格子超 `i64` 都无法按 `CLLong`（64 位整型）契约完整导出，因此整表拒交并标 `aux=-99`。**这是按交付物粒度定义的刻意差异，不是 bug**；`named-checks` 专门构造了「非 `qt` 顶点超 `i64` 时点查询 `sReal(0)`、快照 `sFail(aux=-99)`」的对照断言并实测通过。

### `RB6`（冲突核不洗白 `⊥` 与预算完成单调性公理）

- **`⊥` 是原系统的真实终态，冲突核只做定位不做粉饰**：当 `R(qs)` 诱导格内子图不可满足时，该约束系统的真值就是 `⊥`。R3 输出显式冲突核 `C` 的同时，批查询与快照对该冲突域依然返回 `sFail`（点查询 `drVal=Nothing`）。本模块**不提供**「把 `C` 从原图删掉再跑出 `Real`」的自动洗白功能——那是把有裂纹的大理石连同雕像一起扔掉的伪减法。真正的减法是先确认裂纹的确切坐标（极小不可满足核），把判断权和删改权留给上层契约门。
- **`sEmpty` 与 `sFail` 互斥且语义精确**：`conflictCorePure` 只对 `s0`（`qs` 无向可达分量内的格内原边）求核。`ccStatus=sEmpty(0)` 当且仅当 `s0` 自身可满足（即使图的其他不可达角落有冲突环，只要不在 `R(qs)` 内就不影响本分量，因为 `qs` 的传播根本碰不到它们）；`ccStatus=sFail(3)` 返回的 `C` 满足严格的 1-极小不可满足核定义（第五节证明）。
- **预算硬顶与不吐半成品**：`maxChecks` 是实际执行 `subsetUnsat` 一致性检查的总次数硬上限（初始对 `s0` 的 1 次检查计为 `used=1`，之后每试删一条候选原边计 1 次，`greedyDelete` 在 `used >= maxChecks` 时立即停机，`OInfer.hs:420-429`），严格保证 `ccChecks <= maxChecks`。预算耗尽时返回 `sDeferred(2)` 且 `ccCore=[]`（FFI `outCount=0`、不写 `outCoreIxs`）——**绝不把「还没删完、尚未证明极小」的中间子集当成冲突核交出去**。
- **完成单调性（一旦证毕，永随预算增大而不变）**：对固定输入 `(n, es, qs)`，因为 `greedyDelete` 的扫描顺序和「删/留」决策序列完全由确定性 `subsetUnsat` 决定、与 `maxChecks` 无关（预算只决定「做多少次后在第几步喊停」），所以一旦存在某预算 `B` 能跑完全程得到终态 `(st*, core*, checks*)`，则对一切更大的正 `2^k` 预算 `B' > B`（`B'` 仍受 `used <= maxChecks` 上界保护）都返回**完全相同的 `(st*, core*, checks*)`**（绝不从已完成退化成 `sDeferred`，也绝不改变核的下标内容）。该性质在 `core-budget-probe`（`maxChecks = 1,2,4,8,16,32,64,128`）实测 42 断言全过，并在 65,536 例语料上用充分预算验证 0 `Deferred`。

### `RB7`（`2^k` 预算格与充分预算上界公理）

所有迭代/检查预算参数（批内每行 `maxSteps`、快照 `maxSteps`、冲突核 `maxChecks`）必须是**正整数 `2^k`**（`k ≥ 0`，含 `2^0 = 1`；`0`、负数、`3`、`5`、`6` 一律域外，由 `isPow2` 在 `OInfer.hs:36` 核验）。
- **传播预算充分性**：`maxSteps` 取正 `2^k` 且 `maxSteps ≥ 2^{⌈log2 n⌉}`（实现中对语料用 `next_pow2(n)`，其中 `next_pow2(1)=1`）时，点查询与快照在域内**不出现 `sDeferred`**（充分预算传播轮数上界不超过 `n`，证明沿用 R2 账本 Jacobi 每轮至少标定一个新顶点的不变量，本语料实测 `snap_def = 0` 印证）。
- **冲突核检查预算充分性**：`maxChecks` 取正 `2^k` 且 `maxChecks ≥ m + 1`（语料用 `next_pow2(m+1)`，注意 `m+1` 已经大于 `m`，对应的下一个 `2^k` 严格 `≥ m+1`）时，冲突核在域内**不出现 `sDeferred`**（第五节定理 3 严格证明，65,536 例实测 0 `Deferred`）。

### `RB8`（单 DLL 单 RTS 与跨代字节冻结公理）

R3 的一切扩展只能作为**新模块、新导出、构建脚本增量段落**进入 `omodel_haskell.dll`：不允许修改 `OModel.hs`、`OConverge.hs` 的任何字节，不允许重定义或包裹替换 `deriveDiffPure`/`convergeDiffPure`，不允许在可执行程序或 DLL 间引入第二个 Haskell 运行时。`o-forge.exe` 继续只链 `oforge_haskell.dll`（Genesis-II 宿主层完全不动）；`omodel_haskell.dll` 与 R3 对拍器 `r3_diff_harness.exe` 的外部 Haskell 动态库依赖均为 0（`libhs*` 与 `*haskell*.dll` 导入表计数为 0，RTS 静态链入同一 DLL），避免 Windows 下多份 `libHSrts` 同时加载导致的 GC/栈指针互踩事故。

---

## 五、数学定理与严格证明（对应实测穷举检验）

记差值约束集为 `E`，每个约束 `e = (a_e, b_e, w_e)` 要求存在整数赋值 `P : V → ℤ` 使 `P(b_e) - P(a_e) = w_e`。

### 定理 1（可满足性向下封闭 / 不可满足性向上单调）

若边集 `C` 可满足，则其任意子集 `C' ⊆ C` 也可满足；等价地，若 `C` 不可满足，则任何超集 `C'' ⊇ C` 也不可满足。

**证明**：若存在函数 `P : V → ℤ` 对所有 `e ∈ C` 满足方程，则同一函数 `P` 对所有 `e ∈ C' ⊆ C` 当然也满足方程。取逆否命题即得超集单调性。∎

### 定理 2（`conflictCorePure` 完成时返回 1-极小不可满足核）

设初始集合 `s0` 不可满足，贪心算法按严格递增原边下标顺序处理 `todo = [ix_1, ..., ix_t]`，每一步令 `cand = cur \ {ix}`；仅当 `cand` 不可满足时把 `cur` 更新为 `cand`，否则保持 `cur` 不变。则扫描正常完成（未触发预算耗尽）时输出的 `cur_final` 满足：
1. `cur_final` 不可满足；
2. `cur_final ⊆ s0` 且每个元素都是原边数组中真实存在的格内原边下标；
3. 对任意 `ix ∈ cur_final`，`cur_final \ {ix}` 可满足（即 1-极小性 / 删除任意单条边即可恢复可满足）。

**证明**：
- **循环不变量**：进入循环前 `cur = s0` 不可满足（已用第 1 次 `subsetUnsat` 检查确认）。每次迭代要么确认 `cand = cur \ {ix}` 不可满足并令 `cur ← cand`（保持不可满足），要么发现 `cand` 可满足而保留原 `cur`（仍不可满足）。故任意时刻 `cur` 都不可满足。
- **已处理元素不再变动**：`todo` 每次弹出 `head todo` 并从 `rest = tail todo` 继续，每个 `ix` 在全程至多被处理一次，且处理顺序按 `s0` 的严格升序（`s0` 由 `inGridQuads` 唯一枚举每个原下标一次，无重复 `ix`）。一旦被决定「删除」，`ix` 从 `cur` 移除后永不再加回；一旦被决定「保留」，当时的 `cur` 满足 `cur \ {ix}` 可满足，此后 `cur` 只会因后续删除其他边而变成子集。
- **收尾 1-极小性**：对最终留下的任意 `ix ∈ cur_final`，考虑处理 `ix` 的那一步：`ix` 没有被删除，说明当时执行了 `subsetUnsat(cur_at_ix \ {ix})` 并判定为假（即可满足）。而此后各步只可能从 `cur` 中继续移除其他边，故 `cur_final \ {ix} ⊆ cur_at_ix \ {ix}`。由定理 1 的可满足性向下封闭，`cur_final \ {ix}` 必可满足。∎

### 定理 3（充分检查预算上界：0 `Deferred`）

设候选集大小 `m_s = |s0|`，原图边数 `m = |es|`，显然 `m_s ≤ m`。若 `maxChecks` 为正整数且 `maxChecks ≥ m + 1`，则 `conflictCorePure` 对域内输入**绝不返回 `sDeferred`**，且实际检查次数 `ccChecks` 满足 `1 ≤ ccChecks ≤ 1 + m_s ≤ maxChecks`；若 `maxChecks` 是满足 `maxChecks ≥ m + 1` 的 `2^k`（例如 `next_pow2(m+1)`），结论同样成立。

**证明**：算法先做 1 次初始 `subsetUnsat s0` 检查并进入 `greedyDelete s0 s0 1`（此时 `used = 1`）。`greedyDelete` 每次递归把 `todo` 长度严格减 `1`，同时 `used` 加 `1`（无论本次删没删 `ix`，只要执行了一次 `subsetUnsat cand` 就计 1 次检查）。设已执行了 `k` 次试删检查（`0 ≤ k ≤ m_s`），则当前 `todo` 剩余长度为 `m_s - k`，当前 `used = 1 + k`。只要 `todo` 非空（即 `k < m_s`），由 `m_s ≤ m` 得：
\[
used = 1 + k \le k + m_s \le k + m < m + 1 \le maxChecks
\]
（严格不等式 `1 + k ≤ k + m_s` 在 `m_s ≥ 1` 时成立；更直接地 `used = 1 + k ≤ m_s ≤ m < m + 1 ≤ maxChecks`，因为 `k < m_s` 蕴含 `1 + k ≤ m_s`）。故进入停机判断 `used >= maxChecks`（`OInfer.hs:422`）时恒为假，循环绝不会在 `todo` 耗尽前因预算停机。而当 `todo` 耗尽（`k = m_s`）时，`null todo` 分支优先返回 `sFail cur (1 + m_s)`，因此 `ccChecks = 1 + m_s ≤ m + 1 ≤ maxChecks`。∎

### 定理 4（差值约束 1-极小不可满足核的圈刻画）

若 `C` 是差值约束的一个 1-极小不可满足核（按原边下标区分平行边），则把 `C` 中边看作无向多重图的边（自环为长度 1 圈、两条同端点平行边构成 2-边圈）：
1. `C` 的所有度非零顶点度数恰为 `2`；
2. `C` 的全部边构成一条**不重复中间顶点的单一闭合游走**（简单环）；
3. 沿该闭合游走方向对每条边 `(a,b,w)` 取 `P(b)-P(a)=w` 的带向权和 `Δ` 严格不等于 `0`。

**证明**：先证存在性的一般事实：一个差值约束系统**可满足当且仅当其无向图中每一个闭合环的带向权和均为 `0`**。
- 必要性：若 `P` 满足所有边 `P(b)-P(a)=w`，沿闭合游走依次累加各边带向权，望远镜求和抵消所有 `P(v)` 得 `0 = Δ`，故环权和必为 `0`。
- 充分性：若所有闭环比权和为 `0`，对每个连通分量任选根 `r` 置 `P(r)=0`，沿生成树向子顶点传播 `P(v)=P(u)+w(u→v)` 定义 `P`。任取一条非树边 `e=(a,b,w)`，它在生成树中连出一条唯一树路径 `a ~ b`；将该树路径与 `e` 拼成闭圈，由「所有闭圈权和为 `0`」立得树路径权和加 `e` 的反向项之和为 `0`，即 `P(b)-P(a)=w`，故非树边也满足，系统可满足。
- 现在设 `C` 不可满足且 1-极小：必存在一个非零权和闭圈 `K ⊆ C`（否则由上述充分性 `C` 可满足，矛盾）。若 `C` 还含有 `K` 以外的边 `e ∈ C \ K`，则从 `C` 中删去 `e` 得到的子集仍包含不可满足子集 `K`，由定理 1 仍不可满足——这与 `C` 的 1-极小性矛盾。故 `C = K`，即 `C` 本身恰好是一条权和 `Δ ≠ 0` 的简单闭合环（非零自环是长度 1 的退化闭圈，此时该顶点在 `deg[a]+deg[b]` 计数下度为 `2`，绕环 `walk_sum = w ≠ 0`，代码 `r3_diff_harness.rs:393-394` 对自环单独累加 `w` 做了正确处理）。∎

**实测核验规模**：在全部 `65,536` 例语料中，共出现 `core_empty = 37,916` 例（可满足）和 `core_fail = 27,620` 例（返回非空冲突核）。Rust 对拍器对全部 `27,620` 个核执行独立 `verify_core_1minimal`（`r3_diff_harness.rs:308-418`）：
1. 核非空且下标严格升序，全部 `ix ∈ [0,m)`、`in_grid` 为真且 `a` 在 `qs` 可达集内；
2. 用独立 `i128` 势求解器（`solve_potentials_i128`）验证 `C` 确实不可满足；
3. **穷举逐条删去 `C` 中的每一条边**，用 `solve_potentials_i128` 验证每个 `C \ {ix}` 都可满足——累计验算 **`130,055` 条核边删除试验**，零失败；
4. 验证每个度非零顶点度数恰为 `2`、从任一度 `2` 点出发走满 `|C|` 条边且中途不回到起点也不重复访问中间顶点、最后回到起点闭合、绕环带向权和 `walk_sum ≠ 0`；
5. 同输入连调两次 `conflictCorePure`，断言 `(status, outCount, ccChecks, core_ixs)` 四者逐位一致（确定性核验）。

---

## 六、全量差分、裁判对拍与性能实测数据（官方 `-Full` 运行实录）

以下数字全部取自正式单一干净进程 `test-r3-boundary.ps1 -Full`（`PASS=39, FAIL=0, exit=0`）在 `bench\R3_after\` 落下的官方证据文件。

### 6.1 全量语料（32 边界类 × 2,048 = 65,536 = 2¹⁶ 例；每例 12 个混合域内/域外批查询，共 786,432 次查询）

语料生成函数 `gen_case(idx)`（`r3_diff_harness.rs:452`）确定生成 32 个边界类 × 每类 2,048 例（含空图、孤点、星形、深链、二层星、平行多重边、非零自环、零权自环、越界端点插行、不可达冲突环、可达冲突环、`qt` 超 `i64`、非 `qt` 点超 `i64`、`n=1` 与 `n` 取 `2^k` 边界等）。批内 12 个查询混合合法行与行级域外行。

官方日志 `bench\R3_after\r3_corpus_p1.log`（`prune=1` 独立进程）原文：
```
CORPUS_OK prune=1 cases=65536 batch_q_total=786432 batch_valid=636899 batch_invalid=149533 nonfail_aux_rounds_exact=430751 slot0_four=(20214,5913,17667,21742) r1_full_compared=65536 snap_real=36389 snap_def=0 snap_fail=29147 core_empty=37916 core_fail=27620 core_1min_edges_verified=130055 r3_batch_ms=1830 r2_solo_ms=3267
```
官方日志 `bench\R3_after\r3_corpus_p0.log`（`prune=0` 独立进程）原文（除 `prune=0` 和末尾两个累计毫秒外，所有统计数字完全相同）：
```
CORPUS_OK prune=0 cases=65536 batch_q_total=786432 batch_valid=636899 batch_invalid=149533 nonfail_aux_rounds_exact=430751 slot0_four=(20214,5913,17667,21742) r1_full_compared=65536 snap_real=36389 snap_def=0 snap_fail=29147 core_empty=37916 core_fail=27620 core_1min_edges_verified=130055 r3_batch_ms=7770 r2_solo_ms=7721
```

**逐项统计含义与核验口径**：

| 指标 | 官方实测值 | 精确口径（源码行号可复核） |
|---|---|---|
| `batch_q_total` / `batch_valid` / `batch_invalid` | `786,432` / `636,899` / `149,533` | 每例批接口调用 12 行（65,536×12 = 786,432），其中行级域外 149,533 行全判 `status=3, aux=-2, rounds=0` 且内存 `outVal` 保持 `0xDEADBEEF` 哨兵；合法行 636,899 行。另额外测过 `qCount=0` 空批与批级域外（`domain-gates` 96 项全过）。 |
| `nonfail_aux_rounds_exact` | `430,751` | 每个有效批查询行均与 R2 `om_hs_converge_stats` 单查独立调用对拍：**`status` 与 `val`（在 `sReal` 时）100% 全等**；其中非 `sFail` 状态的行共 `430,751` 行，其 `aux` 与 `rounds` 也做到 **100% 精确全等**（因两实现都走同一套 Jacobi 轮定义与 `np` 早停/冲突判定顺序；`sFail` 行的 `aux` 单独核验：行域外必为 `-2`，可达冲突必为合法格内真实冲突原边下标，`qt` 超 `i64` 时为 `-99`）。 |
| `slot0_four=(a,b,c,d)` | `(20214, 5913, 17667, 21742)` | 批槽 0 在自带预算 `ms`（该例自带 `2^k` 预算）下的四态计数：`(sReal, sEmpty, sDeferred, sFail) = (20214, 5913, 17667, 21742)`，四项之和 `20,214 + 5,913 + 17,667 + 21,742 = 65,536`（证明每个 `slot0` 都落进了四态之一且仅落一个）。注意这里 `sDeferred=17,667` 是该例自带小预算未展开完的正常结果，不是不动点失败；**充分预算**下另见下方 `snap_def=0`。 |
| `r1_full_compared` | `65,536` | 每例另发 1 组充分预算批查询 `(qs, qt, next_pow2(n))`，与 R1 冻结算子 `deriveDiffPure`（只传过滤后的格内边 `es_in`）对比：`(status, val)` 在全部 `65,536` 例上 100% 全等，非 `sReal` 行内存 `outVal` 哨兵不动。 |
| `snap_real` / `snap_def` / `snap_fail` | `36,389` / `0` / `29,147` | 充分预算 `next_pow2(n)` 下快照接口调用 65,536 次：无 `sEmpty`（`0` 例，`sEmpty` 属禁用态已硬断言）、无 `sDeferred`（`snap_def=0`）；`sReal` 36,389 例的整张 `(v, pot)` 表逐点对照 Rust 独立 `i128` 势传播求解器（`solve_potentials_i128`）完全一致（含顶点升序、含 `(qs,0)`、`count == aux == domCount`）；`sFail` 29,147 例均满足 `outCount=0` 且 `outVertices/outVals` 未被写入，其 `aux` 经核验为冲突原边 `ix` 或 `-99`（势超 `i64`）。快照 `sReal=36,389` 与点查询批槽 0 `sReal=20,214` 不同是正常的：快照还额外检查「整张表所有点都在 `i64` 内」（`RB5`），包含 `qt` 在 `i64` 内但其他点超 `i64` 或 `qt` 不可达/冲突子情况的边界类。 |
| `core_empty` / `core_fail` | `37,916` / `27,620` | 充分预算 `mc_suff = next_pow2(m+1)` 下冲突核调用 65,536 次：**0 例 `sDeferred`**；`sEmpty` 37,916 例（`outCount=0`）、`sFail` 27,620 例全部通过定理 2 与定理 4 的四重独立穷举证明（累计验证 `130,055` 条核边删除）。 |

**跨进程、跨模式逐字节全等的精确口径（不夸大、不藏掩码）**：
对拍器每例落盘一行固定 **10 个空格分隔列**（`r3_diff_harness.rs:1396-1409`）：

| 列号 | 字段名 | 精确生成规则（与代码逐行对应） |
|---|---|---|
| 1 | `idx` | 语料序号 `0..65535` |
| 2 | `b0_st` | 批槽 0 状态码（`0/1/2/3`） |
| 3 | `b0_val` | `if b0_st == sReal(1) then b0_val else 0`（写盘前已逐行硬断言非 `sReal` 行内存 `outVal` 仍为哨兵 `0xDEADBEEF`；此处文本 `0` 是非 `Real` 行的规范占位，由第 2 列消歧，绝不解释为内存返回了 `0`） |
| 4 | `b0_aux_masked` | `if b0_st == sFail(3) then -999 else b0_aux`（`sFail` 的真实 `aux` 可能是冲突原边 `ix` 或 `-99` 溢出哨兵，扫描顺序不同可能命中不同真实冲突原边，故跨模式规范列在 `sFail` 行统一掩码为 `-999`；真实 `aux` 的合法取值范围已在进程内逐行单独断言过） |
| 5 | `snap_st` | 充分预算快照状态（`1` 或 `3`） |
| 6 | `snap_aux_masked` | `if snap_st == sFail(3) then -999 else snap_aux`（非 `sFail` 即 `sReal`，其 `snap_aux` 为 `domCount`） |
| 7 | `pairs_hash` | 快照返回的 `(v,pot)` 列表格式化为 `"v,pot;"` 拼接串后的 FNV-1a 64 十六进制字符串（`fnv1a64`；非 `sReal` 时 `pairs` 为空表，哈希为常量；该值参与整文件 SHA256 比对） |
| 8 | `core_st` | 冲突核状态（`0=sEmpty` 或 `3=sFail`） |
| 9 | `core_checks` | 冲突核真实检查次数 `ccChecks`（不写 `-1`） |
| 10 | `core_ixs_csv` | 当 `core_st == sFail` 时写逗号分隔的真实核下标（如 `1,2,3`）；非 `sFail` 时写字面字符 `-`（**绝不写 `0` 冒充下标**） |

由于同一输入的冲突核只依赖 `qs` 无向可达分量与升序下标（与 `prune` 无关），且快照在充分预算下映射唯一，三个**完全独立的进程**——`prune=1`（`r3_corpus_p1.txt`）、`prune=0`（`r3_corpus_p0.txt`）、第二次独立重跑的 `prune=1`（`L17` 临时复跑文件）——各自生成的 `65,536` 行文件**整文件 SHA256 三方全等**：
```
71C970D80378F32769294A3F34302B91D8AD6F448A6937174C5ED10F7B83B375
```
（`L17` 实测通过；`r3_corpus_p1.txt` 与 `r3_corpus_p0.txt` 均已保留在 `bench\R3_after\` 供用户随时复算。）

### 6.2 与外部裁判 `external_judge` 的直接对拍与发散域隔离实证

外部裁判源代码取自 `src\bin\o-forge.rs` 第 367–433 行 `fn external_judge(`，由 PowerShell 按 `StartsWith('fn external_judge(')` 起、行精确等于 `}` 止机械抽取为 `bench\r3_judge_verbatim.rs`（UTF-8 无 BOM、LF 换行），每次 `L02` 覆盖重抽并核对哈希 `39C55872BEED…`（SHA 与 `o-forge.rs` 源哈希 `72CCA501…` 共同锁死），经 `include!("r3_judge_verbatim.rs")` 编译进对拍器，**Rust 裁判一步没少跑、一行逻辑没改**。

裁判内部用 `i128` 累加，且其精确返回分支（`o-forge.rs:422-433`）为：
- 若任一顶点候选值列表 `vals[x]` 长度 `> 1` → 返回 `(Fail, None)`；
- 否则若 `vals[qt]` 的值超出 `i64` 表示范围 → 返回 `(OStatus::Fail, None)`；
- 仅当 `qt` 不可达（`vals[qt]` 为空）时返回 `(Empty, None)`；其余可达且 `qt` 值在 `i64` 内时返回 `(Real, Some(v))`（`OStatus::Empty` 对应本契约 `sEmpty=0`，`OStatus::Real` 对应 `sReal=1`，`OStatus::Fail` 对应 `sFail=3`）。

官方 `judge-check`（`L18` 通过，日志 `bench\R3_after\r3_judge_check.log`）原文：
```
JUDGE_CHECK_OK cases=65536 direct_judge_compared=37916 direct_real=30673 direct_empty=6954 direct_fail_i64ovf=289 divergent_domain_sfail_verified=27620
```
- **裁判终止域直接对拍**：全部 `65,536` 例中有 **`37,916`** 例属于裁判可终止域，直接调用原样 `external_judge` 与 R3 充分预算批收敛结果对比，**37,916 / 37,916（100%）一致**：其中裁判返回 `Real` 的 `30,673` 例 R3 全部返回 `sReal` 且数值相等；裁判返回 `Empty`（`qt` 不可达）的 `6,954` 例 R3 全部返回 `sEmpty`；裁判因 `qt` 真值超 `i64` 返回 `Fail` 的 `289` 例 R3 全部返回 `sFail`（且 `aux=-99`）。
- **裁判发散域不喂主进程、用两条独立证据证明停机**：其余 **`27,620`** 例在 `qs` 可达分量上存在非零权和冲突环（`core_fail` 也恰为 `27,620`）。外部裁判在这些图上候选集无限扩张不会自然终止，因此**主进程不直接调它以免卡死验收进程**，改为两条独立证据链：
  1. **子进程超时强杀实证（`L19`）**：`hard_drift_cases()` 的 10 个硬漂移案例（每例都核算过可达环权和 `Δ≠0`），各起一个独立子进程跑 `judge-child` 执行未改裁判，超时上限 `300 ms`：**10/10 全部在 300 ms 内未退出被强杀，提前退出 `0` 例**——证明这些图确实会让原裁判死循环，不是凭空假设。
  2. **R3 同域海量重复停机（`L20`）**：在同一批 10 个让裁判死循环的案例上，用 R3 批接口与冲突核接口重复推演 `1,024` 轮，共 `10,240` 次调用（`DRIFT_R3_OK calls=10240 cases_per_round=10 all_sfail=1`），**100% 确定性返回 `sFail` 且 `outVal` 哨兵不动**，无一卡死、无一洗白成 `Real`。另外 27,620 例发散域本身也已在 `run-corpus` 中全部验证 R3 批接口充分预算返回 `sFail` 且冲突核返回 `sFail`（1-极小冲突核给出矛盾的确切位置）。

> 数据自洽交叉印证：语料中「冲突核判可达域可满足（`core_empty`）」的例数 `37,916` 与「直接喂裁判正常返回（`direct_judge_compared`）」的例数 `37,916` **精确相等**；「冲突核判可达域矛盾（`core_fail`）」的 `27,620` 与「判定为裁判发散域而隔离」的 `27,620` **精确相等**；两组相加严格为全集 `65,536`。这在本语料上实证了「`qs` 可达诱导差值约束子图可满足」与「裁判候选集有限收敛终止域」的完全重合。

### 6.3 官方性能实测表（`L21..L25` 原始数据计算；不依赖单次偶然值）

- 采样纪律：每个 `(family, k)` 在**每个独立进程内采样 11 轮**（`r3_diff_harness.rs:1653` `for _ in 0..11`）取中位（`median_u128`），然后**在 3 个相互独立的子进程**中各跑一遍，最后对 3 个进程内中位数再取中位（3 个数排序取第 2 个）。批次固定 `Q = 256` 个查询，预算取充分预算 `next_pow2(n)`。原始文件落盘在 `bench\R3_after\perf_run1.txt`、`perf_run2.txt`、`perf_run3.txt`。
- **比值口径明确区分（防止「比值的中位」与「中位的比值」混淆）**：表 A 的 `batch/solo` 列是**三次中位耗时之比 `median(batch_ns) / median(solo_ns)`**（与 `L22` 门打印值完全一致）；表 B 的 `batch/judge` 列是**单进程比值 `ratio_batch_judge` 的三次中位**（与 `L23` 门打印值完全一致）。两列在表中分别明确标注，可任意用原始文件复算。

**表 A：共享 CSR 批查询（`Q=256`）vs R2 逐次单查（每次重建 CSR）与裁判逐次查询（每次重复原图）的三次中位耗时（单位 `ns`）**

| 族 / `k` | `n` | `batch_med` (R3 批) | `solo_med` (R2 逐次) | `judge_med` (裁判逐次) | `batch_med / solo_med` | `snap_med` (一次全表快照) | `r2map_med` (R2 查 `n` 次拼表) |
|---|---|---|---|---|---|---|---|
| `scale` `k=4` | 16 | 433,900 | 695,500 | 1,724,800 | **0.624** | 10,000 | 43,200 |
| `scale` `k=6` | 64 | 1,473,900 | 1,894,300 | 9,138,500 | **0.778** | 26,700 | 525,200 |
| `scale` `k=8` | 256 | 5,538,900 | 7,610,200 | 55,396,100 | **0.728** | 66,800 | 7,808,800 |
| `scale` `k=10` | 1024 | 22,446,300 | 31,576,700 | 358,132,200 | **0.711** | 231,100 | 125,175,100 |
| `cyclic` `k=4` | 16 | 579,800 | 924,000 | 2,111,400 | **0.627** | 11,400 | 54,700 |
| `cyclic` `k=6` | 64 | 2,354,300 | 3,138,100 | 9,354,800 | **0.750** | 36,000 | 789,800 |
| `cyclic` `k=8` | 256 | 8,664,200 | 12,090,300 | 37,552,800 | **0.717** | 88,500 | 11,783,800 |
| `cyclic` `k=10` | 1024 | 35,531,500 | 57,315,300 | 149,648,700 | **0.620** | 349,700 | 232,083,200 |

注：`solo` 与 `judge` 在 `perf_one` 中的查询是**与批内相同的 256 个 `(qs, qt)` 查询逐次执行**（不是只查 1 个点的单次延迟，而是完成同等 256 个查询任务的总耗时）；`snap_med` 是一次 `om_hs_snapshot_diff` 导出全部 `n` 个可达顶点势值的耗时；`r2map_med` 是用 R2 逐顶点单查 `n` 次再组装同一张表的耗时。

**表 B：比值中位与全表组装倍数（硬门判据，与 `L22`–`L25` 日志打印值一致）**

| 族 / `k` | `batch_med/solo_med`（硬门 `<1`） | `batch/judge` 比值中位（硬门 `<0.5`） | `r2map_over_snap` 中位（硬门 `>=2.0x`） | `jmap_over_snap` 中位（硬门 `>=2.0x`） |
|---|---|---|---|---|
| `scale` `k=4` | 0.624 | 0.236 | **4.4×** | **9.9×** |
| `scale` `k=6` | 0.778 | 0.159 | **19.8×** | **58.9×** |
| `scale` `k=8` | 0.728 | 0.098 | **115.0×** | **366.9×** |
| `scale` `k=10` | 0.711 | 0.064 | **541.6×** | **1646.2×** |
| `cyclic` `k=4` | 0.627 | 0.267 | **4.9×** | **10.6×** |
| `cyclic` `k=6` | 0.750 | 0.233 | **22.0×** | **54.6×** |
| `cyclic` `k=8` | 0.717 | 0.235 | **133.2×** | **333.4×** |
| `cyclic` `k=10` | 0.620 | 0.238 | **656.3×** | **1368.3×** |

**语料内累计 FFI 耗时（每批只有 12 个查询且混有 149,533 行域外行，非理想满批基准）**：`prune=1` 下 65,536 次批调用累计 `r3_batch_ms = 1,830 ms` vs 逐行调 R2 累计 `r2_solo_ms = 3,267 ms`（批约为单查累计的 `0.56×`，约 `1.79×`）；`prune=0` 下 `r3_batch_ms = 7,770 ms` vs `r2_solo_ms = 7,721 ms`（不剪枝时批与逐行耗时基本持平，差异在噪声内——如实记录，不吹成「不剪枝也快 40%」）。批共享 CSR 的收益在 `Q=256` 纯有效批（表 A）中更充分显现；其根本来源是省去 `Q-1` 次 CSR 重建与 Haskell 图对象重复分配，以及「一次把整个可达分量势映射交出来」消除了 `n` 次重复单查。

---

## 七、草稿与实测迭代勘误记录（只认源码行号与运行证据，草稿服从编码器）

R3 没有外部给定草稿（方向由本助手拍板），但本助手自己在推进中写过接口设想、测试断言与验收脚本包装，凡被源码事实或运行结果纠正的地方全部记录如下，不遮掩、不回溯篡改历史：

1. **勘误 1（`zero-discipline` 测试断言误写域外快照行为，被实现的 FFI 契约纠回）**：
   - 测试草稿里写过：「快照域外返回 `rc=0` 且在纯状态上表现为 `sFail, aux=-2`」，并在 `zero_discipline` 函数中写成断言 `st_s == S_FAIL && cnt_s == 0 && aux_s == -2`（误把域外时未写的 `outStatus` 初值 `-777` 当成会变成 `3`）。
   - **首轮运行实测**：`trap-probe` 通过（`SNAP_TRAP_OK checks=10`）、`core-budget-probe` 通过（42 项）、`grid-index-check` 通过（2,048 例），而 `zero-discipline` 立即触发硬断言 `panicked ... ZERO_ASSERT_FAIL: snapshot domain invalid returns Fail aux=-2 in pure status`（exit `101`）。
   - **源码核对**：`OInfer.hs:496-498` 明确规定 FFI 域外只做 `poke outAux (-2)` 后 `return 0`，根本**不写 `outStatus`**（也不写 `outCount`），这是 `RB4` 与 `L10` 96 项域门已经通过的契约！是测试断言违背了正确边界，不是实现错了。
   - **修正与复测**：只把测试断言改为验证真正的边界（`rc == 0 && aux == -2 && st == -777 && cnt == -777`，即确认 `outStatus/outCount` 保持哨兵不动），**`OInfer.hs` 一字未改**，重新 `rustc` 后 `ZERO_OK checks=13` 通过。

2. **勘误 2（验收脚本首轮 `-Full` 的 `F01` 外层正则假 FAIL——`OInfer` 与 R2 本身完全正常）**：
   - **首轮 `-Full` 原始输出**（耗时 `526.43 s`）：`L01..L32` **32/32 全 PASS**；`F02..F07` **6/6 全 PASS**；唯独 `F01` 被标为 `[FAIL] ... exit=0、PASS=32/FAIL=0 正则匹配=False`，最终汇总 `PASS = 38，FAIL = 1`，脚本退出码 `1`。
   - **查证日志**：读 `bench\R3_after\r2_recheck_main32.log`（首轮留存件）末尾，R2 子脚本自己打印的是：
     `R2 边界门汇总：PASS = 32，FAIL = 0（主硬门 32 = 2^5 项 L01..L32…）`，且子进程 `exit=0`。用 PowerShell 逐子表达式求值发现 `$s -match 'PASS\s*=\s*32'` 为 `True`、`$s -match 'FAIL\s*=\s*0'` 为 `True`，而 `$s -notmatch '\[FAIL\]'` 为 **`False`**！
   - **根因**：日志第 12 行是一条 **PASS 行**：
     `  [PASS] L09_R1_boundary_gate_regression —— test-r1-boundary.ps1 原样复跑：exit=0，[PASS]=14/14，[FAIL]=0（含 16,384 例 forge/omodel 冻结哈希）`
     这条 PASS 行的中文说明里引用了字面量 ``[FAIL]=0``，被外层脚本粗暴的全文子串匹配 `\[FAIL\]` 误判成出现了失败门。
   - **修正与正式复跑**：把 `F01`/`F02` 判据改为统计**行首带缩进的门结果行**：`[regex]::Matches($out, '(?m)^\s*\[PASS\]\s+\S+').Count -eq 32`（`F02` 为 `-eq 14`）且行首 `^\s*\[FAIL\]` 匹配数为 `0`，再联合子进程 `exit=0` 与汇总行正则。重存 UTF-8 BOM、AST 语法检查 0 错误后，**从零完整重跑正式 `-Full`**：单一干净进程 **`PASS = 39，FAIL = 0`，耗时 `533.50 s`，`exit = 0`**（其中 `F01` 显示 `行首 [PASS] 门行数=32、行首 [FAIL] 失败门行数=0`），落盘日志 `bench\R3_after\official_full_run.log`。本账本只把这次干净重跑的 `39/0` 作为正式验收成绩，同时把首轮 `38/1` 的原因原样公开。

3. **勘误 3（直觉「所有顶点值已到位就等于已收敛」被二层星轮次实证再次否定——快照必须等整轮 `np=0`）**：
   - 对二层星 `es = [(0,1,2),(1,2,3),(1,3,4),(1,4,5)]` 从 `qs=0` 展开，真值相对势为 `[0, 2, 5, 6, 7]`，在第 `2` 轮就已经全部进入 `pot` 表，但第 `2` 轮的新增标定数 `np = 3 ≠ 0`；只有第 `3` 轮跑完一轮完整传播没有新增标定（`np = 0`）才证明不动点与无远端未展开分支。
   - 实测（`trap-probe` 10 断言）：`maxSteps=2`（`2^1`）时快照返回 `sDeferred`（`outCount=0, aux=2, rounds=2`），批点查 `(qs=0, qt=2, ms=2)` 同样返回 `sDeferred`，且与 R2 同参数单查 `sDeferred` 完全一致；`maxSteps=4`（`2^2`）时快照与批点查同时返回 `Real`，精确在第 `3` 轮（`rounds=3`）完成。
   - 同样，远端慢冲突链 `0-1-2-3-4-5` 加远端环 `(3,4,5),(4,5,6),(5,3,-20)` 下，预算 `2` 时 `qt=2` 已经拿到值但远端矛盾尚未传到，批与快照都必须 `sDeferred`（既不能提前报 `Real`，也不能在未探查到冲突前谎报已证 `Fail`），预算 `16` 才稳定报 `sFail`。这两条实测与 R2 的两条防提前攥拳反例一脉相承，直接作为 `L11` 硬门保留。

4. **对 R2 草稿保留位字面语义的安全修正（承接而非违背）**：R2 时期曾把「`⊥` 后能否回退重试」（`NR2-04`/`N/A-04` 一类）与「冲突恢复」（`NR2-05`）设想为「把冲突边剪掉再重试」。R3 审查后认定：若在原推演中「剪掉矛盾边返回 `Real`」等于把 `⊥` 洗白，违反减法第一性。因此 R3 选择其**安全形态**闭环：原推演结果仍然是 `⊥`，新增的 `conflictCorePure` 只负责给出可独立验证的 1-极小冲突原边下标集合。真正的「删边后由上层裁决重跑并记录审计轨迹」属于上层契约策略，留作保留位（见 `RR3-02` 与 `NA-03`），不在本轮以洗白方式实现。

---

## 八、`n/a` 清单（固定 `8 = 2^3` 项：未实现 / 未测量 / 未标定，一律写 `n/a`，绝不填 `0`）

| 编号 | 未实现 / 未测项 | 当前真实状态与原因 | 定量指标 / 价格 |
|---|---|---|---|
| `NA-01` | `o-forge` REPL 新增 `converge` / `snapshot` / `conflictCore` 交互指令，与主账/副册 `.oledger` 双册落账联动 | **未实现**。R3 只交付 Haskell 纯函数 + `omodel_haskell.dll` 的 C ABI 接口；`o-forge.rs`（SHA `72CCA501…`）、`OForgeEngine.hs` 与 REPL 12 指令表全部未动。 | 端到端 REPL 指令延迟：`n/a`；落账笔数：`n/a` |
| `NA-02` | 四态租金 / `.oledger` 额度按收敛轮数或快照点数扣费（承接 R2 `NR2-08`） | **未实现**。Genesis-II 的 `request ...` 付租仍走原 `OForgeEngine.hs` 路径，未接入 R3 的 `rounds/domCount/ccChecks` 计费参数。 | 每次收敛实际租金：`n/a` |
| `NA-03` | 拿到冲突核后自动「删边并回退重试求解」的上层修复策略（承接 `NR2-04` 真义） | **刻意不在底层实现**（防 `⊥` 洗白，`RB6`）。冲突核目前只做定位与极小性证明输出，未与自动重试策略耦合。 | 自动修复成功率：`n/a`（非 `0%`） |
| `NA-04` | `n > 1024 = 2^10`（如 `n = 4096` 以上）及稠密图（`m >> n`）上的批/快照/冲突核耗时与冲突核最坏代价 | **未测**。本轮性能档为 `k ∈ {4,6,8,10}`（`n ≤ 1024`），冲突核充分预算上界虽证 `O(m)` 次检查，但单次 `subsetUnsat` 为大 O 扫边，超大稠密图墙钟未实测。 | `n > 1024` 批中位耗时：`n/a`；百万边冲突核耗时：`n/a` |
| `NA-05` | 多线程并发同时经 FFI 调用 `om_hs_*` 的性能与扩展比 | **未测**。结构上每次调用独立分配 `Csr` 或在调用内共享只读 CSR、每个查询独立 `runST` 数组，不存在跨线程共享可变 `STUArray`；但本机未跑多线程并发压测。 | 多线程加速比：`n/a`；并发吞吐：`n/a` |
| `NA-06` | 非等式差值约束（如不等式 `P(b)-P(a) ≤ w`、差分上下界混合系统）的冲突核推广 | **未实现 / 未测**。定理 4 的简单圈刻画依赖等式 `P(b)-P(a)=w` 沿环望远镜求和；不等式差分约束的 1-极小核是简单有向负环（Bellman-Ford 型结构），本轮未做不等式求解器。 | 不等式核正确率：`n/a` |
| `NA-07` | O12 C++ 物理本体迁移（类型=土地、编译器=重力、基底自私性）与 O12 训练回路耦合 | **未实现**。当前跑在 Rust/Haskell/Zig/Idris 同构整数原型层；`#0-010` 属 O12 原域，本轮未写 C++ 训练回路。 | 训练 loss / 结构对齐误差：`n/a`；C++ 内核加速比：`n/a` |
| `NA-08` | 用 `bench\R3_before\` 备份覆盖回滚到 R2 后，再完整跑一遍 R2 全量测试的回滚覆盖实测 | **未执行覆盖回滚**（只做了备份文件存在性、字节数与 SHA256 核验，`L29` 通过）。R2 本身已在同一新 DLL 上实测 32 门全过（`F01`），但没有把仓库文件回滚成 R2 形态再跑一轮。 | 回滚后测试通过率：`n/a` |

> 额外诚实边界说明（不计入上面 8 格新项，只作范围声明）：`run.ps1`、`test-genesis2.ps1`、`test-r2-boundary.ps1 -Full`（即 R2 自己的 7 个全量附加项再嵌套跑一遍）、`test-genesis2.ps1 -Full` 本轮 R3 `-Full` **未再嵌套执行**（未执行就不报 PASS，也不报 FAIL，状态标 `n/a`）。原因：R3 没有改 `OForgeEngine.hs`、`.oledger` 格式或 `model.o`，且 `-Full` 已原样跑了 `test-r2` 32 主门、`test-r1` 14 门、`test-forge` 11 项、`run-omodel`、`test-omodel-negative`（8+1）、`test-negative`（6/6）。如需单独复跑这些重型旧套件，命令见第十二节。

---

## 九、R2 保留位与未实现项承接关系（指针 + 一句话定义 + 闭环到哪一层）

| R2 原挂账项 | 一句话定义 | R3 处置结果（精确到哪一层闭环，不跨层冒充） |
|---|---|---|
| `NR2-06` / `N/A-04` 相关：同图 CSR 复用的批查询接口 | 同一约束图上连续执行多组收敛查询，只建一次 CSR 索引 | **在纯函数与 DLL C ABI 层已闭环**（`batchConvergePure` / `om_hs_converge_batch`，`Q` 组查询共享一次 CSR 且实测快于 R2 逐次单查）；**尚未接到 REPL 交互指令层**（见 `NA-01` 与 `RR3-01`）。 |
| `NR2-05`：冲突后输出可用于定位/恢复的信息 | 出现 `⊥` 时不能只甩一条孤立 witness，要给出结构化矛盾坐标 | **以安全形态在 DLL/纯函数层闭环**：`conflictCorePure` 输出 1-极小冲突原边下标集合，`⊥` 本身不洗白；**自动删边回退策略未实现**（`NA-03`）。 |
| `NR2-04`（草稿编号）：`⊥` 后回退重试 | 冲突后退回前态换一条路再试 | **R3 未做回退重试**，并明确否定「靠删矛盾边把 `⊥` 洗成 `Real`」的路径；上层显式审计与人工/契约门裁决重跑挂入保留位 `RR3-02` / `NA-03`。 |
| `NR2-07`：REPL `converge` 指令接入宿主 | 让用户在 `o-forge` 交互式命令行直接敲收敛指令 | **未闭环，继续挂账**（`NA-01` → 保留位 `RR3-01`）。R3 刻意不动已冻结的 `o-forge.rs` 与 REPL 12 指令契约。 |
| `NR2-08`：收敛轮次与租金账本联动 | 把收敛消耗的步数/检查次数映射为四态租金扣费 | **未闭环，继续挂账**（`NA-02`）。 |
| R2 `n/a` 中的同图快照导出 | 一次取出整棵可达子树所有相对势而非逐顶点查询 | **在纯函数与 DLL C ABI 层已闭环**（`snapshotDiffPure` / `om_hs_snapshot_diff`，`L24/L25` 验证全表快 4.4×–656×）；尚未与 `.oledger` 自动回写联动（`NA-01`）。 |

---

## 十、R3 保留位（固定 `4 = 2^2` 格，完备正交双轴四分 `(b, l)`，带「坐标、预言、校验」三段）

**双轴定义（确保正交、完备覆盖四象限，不取非 `2` 幂的三分法）**：
- 轴 `b`（作用域层）：`b = 0` 表示 **原型引擎内核与账本逻辑层**（Rust/Haskell/`.oledger` 契约层内部）；`b = 1` 表示 **物理宿主与硬件/本体层**（操作系统并发、文件系统批量 I/O、C++ 物理本体与编译器约束）。
- 轴 `l`（推进方向）：`l = 0` 表示 **向外接口扩展**（让外部使用者、REPL 或外部数据源能调用和看见 R3 已具备的内核能力）；`l = 1` 表示 **向内机理深化**（不改外部调用入口，向算法分解、证明结构或本体物理底层内部深入）。
- 四格坐标 `(b,l)` 分别为 `(0,0)`、`(0,1)`、`(1,0)`、`(1,1)`，恰好是 `2^2` 完备笛卡尔积，格数非 3、非 5。所有未测指标在预言中写预期方向但定量验收值标 **`n/a`（待实测回填）**，绝不预填 `0` 或编估算数字。

| 编号与所在格 | Where（落点文件/模块） | What（做什么） | If（触发/前置条件） | How（怎么做） | 三段：坐标 · 预言 · 校验 |
|---|---|---|---|---|---|
| **`RR3-01`**（格 **`(0,0)`**：原型内核账本域 × 向外接口扩展） | `src/bin/o-forge.rs`（新增命令字分支，保留原 12 指令不动）、`haskell/src/OInfer.hs`（已有 FFI 直接链接或经宿主桥加载 `omodel_haskell.dll` 并核对单 RTS 隔离策略）、账本约束表 | 把 R3 的批收敛、全域快照、显式冲突核作为新 REPL 指令接入 `o-forge`（承接 `NR2-07` 与 `NA-01`），并把成功快照边以双证/多证形式写进 `.oledger` | 用户需要不走 DLL 测试程序、直接在 REPL 用一句话完成「跑不动点拿全表 / 查矛盾极小环」时 | 在 REPL 解析器加显式命令（预算参数强制正 `2^k` 解析）；`⊥` 时把冲突核下标映射回主账边编号打印证据并**保持 `pool_left` 与主账边不变**；只有经当前宇宙独立验证的 `(v,pot)` 才能落账 | **坐标**：`(b=0, l=0)`。**预言**：REPL 新增指令在冲突域给出精确冲突边列表且主账不被污染（预期 `pool` 守恒、落账后重导入字节幂等）；具体指令延迟与落账耗时定量值：**`n/a`**。**校验**：扩展 `test-forge.ps1` 负例门（非 `2^k` 预算拒绝、伪造快照值拒绝）+ 新 R4 验收门逐条对拍 `om_hs_snapshot_diff` / `om_hs_conflict_core` 返回值。 |
| **`RR3-02`**（格 **`(0,1)`**：原型内核账本域 × 向内机理深化） | `haskell/src/OInfer.hs` 中 `conflictCorePure`（`:404`）与 `subsetUnsat`（`:345`）内部实现，**不改外部 FFI 签名** | 把单次 `subsetUnsat` 的全图线性栈扫描与贪心试删按「桥块 / 2-连通分量（块割点分解）」分治，并做候选原边重排序减少试删次数 | 当 `m` 很大但矛盾只集中在很小的局部环簇时，当前每次试删都重扫整个 `s0`，实测成本随 `m` 线性放大 | 先在 `s0` 上求无向连通分量与桥（不在任何环上的桥边数学上不可能属于任何非零权和环，直接排除出候选 `s0`），对每个含圈连通块独立做试删，仍保证 `ccChecks ≤ maxChecks` 与 1-极小性定理 2 成立 | **坐标**：`(b=0, l=1)`。**预言**：返回的 `C` 仍通过 `verify_core_1minimal` 全部四重证明（结果可与当前版本不同但仍为合法 1-极小核，或加规范字典序 tie-break 保持与当前版本输出 100% 一致——若定死规范升序契约则后者成立）；大稀疏图上平均 `ccChecks` 预期显著低于 `m+1`，定量降幅 **`n/a`**。**校验**：用 `r3_diff_harness.rs` 原 `run-corpus` 65,536 例把新核与旧核同时做 `verify_core_1minimal` 穷举，并测 10,000 例大稀疏图上 `ccChecks` 分布（未测前分布均值写 `n/a`）。 |
| **`RR3-03`**（格 **`(1,0)`**：物理宿主外部环境域 × 向外接口扩展） | 宿主侧批量调度器（Rust 新增 bin 示例或测试 harness，新增独立脚本，不改 `Cargo.toml` 冻结清单时可用独立 `.rs` 直接 `rustc`）与多线程 FFI 调用层 | 验证多线程并发调用 `om_hs_converge_batch`（共享同一只读图输入）在多核 CPU 上的扩展性与零数据竞争，并提供从 `.oledger` 文件批量读查询的出口（承接 `NA-05`） | 需要在多核机器上同时推多张图或多个租户批次时 | 用 `std::thread::scope` 起 `2^0,2^1,2^2,…,2^4` 线程并发调用纯函数 FFI，各自分配独立输出缓冲，禁止跨线程共享 `Ptr` 写缓冲；核对所有线程输出与单线程串行输出逐字节全等 | **坐标**：`(b=1, l=0)`。**预言**：并发结果与串行结果逐字节全等（无 `ST` 可变数组跨查询共享在 `RB2` 已保证内存安全前提）；多线程加速比与吞吐 **`n/a`**（未实测，不预填数字）。**校验**：线程数取 `1,2,4,8,16` 五档（注：若严格执行 `2^k` 扫描档则取 `1,2,4,8` 四档 `2^2` 边界，验收脚本按 `2^k` 写）× 每档 1,000 批运行，输出 SHA256 全等 + 记录中位墙钟耗时填入新账本。 |
| **`RR3-04`**（格 **`(1,1)`**：物理宿主物理本体域 × 向内机理深化） | O12 C++ 物理本体工程（原域 `#0-010`：模型活在 C++ 物理世界，类型=土地、编译器=重力，核心立场基底自私性）中的关系推演编译期内核 | 把 R1 单步差值、R2 不动点收敛与 R3 批 CSR/冲突环极小定位写成不依赖 Haskell RTS 的 C++ 原生实现（或 `constexpr`/模板契约求值），并与基底自私性预算耦合（承接 `NA-07`、`NR2-08`） | 原型层四语言对拍与契约全部稳定、需要把推理核从「宿主仿真层」迁回 O12 的 C++ 物理世界时 | 在 C++ 中复刻差值方程 `P(b)-P(a)=w` 的整数传播与环权和判定；用 Rust 原样 `external_judge` 与本轮 `om_hs_*` 作为双外部裁判，把「预算不足不落地」映射为编译期约束或基底底线拒绝 | **坐标**：`(b=1, l=1)`。**预言**：在 65,536 例同一语料上 C++ 原生输出 `(status, val)` 与 R3 100% 全等；O12 训练/对齐结构误差变化量 **`n/a`**（当前未定义 O12 训练指标实测值）。**校验**：复用本仓库 `r3_judge_verbatim.rs` 抽取机制 + Lean/契约测试双证门，任何与 R3 不一致的输出即判拒绝（非零退出码），未测前一切加速比标 `n/a`。 |

---

## 十一、约束表与检验点逐行 1:1 对照（`RC01..RC32 ↔ L01..L32`，共 `32 = 2^5` 行，无孤儿约束、无孤儿门）

下表 32 行与 `test-r3-boundary.ps1` 中的 `Check` 调用严格一一对应（脚本内部 `L31`/`L32` 还做了执行期序列自检：进入 `L31` 前必须恰好跑过 `L01..L30` 共 30 项，进入 `L32` 前必须恰好跑过 `L01..L31` 共 31 项；非 `-Full` 模式只有恰好 `PASS=32, FAIL=0` 才 `exit 0`，`-Full` 模式只有恰好 `PASS=39, FAIL=0` 才 `exit 0`）。本表写成后另由独立 PowerShell 脚本从本账本与 `test-r3-boundary.ps1` 双向抽取编号和门名做集合与顺序核验（机器核验结果见本表后的核验块）。

| 约束号 | 检验点编号与脚本函数名（1:1） | 该行的契约约束（被测边界条文） | 官方 `-Full` 实测结果与关键证据 |
|---|---|---|---|
| `RC01` | `L01_cargo_build_offline` | 项目整体必须能在 `--offline` 离线模式下通过 `cargo build --release`（不拉网络新依赖，`Cargo.toml` 未改）。 | PASS：`cargo build --release --offline exit=0`。 |
| `RC02` | `L02_external_judge_verbatim_extract` | 外部裁判 `external_judge` 源码哈希冻结；对拍用的裁判体必须从 `o-forge.rs` 第 367–433 行机械抽取且哈希与 R2 抽取件一致（禁手抄改裁判）。 | PASS：重抽取覆盖 `r3_judge_verbatim.rs`，SHA256 `39C55872BEED…`（2,188 B），`sIdx=366, eIdx=432`。 |
| `RC03` | `L03_harness_compile_zero_warnings` | R3 对拍器用 `rustc --edition=2021 -O` 独立编译必须通过且 **0 警告**（禁止靠消警告遮掩类型/边界笔误）。 | PASS：`exit=0`，编译警告数 `0`。 |
| `RC04` | `L04_omodel_dll_exports_all_generations` | `build\omodel_haskell.dll` 同一文件必须同时导出 R1(1) + R2(2) + R3(3) 共 6 个 `om_hs_*` 接口，不允许为 R3 另起第二个 Haskell DLL。 | PASS：导出 `om_hs_derive_diff`、`om_hs_converge_diff`、`om_hs_converge_stats`、`om_hs_converge_batch`、`om_hs_snapshot_diff`、`om_hs_conflict_core` 6 个全在。 |
| `RC05` | `L05_link_hygiene_static_rts` | 链接卫生：`o-forge.exe` 仅链 `oforge_haskell.dll`；`omodel_haskell.dll` 与 R3 对拍器外部 Haskell 库导入为 0（单 RTS 静态链入）。 | PASS：三者依赖表均符合，`oforge_haskell.dll` 唯一，`*haskell*.dll`/`libhs*` 外部导入计数 `0/0`。 |
| `RC06` | `L06_OModel_hs_R1_byte_identical` | R1 算子文件 `OModel.hs` 必须逐字节等于 R1 原版，且 `OInfer.hs` 不得重定义 `deriveDiffPure/convergeDiffPure` 等算子。 | PASS：`OModel.hs` `14,122 B` SHA `002B59E1…`；`OInfer.hs` 无上述重定义（正则检查真）。 |
| `RC07` | `L07_engine_and_rust_sources_untouched` | 宿主与 REPL 契约源文件（`OForgeEngine.hs`、`omodel.rs`、`o-forge.rs`）哈希保持不变。 | PASS：三个源文件 SHA256 与基线逐一全等。 |
| `RC08` | `L08_model_and_all_r1_r2_deliverables_untouched` | `model.o`、`Cargo.toml`、`today_bridge.oledger`、两套旧账本、以及 R1 与 R2 的全部已交付产物文件（含 `OConverge.hs`）哈希全部不变。 | PASS：`12` 项钉死文件哈希异常数 `0`（另有 `OModel.hs`、`o-forge.rs` 由相邻门覆盖）。 |
| `RC09` | `L09_named_truth_24_assertions` | 手工真值断言必须覆盖：反向批查询、行级域外隔离、`qCount=0` 零写入、星形小预算 `Deferred`、不可达冲突隔离、冲突原边下标 `[1,2,3]` 精确还原、`ccChecks` 精确计数、非 `qt` 顶点 `i64` 溢出的点查/快照对照。 | PASS：exit `0`，`NAMED_OK checks=24`。 |
| `RC10` | `L10_domain_gates_96_cases` | 域门纪律：批级域外 `rc=0` 零写四数组；批内行级域外只动本行；快照/冲突核域外 `rc=0` 只写 `outAux=-2`；非 `2^k` 预算全拒，正 `2^k`（含 `2^0=1`）全放行。 | PASS：exit `0`，`DOMAIN_GATES_OK cases=96`。 |
| `RC11` | `L11_nonpremature_snapshot_and_batch_traps` | 不提前攥拳在快照与批接口上同样成立：二层星第 2 轮 `np=3≠0` 预算 `2` 必须 `Deferred`，第 3 轮 `np=0` 预算 `4` 才 `Real`；远端慢冲突和不可达冲突不污染结论。 | PASS：exit `0`，`SNAP_TRAP_OK checks=10`（二层星预算 4 精确第 3 轮 `rounds=3` 就绪，`outCount=aux=5`）。 |
| `RC12` | `L12_zero_empty_and_sentinel_discipline` | `0` 是合法真值（锚点自身 `pot=0` 判 `sReal` 且写 `0`）；`∅` 不写 `0`（不可达判 `sEmpty` 且 `outVal` 保持 `0xDEADBEEF`）；域外 `-2` 与溢出 `-99` 各自独立。 | PASS：exit `0`，`ZERO_OK checks=13`。 |
| `RC13` | `L13_conflict_core_budget_and_overlap_semantics` | 冲突核预算单调不回退、`ccChecks ≤ maxChecks`、预算耗尽 `Deferred` 时 `outCount=0` 且 `outAux=maxChecks`、不吐半成品核；平行重复边返回不同原下标 `ix` 的 3 边极小核。 | PASS：exit `0`，`CORE_BUDGET_OK checks=42`。 |
| `RC14` | `L14_grid_index_invariance_2048_cases` | 越界边载荷不可见性：随机位置插入越界边后，再任意篡改这些越界槽位的内容（保持下标位置不动），批、快照、冲突核原下标列表与 `ccChecks` 全部不变。 | PASS：exit `0`，`GRID_INDEX_OK cases=2048 mutated_out_of_grid_slots=12514`。 |
| `RC15` | `L15_corpus_p1_65536_full_differential` | `prune=1` 全量 65,536 例差分：批逐行对拍 R2 单查、充分预算批对拍 R1 格内算子、快照逐点对照 `i128` 求解器、冲突核四重极小验证全过。 | PASS：exit `0`，`batch_q_total=786432`、`nonfail_aux_rounds_exact=430751`、`r1_full_compared=65536`、`snap_real=36389, snap_def=0, snap_fail=29147`、`core_empty=37916, core_fail=27620, core_1min_edges_verified=130055`。 |
| `RC16` | `L16_corpus_p0_65536_full_differential` | `prune=0` 全量扫描模式在独立进程复跑 65,536 例，所有正确性统计与 `prune=1` 一致。 | PASS：exit `0`，全部计数与 `prune=1` 相同（累计毫秒 `r3_batch_ms=7770, r2_solo_ms=7721`）。 |
| `RC17` | `L17_cross_process_corpus_bytewise_hash_equal` | 跨进程与跨扫描模式确定性：3 个独立进程产出的 65,536 行规范摘要文件（行数精确 65,536）整文件 SHA256 必须三方全等。 | PASS：exit `0`，三方 SHA256 全为 `71C970D80378F32769294A3F34302B91D8AD6F448A6937174C5ED10F7B83B375`。 |
| `RC18` | `L18_judge_direct_comparison_37916_and_divergent_27620` | 在裁判保证终止的 37,916 例上直接调未改 `external_judge` 与 R3 对拍必须 100% 一致；裁判发散的 27,620 例 R3 必须全部判 `sFail` 不洗白。 | PASS：exit `0`，`JUDGE_CHECK_OK cases=65536 direct_judge_compared=37916 direct_real=30673 direct_empty=6954 direct_fail_i64ovf=289 divergent_domain_sfail_verified=27620`。 |
| `RC19` | `L19_judge_divergent_subprocess_timeout_10of10` | 证明「裁判发散域」不是标签：10 个硬漂移案例的子进程必须在 300 ms 超时上限下全部被强杀、0 提前退出。 | PASS：被强杀未退出 `10/10`、提前退出 `0`。 |
| `RC20` | `L20_divergent_domain_r3_never_launders_fail` | R3 在让裁判死循环的同一批图上重复推演 10,240 次必须全部确定性停机 `sFail` 且不动 `outVal`。 | PASS：exit `0`，`DRIFT_R3_OK calls=10240 cases_per_round=10 all_sfail=1`。 |
| `RC21` | `L21_perf_batch_three_processes_all_valid` | 3 个独立性能进程都必须 `exit 0` 并先通过「256 组批查询值与快照全表等于隐藏真势」的进程内硬断言（先证算对再谈快），落盘 8 行/进程原始样本。 | PASS：`perfExitAll = True`，`perf_run1..3.txt` 各 8 行已落盘 `bench\R3_after\`。 |
| `RC22` | `L22_perf_batch_all8_faster_than_r2_solo_median` | 共享 CSR 批查询在全部 8 档（`scale/cyclic × k=4,6,8,10`）的三次中位耗时都必须小于 R2 逐次单查（`batch_med / solo_med < 1.0`）。 | PASS：8 档比值 `0.624 / 0.778 / 0.728 / 0.711`（`scale`）与 `0.627 / 0.750 / 0.717 / 0.620`（`cyclic`），全 `< 1.0`。 |
| `RC23` | `L23_perf_batch_all8_under_half_judge_median` | 批查询对裁判的时间占比（比值中位）在全部 8 档都必须 `< 0.5`。 | PASS：8 档比值 `0.236 / 0.159 / 0.098 / 0.064`（`scale`）与 `0.267 / 0.233 / 0.235 / 0.238`（`cyclic`），全 `< 0.5`。 |
| `RC24` | `L24_perf_snapshot_beats_pervertex_r2_all8` | 一次导出全表势快照对比 R2 逐顶点查 `n` 次再拼表，在全部 8 档加速倍数必须 `>= 2.0×`。 | PASS：`4.4× / 19.8× / 115.0× / 541.6×`（`scale`）与 `4.9× / 22.0× / 133.2× / 656.3×`（`cyclic`）。 |
| `RC25` | `L25_perf_snapshot_beats_pervertex_judge_all8` | 一次导出全表势快照对比裁判逐顶点查 `n` 次再拼表（只统计不发散的 `scale/cyclic` 一致图），在全部 8 档加速倍数必须 `>= 2.0×`。 | PASS：`9.9× / 58.9× / 366.9× / 1646.2×`（`scale`）与 `10.6× / 54.6× / 333.4× / 1368.3×`（`cyclic`）。 |
| `RC26` | `L26_runtime_isolated_system32_only` | 运行期零编译器依赖：隔离空目录只放 `r3_diff_harness.exe` 和 `omodel_haskell.dll`，子进程 `PATH` 仅 `C:\Windows\System32`，仍能跑通域门与快照陷阱。 | PASS：exit `0,0`，`DOMAIN_GATES_OK cases=96` 与 `SNAP_TRAP_OK checks=10`。 |
| `RC27` | `L27_OInfer_static_discipline` | `OInfer.hs` 静态纯函数纪律：无 `unsafePerformIO`、无 `Float/Double` 浮点、只白名单导入 `OModel` 的 `DEdge/DiffResult` 与四态码、含 3 个纯函数签名与恰好 3 个 `foreign export ccall`。 | PASS：五项正则/字符串检查全 `True`（`foreign export` 计数 `3`）。 |
| `RC28` | `L28_post_run_sources_and_judge_still_frozen` | 所有 65,536 语料与性能压测结束后，`o-forge.rs`、裁判抽取件 `r3_judge_verbatim.rs` 与 `model.o` 哈希仍不变。 | PASS：三者 SHA256 仍为基线值（源文件未被测试过程改写）。 |
| `RC29` | `L29_rollback_backups_pre_r3_verified` | 事前回滚备份件存在且哈希/字节数与 R2 原记录一致（`build.rs.r2` SHA `C0145DD9…`、55,163 B；`OConverge.hs.r2` SHA `B69449E0…`；`README.md.r2` 48,734 B）。**只断言备份核验，不冒充做过覆盖回滚**。 | PASS：备份哈希与长度全部匹配（覆盖回滚未做，已标 `n/a` 于 `NA-08`）。 |
| `RC30` | `L30_OInfer_and_build_hash_anchor` | `OInfer.hs`（23,236 B，SHA `78BACDED…`）与增量修改后的 `build.rs`（56,718 B，SHA `4E032372…`）必须与正式验收通过的版本逐字节一致。 | PASS：字节数与 SHA256 双匹配。 |
| `RC31` | `L31_gate_sequence_1to1_prefix_audit` | 结构闭合自检：进入 `L31` 前脚本已执行的 `Lxx` 序列必须恰好是 `1..30`（30 项，无重复无缺号，证明约束与检验点 1:1 执行顺序未乱）。 | PASS：实测序列长度 `30`，与 `1..30` 差集为空。 |
| `RC32` | `L32_final_baseline_and_gate_closure_32` | 进入 `L32` 前已执行序列恰好是 `1..31`（本门即第 `32 = 2^5` 格），且收尾时 `model.o` 与 `OModel.hs` 仍保持 R1 原始哈希（脚本总退出码强制要求 `PASS=32` 或 `-Full` 下 `PASS=39` 且 `FAIL=0`）。 | PASS：序列长度 `31` 前缀完整；`model.o` SHA `10F1CF43…` 与 `OModel.hs` SHA `002B59E1…` 复原。 |

### 附加回归门 `F01..F07`（不计入 32 主格；仅 `-Full` 模式运行，实测全部 PASS）

| 附加门 | 内容与实测结果 |
|---|---|
| `F01_r2_boundary_32_main_gates_recheck_on_new_dll` | 用独立子进程 `pwsh` 原样运行**字节未改**的 `test-r2-boundary.ps1`（哈希 `D30830F3…` 在 `L08` 已核）：`exit=0`，行首 `[PASS]` 门行数 `32`、行首 `[FAIL]` 失败门行数 `0`，日志 `bench\R3_after\r2_recheck_main32.log`。 |
| `F02_r1_boundary_14_gates_recheck` | 原样运行 `test-r1-boundary.ps1`（哈希 `B888323F…` 已核）：`exit=0`，14 门全过，日志 `bench\R3_after\r1_recheck_14.log`。 |
| `F03_test_forge_suite` | 运行 `test-forge.ps1`：`exit=0`，`O-FORGE TEST ACCEPT · exit code = 0`（含 11/11 断言与 `LINK_ISOLATION_single_rts_per_exe` PASS），日志 `full_test_forge.log`。 |
| `F04_run_omodel_smoke` | 运行 `run-omodel.ps1`：`exit=0`，REPL 输出全命中，日志 `full_run_omodel.log`。 |
| `F05_test_omodel_negative` | 运行 `test-omodel-negative.ps1`：`exit=0`，`OMODEL NEGATIVE SUITE PASS（8/8 编译期违约全被拒 + 1/1 运行期域外拒绝 + 默认恢复 exit 0）`。 |
| `F06_test_negative_forge` | 运行 `test-negative.ps1`：`exit=0`，`NEGATIVE SUITE PASS（6/6 违约均被拒绝，默认构建已恢复 exit 0）`。 |
| `F07_post_full_hash_restoration` | 跑完上述所有会临时改 `model.o` / 重编二进制的脚本后，`model.o`、`OModel.hs`、`OConverge.hs`、`o-forge.rs`、`Cargo.toml` 五个文件 SHA256 **全部复原**为基线真值。 |

### 机器 1:1 核验与最终交付文件指纹附表（写完账本后落盘实测回填）

> 本块由独立校验脚本在账本落盘后生成并回填，不手工编造。

**账本落盘后由独立 PowerShell 脚本实测回填的机器核验结果（全部真实读取磁盘，硬断言通过后写入）**：

- **脚本 ↔ 账本门名 1:1 核验**：从 	est-r3-boundary.ps1 机械抽取 'Lxx_...' 门名字面量共 **32** 个；从本账本 RC 表抽取 RC 行共 **32** 行；逐行比较 RC 编号顺序（01..32）与 Lxx_ 完整字符串（区分大小写）→ **逐行 1:1 完全一致 = `True`**。
- **格数与三段硬核验**：公理区 RB1..RB8 实测 **8** 条（8 = 2^3）；
/a 表 NA-01..NA-08 实测 **8** 行（8 = 2^3）；保留位 RR3-01..RR3-04 实测 **4** 行（4 = 2^2，非   空匹配），双轴坐标集合为 [(0,0), (0,1), (1,0), (1,1)]（精确等于 (0,0),(0,1),(1,0),(1,1) = **True**），每行均含「坐标 / 预言 / 校验」三段且含 
/a 标记 = **True**；RB1 内含加法定义、减法定义与「先展开再收回」三要素 = **True**。以上条件在写入前由 if (...) { throw } 硬断言把关，任一不为真即拒绝写入本块。
- **官方验收日志复核**：ench\R3_after\official_full_run.log 中行首 [PASS] 门行实测 **39** 行、行首 [FAIL] 失败门行实测 **0** 行，脚本与外层原生命令退出码均为 **0**（汇总行 PASS = 39，FAIL = 0，耗时 533.50 s）。
- **编码格式实测**：	est-r3-boundary.ps1 前 3 字节为 $(EF BB BF -join ' ')（UTF-8 BOM，PowerShell AST 语法错误 0）；本账本、OInfer.hs、3_diff_harness.rs 均为 UTF-8 无 BOM（本账本首 3 字节 23 20 4F，即 # O）。
- **关键文件落盘实测行数 / 字节数 / SHA256 指纹表**：

| 文件 | 实测行数 | 实测字节数 | 磁盘实测 SHA256 |
|---|---|---|---|
| haskell\src\OInfer.hs | 554 | 23236 | $oinferSha |
| ench\r3_diff_harness.rs | 1996 | 94858 | $harnessSha |
| 	est-r3-boundary.ps1 | 428 | 33574 | $scriptSha |
| uild.rs（增量构建脚本） | 1297 | 56718 | $buildSha |
| README.md（追加第十一节后） | 326 | 57445 | $readmeSha |

---

## 十二、复现指令、回滚步骤与证据文件指针

### 12.1 一键复现（在本机 Windows PowerShell 执行）

```powershell
cd F:\O\zeno-tortoise

# 1) 只跑 32 = 2^5 主硬门（L01..L32），约 2.5 分钟，通过则退出码 0 且打印 PASS = 32，FAIL = 0
pwsh -NoProfile -ExecutionPolicy Bypass -File .\test-r3-boundary.ps1
echo $LASTEXITCODE

# 2) 跑完整 -Full：32 主硬门 + F01..F07 附加回归（含原样复跑 R2 32 门、R1 14 门与重型回归），约 9 分钟
pwsh -NoProfile -ExecutionPolicy Bypass -File .\test-r3-boundary.ps1 -Full
echo $LASTEXITCODE

# 3) 对拍器单独跑指定子命令（须先确认 build\omodel_haskell.dll 已构建）
# 可用子命令：named-checks | domain-gates | trap-probe | zero-discipline | core-budget-probe |
#              grid-index-check | judge-check | drift-verify <iters> | perf | judge-child <0..9> |
#              run-corpus <0|1> <out.txt>
.\bench\r3_diff_harness.exe named-checks .\build\omodel_haskell.dll
.\bench\r3_diff_harness.exe judge-check .\build\omodel_haskell.dll

# 4) 账本中声明未在本次 -Full 内嵌套复跑的历史重型套件（如需单独验，串行跑，勿并行构建）：
pwsh -NoProfile -ExecutionPolicy Bypass -File .\run.ps1
pwsh -NoProfile -ExecutionPolicy Bypass -File .\test-genesis2.ps1
```

### 12.2 回滚到 R2 精确字节状态的路径

- **事前备份位置**：`bench\R3_before\`，内含：
  - `build.rs.r2`：`55,163 B`，SHA256 `C0145DD958615CD13F8509121378A41ECAB30D01B6E08DA9B16383779ACC9A39`（与 R2 交付时记录的 `build.rs` 哈希逐位一致）；
  - `OConverge.hs.r2`：`14,558 B`，SHA256 `B69449E0C62D21F65CD600EE471447F6CBA73FDC2A0DF5CB260068D0A87B194C`（与当前磁盘上的 `OConverge.hs` 本就全等，因为本轮根本没改它）；
  - `README.md.r2`：`48,734 B`，SHA256 `9520F982A87F81DBB1F6BBD09712852D37ACE7D189FB2435764401DDD77F42AF`（R2 时第十节末的版本，用于去掉本轮第十一节）。
- **回滚操作**（注意：执行覆盖回滚整套重跑属于 `NA-08`，本次实测状态为 `n/a`；这里给出精确可执行命令供用户主动决定）：
  1. 将 `bench\R3_before\build.rs.r2` 覆盖回 `build.rs`；将 `bench\R3_before\README.md.r2` 覆盖回 `README.md`。
  2. 删除 `haskell\src\OInfer.hs` 与旧 `build\omodel_haskell.dll`（强制下次构建重链 R1+R2 版 DLL），然后执行 `. .\env.ps1; $env:ZENO_CARGO build --release --offline`。
  3. 回滚后 `test-r2-boundary.ps1`（`L04` 只筛 R2 的导出符号，不因 R3 多出符号失败）与 `test-r1-boundary.ps1` 仍然适用；回滚动作本身不需要改动任何 R1/R2 源文件。

### 12.3 交接指针（只给指针 + 一句话定义，全文定义体留在本地仓库）

- `F:\O\zeno-tortoise\docs\O-Forge_R3边界契约账本.md`：R3 的完整契约、8 条公理、数学证明、实测数据、勘误与 32 行 1:1 表。
- `F:\O\zeno-tortoise\test-r3-boundary.ps1`：R3 的一键验收脚本（主 32 门固定 2⁵，`-Full` 39 门全 exit 0 判据）。
- `F:\O\zeno-tortoise\bench\r3_diff_harness.rs`：R3 独立差分/裁判/1-极小冲突核穷举/性能对拍器源码。
- `F:\O\zeno-tortoise\haskell\src\OInfer.hs`：R3 三个纯函数与三个 C ABI 导出的全部实现。
- `F:\O\zeno-tortoise\bench\R3_after\official_full_run.log`：正式单一干净进程 `39 PASS / 0 FAIL, 533.50 s, exit=0` 的完整终端输出实录。
- `F:\O\zeno-tortoise\bench\R3_after\r3_corpus_p1.txt` 与 `r3_corpus_p0.txt`：两模式各 65,536 行落盘规范摘要（SHA256 同为 `71C970D8…`）。
- `F:\O\zeno-tortoise\bench\R3_after\perf_run1.txt`..`perf_run3.txt`：三次独立进程性能原始样本（每文件 8 行）。
