# O-Forge · R4（RR3-01）推理真指令、双证账本与四态租金边界契约账本

版本：R4 / RR3-01 正式边界账本  
基线前身：R1（差值算子）、R2（不动点收敛）、R3（全域快照与冲突核）均已冻结交付  
测试宿主：`F:\O\zeno-tortoise`（Windows 真机，PowerShell 7.6.4，Rust（MinGW-w64 链接环境）+ GHC RTS DLL）  
验收脚本：`test-r4-boundary.ps1`（UTF-8 BOM，32 = 2^5 固定主硬门 + 可选 `-Full` 重型回归）

---

## 0. 结论与当前验收状态

> **定稿说明（正式验收全绿后回填）**：本账本在正式 `test-r4-boundary.ps1` 全量验收实测通过后回填定稿，全程留痕可追溯：首轮 32 门实测 `23 PASS / 9 FAIL / exit 1`（日志 `bench\R4_after\test-r4-run2.log`，9 个 FAIL 门根因全部定位为测试脚本自身的断言/工具函数与真实契约偏差，Haskell 与 R4 推理/桥/裁判实现代码零改动，详见 §12 E10）；校准测试脚本后第二轮跑出 `32 PASS / 0 FAIL / exit 0`（日志 `bench\R4_after\test-r4-run3.log`）；随后回填本账本定稿并在「最终脚本 + 定稿账本」字节组合下做最终复跑（日志 `bench\R4_after\test-r4-final.log`），定稿实测结论如下。

- 验收命令：
  - 主硬门：`pwsh -NoProfile -File .\test-r4-boundary.ps1`
  - 含重型回归：`pwsh -NoProfile -File .\test-r4-boundary.ps1 -Full`
- **正式定稿验收汇总：主硬门 `32 PASS / 0 FAIL`、脚本与进程退出码 `0`**（32 = 2^5 门全部实跑、逐门 try/catch 隔离无连坐；原始日志见 `bench\R4_after\test-r4-run3.log` 与定稿复跑 `bench\R4_after\test-r4-final.log`）。关键实测硬指标：① 冻结核心文件/历史脚本与账本 21/21 项 SHA256 未动，`model.o` 未动，`o-forge.rs` 逆向剥离 4 段插入精确还原 R3 原字节 `72CCA501…`、`external_judge` 抽取 SHA 恒为 `39C55872…`（L02/L04/L32）；② REPL 三指令与直调 C ABI 1024 例逐字节全等 `concat_fnv=6fd53293fa9a1a9f`（L09），桥交叉 512/512 全等（L10），C ABI 原生边界 11 项全过（L11）；③ 纯 PS 独立复验、`verify-fast`、`verify` 三方汇总串逐字节全等（L12），10×3=30 次篡改全拒（L13），rehash 重算攻击 A 三方全拒、攻击 B 被 `verify` 重调 C ABI 硬拒（`rec #5 C ABI recompute col 0 mismatch`）（L14）；④ 四态租金 L09 账本实测 `Real=149, Empty=350, Fail=487, Deferred=38`，`bill_st=Deferred ⇔ paid=0` 违规 0（L16），Deferred 实执 4 笔 `paid=0` 且 `streak_a=1,2,3,4`（L18）、熔断 3 笔门前挂起 `exec=0` 零 DLL 调用且 `rent-config`/`rent-reset` 后恢复（L19）、`reserve_floor` 底线精确序列 `exec=[0,1,0]`（L20）；⑤ `external_judge` 原字节交叉对拍 `273/273` 逐字节全等（L25）；⑥ R1 原件 `14/14 exit 0`（L27），R2/R3 原件 `29/32` 且 FAIL 门号精确 `{2,7,28}`（L28），R2/R3 宿主适配副本均 `32/32 exit 0`（L29）；⑦ 4 进程并发在各自隔离目录落专属账本 4/4 全部通过 PS 与 `verify` 复验（L31）。未测/不适用项一律如实标 `n/a`（共 8 = 2^3 项，见 §13）。

### 0.1 用户拍板的验收原文与硬边界

**验收原文**：
1. 「REPL 三条新指令全部可用，输出与 DLL C ABI 逐字节全等。」
2. 「.oledger 落盘文件可被独立脚本复验，哈希一致。」
3. 「租金账本四态（Real/Empty/Fail/Deferred）全部有对应扣费记录，Deferred 不扣费。」

**「不做的事」原文与执行方式**：
- 不改 `OModel.hs / OConverge.hs / OInfer.hs` 的字节 → `L04` 逐文件 SHA256 钉死核验；`src\bin\OForgeEngine.hs`、`src\bin\omodel.rs`、`model.o`、`Cargo.toml`、`build.rs` 同样钉死未动。
- 不改 Rust 裁判（`external_judge`） → `o-forge.rs` 第 367–433 行（0 基索引 `366..432`）逐行未动，抽取后 LF 拼接 SHA256 仍为 `39C55872BEED3CA208D17F8B01DD0515E69C80C86060E5E0153078FFEF6E892F`（`L02`）。
- 不引入概率、不引入浮点、不引入 Python → 全链路使用整数、`i64`/`i128` 定宽运算、`µs` 整数耗时与规范十进制字符串；`L30` 扫描 R4 非注释代码断言零浮点类型、零 Python 调用、零 `softmax/logits/probability/概率` 术语。O 模型在本框架中的定位是**确定性关系推演引擎（自指结构、关系符号套用）**，不是概率语言模型，其误差是结构对齐误差而非概率。

---

## 1. 原域声明（引用 #0-010 基底自私性与自保池前必守）

**#0-010 的原域是 O12，不是本仓库直接等价物。**

- O12 的世界观是：**模型活在 C++ 物理世界里**（类型 = 土地，编译器 = 重力），立场核心是**基底自私性**（模型作为物质性进程，其存在以守住底层资源池的底线为前提，不能把「自己的土地」无偿耗尽去服务外部请求）；O11（双膜架构）在 O12 中降格为**数据库层**，其定义体常驻 `#0-010`。
- 本仓库 `F:\O\zeno-tortoise` 是这一立场在**离散整数契约上的可执行同构原型**：`model.o` 中的 `selfish 256 64 2 1` 与 REPL 指令 `selfish / budget / request / xfer` 对应的是 Genesis-II 的**旧自保池**（`pool_left=256, reserve_min=64`），已在铁砧中钉死守恒方程 `pool_init == pool_left + spent_total`。
- R4 新增的「四态推理租金账本」是**独立的第二张账本池**（默认 `pool_init = 65536 = 2^16`，`reserve_min = 256 = 2^8`），它把「基底自私性」从资源配额概念具体化为**推理请求的准入/熔断/扣费状态机**：宁可门前挂起 `Deferred`（`paid=0`）也不破底线、不为连续白算的请求无限烧 CPU，且**分文不动 `anvil.selfish` 的旧自保池**（由 `L07` 硬断言证明）。

---

## 2. 四条公理（4 = 2²）与密码学同构的精确边界

用户随稿给出四条公理与密码学同构叙事。本账本按工程事实分层：**框架叙事作为设计立场尊重并保留；进入代码、账本与验收门的每一条都写成可判定、可证伪的离散命题，不写成未证明的密码学等价定理。**

### 2.1 四条公理的可执行落点

1. **公理 1：世界是最大坐标系。**
   - 框架表述：所有事物都在一个离散格上，坐标是整数，约束是差值；对应「世界是最大的坐标系」。
   - 可执行落点：顶点坐标为整数 `0..n-1`，每条有向边 `u -> v (w)` 编码差值约束 `P(u) - P(v) = w`；`converge`（R1/R2）给出锚点到目标点的相对势差，`snapshot`（R3 全域快照）给出同一可达分量内全部顶点的相对势表 `(v : P(v) - P(anchor))`。
2. **公理 2：现实是最高准绳。**
   - 框架表述：只有满足全部约束的解才是真值，否则落入排斥态。
   - 可执行落点：结果必须先经 C ABI（R2 不动点收敛）裁决，并由独立第二证（纯整数 i128 复核 `x_u - x_v == w` 对全部相关边成立）验证 `dual_ok=1` 才允许作为 `Real` 落账。C ABI 结果与第二证不一致时绝不谎报 `Real`。
3. **公理 3：矛盾普遍存在。**
   - 框架表述：约束之间可能互相矛盾，矛盾在结构上具体表现为差值不一致的环。
   - 可执行落点：差值约束系统矛盾 ⟺ 存在一条带向权和 `Δ ≠ 0` 的简单闭回路；R3 冲突核算子精确交付 **1-极小冲突核**（原边下标集合，删任意一条即恢复可满足）。`conflict-core` 将核下标 `ixs` 原样落账，同时记录 C ABI 原态码 `infer_st=3`（`sFail` 在 op=3 上表示「成功发现矛盾环」）与计费态 `bill_st=Real`。
4. **公理 4：事物在矛盾中取舍。**
   - 框架表述：先展开（从全集 ℤ 摊开候选），再收回（用约束排除），直到不动点或矛盾，对应「加法生成 → 减法收敛」。
   - 可执行落点：预算 `max_steps / max_checks` 是展开与收回的代价上限；预算摊尽未收敛返回 `Deferred`（`infer_st=2`），冲突无法调和则明确交付冲突核或 `Fail`；R4 在「收回」环节引入租金账本底线与熔断，防止资源在永不收敛的分支上无限耗散。

### 2.2 与密码学同构的精确数学边界（不作等价定理）

| 密码学概念 | 用户同构表述 | 数学事实与精确边界（账本与验收口径） |
| --- | --- | --- |
| Lattice（格） | 坐标系 `0..n-1` 上的差值约束；世界是最大坐标系 | 密码学 lattice 是欧氏空间 ℝ^m 中离散生成的加法子群；本模型的结构格是**坐标格与 2^k 预算正交格**（结构划分判据，排斥非 2 幂三分法）。两者名称同源但不是同一数学对象；且 C ABI 的 `n` 参数接受非 2 幂正整数（`L11` 原生边界测试实测），`2^k` 是**预算域与结构划分**判据，不是 C ABI 顶点数的硬限制。 |
| SVP（最短向量问题） | 从锚点出发把候选域压回单点真值（势能最低点） | 标准 SVP 是 NP-hard（即使在近似因子多项式有界意义下也属困难假设基础）；而**纯等式差值约束 `x_u - x_v = w` 的可满足性与单点势差求解是无向差分约束传播，多项式时间可解**（本质上是无向带权图求连通分量内势差）。因此 R1–R3 求解问题与格密码 SVP **不同复杂度类**，这里只是「从多解候选收缩到确定坐标」的结构性类比。 |
| LWE 噪声 | 约束中的 `w`（差值权重）；矩阵空缺 + 势能差 | LWE 的误差项是**随机小噪声 `e`**（`b = A·s + e`，安全来自 `e` 的统计不可消除性）；本模型的边权 `w` 是**精确整数差值权重**，无随机噪声。两者地位相反：密码学把精确点藏进噪声，本模型按精确约束把真值解出来。 |
| 矛盾环 | 矛盾普遍存在，事物在矛盾中取舍 | 精确数学命题：**差值约束冲突核 = 无向简单环且带向权和 Δ ≠ 0**（见 §8 定理与证明）。这是严格定理，非比喻。 |

---

## 3. 开工对草稿三处硬伤的勘误与裁决（先声明，后落码）

### 勘误 1：「防止 Deferred 白算」与「Deferred 不扣费」的字面矛盾

- **草稿自相矛盾处**：草稿在同一段同时写「把四态租金按收敛扣费做实，防止 Deferred 白算」和验收标准「Deferred 不扣费」。若按「防止 Deferred 白算」字面对 `Deferred` 也扣费，就直接违反「Deferred 不扣费」；若单纯对 `Deferred` 永不扣费又不设上限，调用方就可以用 `max_steps=1` 反复请求同一条长链，白烧 CPU 而一分钱不扣——恰恰造成真正的「白算」。
- **本小姐裁决（死结论，双层化解，互不违背）**：
  1. **账目铁律不可破**：账本中所有 `bill_st == "Deferred"` 的记录（无论是否执行）`paid` 恒等于 `0`，`pool_a == pool_b`（独立 PS、Rust verify-fast、Rust verify 三方同时强制校验此式，且核验全局充要关系 `bill_st=Deferred ⇔ paid=0`）。
  2. **用 `exec` 区分「已烧 CPU 的 Deferred」与「未烧 CPU 的 Deferred」**：
     - `exec=1, infer_st=2`：真实调用了 DLL，但预算未摊尽未收敛。计为 `bill_st=Deferred, paid=0`（严格遵守不扣费），但**连续未收敛计数器 `streak` 加 1**（非 Deferred 的清零）。
     - 当 `streak_b >= STREAK_LIMIT = 4 (= 2^2)` 时，后续请求在**预算门前直接挂起**：`exec=0, bill_st=Deferred, paid=0`，**完全不调用 DLL**，`elapsed_us=n/a, dual_ok=n/a`，不消耗一秒 CPU（防白算的物理实现是「不再调用」，不是「事后扣钱」）。
     - 熔断解除：`rent-config <pool> <reserve>` 或 `rent-reset` 写 `cfg` 行重置池与底线并清零 `streak`（可重放）。
  3. **预算底线保护**：即使 `streak < 4`，若 `pool_b - quoted < reserve_min`，同样门前挂起 `exec=0`（原因 `reason=reserve_floor`），保证扣费态的池余额 `pool_a` 永远满足 `pool_a >= reserve_min`（配置 `0 <= reserve <= pool` 恒合法）。

### 勘误 2：⊥ 不能吞 ∅，0 不能冒充 ∅

- **C ABI 原态码 `infer_st` 与计费态 `bill_st` 双列并存**：
  - `infer_st` 原封不动记录 DLL 写出的状态槽（含域外 `rc=0` 时的 `-777`、门前未调 DLL 时的 `-1`），账本列名即 `infer_st`；
  - `bill_st` 记录**计费四态**（`Real / Empty / Fail / Deferred`），由 `(op, rc, infer_st)` 确定性映射（见 §6.3 表）。
- **三者的数学区分**（在真机 C ABI 上实测确认）：
  - **自身查自身 `qs=qt`**（无向分量内）：返回 `st=1, val=0`。这里的 `0` 是**真正的数学零差值**，属 `Real`，合法且必须交付！
  - **不可达 `qt`（跨无向连通分量）**：返回 `rc=1, st=0`（`Empty`，空集 `∅`），物理 `val` 槽保持哨兵 `3735928559` 不写真值，账本 `val` 如实记 `3735928559`，绝不写成 `0`！
  - **域外参数（非 2 幂预算、非法 `prune`、越界坐标等）**：返回 `rc=0`（物理 `st=-777`），计费落入 `bill_st=Fail`（`⊥` 拒绝），`val` 保持 `3735928559`。
  - **C ABI 各指令无对应物理槽的列**（如 `op=1` 的 `cnt` 与 `payload`、`op=2` 的 `val` 与 `edges`、`op=3` 的 `rounds`/`edges`/`val`）一律写 **`n/a`**（输入不适用或无物理槽），冲突核无 ixs 时按协议写 `payload=-`（表示空列表，因为列表长度已有 `cnt=0` 明确定义，不是拿 0 冒充未知测量）。门前挂起 `exec=0` 时所有测量列（`val/aux/rounds/edges/cnt/elapsed_us/dual_ok`）全部 `n/a`、`payload=-`。由 `L17`、`L24` 逐行硬断言。

### 勘误 3：密码学同构不升格为数学等价定理

见 §2.2。账本、注释、REPL 提示与验收脚本中没有任何一条声称「差值收敛等价于格密码破译」或「O 模型解决 SVP/LWE」。开发代码非注释行零概率术语。

---

## 4. 工程架构与链接隔离（铁律：单 exe 单 Haskell RTS）

### 4.1 为什么不能直接在一个 exe 里再静态链接 `omodel_haskell.dll`

`test-forge.ps1`（R1 基线）的 `LINK_ISOLATION_single_rts_per_exe` 门硬检查 `o-forge.exe` 的导入表中 Haskell DLL 只能出现 `oforge_haskell.dll`（因为铁砧引擎 `OForgeEngine.hs` 的 RTS 已经在 `oforge_haskell.dll` 里初始化，若同一进程静态导入 `omodel_haskell.dll` 会出现两个 Haskell RTS，导致 GC/能力集崩溃或初始化冲突）。

### 4.2 R4 采用「同目录兄弟子进程桥」隔离方案

- **`src\bin\o-forge.rs`（宿主侧，Rust REPL）**：
  - 自身只静态链接 `oforge_haskell.dll`（`L03`、`L32` 用 `objdump -p` 双重核验）。
  - 新增独立模块 `R4HostState`（独立推理池 `pool_left`、底线 `reserve_min`、连续未收敛计数 `streak`、账本路径与 `gid` 图快照去重缓存），**不修改 `ForgeAnvil` 结构体与 `impl ForgeAnvil` 的任何字段或方法**（`L07` 机械抽取哈希对比）。
  - 在 `run_repl()` 中新增局部变量 `let mut r4 = R4HostState::new();` 与 6 个 `match` 分支，不进入 `ForgeAnvil` 状态。
  - 执行推理时定位 `current_exe()` 同目录的 `r4_infer_cli.exe` 与 `omodel_haskell.dll`（传绝对路径，不依赖 PATH 查找 DLL；在 `PATH=C:\Windows\System32` 隔离环境中实测正常）。
- **`bench\r4_infer_cli.rs`（编译为 `r4_infer_cli.exe`，独立桥进程兼独立复验器）**：
  - 静态导入表无任何 Haskell DLL；运行时通过 Windows API `LoadLibraryW` 在**本桥子进程内**单独加载 `omodel_haskell.dll`，调用 `hs_init` 一次，执行 `oforge_*` C ABI 函数（纯整数 ABI），读完结果后 `std::process::exit` 退出，随进程销毁该 RTS。
  - 桥职责二合一：
    1. `exec` 子命令：与 REPL 的三条新指令共用**同一套 C ABI 调用与规范串拼装函数**，保证「REPL 输出 == `exec` 子进程输出 == 对拍器直调 C ABI 输出」三方逐字节全等。
    2. `verify` / `verify-fast` / `rehash-file`：独立 `.oledger` 复验与攻击实验工具。
- **为什么用 `rustc` 直接编译到 `target\release\` 而不往 `src\bin` 塞新 bin**：
  - `Cargo.toml`（SHA `875F7AD8…`）和 `build.rs`（SHA `4E032372…`）属于冻结钉值文件；若把 `.rs` 放进 `src/bin/`，Cargo 会自动发现新 bin target，污染后续 `cargo build` 行为。
  - 因此 `bench\r4_infer_cli.rs` 与 `bench\r4_harness.rs` 直接以 `rustc --edition=2021 -O -D warnings` 编译到 `target\release\`，零警告通过（`L01`）。

---

## 5. REPL 新增真指令契约

REPL 必须带参数 `repl` 启动（`o-forge.exe repl`）。注意：**`o-forge.exe` 不带参数运行是执行 B01–B16 自检批次后退出，不进入交互 REPL**（无参自检已在隔离目录单独验证 16 格全绿 exit 0）。

| 指令 | 参数格式 | 对应 C ABI | 调用映射与行为 |
| --- | --- | --- | --- |
| `converge` | `converge <qs> <qt> <max_steps> [prune]`（`prune` 默认 `1`） | op=1 | 桥参数 `p2=qt, p3=max_steps`；`prune` 透传。C ABI 裁决预算 `max_steps` 须为正 `2^k`（非 2 幂返回 `rc=0` 落 `Fail`）。 |
| `snapshot` | `snapshot <qs> <max_steps> [prune]`（`prune` 默认 `1`） | op=2 | 桥参数 `p2=max_steps, p3=0`；输出相对势表 `pairs=v:p,...`。 |
| `conflict-core` | `conflict-core <qs> <max_checks>` | op=3 | 桥参数 `p2=max_checks, p3=0, prune=-1`；`qs` 为输入锚点参数（冲突核为全图/指定入口检测，参数槽按 ABI 原样保留记录）。 |
| `rledger` | `rledger` 或 `rledger save <文件名>` | 无（宿主落盘指令） | 不带参数打印当前推理池与账本汇总统计（不动旧池）；`save` 立即把当前账本写为指定 `.oledger` 文件名（纯文件名，禁分隔符/`..`/超长，失败打 `[R4保存拒绝]` 不改账）。 |
| `rent-config` | `rent-config <pool> <reserve>` | 无 | 校验 `0 <= reserve <= pool <= 10^12`，写一条 `cfg` 记录入账并立即原子落盘；重置 `pool_left`、`reserve_min` 并清零 `streak`（解除熔断）。非法参数拒绝且**零副作用**（不写账、不建账、不改池）。 |
| `rent-reset` | `rent-reset` | 无 | 等价于恢复默认 `pool=65536 (2^16)`、`reserve=256 (2^8)`、`streak=0`，写 `cfg` 行入账并落盘。 |

### 5.1 REPL 打印格式与解析纪律

- 实际调用 DLL 的指令（`exec=1`）**首行原样打印桥的 `CABI` 规范串**（无前缀）：
  - `op=1`：`CABI op=1 rc=<rc> st=<st> val=<val> aux=<aux> rounds=<r> edges=<e> rc_d=<rc_d> st_d=<st_d> val_d=<val_d> aux_d=<aux_d> diff_match=<0|1> untouch=<0|1>`
  - `op=2`：`CABI op=2 rc=<rc> st=<st> cnt=<cnt> aux=<aux> rounds=<rounds> untouch=<0|1> pairs=<v:val,...或->`
  - `op=3`：`CABI op=3 rc=<rc> st=<st> cnt=<cnt> aux=<aux> untouch=<0|1> ixs=<i0,...或->`
  - 其中 `_d` 列为**第二证（独立纯整数 i128 重算）**的结果，`diff_match=1` 表示主算子与第二证一致，`dual_ok=1`（第二证完备性通过），`untouch=1` 表示 C ABI 未触碰的非本态槽位严格保持预置哨兵。
- 门前挂起的指令（`exec=0`）打印 `HOLD op=... bill_st=Deferred exec=0 quoted_cost=... paid=0 pool_left=... streak=... reason=circuit_breaker` 或 `reason=reserve_floor`（**不以 `CABI` 开头**）。
- **管道解析硬纪律**：REPL 输出提示符 `O> ` 不回显输入命令，导致提示符 `O> ` 粘在紧接的命令输出首行（如 `O> CABI op=1 ...`）。提取 `CABI` 行必须**循环剥掉行首 `O> ` 后**再判 `StartsWith("CABI ")`（`Get-CabiLinesFromRepl`），禁止裸用 `(?m)^CABI `。

---

## 6. `.oledger` 格式（`OLEDGER-R4 1`）与租金状态机规范

### 6.1 原始字节与行结构规范

- 编码：**UTF-8 无 BOM**；换行：**全 LF**（禁止 `\r`）；禁止任何空行；文件最后一字节必须是 `0x0A`（LF）。
- 所有整数 token 为**规范十进制**（`i64`/`u64` 解析后转回字符串与原串全等，禁止 `007`、`+5`、`-0`）；token 之间严格**单个空格**（禁止连续空格、首尾空格、Tab）。
- **固定头 6 行**（永远固定，保证创世哈希不随账本长度变化）：
  1. `OLEDGER-R4 1`
  2. `meta_pool_init 65536`
  3. `meta_reserve_init 256`
  4. `meta_slots 0`
  5. `meta_fmt 1`
  6. `meta_kind inference_rent_dual_witness`

### 6.2 哈希链（FNV-1a 64）

- 参数：`offset_basis = 14695981039346656037`（`0xcbf29ce484222325`），`prime = 1099511628211`（`0x100000001b3`），模 `2^64 = 18446744073709551616`（整数精确模运算，零浮点）。每字节先 `xor` 后模乘。
- 自检向量：空字节串 `""` → `cbf29ce484222325`；`"a"` → `af63dc4c8601ec8c`（PowerShell `BigInteger` 实现与 Rust `u64.wrapping_mul` 实现在此对齐，特别注意 .NET `BigInteger.ToString("x")` 采用补码约定会在高位 ≥8 时补前导零，必须转 `[uint64]` 再格式化 `"x16"`）。
- `genesis_hash`：头 6 行各加 `\n` 拼接后的 UTF-8 字节 FNV-1a 64，16 位小写 hex。
- 每条中间行原始文本形如 `<core_str> hash=<hash16>`：
  - `hash16 = FNV1a64(core_str 的 UTF-8 字节)`；
  - `core_str` 最后一个 token 为 `prev=<上一条中间行的 hash16>`，首条 `prev = genesis_hash`；
  - 三类中间记录（`grf` 图快照、`cfg` 池配置、`rec` 推理记录）**共用同一个从 1 连续递增的序号 `seq`**（等于该行在所有中间行中的序号，1 基）。

### 6.3 三类中间记录与状态机重放公式

1. **`grf` 行（8 token）**：`grf seq=<u64> gid=<u64> n=<i32> m=<usize> gfnv=<16hex> data=<u:v:w,...或-> prev=<16hex>`
   - `gid` 唯一不重复；`data` 为该输入图的全部有向边（按加入顺序），`gfnv = FNV1a64(data)`；空图 `data=-, m=0`；每条边满足 `0 <= u,v < n`。
   - 相同 `(n, data)` 的图复用旧 `gid` 不重复插行；一旦写入的 `grf` 永不修改（**历史输入图快照不可变**）。
2. **`cfg` 行（5 token）**：`cfg seq=<u64> pool=<i64> reserve=<i64> prev=<16hex>`
   - 要求 `0 <= reserve <= pool <= 1_000_000_000_000`；重放效果：`pool_left = pool, reserve_min = reserve, streak = 0`。
3. **`rec` 行（严格 28 token，下标固定）**：
   - 键序：`rec, seq, op, gid, qs, p2, p3, prune, pool_b, quoted, exec, rc, infer_st, bill_st, paid, pool_a, streak_b, streak_a, val, aux, rounds, edges, cnt, payload, elapsed_us, dual_ok, m, prev`
   - 绑定约束：`gid` 必须已在之前的 `grf` 中定义；`m` 必须等于该 `gid` 图的边数（确保**每条推理记录精确绑定当时的输入图快照**）。
   - 参数保留位规则：`op=3 ⇒ prune=-1 且 p3=0`；`op=2 ⇒ p3=0`。

**报价公式 `quoted_cost(op, p2, p3)`**（恒为正整数）：
- 取预算基数 `b = p3`（若 `op=1`）否则 `b = p2`；
- `k = floor(log2(max(b, 1)))`（整数右移计数，封顶 `min(k, 20)`，纯整数无浮点 `log2`）；
- `op=1`：`quoted = 2 + 2k`；`op=2`：`quoted = 4 + 2k`；`op=3`：`quoted = 8 + 4k`。

**重放状态转移**（给定进入本条 `rec` 前的 `(pool, reserve, streak)`）：
1. 校验 `pool_b == pool`、`streak_b == streak`、`quoted == quoted_cost(...)`。
2. 计算门前挂起判据 `hold = (streak >= 4) || (pool - quoted < reserve)`，期望 `exec = 0`（若 `hold`）否则 `exec = 1`。记录的 `exec` 必须与之精确相等。
3. 若 `exec = 0`：
   - `rc = -1, infer_st = -1, bill_st = Deferred, paid = 0, pool_a = pool_b, streak_a = streak_b`；
   - `val=aux=rounds=edges=cnt=elapsed_us=dual_ok="n/a"`，`payload="-"`；
   - 重放后 `(pool, streak)` 不变。
4. 若 `exec = 1`：按 `bill_status_of(op, rc, infer_st)` 推导 `bill_st`：

| `op` | `bill_st = Real`（主结果已交付，`paid=quoted`） | `bill_st = Empty`（确定的空结论，`paid=quoted`） | `bill_st = Deferred`（预算未摊尽，`paid=0`） | `bill_st = Fail`（拒绝或矛盾 ⊣，`paid=quoted`） |
| --- | --- | --- | --- | --- |
| 1 `converge` | `rc=1, st=1` | `rc=1, st=0` | `rc=1, st=2` | `rc≠1` 或 `st=3` 等其他 |
| 2 `snapshot` | `rc=1, st=1` | 无（快照连通分量至少含自身 `0:0`，不存在非空下合法 Empty；不可达不在快照定义域内返回 st=2/st=1 由 ABI 裁决） | `rc=1, st=2` | `rc≠1` 或 `st=3`（Fail 分支如溢出/约束异常，`aux` 保留 C ABI 原值，i64 溢出样本为 `-99`） |
| 3 `conflict-core` | `rc=1, st=3`（成功找到并交付冲突核！） | `rc=1, st=0`（确认无冲突核） | `rc=1, st=2` | `rc≠1` 或其他 `st` |

   - `paid = (bill_st == "Deferred") ? 0 : quoted`（且非 Deferred 时 `quoted > 0`）；
   - `pool_a = pool_b - paid`（恒 `>= reserve_min`）；`streak_a = (bill_st == "Deferred") ? streak_b + 1 : 0`；
   - 重放更新 `(pool, streak) = (pool_a, streak_a)`。
   - **为什么 `op=3, st=3` 是 `bill_st=Real`**：C ABI 的状态码枚举里 `3` 叫 `sFail`（表示「模型约束被证伪」），但在 `conflict-core` 指令中，用户要的核心交付物**恰恰就是证明模型约束矛盾的那个 1-极小冲突核**——当 `st=3` 且返回非空 `ixs` 时，推理任务已经**成功交付了完整答案**，理应按 `Real` 计费。这就是必须把「C ABI 原码 `infer_st`」和「业务计费态 `bill_st`」分成两列的根本原因（`L17` 专门验证 `op=3, infer_st=3, bill_st=Real` 的记录存在且实扣租金 > 0）。

### 6.4 固定尾 4 行

- `end_lines <N>`：`N` 为全部中间行（`grf+cfg+rec`）的行数，总文件行数恒为 `6 + N + 4 = 10 + N`。
- `end_pool <i64>`：全量重放后的最终 `pool_left`。
- `end_last_hash <16hex>`：最后一条中间行的 `hash16`（若 `N=0` 则为 `genesis_hash`）。
- `end_checksum <u64 十进制>`：对 `end_checksum` 行**之前的全部原始字节**（6 行头 + N 行中间行 + `end_lines` + `end_pool` + `end_last_hash`，每行末尾均带 `\n`）计算的 FNV-1a 64（十进制书写）。

---

## 7. 独立复验三件套与职责边界（不夸大哈希链的能力）

同一份 `.oledger` 必须由三个**互不共享代码实现**的复验器验证：

| 复验器 | 实现位置与依赖 | 校验范围 | 结论汇总输出 |
| --- | --- | --- | --- |
| ① 纯 PowerShell 独立复验 `Invoke-R4PsVerify` | 内嵌于 `test-r4-boundary.ps1`，只用 PowerShell + `[System.Numerics.BigInteger]` 算 FNV，**不调用任何 Rust 程序或 DLL** | 字节规范（BOM/CR/LF/空行/尾 LF）、规范十进制与单空格、逐行 FNV `hash` 与 `prev` 链、`end_lines`/`end_last_hash`/`end_checksum`、完整池与 streak 状态机重放、`exec=0` 的 `n/a` 纪律、`exec=1` 的 FFI 物理槽不变量（含 `rc=0` 负哨兵 `-777/-888/-2` 与 `st≠1` 的 `3735928559` 哨兵、op=2 顶点升序范围、op=3 下标互异范围） | `PS_R4_OK <汇总字段>`，末尾 `end_fnv` 为十六进制 |
| ② `r4_infer_cli verify-fast <ledger>` | Rust 纯整数重放（不加载 DLL） | 与 ① 完全对齐的字节/链/状态机/物理槽检查 | `R4LEDGER_OK lines=... recs=... ... end_fnv=<16hex>`，exit 0；失败仅输出一行 `R4LEDGER_FAIL <原因>`，exit 1 |
| ③ `r4_infer_cli verify <ledger> <dll>` | Rust 重放 + `LoadLibraryW` 加载 DLL **对每条 `exec=1` 记录按 `gid` 历史 `grf` 图快照重新调用 C ABI** | 包含 ② 的全部检查，外加按图快照重算 `rc`、`infer_st` 与 6 个结果列（`val/aux/rounds/edges/cnt/payload`）并核验重算第二证 `dual_ok=1` | **与 `verify-fast` 逐字节完全相同的汇总串格式**，exit 0 |

**哈希一致性的精确判据**（`L12`）：
- `verify-fast` 与 `verify` 的完整输出字符串逐字节全等（实测 `-ceq` 为真）；
- 纯 PS 独立复验把 `PS_R4_OK ` 换成 `R4LEDGER_OK ` 后，其主体汇总串与 Rust 输出**逐字节全等**（`lines, recs, cfgs, graphs, Real, Empty, Fail, Deferred, exec1, exec0, paid_sum, final_pool, genesis, final_hash, end_fnv` 共 16 项全部一致）；
- 账本文件本身不含本机绝对路径或文件名，因此复制到任意目录、改成任意文件名后，三者的复验输出依然逐字节不变（`L15`）。

**职责边界的诚实声明（不夸称 `verify-fast` 能抓一切假账）**：
- **哈希链（FNV-1a + `end_checksum`）证明的是「事后未被篡改」**：不重新计算链哈希的修改（改数字、删行、换行、改 prev、改尾计数等）会被三方 100% 拒绝（`L13` 30 次攻击全拒）。
- **若攻击者有能力修改记录后重新计算全部链哈希（`rehash-file`）**：
  - 若破坏的是**租金状态机算术不变量**（例如让 `pool_a ≠ pool_b - paid` 或让非 Deferred 的 `paid=0`），即使重算全链哈希，`verify-fast`、`verify` 和纯 PS **照样全部拒绝**（`L14` 攻击 A）。
  - 若修改的是**不进入租金方程的物理结果值**（例如把一条 `op=1` `bill_st=Real` 的 `val` 改为 `val+1`——仍是合法整数，物理哨兵约束和状态机算术依然自洽），并调用 `rehash-file` 重算全链哈希：
    - `verify-fast`（纯重放）**预期通过**（这是纯格式重放器的能力边界，本账本如实记录并在 `L14` 中把其退出码实测打印出来，绝不隐瞒）；
    - `verify`（按 `gid` 图快照**重调 C ABI** + 独立第二证重算）**必然硬拒**，输出 `R4LEDGER_FAIL` 且退出码非 0（`L14` 攻击 B）。
  - 同理，把历史 `rec` 的 `gid` 篡改为另一条边数 `m` 相同但边权不同的图快照 `gid` 并重算哈希后，`verify-fast` 因 `m` 匹配而通过，`verify` 重调 C ABI 必拒（`L26` 反证）。
  - **一句话**：哈希链防「事后篡改」，双证重调 C ABI 防「初始假账」。二者分工明确，互不替代，不作虚假宣传。

---

## 8. 冲突核数学定理与第二证边界

### 8.1 定理（差值约束 1-极小冲突核的结构刻画）

给定有向图边约束集合 `E = { e_i : x_{u_i} - x_{v_i} = w_i }`（`w_i ∈ ℤ`），坐标为任意交换环（本系统为 `ℤ`，无零因子）：

> **命题**：一个边下标子集 `C ⊆ {0..m-1}` 是约束系统的**不可满足且 1-极小（删任意一条边即恢复可满足）子集**，当且仅当忽略边方向后，`C` 构成一条**无向简单回路（simple cycle，允许平行边构成的 2-环与单顶点非零自环 1-环）**，且沿回路方向带向权的权和 `Δ ≠ 0`。

**证明**：
- （⟸ 充分性）设 `C` 为无向简单回路，按回路顺序将边定向，第 `k` 条边约束为 `s_k(x_{a_k} - x_{b_k}) = s_k w'_k`，其中方向符号 `s_k ∈ {+1, -1}`（正向取 `+1` 则约束 `x_{tail} - x_{head} = w`）。沿回路首尾相接累加所有方程，坐标变量全部两两抵消，得到必要条件 `Δ = Σ s_k w'_k = 0`。若 `Δ ≠ 0`，则任意赋值都矛盾，故 `C` 不可满足。若删去 `C` 中任意一条边 `e_j`，剩余 `|C|-1` 条边不再成环，而是**无向路径或空图（森林）**；从任一端点起沿路径依次直接赋值 `x_{head} = x_{tail} - w`（无向回推）即可满足每一条边约束（森林无环，无第二路径产生冲突），故剩余约束可满足。因此 `C` 为 1-极小冲突核。
- （⟹ 必要性）设 `C` 是不可满足的 1-极小子集。若 `C` 含一个不在任何回路中的桥边（割边）`e`，删去 `e` 不会破坏 `C \ {e}` 的任何回路结构（若 `C \ {e}` 仍不可满足则矛盾于 1-极小性；严格证明：对任意差值约束图，可满足性只取决于其每个连通分量的生成森林能否闭合成零权和环——把 `e` 作为连接两块子树的桥边，删去 `e` 后两块各自可满足，总可通过整体平移其中一块的所有势值使桥边方程 `x_u - x_v = w` 恰好成立！因为**桥边不约束相对势差之外的任何绝对坐标，整块平移自由度恒可吸收任意单条桥边权重 `w`**）。故 1-极小不可满足子集中**每条边都在回路里、无弦外树边**；若含两个不共享边的独立回路 `C1, C2` 或一个包含分叉顶点的连通图（其边数 ≥ 顶点数且去掉某回路的一条非割边后仍含另一独立回路），则删去某条边后剩余部分仍含非零权和回路而矛盾，违背 1-极小。因此 `C` 的无向图恰为一条简单回路（含平行边 2-环与自环 1-环）。由充分性证明中的累加抵消，不可满足 ⟺ 沿环带向权和 `Δ ≠ 0`（在 `ℤ` 上亦无需担心非零因子问题）。∎

**交叉验证**：
- R3 阶段已用独立 Rust `i128` 求解器穷举验证 **27,620** 个冲突核，全部满足上述简单环结构与 `Δ ≠ 0` 条件，零失败（R3 冻结成果）。
- R4 阶段每次推理调用桥函数同时执行主 C ABI 调用与**独立的纯整数第二证**（对 `op=1` 独立 BFS 验证势差，对 `op=2` 独立验证相对势表，对 `op=3` 独立验证返回下标互异、去重后张成无向简单环且 `Δ ≠ 0`），只有第二证通过才记 `dual_ok=1`（`L24` 实测 `exec=1` 全部 `dual_ok=1`）。

---

## 9. 重大边界发现：`external_judge` 的终止域（交叉裁判使用纪律）

在开发 R4 交叉裁判门 `L25` 时，发现并实证了旧裁判 `external_judge`（`o-forge.rs` 第 367–433 行，R4 禁止修改其字节）的一个**硬性运行域限制**：

- 源码第 395–421 行是 `while changed { ... }` 传播循环，第 422 行才检查 `if vals.iter().any(|vs| vs.len() > 1)` 判矛盾。
- 在一个带非零权和回路的连通分量上，循环每跑一轮都会沿环累加出新的不同整数值塞进 `vals` 集合，`changed` 恒为 `true`，**第 422 行永远执行不到，`external_judge` 在非零权和环分量上不会自行停机**（无界 `Vec` 增长直至超时或内存耗尽）。
- 此外开发探针还发现若 `qs` 为负数解析成 `usize` 会 panic（这属于探针输入格式错误，已修正）。

**处置纪律（不改裁判字节、也不让测试假死）**：
1. 裁判交叉核验（`L25`）**只喂「无矛盾连通分量」上的样本**：先用脚本内独立 BFS 相对势赋值预检整张图在 `qs` 可达分量的无向加权图上**不存在非零权和环**（O(V+E) 精确判据：若任一已访问邻居的期望势与当前势不等，即判定存在非零权和环，直接跳过该样本，绝不喂给 `external_judge`）。
2. 筛选条件精确为 C ABI 已给出 `rc=1` 且 `infer_st ∈ {0, 1}`（`Real` 或 `Empty`，即预算内已完成收敛并交付结论）。不喂 `infer_st=2`（Deferred，预算未摊尽）样本：`external_judge` 没有预算上限、会继续传播到不动点，与预算内 `Deferred` 属不同终止语义。定稿实测从 L09 账本筛出 **273** 条满足条件的样本（`249 Empty + 24 Real`），BFS 预检 **273/273** 无矛盾环，与 `external_judge` 输出比对 **273/273** 逐字节全等。
3. 裁判包装器 `judge_wrap.rs` 由脚本现场拼装 `bench\r3_judge_verbatim.rs` **原字节**（include 原文件）编译为独立子进程，经统一进程封装 `Invoke-Proc` 重定向 stdin/stdout 异步双管道读取并设 **30 秒超时 Kill** 兜底；包装模块内加 `pub fn pub_judge` 公开入口调用私有 `external_judge`（签名 `(n: usize, edges: &[(i64, i64, i64)], qs: usize, qt: usize) -> (OStatus, Option<i64>)`，参数坐标数 `n` 取账本 `grf` 行的 `n=` 字段），不修改裁判文件任何字节。
4. 开发过程中曾因在 `external_judge` 上误喂矛盾环样本/越界参数导致两个后台探针任务挂起，均已通过 `TaskStop` 终止并检查确认无残留 `judge_wrap` 进程。该教训完整记录于本节，绝不隐去。

---

## 10. C ABI 实测语义事实清单（账本判据的事实依据）

以下全部由真机 `omodel_haskell.dll` 实测与上万次 `untouch` 槽位不变量验证得出，不接受纸面猜测：

1. **`converge`（op=1）是无向连通分量双向差值传播**：链 `0->1(3), 1->2(4)`，反向查询 `qs=2, qt=0` 返回 `st=1, val=-7`（即 `P(2) - P(0) = +7` 的反向差 `P(0) - P(2) = -7`），与 `external_judge` 的双向传播定义一致。
2. **自身查自身**：孤立顶点 `qs=qt=7` 返回 `rc=1, st=1, val=0`（`Real` 的真零差值），证明「`∅` 不是 `0`」。
3. **不可达**：`qt` 不在 `qs` 无向连通分量内时返回 `rc=1, st=0`（`Empty`），物理 `val` 槽保持哨兵 `3735928559`。
4. **预算耗尽**：小预算 `max_steps=1` 在多步长链上返回 `rc=1, st=2`（`Deferred`），`val` 保持 `3735928559`。
5. **参数域**：
   - 预算参数（op=1 的 `max_steps`、op=2 的 `max_steps`、op=3 的 `max_checks`）只接受**正整数 2 幂** `{1,2,4,...}`；`0, -1, 3, 5, 6, 7, 12, 100` 均返回 `rc=0`。
   - `prune` 仅 `0`（不剪冗余展开，实测某链展开 `edges=6`）和 `1`（剪冗余重展开，同一链 `edges=4`）合法；`-1, 2` 返回 `rc=0`（注意：**参数名虽叫 prune，但一致性校验从不被剪除**，只剪冗余展开）。
   - 顶点坐标 `n`：C ABI 接受非 2 幂正整数（实测 `n=1,3,5,7` 正常返回）；`n=0, -1` 返回 `rc=0`。**`2^k` 是铁砧结构域与预算判据，不是 C ABI `n` 参数的限制**。
6. **FFI 物理槽契约（`untouch`）**：
   - `op=1`：`rc=0` 时 `st=-777, val=3735928559, aux=-2, rounds=-888, edges=-888`；`rc=1` 时 `st ∈ {0,1,2,3}`，非 `st=1` 时 `val=3735928559`（`st=1` 时若真值恰为 `3735928559` 也合法），`rounds/edges >= 0`。
   - `op=2`：`rc=0` 时 `st=-777, cnt=-777, aux=-2, rounds=-888`；`rc=1` 时若非 `st=1` 则 `cnt=0` 且无 `pairs`；`st=1` 时 `0 <= cnt <= n` 且 `pairs` 顶点严格升序不重复、在 `0..n` 内。
   - `op=3`：`rc=0` 时 `st=-777, cnt=-777, aux=-2`；`rc=1` 时若 `st=3` 则 `cnt >= 1` 且 `ixs` 为互不相同的 `0..m-1` 下标；若非 `st=3`（`st ∈ {0, 2}`）则 `cnt=0` 且无 `ixs`。
7. **`snapshot` 与 `conflict-core` 的特殊边界**：
   - `snapshot` 的 `st=2`（预算耗尽）时 `cnt=0` 且无 `pairs`；`st=3`（Fail 分支）时 `aux` 按 C ABI 原值保留（如边权 `i64::MAX - 1` 长链累加触发 `i64` 溢出样本返回 `aux=-99`，其他冲突异常样本可返回对应顶点号如 `aux=1,2`，均如实入账）（且对应物理未写槽位不动）。
   - `conflict-core` 能找到冲突核时返回 **`rc=1, st=3`**，`cnt` 为核边数，`ixs` 为原输入边 0 基下标；未找到冲突核时 `st=0, cnt=0`。原生边界测试（`L11`）实证：非零权自环 `(0,0,5)` 核为 `ixs=0`；零权自环 `(0,0,0)` 返回 `st=0`（不矛盾）；平行边 `(0->1 w=5, 0->1 w=9)` 构成 2-环，核为 `ixs=0,1`。
   - **为什么 REPL 测不到自环与平行边**：REPL 的旧指令 `add u v w` 自身就拒绝自环、拒绝同 `(u,v)` 重复边、限制顶点在铁砧 `node_slots=8` 范围内；所以经 REPL `add` 构造的图恒为无自环、无平行边的简单有向图。自环、平行边、`n≠8` 等 C ABI 原生能力全部由 `r4_harness raw-boundary` 直接调用 C ABI 覆盖（`L11`）。

---

## 11. 历史跨代契约演进勘误（R1/R2/R3 原件零篡改原则下的诚实交代）

### 11.1 跨代契约冲突的事实

R1 的脚本不引用 `o-forge.rs`。但 R2 与 R3 的验收脚本把当时的铁砧宿主整文件 `src\bin\o-forge.rs` 的 SHA256 钉死为常量 `72CCA5012194E06F0FA36CA8279F5F9BCE8C4849B812EC1EEEE07C96439C25E7`，并在 **`L02`、`L07`、`L28`** 三个门内将该整文件哈希断言与「`external_judge` 裁判函数逐字哈希 `39C55872…` / 宿主行为正确」等子句用逻辑与（`-and`）合取在同一行。

本任务用户明确要求在 REPL 中新增真指令，因此 **`src\bin\o-forge.rs` 必然发生合法演进，整文件 SHA 不再等于 `72CCA501…`**。若为了满足旧哈希而偷偷篡改 R2/R3 历史脚本（把钉值改掉再谎称原件通过），就违背了历史账本不可篡改的铁律。

### 11.2 三层诚实回归证据（由 `L27`–`L29` 现场实跑产生，不靠预存日志）

1. **第一层：R1 原件原样直跑**（`L27`）：`test-r1-boundary.ps1` 原件字节未动，在 R4 工作树直接运行，结果 `14 PASS / 0 FAIL`、退出码 `0`。
2. **第二层：R2/R3 原件原样直跑留证**（`L28`）：`test-r2-boundary.ps1` 与 `test-r3-boundary.ps1` **原件字节完全不动**地现场运行：
   - 两者均为 **`PASS = 29`、`FAIL` 门号集合精确等于 `{2, 7, 28}`（即 `{L02, L07, L28}`）**；
   - 日志中显示这两份脚本的裁判函数抽取哈希本身**仍为 `39C55872BEED…`（未变）**，其 65,536 语料对拍、性能压测等其余 29 门全部通过；
   - 脚本硬断言「行首 FAIL 门号集合精确等于 `{2,7,28}`，绝不多一个也不少一个」——若除整文件 SHA 外任何真实逻辑退化，门号集合立刻改变，`L28` 当场转 FAIL。这比口头解释「只有哈希变了」严格得多。
3. **第三层：R2/R3 宿主适配临时副本全绿复跑 + 机械可逆审计**（`L29`）：
   - 历史原件永不修改。在 `bench\R4_after\host_adapted\` 下生成临时副本 `test-r2-host-adapted.ps1`、`test-r3-host-adapted.ps1`，**只改三处字符串**：
     1. `$Root = Split-Path -Parent $MyInvocation.MyCommand.Path` → 固定 `$Root = 'F:\O\zeno-tortoise'`（各 1 处）；
     2. `$evidenceDir = ...` → 重定向到 `bench\R4_after\r2_evidence` 与 `bench\R4_after\r3_evidence`（各 1 处，**绝不覆盖已交付的 `bench\R2_after` 与 `bench\R3_after` 历史证据目录**）；
     3. 旧整文件哈希 `'72CCA501…'` → 当前 R4 `src\bin\o-forge.rs` 的实际 SHA256（R2 中出现 **3** 次、R3 中出现 **4** 次，脚本硬断言命中次数恰为 3 与 4）。
   - **机械可逆审计**：脚本对生成后的临时副本执行这三处字符串的逆向替换，断言还原后的字符串与历史原件**逐字符全等**（`Reversible = True`）——从代码层面证明适配副本除了这三处声明外，与原件一字不差！
   - 副本只跑**主 32 门**（不带 `-Full`，因为 R3 `-Full` 的 F01/F07 会回头调用钉死旧哈希的 R2/R3 原件，那属于已被 `L28` 如实揭示的跨代契约现象，不在适配副本职责内）。
   - 主 32 门实测结果：R2 适配 `32 PASS / 0 FAIL / exit 0`，R3 适配 `32 PASS / 0 FAIL / exit 0`，且历史脚本与历史账本原件 SHA 在跑后再次核验未变。
4. **第四层：R4 宿主改动自身的「纯插入可逆证明」**（`L02`）：
   - 用纯插入序列对齐算法找出当前 `o-forge.rs` 相对 `bench\R4_before\o-forge.rs.r3` 的全部插入段（断言恰为 **4 段**：R4 宿主模块、help 6 行追加、`let mut r4` 局部变量声明、6 个 `match` 分支）。
   - 将这 4 段插入逆向剥离后拼接其余骨架，断言得到的字符串与 `o-forge.rs.r3` **逐字符全等**，且 UTF-8 编码后的 SHA256 **精确等于 `72CCA5012194E06F0FA36CA8279F5F9BCE8C4849B812EC1EEEE07C96439C25E7`**。这证明 R4 对 `o-forge.rs` 的全部改动严格限制在授权纯插入范围内，未删改任何一行旧代码。

---

## 12. 开发过程真实失败与修正勘误（不藏丑、如实记）

本轮工程在 R4 开发中真实踩过并修复了以下问题，全部有日志或编译记录可查。保留它们是为了说明验收门为什么长成现在这样：

| # | 真实发生的失败现象 | 根因诊断 | 最终修正与固化防线 |
| --- | --- | --- | --- |
| E1 | 首次补丁脚本在 parse 阶段直接报错，未执行 | 在 PowerShell 双引号字符串里写 `\"` 当作转义双引号（PowerShell 转义符是反引号 `` ` ``） | 改用 UTF-8 BOM `.ps1` 文件 + 单引号 here-string `@'...'@`；所有交付 `.ps1` 生成后强制 `[Parser]::ParseFile` 检查 `$errs.Count -eq 0` |
| E2 | 往 REPL 管道输入命令却直接跑完 B01–B16 自检退出，以为 REPL 坏了 | `o-forge.exe` 无参运行是跑自检批次，不是进交互模式 | 进 REPL 必须传 `repl` 参数（`o-forge.exe repl`）；无参自检另行在隔离目录验证通过 |
| E3 | 对拍器 `compare` 解析不到 REPL 的 `CABI` 行 | 管道输入不回显，提示符 `O> ` 粘在输出首行（`O> CABI ...`），正则 `^CABI` 失配 | `Get-CabiLinesFromRepl` 循环剥掉行首 `O> ` 再判前缀；HOLD 行明确不以 `CABI` 开头 |
| E4 | 用 `del u v` 删边导致图没清空 | 旧指令 `del <边号>` 按 **0 基边下标**删除；初始边为 `0:1:3`、`2:3:5` | 脚本统一连续 `del 0` `del 0` 清空铁砧再 `add`，并在 L08/L18/L19 等场景明确按此构造 |
| E5 | 1024 全量对拍时后 675 笔全变成 HOLD，只收到 349 行 `CABI` | 默认池最初定为 `4096`，1024 笔推理扣费使池余额触及底线 `reserve=256` 后大量触发 `reserve_floor` 门前挂起 | 默认池升为 `65536 (2^16)`；`r4_harness gen` 内置同款模拟状态机（`sim_pool, sim_streak`），预测下一条会门前挂起时自动先插入一条真实 `rent-reset` 指令（落 `cfg` 行可重放），保证 1024 对拍批次 **1024/1024 全部真实 `exec=1`**；熔断与底线挂起放到 L18–L20 专门门测试 |
| E6 | 两个开发探针后台任务卡死不退 | ① 探针参数负索引解析 `usize` panic 导致子进程异常退出/管道阻塞；② 把含非零权和矛盾环的图直接喂给 `external_judge`，其 `while changed` 在判矛盾前无限绕环扩张集合永不退出（见 §9） | 所有探针以 `TaskStop` 终止并核查进程清零；正式测试所有外部进程统一使用 `Invoke-Proc` 异步双管道读取 + 超时 `Kill`；`L25` 严格用 BFS 预筛无矛盾分量后才喂裁判 |
| E7 | FFI 物理槽加固第一版上线后可能误杀 `rc=0` 负向账本 | 第一版不区分 `rc`，笼统要求 `rounds/edges >= 0`，而 FFI 契约规定 `rc=0` 时 `rounds=-888` 是合法物理哨兵；且修正代码里多写了一行 `let _ = is_canon_i64(&rounds_s)?;` 对返回 `Option` 的函数用 `?` 触发 E0277 编译错误 | 按 `rc==0` 与 `rc!=0` 分支精确实现物理槽契约（§10.6），删掉多余的 `?` 行；编译后用真实 1024 混合账本（含 487 条 `Fail`/`rc=0` 负哨兵记录）回归确认 `verify` 与 `verify-fast` 均 100% 通过 |
| E8 | 纯 PS 复验器初版 FNV hex 多一位 0、`end_last_hash` 校验报格式错 | ① .NET `BigInteger.ToString("x")` 对首位 ≥8 的正数按补码规则补前导 `0`（17 位）；② 手写 `Substring(15)` 数错前缀长度（`"end_last_hash "` 实为 14 字符） | 统一用 `([uint64]$h).ToString("x16")`（无符号格式化恒 16 位）并用 `FNV("")` 已知向量自检；全部 `Substring` 改为 `.Substring("前缀".Length)` 消除手数偏移；三方汇总串实测逐字节全等 |
| E9 | 新脚本拼装时因切片截断了 L31 的 `Check` 行且 here-string 拼接粘连了 `Check` | PowerShell here-string 定界符 `@` 前不留换行时文本末尾无 `\n`，以及切片区间包含了下一语句 | 拼装后强制 AST 语法检查（`Parse errors = 0`）与 32 个字面门名正则提取检查（恰 32 个、顺序 1..32），未过不启动正式验收 |
| E10 | 首轮正式全量验收 32 门实跑出 23 PASS / 9 FAIL（exit 1，日志 `test-r4-run2.log`）；底层 REPL 与 C ABI 一致性、账本复验、四态扣费本身均已由 PASS 门证明正常 | 9 门 FAIL 全部源于测试脚本断言/工具函数与真实契约的偏差：① `Get-CabiLinesFromRepl` 末尾 `return ,$arr` 的逗号产生嵌套数组致外层 `Count=1`（波及 L19/L23）；② `scale 2` 除末尾三项墙钟外还有 `无碰撞，N µs` 墙钟未归一化（L06）；③ L17 误断言 `op=2` 且 `st=3` 时 `aux` 恒 `-99`，实测冲突顶点号 `aux=1/2`（44 笔）；④ `cfg` 事件行占 `seq` 但不是 `rec` 导致 L20 误期 5 条 `rec`（实为 3 条，`exec=[0,1,0]`）；⑤ 管道单元素解包成 `string` 后用 `[0]` 取到首字符 `[char]` 再调 `Substring` 抛异常（L25/L26）；⑥ `external_judge` 真实签名为 `(n, &edges, qs, qt)` 返回元组 `(OStatus, Option<i64>)` 且非 `pub`，须模块内 `pub_judge` 包装、`n` 取 `grf` 的 `n=` 字段（L25）；⑦ L26 反证改靠前 `rec` 指未来 `gid` 触发账本历史因果律先被格式拒，改为因果内改指已出现的同 `m` 不同边内容 `gid`（实测 `verify-fast` 过而 `verify` 拒）；⑧ L30 找带引号 `"n/a"` 而宿主段实写 `val=n/a` 占位；⑨ L31 `Start-Job` 未设 `cwd` 致 4 本账本落仓库根目录（事后对这 4 本跑 `verify` 实测全部 exit 0，已清理孤儿文件）（L31） | 仅修改 `test-r4-boundary.ps1` 对应断言与工具函数，Haskell 模块、C ABI、桥、裁判与 `o-forge.rs` 生产逻辑零字节改动；第二轮 32/32 全绿（`test-r4-run3.log`），回填本账本定稿后做最终组合复跑 |

---

## 13. 未测量 / 不适用（`n/a`）清单（8 = 2³ 项）

> 纪律：凡本阶段未测量、物理上无对应测量槽、或按契约不属于该态的量，一律显式标 `n/a`（或协议为列表定义的空列表 `payload=-`），**绝不填 `0` 冒充已测**。

<!-- NA_LIST_START -->
| NA1 | 推理前池余额 / 状态增量（`exec=0` 门前挂起记录） | 未调用 C ABI，没有物理测量结果：`val/aux/rounds/edges/cnt` 在账本中一律写 `n/a`，不以 0 冒充「测得值为 0」 |
| NA2 | 推理耗时（`exec=0` 门前挂起记录） | 门前挂起未启动计时与 FFI 调用，物理无耗时测量值：`elapsed_us` 写 `n/a`（不写 `0µs` 假装瞬间完成） |
| NA3 | 第二证标志（`exec=0` 门前挂起记录） | 未执行推理，无第二证验证活动：`dual_ok` 写 `n/a`（不写 `0` 冒充「第二证失败」，也不写 `1` 冒充「验证通过」） |
| NA4 | `op=1 converge` 的 `cnt` 与 `payload` 列 | C ABI op=1 不输出元素计数与列表负载，协议规定列恒为 `cnt=n/a, payload=-`（`n/a` 表示无槽，`-` 表示协议空负载） |
| NA5 | `op=2 snapshot` 的 `val` 与 `edges` 列 | C ABI op=2 不返回单点 `val` 或传播边数统计 `edges`（结果在 `pairs` 与 `cnt/rounds/aux`），对应列恒写 `n/a` |
| NA6 | `op=3 conflict-core` 的 `val / rounds / edges` 列 | C ABI op=3 物理结果在 `ixs/cnt/aux` 中，`val/rounds/edges` 无对应写入语义，账本列恒写 `n/a` |
| NA7 | C ABI `rc=0` 或 `st≠1` 时的 `op=1` 真值解 | C ABI 未交付有效真值（保持物理哨兵 `3735928559` 或 `st=-777`）：账本按物理原值记录哨兵并在说明中声明其为哨兵，不以 0 冒充差值解 |
| NA8 | 与密码学 LWE/SVP 的定量归约复杂度界、LWE 噪声分布参数 | 本模型为精确整数差值约束系统，未做也不声称做密码学归约证明与统计噪声参数测量：相关理论等价证明状态显式记为 `n/a`（见 §2.2） |
<!-- NA_LIST_END -->

---

## 14. 保留位契约（4 = 2² 个保留位，结构基准 4 = 2² 双轴四分）

> 保留位遵循「坐标、预言、校验」三段与 `Where / What / If / How` 完整四问结构，坐标取双轴四分正交格 `(0,0), (0,1), (1,0), (1,1)`。

<!-- RESERVE_SLOTS_START -->
| RS1 | 坐标 `(0,0)`（低轴 0 × 低轴 0：执行轴未执行 × 结果轴确定性排斥） | **坐标**：推理池连续未收敛计数 `streak_b >= 4`，或底线余量不足 `pool_b - quoted < reserve_min` 的门前准入层。**预言**：REPL 输出以 `HOLD` 开头且不含 `CABI` 行，账本落 `exec=0, bill_st=Deferred, paid=0`，测量列全部 `n/a`。**校验**：Where 在宿主 REPL 分支与门前准入判断；What 为熔断/底线拦截且不调用子进程桥；If 若发现 `exec=0` 却出现 `CABI` 行或 `paid != 0`；How 由 `L19`、`L20` 及三方复验器直接判门失败（FAIL）。 |
| RS2 | 坐标 `(0,1)`（低轴 0 × 高轴 1：执行轴未执行 × 结果轴状态改写事件） | **坐标**：`rent-config <pool> <reserve>`（`0 <= reserve <= pool`）与 `rent-reset` 指令配置写入层。**预言**：向账本追加一条 `cfg seq=... pool=... reserve=...` 行，重放后 `pool_left=pool, reserve_min=reserve, streak=0`，后续挂起请求恢复 `exec=1` 并正常调用 C ABI。**校验**：Where 在 `R4HostState` 的 `rent-config`/`rent-reset` 分支与重放器 `cfg` 分支；What 为池额度与熔断状态重置；If 非法配置（负池或 `pool<reserve`）写入账本或改动池；How 由 `L19`（恢复执行）和 `L21`（非法配置零副作用）双门核验。 |
| RS3 | 坐标 `(1,0)`（高轴 0 × 低轴 1：执行轴已执行 × 结果轴未收敛预算态） | **坐标**：已调用 C ABI（`exec=1`）且返回 `infer_st=2`（预算未摊尽 Deferred）的推理结算层。**预言**：账本记录 `rc=1, infer_st=2, bill_st=Deferred, paid=0`，`pool_a = pool_b`（分文不扣），`streak_a = streak_b + 1`。**校验**：Where 在 `bill_status_of` 映射与扣费结算式；What 为 Deferred 免费但累计连续未收敛计数；If 出现任何 `bill_st=Deferred` 而 `paid != 0`；How 由 `L16`、`L18` 逐行扫描与三个独立复验器强制状态机拒绝。 |
| RS4 | 坐标 `(1,1)`（高轴 0 × 高轴 1：执行轴已执行 × 结果轴确定性交付态） | **坐标**：已调用 C ABI 且交付主结果的记录层（`op=1 st=1` Real 真值、`op=1 st=0` Empty 空结论、`op=2 st=1` 快照、`op=3 st=3` 交付冲突核、`op=3 st=0` 确认无核，以及域外/矛盾 `Fail` 落账）。**预言**：账本保留 C ABI 原码 `infer_st`，计费 `bill_st` 按 §6.3 表映射，`paid = quoted > 0`，`pool_a = pool_b - paid >= reserve_min`，`streak_a = 0`。**校验**：Where 在 `exec=1` 结果列与扣费槽；What 为按实际交付结算租金并保留物理原码；If 非 Deferred 的 `paid` 不等于 `quoted` 或把 `op=3 st=3` 误记为非 `Real` 少扣费；How 由 `L16`、`L17` 与 `verify`（重调 C ABI + 第二证）交叉核验。 |
<!-- RESERVE_SLOTS_END -->

---

## 15. 约束表 ↔ 检验点严格 1:1（`RC01..RC32` ↔ `L01..L32`，主硬门 32 = 2^5）

> 下表标记区仅含 32 行纯数据（表头放在标记区外），供 `L32` 以行首简单正则抽取并与 `test-r4-boundary.ps1` 源码中 32 个字面 `Check` 门名双向逐行比对，禁止增删顺序错位。

| 约束编号 | 检验点门名 | 硬判据正文 |
| --- | --- | --- |
<!-- RC_TABLE_START -->
| RC01 | L01_build_and_zero_warnings | 离线 cargo --offline 编 o-forge 与 rustc --edition=2021 -O -D warnings 编 r4_infer_cli/r4_harness：退出码全 0 且警告行计数=0 |
| RC02 | L02_judge_verbatim_and_reversible_insert_proof | o-forge.rs 第 367..433 行 external_judge 抽取 LF 拼接 SHA256=39C55872…；相对 R3 备份纯插入段恰 4 段，机械剥离后全文与 R3 逐字全等且 SHA=72CCA501… |
| RC03 | L03_link_isolation_single_rts | objdump -p：o-forge.exe 导入 Haskell DLL 恰 1 个 oforge_haskell.dll（无 omodel_haskell.dll）；r4_infer_cli.exe 静态导入 Haskell DLL 数=0 |
| RC04 | L04_frozen_core_files_and_scripts_pins | pins_before.json 共 22 键，除 src\bin\o-forge.rs 外 21/21 项 SHA256 全等；bench\R4_before\o-forge.rs.r3 仍为 72CCA501… |
| RC05 | L05_repl_help_and_new_commands_registered | 隔离环境 PATH=C:\Windows\System32 跑 help：退出码 0，原 22 条旧指令帮助行全保留（quit 行索引 29），6 个新指令条目齐全 |
| RC06 | L06_legacy_repl_commands_byte_identical_to_r3 | R3 基线与 R4 二进制跑覆盖全部旧指令序列：确定性旧指令剔除且仅剔除 6 行新 help 后 stdout 零容差逐字节全等；scale 2 打印真实墙钟 µs（两次运行天然不同），单列屏蔽 µs 数字后结构串逐字节全等；export SHA 全等、零 r4 账本产生 |
| RC07 | L07_r4_module_isolation_and_old_pool_untouched | ForgeAnvil 结构体与 impl 块机械抽取与 R3 逐字全等；跑 25 笔 R4 推理前后 selfish 输出逐字不变（旧自保池 pool_left=256, spent_total=0） |
| RC08 | L08_three_new_commands_smoke_and_triple_match | 6 个定向场景（Real/跨分量 Empty/ms=1 Deferred/三角冲突核/快照/prune=2 域外）：REPL 的 CABI 行与桥 exec 首行 6/6 逐字节全等 |
| RC09 | L09_repl_cabi_1024_byte_exact | 1024=2^10 全执行对拍：REPL CABI 行与直调 C ABI 期望 byte_exact=1、concat_fnv 与 gen 一致、1024 笔全 exec=1、bill_st 与 meta.tsv 1024/1024 一致 |
| RC10 | L10_bridge_cross_512_byte_exact | cross-bridge 512 例直调 C ABI vs 桥子进程 byte_exact=512、dual_ok_all=1 |
| RC11 | L11_cabi_native_unexpressible_boundaries | C ABI 原生 REPL 不可表达边界 11 项直测 checks_failed=0（自环核、零权自环、平行边 2-环、n 域、rc=0 哨兵、i64 溢出 aux=-99） |
| RC12 | L12_ledger_format_and_independent_ps_verify | L09 账本字节规范（无 BOM/全 LF/无空行/尾 LF）：纯 PS Invoke-R4PsVerify、verify-fast、verify 三方汇总串逐字节全等且 end_fnv 与 PS BigInteger 计算一致 |
| RC13 | L13_ledger_tamper_matrix_10x3_all_rejected | 10 种字节篡改 × 3 复验器（PS / verify-fast / verify）= 30 次全部非零退出且 Rust 端输出 R4LEDGER_FAIL |
| RC14 | L14_rehashed_attack_semantic_firewall | rehash-file 构造全链自洽攻击：攻击 A（池账不平）被三方拒；攻击 B（Real 真值 val+1 后链哈希自洽）verify-fast 如实记录通过而 verify 重调 C ABI 硬拒 |
| RC15 | L15_ledger_relocation_and_path_safety | 账本复制改名迁移后复验结果不变（不绑路径）；rledger save 拒 ..\\、a/b、a\\b、85 字节超长名，拒后只保留原合法账本且正常账本仍可复验 |
| RC16 | L16_four_billing_states_present_and_paid_rules | L09 账本 Real/Empty/Fail/Deferred 四态计数均 >0；bill_st=Deferred⇔paid=0，非 Deferred 实执 paid=quoted>0 且 pool_a=pool_b-paid（违规 0） |
| RC17 | L17_abi_raw_code_preserved_and_na_slots_exact | infer_st 保留 C ABI 原码不改写（op=3 st=3 配 bill_st=Real 实测 49 笔）、bill_st 四态映射与宿主 r4_bill_status 1024/1024 零错位、bill_st=Deferred⇔paid=0、op=1 cnt=n/a 且非 st=1 时 val=3735928559、op=2 val/edges 与 op=3 val/rounds/edges 严格 n/a 且 op=3 prune=-1、op=2 的 st=3 aux 按 ABI 原值保留不强绑 -99（全部违规 0） |
| RC18 | L18_deferred_executed_unpaid_and_streak_accumulate | 长链 4 连 ms=1：全 exec=1, infer_st=2, bill_st=Deferred, paid=0，streak_a=1,2,3,4，池余额不变，PS 复验通过 |
| RC19 | L19_circuit_breaker_holds_no_dll_and_reset_recovers | 4 连 Deferred 后第 5–7 笔三指令全部 HOLD reason=circuit_breaker（零 CABI 输出），账本 exec=0 且槽位 n/a；rent-config 8192 128 与 rent-reset 后恢复 CABI Real |
| RC20 | L20_reserve_floor_inequality_exact | pool=256,reserve=256 全挂；pool=280,quoted=4 时 reserve=276 放行、reserve=277 以 reason=reserve_floor 挂起，exec 序列精确 [0,1,0] |
| RC21 | L21_invalid_syntax_and_bad_config_no_side_effect | 9 类非法语法/配置（非整数、参数个数错、负池、池小于底线）：无账本目录零文件生成；已有账本在坏输入前后推理池三元组 pool/reserve/streak 完全不变 |
| RC22 | L22_lazy_ledger_creation_only_on_r4_activity | 全新目录只跑旧指令零 .oledger；第 1 条 converge 自动生成 r4_infer_<pid>.oledger 且 verify 全量通过 |
| RC23 | L23_power_of_two_budget_domain_via_cabi | 正 2 幂 {1..128}×3 指令共 24 个 rc=1；非 2 幂/非正 {0,-1,3,5,6,7,12,100}×3 共 24 个 rc=0（exec=1 落 Fail）；prune 0/1 收、-1/2 拒；账本复验通过 |
| RC24 | L24_elapsed_us_real_only_when_executed | exec=1 的 elapsed_us 全为正整数规范十进制、distinct 值 ≥2 且 dual_ok=1；exec=0 的 elapsed_us/dual_ok 严格 n/a |
| RC25 | L25_external_judge_cross_on_consistent_component | include! 嵌入 bench\r3_judge_verbatim.rs 原字节（模块内 pub_judge 包装调用私有 external_judge）编译独立裁判子进程（Invoke-Proc 30s 超时 Kill）：≥250 条（定稿实测 273 条）经无向 BFS 预检无矛盾环的 op=1 非 Deferred（infer_st∈{0,1}）样本（n 取 grf 行 n= 字段），st=1 真值与 st=0 Empty 输出与 external_judge 逐字节全等（定稿 273/273） |
| RC26 | L26_graph_snapshot_immutability_and_gid_binding | 历史 grf 图块只增不改，各 rec 的 gid 与 m 与快照一致（不同 gid ≥3）；反证：改历史 rec 的 gid 为同 m 新图并 rehash 后 verify-fast 过、verify 必拒 |
| RC27 | L27_r1_original_14_gates_unchanged_pass | 原样跑 test-r1-boundary.ps1 原件：退出码 0，行首 PASS=14，行首 FAIL=0 |
| RC28 | L28_r2_r3_original_only_whole_file_sha_clauses_fail | 原样跑 R2/R3 原件：各 PASS=29，FAIL 门号集合精确 {2,7,28}，且日志含裁判哈希 39C55872（证明唯一失败子句为钉死的 o-forge.rs 整文件 SHA） |
| RC29 | L29_r2_r3_host_adapted_32_gates_all_green | 生成 R2/R3 宿主适配副本（机械逆向替换审计还原=原件：仅改 $Root、$evidenceDir 与 3/4 处旧 SHA 字符串）：串行跑主 32 门均 PASS=32 FAIL=0 exit=0，原件哈希不变 |
| RC30 | L30_source_no_float_no_python_no_probability | R4 宿主插入段、桥、对拍器非注释代码无 f32/f64、无 Python 调用、无 softmax/logits/probability/概率 术语，且宿主非注释代码含 val=n/a 无槽占位、桥代码含 n/a 落账逻辑 |
| RC31 | L31_multiprocess_isolated_ledgers_concurrent_safe | 4 个 Start-Job 内显式 Set-Location 到各自隔离目录真正同时并行跑 4 个 o-forge.exe repl（各 24 笔混合指令）：全正常退出（exit=0）、各隔离目录共落 4 个 r4_infer_<pid>.oledger、PS 与 verify 逐本复验全过、零临时文件残留 |
| RC32 | L32_ledger_1to1_na8_reserve4_and_final_freeze | L32 进入时前 31 个 lSeq 恰为 1..31；脚本源码抽取 32 个 Check 字面门名与账本标记内 RC 表右列逐行 1:1；NA_LIST 恰 8 项；RESERVE_SLOTS 恰 4 项含四坐标、坐标/预言/校验与 Where/What/If/How；终态 21 钉值、model.o 与链接隔离未变 |
<!-- RC_TABLE_END -->

---

## 16. 冻结钉值文件清单与运行证据位置

- 冻结钉值基线：`bench\R4_before\pins_before.json`（共 22 个键，其中 21 个冻结钉值键，另 1 个为授权演进的 `src\bin\o-forge.rs`）。除 `src\bin\o-forge.rs` 由 `L02` 构造性纯插入证明接管外，其余 **21 个文件**（`OModel.hs`、`OConverge.hs`、`OInfer.hs`、`OForgeEngine.hs`、`src\bin\omodel.rs`、`model.o`、`Cargo.toml`、`build.rs`、`today_bridge.oledger`、`test-r1/r2/r3-boundary.ps1` 原件、R1/R2/R3 历史账本原件、`bench\r1/r2/r3_diff_harness.rs` 等）在 `L04` 与 `L32` 首尾两次核验 SHA256 完全不变。
- `omodel_haskell.dll`（`build\` 与 `target\release\` 相同）SHA256 = `027650997D1C0D72D8BADAF9676BAB6D2BB44B35945087905F70F985C695F370`，未重新编译 Haskell 库（`OModel.hs / OConverge.hs / OInfer.hs` 字节未动）。
- R4 运行证据目录：`bench\R4_after\`（隔离测试目录 `iso\`、1024 对拍主账本 `iso\l09_repl\r4harness.oledger`、直调对拍器产物 `harness_main\`、R2/R3 原件直跑与宿主适配副本运行日志 `verify_*.log`、宿主适配证据子目录 `r2_evidence`/`r3_evidence`）。
- R4 新增源码与脚本（4 件全新交付物）：
  1. `docs\O-Forge_R4边界契约账本.md`（本文件）
  2. `test-r4-boundary.ps1`（含纯 PowerShell 独立 FNV-1a 与状态机复验器 `Invoke-R4PsVerify`）
  3. `bench\r4_harness.rs`（独立对拍器：直调 C ABI 期望串生成、REPL 输出逐字节比对、桥三方交叉、C ABI 原生边界）
  4. `bench\r4_infer_cli.rs`（R4 推理桥 + 双模式独立复验器 `verify`/`verify-fast` + `rehash-file` 测试工具）
- 既有文件修改（不单独作为新产物重复交付）：`src\bin\o-forge.rs`（仅 4 处纯插入）、`README.md`（追加第十二节说明 R4 用法与契约）。
