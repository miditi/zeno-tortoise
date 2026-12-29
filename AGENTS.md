# AGENTS.md —— O 模型（zeno-tortoise / O-Forge）仓库接手指南

> **致下一位接手的 AI（Claude Code / Cursor / Codex / 豆包等）**：
> 这个文件会在你打开本仓库时被优先加载。请先通读本文件再动手，**不要一上来就改源码或重跑拼装脚本**——仓库里有若干「看起来能优化、一动就炸」的冻结契约和哈希钉值。
> 作者（项目所有者）习惯中文交流，不喜欢 Python 和 C++，偏好 Rust；对「模型」的定义是**确定性关系推演引擎**，严禁用概率语言模型（预测下一个字 / softmax 采样 / 统计语言模型）的话术来定义它。
>
> **AI 直调之手（omodel-hand，2026-12-29 增补）**：仓库新增 `hand\omodel-hand.exe`（Rust 零外部 crate，JSON 进出），让接手 AI 直接调用 R4 推演、包自检、判据门与带 DLL 验账；默认只读使用 `dist\OModel-R4-portable`，不改任何冻结钉值。用法见 `hand\README.md`；重建 `hand\build.ps1`；自测 `hand\test-hand.ps1`（8=2^3 门，PowerShell 7 与 5.1 均实测通过）。

---

## 第零节指针：L0 / R0 地基声明与接手认知门（全文定义体在本地包内，此处只给指针与一句话）

- **指针**：`dist/OModel-R4-portable/00_第零条声明.md`（便携 zip 包内根目录同名文件）。**一句话定义**：L0 为「坐标先于逻辑」（整数域、`model.o` 基准、正 `2^k` 预算先于一切规则生长），R0 为「现实先于结论」（任何结论须经 R1 实调 `exec=1`、R2 第二证 `dual_ok=1`、R3 `verify` 带 DLL 重算撞现实）；文件内含 L/R 对照表、4 条不互冒充红线、命名空间消歧与 R5 `NR5-01..04` 四格保留位三段（R5 代码实现与性能实测仍为 `n/a`）。
- **指针**：`dist/OModel-R4-portable/Gate0_接手认知验收.ps1`（配套题干 `gate0_questions.json`）。**一句话定义**：机器自检 `PASS=8 FAIL=0` 只证明机器能转；任何接手 AI 必须通过 Gate 0（8 道行为预言题现场实跑撞现实比对 + 4 槽非照抄原创自述），拿到 `GATE0_HANDOVER_OK` 才算完成接手，并产出 `gate0_verdict.json` 供用户审计。
- **指针**：`dist/OModel-R4-portable/理解验收.ps1`。**一句话定义**：与 `一键自检.ps1`（字节回归）并列的「模型判据门」，用脚本内纯整数 BFS 独立裁判现场出题验变形（换皮、断链/冲突 1-极小、账本逃逸与 `verify` 能力边界、`streak` 阈值与双挂起原因），`4 组 × 4 门 = 16 = 2^4` 门全过输出 `OMODEL_COMPREHENSION_OK`（退出码 `0`），证明模型按判据推演而非背示例；不改模型代码、不影响 21 项冻结钉值。

---
## 0. 用户协作铁律（必须遵守）

1. **结论先行、直接执行**：作者授权「权力完全下放，你认为对就执行」，不要反复问「要不要我做下一步」。但**只执行符合本文件契约的事**。
2. **n/a 纪律**：未测量、未实现的项一律标 `n/a`，**严禁填 0 冒充已测**；模型非 Real 态的物理哨兵（`val=3735928559`、`st=-777`、`rounds/edges=-888`、账本列 `n/a`）不是真实业务值。
3. **结构与账本格式纪律**：
   - 结构划分偏好 `2^k` 完备正交格（`4=2²` 双轴四分、`16=2⁴`、`32=2⁵`），排斥非 2 幂的「三分法」（注意：这与 `max_steps` 预算必须正 2 幂是同一审美观，但**图顶点坐标 `u,v` 与参数 `n` 不需要是 2 的幂**，`0..7` 内任意整数顶点都合法，不要混淆）。
   - 约束表条目与检验点逐行 `1:1`；保留位必须带「坐标、预言、校验」三段。
   - 引用 `#0-010`（基底自私性）时先声明其原域为 **O12 域**（模型活在 C++ 物理世界、类型=土地、编译器=重力、基底自私性）；本项目只做类型/契约跨基底同构迁移，**O12 训练回路未实现（`n/a`）**。
   - 若提到「减法质数」定义域，声明 O 模型自定义域 **`n < 3` 为域外（0/1/2 均拒，故 2 在本域内不算质数）**，与标准数论不同。

---

## 1. 项目一句话现状（截至 2026-12-24）

本仓库 `F:\O\zeno-tortoise` 是「芝诺的龟 → O model → O-Forge（四锤归一）→ Genesis-II → R1/R2/R3/R4」连续迭代的代码库。

- **已完成并验收闭环**：R1（`deriveDiffPure` 差值优化）、R2（不动点收敛 `OConverge`）、R3（相对势快照与 1-极小冲突核 `OInfer`）、**R4（RR3-01：REPL 推理真指令、`.oledger` 双证账本、四态租金与 `streak>=4` 门前 HOLD 熔断）**。
- **R4 正式验收结果**：`test-r4-boundary.ps1` 在干净无负载环境下跑出 **`PASS=32 FAIL=0`，退出码 `0`**（日志 `bench\R4_after\test-r4-final2.log`，总耗时约 703 秒；交付账本 `docs\O-Forge_R4边界契约账本.md`）。
- **R5（势能释放：自动升幂/冲突投影重收敛）尚未立项写代码（状态 `n/a`）**：目前代码里只有 `streak>=4` 的 `HOLD` 熔断与手动 `rent-reset` / `rent-config` 复位。用户明确表示此前 R5 2×2 讨论「仅供参考」，**未经用户明确立项指令不要去写 R5 代码**。
- 外部组件审计结论（供后续对话对齐，不要推翻重来）：OccamLLM 的 router 与 MLP 回归是浮点概率的、不能进本模型（只能借「离散算子插槽」壳形状）；LLaMA Pro 块扩展需 16×H800×7 天（2830 卡时）且引入浮点主干，与本模型不兼容；DeepSeek Harness/Cordis 是模型外部运行时壳（`Agent = Model + Harness`），不是模型内部插槽的反例。

---

## 2. 只想「使用模型」（最快 30 秒，不用编译）

### 方式一：用已打包好的便携模型包（最干净，推荐）

仓库 `dist\OModel-R4-portable\`（以及同目录压缩包 `dist\OModel-R4-portable.zip`）是**可整包拷走到任何 Win10/11 x64 电脑裸跑的自包含模型包**：
- 包内自带：`o-forge.exe`、`r4_infer_cli.exe`、`r4_harness.exe`、`oforge_haskell.dll`、`omodel_haskell.dll`、`model.o`，以及一键自检脚本 `一键自检.ps1`、客户端函数库 `OModelClient.ps1`、详细手册 `使用与接手指南.md` 和包内 `AGENTS.md`。
- **上手动作**：
  1. 在包目录运行 `pwsh -NoProfile -ExecutionPolicy Bypass -File .\一键自检.ps1`（约 10 秒，应输出 `PASS=8 FAIL=0` 与 `OMODEL_PACKAGE_SELF_CHECK_OK`，exit 0）。
  2. 用 `. .\OModelClient.ps1` 后调用 `Invoke-OModel -Commands @(...) -LedgerName demo.oledger` 向模型发指令，直接拿结构化结果与 `VerifyOk` 账本验真结论。
  3. 细节查阅包内 `使用与接手指南.md` 或包内 `AGENTS.md`。

### 方式二：直接用源码仓库已编译好的二进制 `target\release\`

若 `dist\` 不存在或被清理，直接用 `target\release\`（运行时不需要编译器）：
- `o-forge.exe` 运行时必须能找到同目录的：`oforge_haskell.dll`（静态链接）、`r4_infer_cli.exe`（同目录兄弟子进程推理桥），而 `r4_infer_cli.exe` 调推理时加载**同一个目录**的 `omodel_haskell.dll`（另外根目录要有 `model.o` 初始基准文件；REPL 启动读取 `model.o` 相关配置以当前工作目录或 exe 目录逻辑为准，**最稳妥是开一个独立临时目录，把 `o-forge.exe`、`r4_infer_cli.exe`、`oforge_haskell.dll`、`omodel_haskell.dll` 和 `model.o` 都放进去，在该目录下跑 `.\o-forge.exe repl`**）。
- 重编译以上二进制的方式见第 4 节。

### 核心指令速记（详细契约看 `README.md` §十二 与 `docs\O-Forge_R4边界契约账本.md`）

- 边规则 `add u v w`：`x_v - x_u = w`，顶点 `u,v` 范围 `0..7`（`model.o` 默认 `slots=8`），`u!=v`、`|w|<=1000000`。初始主账自带两条互不相连的边 `#0:(0,1,3)`、`#1:(2,3,5)`；要做干净实验图先 `del 0` `del 0`。
- `del <idx>`：按 **0 基边下标**删边（下标随删除前移，删多个时**从大到小删**）。
- `converge <qs> <qt> <max_steps> [prune]`（op=1）、`snapshot <qs> <max_steps> [prune]`（op=2）、`conflict-core <qs> <max_checks>`（op=3）。预算必须正 2 幂（`1,2,4,8...`），`prune` 取 `0/1`（默认 1）。
- `rledger` / `rledger save <纯文件名.oledger>`（建议显式 save 成固定名，避免猜自动生成的 `r4_infer_<pid>.oledger`）；`rent-config <pool> <reserve>` / `rent-reset`（重置推理池并清 `streak` 解除熔断；绝不动 `selfish` 旧自保池）。
- **会话内存边界（下一个 AI 最易踩的坑）**：`o-forge.exe repl` 每次启动（含每次调用 `Invoke-OModel`）都从只读 `model.o` 重新加载初始两条边；进程内的 `add/del` 改动只在本次进程内存里有效，退出不持久化。跨多次调用保持图：有依赖的指令放**同一次** `Invoke-OModel` 内做完；或调用方脚本持有规则列表、每次先 `del 0` 清初始边再重放 `add`（完整脚本见包内手册「配方 E」）；跨实例迁移关系图用 `export`/`import`。
- 四态 `bill_st` 铁律：**只有 `Deferred` 不扣费（`paid=0`）**；`Empty`（确定的空结论）和 `Fail`（实调的失败/拒绝）都扣费；**`conflict-core` 的 `infer_st=3`（找到核）对应 `bill_st=Real`**，而 `converge` 的 `infer_st=3` 对应 `Fail`。连续 4 次实调 `Deferred` 后触发 `HOLD`（`exec=0`，门前不调 DLL）。
- 验账本：`target\release\r4_infer_cli.exe verify <r4账本> <omodel_haskell.dll绝对路径>`（带 DLL 重算，exit 0 才算真过）与 `verify-fast <r4账本>`（只重放格式与状态机，防不了改值后重算哈希）。
- **两类 `.oledger` 不同格式**：`export` 导出的关系交换账本首行 `OLEDGER 1`（用 `import` 交换，**不能拿 `r4_infer_cli verify` 验它**，会报 `bad magic`）；R4 推理租金账本首行 `OLEDGER-R4 1`（只能用 `r4_infer_cli verify` 验，不能 `import` 进主账）。

---

## 3. 架构地图与不可逾越的工程铁律

### 3.1 四语言职责（`model.o` 驱动四锤归一）

- 唯一人工坐标声明文件：`model.o`（全整数离散：槽位、切分参数、预算、目标、桥、`selfish` 等）。
- 构建期总指挥：`build.rs`（cargo 构建脚本）读取 `model.o`，生成 Idris / Zig / Haskell / Rust 四份代码并调用仓库自带工具链编译、链接与生成校验凭据（`OFORGE_IDRIS_RECEIPT` 等）。
- **Idris2**（`idris\OForgeContract.idr` 等）：编译期契约证明（切口 `1<=d<=N` 等类型级守卫），运行期零子进程。
- **Zig**（`zig\oforge_config.zig` 等）：编译期 `comptime` 参数与 2 幂契约（如 `budget_min1`、`T(n)` 倒计时等）。
- **Haskell**（`haskell\src\OModel.hs`、`OConverge.hs`、`OInfer.hs`、`OForgeEngine.hs` 等）：
  - `OForgeEngine.hs` 等 → 编成 `oforge_haskell.dll`（铁砧逻辑，被 `o-forge.exe` 静态导入）；
  - `OModel.hs / OConverge.hs / OInfer.hs` → 编成 `omodel_haskell.dll`（R1 差值 `om_fe_derive`、R2 收敛与统计、R3 快照与 1-极小冲突核 C ABI 所在地）。
  - 状态码约定：Haskell/C ABI `infer_st` 为 `0=Empty, 1=Real, 2=Deferred, 3=Fail`（冲突核 op=3 特用 `st=3` 表示找到核，见契约账本 §5/§10）；非 Real 不写结果槽（保持 `0xDEADBEEF = 3735928559` 哨兵）。
- **Rust 宿主与裁判**：
  - `src\bin\o-forge.rs`：铁砧 REPL、旧 22 条指令、R4 插入的推理指令状态机/四态租金账本/链哈希 WAL、内嵌 Rust 外部裁判 `external_judge`（约第 367–433 行，`i128` 中间势累加，字节未改）。
  - `bench\r4_infer_cli.rs`：推理桥 + 独立账本复验器（`verify` / `verify-fast` / `rehash-file` / 行协议调用）。在自身子进程内 `LoadLibraryW` 加载 `omodel_haskell.dll`（单 DLL 单 RTS）。
  - `bench\r4_harness.rs`：独立直调 C ABI 对拍器（`gen` / `compare` / `cross-bridge` / `raw-boundary`）。用 `rustc --edition=2021 -O -D warnings` 直接编译，不走 cargo `[[bin]]`。
  - `src\bin\omodel.rs`：O model 独立旧入口（对应 `omodel.exe`）。

### 3.2 单 exe 单 Haskell RTS 铁律（严禁违反）

**绝对不要试图把 `omodel_haskell.dll` 静态链接进 `o-forge.exe`，也不要把两个 Haskell DLL 合并成一个「大一统单 exe」！**
- 每个 Haskell DLL 自带一套 GHC RTS；两个 RTS 静态进同一进程会符号冲突、初始化冲突或状态互相污染。
- 本仓库现行合法架构是**进程隔离**：`o-forge.exe` 只静态链 `oforge_haskell.dll`（测试 `L03` 用 `objdump -p` 审计导入表强制验证这一点），把 `omodel_haskell.dll` 放进同目录的兄弟子进程 `r4_infer_cli.exe` 里跑（`o-forge.rs` 通过 `current_exe()` 找同目录 `r4_infer_cli.exe`）。REPL 与直调 C ABI 1024 例逐字节全等（`L09`）就是在这套隔离结构下达成的。

### 3.3 冻结钉值（21 项字节不动 + `o-forge.rs` 受控演进）

文件 `bench\R4_before\pins_before.json` 记录了 R4 开工前 22 个关键文件的 SHA256：
- **其中 21 个文件在任何后续改动中必须保持字节零改动**（改一个字节都会破坏 `L01/L02/L28` 等契约门）：
  `haskell\src\OInfer.hs`、`haskell\src\OConverge.hs`、`haskell\src\OModel.hs`、`haskell\src\OForgeEngine.hs`、`build.rs`、`Cargo.toml`、`model.o`、`today_bridge.oledger`、`src\bin\omodel.rs`、`test-r1-boundary.ps1`、`test-r2-boundary.ps1`、`test-r3-boundary.ps1`、`bench\r1_diff_harness.rs`、`bench\r2_diff_harness.rs`、`bench\r3_diff_harness.rs`、`bench\r3_judge_verbatim.rs`、`bench\R4_before\o-forge.rs.r3`、`bench\R4_before\iso_r3\o-forge.exe`、`docs\O-Forge_R1边界契约账本.md`、`docs\O-Forge_R2边界契约账本.md`、`docs\O-Forge_R3边界契约账本.md`。
- `model.o` 的 SHA256 钉值：`10F1CF43FDFC831B222AF0577DC24109188C40DACB181A87CAE775B10DFBDC34`（改动 `model.o` 会改变初始坐标/边槽，破坏全套验收；要改配置请另存实验文件或明确走 Genesis-II 繁衍流程并同步恢复）。
- **`src\bin\o-forge.rs` 是唯一允许在 R4 中演进的源文件**，但演进方式受硬约束：
  - 前 433 行与 `external_judge` 函数体**一字节都不能改**（测试 `L02` 抽取 `external_judge` 的哈希钉值为 `39C55872...` 前缀）。
  - R4 代码全部是在 R3 基线副本（`bench\R4_before\o-forge.rs.r3`，SHA `72CCA501...`）的指定锚点处做的**纯插入块**；测试 `L02` 会从当前 `o-forge.rs` 中精确减去 4 段 R4 纯插入块，要求还原结果 SHA256 逐字节等于 `o-forge.rs.r3`（当前合法演进后的整文件 SHA 为 `736F90C7EA2C79C7AF1DADC721B1212B8028EA321D62F58E0801582A87B00257`）。
  - **因此：修改 `o-forge.rs` 时，只能在既有 R4 纯插入块内部改，绝不能动非 R4 锚点区域的任何空格或换行**；否则 `L02` 还原比对立刻失败，而 R2/R3 的旧整文件 SHA 钉死状态也会改变含义。

---

## 4. 从源码编译（Windows，仅开发机需要）

工具链**已内置在仓库 `tools\` 目录下**（Zig 0.17.1、GHC 9.8.4、Idris2 0.8.0、Chez、Rust 1.100.1 的 cargo/rustc、MinGW gcc/ld 全在内，机器上无需另装）。`env.ps1` 优先用 `tools\rust\bin\cargo.exe`，并把 `CARGO_HOME` / `RUSTUP_HOME` 指向 `tools\cargo-home`、`tools\rustup-home`；缺失才退回用户级并黄字告警。集成包边界与 n/a 清单唯一正本：`docs\集成包边界_n_a台账_20261229.md`；腿能力矩阵：`docs\腿能力矩阵_20261229.md`。运行 `.\集成包自检.ps1` 末行 `INTEGRATED_PACKAGE_OK` 才算集成包成立。所有工具路径激活脚本在 `env.ps1`（只改当前会话环境变量，不改系统注册表）。

在仓库根目录用 **PowerShell 7（`pwsh`）** 执行：

```powershell
# 1) 激活本仓库编译环境
. .\env.ps1

# 2) 编译主程序 o-forge（触发 build.rs 四语言构建，链接 oforge_haskell.dll；--offline 禁止联网拉包）
& $env:ZENO_CARGO build --release --offline --bin o-forge

# 3) 编译推理桥+复验器 与 独立对拍器（直接 rustc，需把 MinGW 链接器加进 PATH，env.ps1 已加 GHC 自带 mingw\bin）
rustc --edition=2021 -O -D warnings bench\r4_infer_cli.rs -o target\release\r4_infer_cli.exe
rustc --edition=2021 -O -D warnings bench\r4_harness.rs -o target\release\r4_harness.exe
```

- 若报错缺 `ld`/`gcc`，确认 `. .\env.ps1` 已执行（GHC 自带 `mingw\bin` 已在 `$env:PATH`）；部分手工会话若 MinGW 路径不同，检查 `C:\ProgramData\mingw64\mingw64\bin` 或 `tools\ghc\...\mingw\bin`。
- `omodel_haskell.dll` 由 `build.rs` / 相应脚本在构建阶段生成并放在 `target\release\omodel_haskell.dll`（`test-r4-boundary.ps1` 的 `L01` 会自动确保三个二进制与两个 DLL 就位，重编方式可参考 `test-r4-boundary.ps1` 开头 80 行）。
- 若要全量四语言从零清零重建铁砧（含 Idris/Zig 生成物刷新）：看 `./forge.ps1`（默认主入口为 `o-forge`）。**不要跑 `.\clean.ps1` 清库除非用户明确要求全量重建**（清零重编后需重跑全部负例/历史回归）。

---

## 5. 验收脚本与已知陷阱（血泪经验，务必读完）

### 5.1 正式验收命令

- **R4 正式验收（当前阶段准绳）**：
  ```powershell
  pwsh -NoProfile -ExecutionPolicy Bypass -File .\test-r4-boundary.ps1
  ```
  - 主硬门 `32 = 2^5` 项 `L01..L32`；加 `-Full` 还会附跑 R1 的 6 套重型回归（更久）。
  - 结果日志建议用 `Tee-Object` 存到 `bench\R4_after\` 下新文件（如 `test-r4-<日期>.log`），不要覆盖历史验收证据 `test-r4-final2.log`。
  - 测试脚本会在系统临时目录创建大量隔离副本目录运行（避免污染仓库根目录）。
- 历史阶段套件（各自有冻结契约）：`test-r1-boundary.ps1`、`test-r2-boundary.ps1`、`test-r3-boundary.ps1`、`test-genesis2.ps1`、`test-forge.ps1` 等（原件均为 21 项钉值文件，不可改）。

### 5.2 已知「看起来像失败、实际符合契约」的现象（不要试图去「修」它们！）

1. **跨代 SHA 钉死导致 R2/R3 原件直跑 29/32**：
   - R2、R3 验收脚本原件把 `src\bin\o-forge.rs` 整文件 SHA256 钉死在各自时代的版本（如 R3 版 `72CCA501...`）。R4 合法新增了 REPL 推理指令，整文件哈希变为 `736F90C7...`，因此**直接运行 R2/R3 原件必然各为 `29 PASS / 3 FAIL`，FAIL 门号精确是 `{L02, L07, L28}`**（仅这三门里的整文件 SHA 子句失败，裁判函数哈希 `39C55872...` 本身未变，其余 29 门全过）。
   - **这是设计好的历史不可篡改性，不是代码坏了！** `test-r4-boundary.ps1` 的 `L28/L29` 专门同时验证：① 原件直跑 FAIL 集合精确等于 `{L02,L07,L28}`；② 机械可逆审计的「宿主适配副本」（只改 `$Root`/输出目录/旧 SHA 三处，可 100% 还原原件）跑出 `32/32` 全绿。**千万不要去改 `test-r2-boundary.ps1` 或 `test-r3-boundary.ps1` 原件来让它们变绿**（它们是 21 项冻结钉值成员）。

2. **`test-r4-boundary.ps1` 与旧拼装脚本的覆盖陷阱**：
   - `bench\R4_before\build_r4_test_script.ps1` 是开发早期用来拼装测试脚本的临时工具，**它不认识定稿版 `test-r4-boundary.ps1` 里的多处契约断言修正**（例如 `Get-CabiLinesFromRepl` 嵌套数组修复、`L17` 全量 1024 账本四态与物理槽核对、`L25` 嵌入 `r3_judge_verbatim` 真裁判、`L26` gid 篡改检验、`L30` 标记检查与 `L31` Job 内 `Set-Location` 等）。
   - **若重跑该 builder 直接输出覆盖 `test-r4-boundary.ps1`，会把测试脚本打回早期 `23 PASS / 9 FAIL` 的坏版本！** 如需修改测试脚本，直接改 `test-r4-boundary.ps1` 本身；除非把 builder 同步修好，否则**不要执行 builder 覆盖正式脚本**。
   - 同理 `docs\O-Forge_R4边界契约账本.md` 内有 `RC_TABLE` / `NA_LIST` / `RESERVE_SLOTS` 标记结构，供 `L32` 做 1:1 离线一致性核对——改账本正文可以回填实测数字，**不要破坏这三个标记块结构和逐行 1:1 对应关系**（文件保持 UTF-8 无 BOM、LF 换行）。

3. **全量验收期间严禁外部负载争用（偶发 `L29` 性能门失败的原因）**：
   - 完整跑一轮 `test-r4-boundary.ps1` 正常耗时约 **10–12 分钟**（实测 583s–703s，其中历史回归与多轮 `perf` 采样占大头）。
   - `L29` 内 R3 适配副本的 `perf` 测试包含 120 秒内部超时与档位产出计数；本机实测单轮 `perf` 正常只需 **约 30 秒（8/8 档齐全）**。但在上一轮复跑中，另一会话恰在测试期间下载解压 Godot 引擎（几个 GB 的 zip 落盘解压），抢占 CPU/磁盘导致 `L29` 120 秒只完成 5/8 档而 FAIL。
   - **经验法则：跑 `test-r4-boundary.ps1` 全量时，不要同时下载/解压大型文件、不要并行跑编译或游戏**。遇到疑似负载导致的 `perf` 偶发 FAIL，先确认没有后台下载解压任务，再单独干净重跑，不要急着改被测代码。

4. **脚本与文件编码铁律（本仓库测试大量依赖正则、BOM 与哈希）**：
   - 所有 `.ps1` 必须保存为 **UTF-8 with BOM**（PowerShell 5.1 与跨工具正则匹配含中文/特殊符号脚本时，无 BOM 会被误按 ANSI 解码造成语法或字符串错乱）。写完后用 `[System.Management.Automation.Language.Parser]::ParseFile` 校验 `$errs.Count -eq 0`。
   - `.rs`、`.md`（特别是账本）、`.oledger` 保存为 **UTF-8 无 BOM**。
   - REPL 输出首行提示符 `O> ` 粘在输出开头，提取 `CABI` 行务必循环剥 `O> ` 前缀。
   - 运行完实验后检查仓库根目录，若不小心生成了测试用 `r4_infer_*.oledger`、`probe_*.oledger`、`old_exp.oledger` 等临时账本残留请清理干净——**但绝不能删 `today_bridge.oledger`（它是冻结钉值资产）！**

---

## 6. 关键文件索引（查文档先看这些）

- `README.md` §七–§十二：O-Forge、Genesis-II、R1、R2、R3、R4 的逐代实测摘要与运行说明。
- `docs\O-Forge_R4边界契约账本.md`：**R4 最高权威契约文档**（`RC01..RC32 ↔ L01..L32` 1:1 表、四态与双列映射、物理哨兵、8 项 `n/a` 清单、4 项保留位、冲突核简单环定理、LWE/SVP 同构数学边界与跨代勘误）。
- `docs\O-Forge_R3边界契约账本.md`、`O-Forge_R2...`、`O-Forge_R1...`：前代契约（原件哈希已冻结）。
- `bench\R4_before\pins_before.json`：21 项冻结文件 + R3 基线 `o-forge.rs.r3` 哈希锚点。
- `bench\R4_after\test-r4-final2.log`：R4 定稿版 32/32 全绿（exit 0）正式验收运行日志。
- `dist\OModel-R4-portable\`：可直接拷走运行的自包含模型包（含一键自检、客户端封装和给下一个 AI 的详细使用指南）。

---

## 7. 如果用户让你继续做「下一步」

- 用户提到「继续做 / 用起来 / 封装 / 给下一个 AI」时：优先维护好 `dist\OModel-R4-portable\` 便携包、本 `AGENTS.md` 与包内手册的同步，确保「拷走解压 + 跑自检 + 按手册调用」永远 100% 可复现。
- 用户若明确说「**R5 立项**」：先按用户老规矩列 1:1 约束表与保留位三段（坐标、预言、校验），并严格在既有冻结钉值框架下设计（`o-forge.rs` 只能在 R4 纯插入块内继续插入、不改前 433 行与 `external_judge`、21 项钉值文件不动、`model.o` 不动）。在拿到用户明确立项指令前，保持 `streak>=4 → HOLD` 现状，并把 R5 标为 `n/a`（未实现）。

---

## 8. AI 直调之手（omodel-hand，非冻结新增工具）

- **是什么**：`hand\omodel-hand.exe`，原生 Rust CLI（零外部 crate、零 Python、零 GUI），把 `o-forge.exe repl` 与 `r4_infer_cli.exe verify` 收成一个稳定的 JSON 调用入口。它不属于四腿源码/冻结钉值，不修改 `model.o` 与任何被钉文件。
- **常用直调**：`hand\omodel-hand.exe health`；`hand\omodel-hand.exe infer 0 3 8 "0:1:3;1:2:4;2:3:5"`；`hand\omodel-hand.exe conflict-core 0 8 "..."`；`hand\omodel-hand.exe snapshot 0 8 "..."`；`hand\omodel-hand.exe selfcheck`；`hand\omodel-hand.exe comprehension`；`hand\omodel-hand.exe verify <ledger> --mode both`。
- **程序化调用**：`--request '<json>'`（PowerShell 7）或 `--request-file <path>`（PowerShell 5.1 稳妥）；动作 `run / infer / snapshot / conflict-core / verify / health / selfcheck / comprehension / help`。完整字段与返回口径见 `hand\README.md`。
- **口径**：顶层 `ok` 只表示执行与所请求验账成功；模型业务态看 `records[].bill_st`（`Real/Empty/Deferred/Fail`），哨兵保持原样。默认临时目录验账后清理，`ledger_kept=false` 但保留 `ledger_sha256`；需要账本文件传 `workdir` 或 `keep=true`。不跨调用保留图状态。
- **重建与自测**：`pwsh -NoProfile -ExecutionPolicy Bypass -File .\hand\build.ps1`（需仓库内 rustc，走 `env.ps1`）；`pwsh -NoProfile -ExecutionPolicy Bypass -File .\hand\test-hand.ps1`，8=2^3 门 `H01..H08`，末行 `OMODEL_HAND_SELF_TEST_OK`、exit 0 为全绿。
- **Lean 4 / Lake 内置（2026-12-29 增补）**：`tools\lean` 已收进 Lean `4.37.1` + Lake `5.0.0`（3.51 GiB / 18,717 文件，来自本机 `.elan` 完整复制，离线自包含）；`env.ps1` 自动加入 PATH 并设 `ZENO_LEAN` / `ZENO_LAKE`。手新增 `lean` / `lake` 动作：`hand\omodel-hand.exe lean [file]`、`hand\omodel-hand.exe lake <dir> [args...]`；专项自测 `hand\test-lean.ps1`（4 = 2^2 门，末行 `OMODEL_LEAN_BUNDLE_OK`）。它是可选内置工具链，**不是第五腿**，不占 `docs\腿能力矩阵_20261229.md` 的 `4 = 2^2` 四行，不改 Idris2 冻结契约与 21 项钉值；详见 `docs\Lean内置说明_20261229.md`。
- **O 平台便携运行时与打包（2026-12-29 增补）**：平台只认 `F:\O\zeno-tortoise`。`tools\pwsh` 已内置便携 PowerShell 7.6.5（`ZENO_PWSH`），`tools\7zip` 已内置 7-Zip 25.01（`ZENO_7Z`），`env.ps1` 另设 `ZENO_OBJDUMP=tools\mingw\bin\objdump.exe`；手 `find_powershell` 优先用 `tools\pwsh\pwsh.exe`。非钉值脚本 `forge.ps1` / `run-omodel.ps1` / `test-forge.ps1` / `test-omodel-negative.ps1` 已去掉对外部 `C:\ProgramData\mingw64` 与 `C:\Users\Administrator\.cargo` 的硬编码依赖；冻结 R1/R2/R3 原件未改。根目录 `打包O平台.ps1` 可用内置 7z 把整平台（默认含 tools/bench/dist/target/docs/hand，不含可重建 build）打成可带走压缩包并写 `.sha256.txt`；`-DryRun` 可先看清单，`-Slim` 排除 bench。DSH 宿主、Python/Node 独立分发、全局 npm CLI、MATLAB/LibreOffice 不属于本平台，未塞入；Git for Windows 2.55.0.windows.5 已按后续要求完整内置到 `tools\git`（397.9 MiB / 9,590 文件，含 `usr`/Git Bash/Git LFS；`ZENO_GIT`、`ZENO_GIT_BASH`，仅 AI/开发工作流用，O-Model 推理核不调用 Git）。详见 `docs\O平台便携打包_20261229.md`。
- **边界**：R5 仍未实现（`n/a`）；手不核验 `elapsed_us`、不冒充历史监控器；不依赖桌面 CUA 桥。

---

## 9. O 系统本体：O-boot 0（2026-12-29 第一块独立启动种子）

- **定位**：用户最终目标不是把工具塞进便携包，而是造独立于 Windows/Linux/鸿蒙、可从 U 盘安装到新电脑的 O 操作系统。`os\` 是 O 系统本体目录，不属于四腿源码目录，不碰 21 项冻结钉值、`model.o` 与 R1–R4 冻结脚本。
- **当前实物**：`os\boot0\dist\BOOTX64.EFI`，64,000 字节，SHA256 `0E15B5D459C3AAA0B1C98C1BF5A6289377A60467AFA3ADB1325C5FF4014B1DDB`，freestanding x86_64 UEFI 应用（PE32+ / Machine 0x8664 / Subsystem 10 / ImageBase 0 / 无 DLL 导入 / 无 `.reloc`）。同目录 `dist\ESP\EFI\BOOT\BOOTX64.EFI` 为 U 盘 ESP 目录布局。
- **内核语义**：`os\boot0\src\o_core.zig` 实现固定整数差势图（顶点 0..7，最多 16 边 `u -> v (w)` 表 `P(v)-P(u)=w`）：`converge` / `snapshot` / `conflictCore`；状态 `Real=1 / Empty=0 / Deferred=2 / Conflict=3 / OutOfDomain=-777`；哨兵 val `3735928559` 不冒充 0；1-极小冲突核（删任一边即一致）；独立第二证 `referenceSolve` 不动点松弛交叉复核；FNV-1a-64 哈希链账本。无 libc、无堆、无 GHC/PS/Python 运行时。
- **自检判据**：`os\boot0\src\o_boot.zig` 的 21 项全部 ok=1；账本创世 `8322bac782fdc402`、最终链尾 `72a5c95eb979435d`（`EXPECTED_FINAL_HASH` 钉死）；最终行 `OBOOT0_SELFCHECK_OK val=12 hash=72a5c95eb979435d checks=21 pass=21 pin=1`。
- **一键重建/验证**：`tools\pwsh\pwsh.exe -NoProfile -ExecutionPolicy Bypass -File .\os\boot0\build-boot0.ps1`（PS7 与 PS5.1 均实测 `OBOOT0_BUILD_OK`）。脚本编译并运行主机自测 `boot0-host-test.exe`（独立 FNV 逐行重算 21 条哈希链）、UEFI 入口路径主机实测 `boot0-uefi-path-test.exe`（假 `SimpleTextOutput`，真实 `uefi_main.runWithConsole` + `UefiSink`，2947 UTF-16 字符全 CRLF）、UEFI 编译、PE/EFI 头校验、ESP 暂存。日志在 `os\boot0\dist\`。
- **边界（必须如实）**：本机无 QEMU/OVMF/VirtualBox/VMware/Bochs/WSL/Hyper-V，**真实固件启动 `n/a`**；未做持久化、块设备/文件系统、安装器、驱动、多任务、Secure Boot 签名。下一步 O-boot 1：在有 OVMF/QEMU 或真机时真实启动取证，再接 BootServices 内存/GOP/块设备与账本落盘。详见 `os\boot0\README.md`。

---

## 10. O-TM0：图灵机正统的 O 原生重建（2026-12-29）

- **背景**：独立归档 `F:\O\图灵机实验`（806 原件 + 3 辅助，`核验.ps1` 806/806）是“另一个图灵机正统”（四态 {-1,0,+1,∅}、SUBLEQ、平衡三进制、SEAL-TM 封签轨迹外审、BB(2,4)）。用户要求“重建，而不是用 C++”。
- **实物**：`F:\O\zeno-tortoise\os\tm0\`，纯 Zig 重建（22 个 `.zig`，0 个 `.c/.cpp/.h`，0 个 `@cImport`；`dist\otm0.exe` 707,584 B，导入表仅 `ntdll.dll` / `KERNEL32.dll`；freestanding UEFI 应用 `dist\OTM0.EFI` 280,064 B，SHA256 `ce8584fa42ce276dbbed80fd3443ca7777babdc9fab247df80744119d5fe2a66`，PE32+ / Machine 0x8664 / Subsystem 10 EFI app / Import RVA+Size 0，ESP 布局 `dist\ESP\EFI\BOOT\BOOTX64.EFI` 同哈希；假 `SimpleTextOutput` 主机路径 `OTM0_UEFI_PATH_TEST_OK chars=12183 markers=29/29 crlf=1`；真实固件启动 n/a）。
- **重建范围**：`sha256.zig`（纯 Zig SHA-256）、`subleq.zig`（SUBLEQ 18 例）、`quaternary.zig`（16 任务四态收容 9+2+5）、`tm_to_subleq.zig`（平衡三进制 TM→SUBLEQ，217 指令、7 例指令数 12/19/26/11/33/11/11 全等）、`seal_engine/seal_verify/seal_tm.zig`（5 Spec、封签 `3b79741d...`、clean 账本 483,979 B SHA `ae039944...`、T1/T2/T3 账本哈希与归档全等、独立 golden 外审拒篡改）、`bb24/bb24_verify/bb24_suite.zig`（3,932,964 步、Σ=2050、40 检查点、14 个 R(n)、final_chain `21fadff1...`、tape `71d2f97d...`、账本 3,579 B SHA `55118161...` 与归档全等、独立重放 PASS）；`stop_probe.zig`（Stop−XN：stop=1000 用尽→BudgetExhausted、stop=1 命中 halt→HaltState、stop=100 早停 remaining=99；意外 `stop=130` 走 1 步遇 MissingRule→remaining=129、halted=false、Empty(MissingRule)）；`subtraction_zig.zig`（O8 减法质数 max=5000 → 668，不含域外 2；筛法失配 0；孪生 126/三胞胎 1/四胞胎 10；47 mod5 反复减 9 次余 2）。
- **一键验证**：`tools\pwsh\pwsh.exe -NoProfile -ExecutionPolicy Bypass -File .\os\tm0\build-tm0.ps1`（PS7 与 PS5.1 均 `OTM0_BUILD_OK`）。脚本硬检无 C/C++ 源/无 `@cImport`，运行全部套件，并用 .NET SHA256 对归档 5 个账本原件与 Zig 生成哈希交叉核验；日志 `os\tm0\dist\otm0-rebuild.log`、`build-report.txt`。
- **边界**：不是 179 个 C 文件的全量移植；独立外审目前为同进程独立模块（非独立 CLI 读文件，n/a）；`OTM0.EFI` 已是 freestanding UEFI 应用，但 `otm0.exe` 只是 Windows 宿主验证；`OTM0.EFI` 与 `os\boot0\dist\BOOTX64.EFI` 仍是两个独立 EFI，尚未组成“boot0→O-TM Core”镜像；OTM0 仍是启动自检/重建套件形态，非完整 OS；真实固件启动 n/a；尚未加 Haskell/Idris2 第二腿。归档 `F:\O\图灵机实验` 未改动。详见 `os\tm0\README.md`。

---

## 11. O-TM Core：正统图灵机核心（2026-12-29，安全 Rust）

- **用户纠偏（最高优先）**：核心是**正统图灵机**（**无限纸带** + 有限控制转移表 + 读写头；一步只有读格/查表/写格/移头/换状态），**不是冯·诺依曼-图灵机**（无 PC、无指令存储、无指令集、无 ALU、无存储程序）。有限纸带有三难：用不完停机浪费、刚好用完、被迫停机无法与算完区分且丢胶片；所以纸带必须无限（稀疏 `BTreeMap<isize,u8>`，空白 `0=V` 隐含，无长度/无胶片浪费）；停机只能来自显式 `halt_state`，预算耗尽记 `BudgetExhausted`/`halted=false`（未定），绝不冒充停机。C/C++/Python 不要；模糊动态语言不要；Rust 安全子集可用（内存安全，但不是杀毒/全安全）。GitHub 现成代码可当参考但不能把 C/C++/Py 带进核心。
- **实物**：`F:\O\zeno-tortoise\os\tmcore\`，9 个 `.rs`；crate 根 `#![forbid(unsafe_code)]`；无 C/C++/Python 文件、无 `unsafe` token、无 `Cargo.toml`/外部 crate；`rustc 1.100.1` 直接编译出 `dist\tmcore.exe`（974,848 B，SHA256 `dfdc69e1643790c50739dc5f4c5c7ad279c2ff6028c42d1f794c6b01db1eab5d`）。
- **核心**：`src\tm.rs`（`Program` 转移表 + `run` 单步原语 + `audit` 独立重放 + `trace_fnv64`）；`src\spec.rs` 解析 `.tm` 转移表规格（非指令程序）；CLI：`tmcore.exe selftest | run <spec.tm> [--trace] | unary-sub a b | judge44 <V|-|0|+> ...`。示例 `examples\binary_inc.tm`。
- **已对齐归档**：`tt_unary_sub`（32 格表，16/16，总步数 220，b=0 步数 4/6/8/10，a=3 b=1 轨迹 16 步，audit 16/16）、`tt_judge44`（无限纸带适配：10 工作状态 + 显式 HALT，40 格，16/16，全 3 步，∅ 写出 9 组，audit 16/16）、`core44`（hash `0xf11ab947476f8967`，双零格唯一 (3,3)，distinct=8，6 探针，改一格被哈希+自检抓住）。
- **一键验证**：`tools\pwsh\pwsh.exe -NoProfile -ExecutionPolicy Bypass -File .\os\tmcore\build-tmcore.ps1` → `TMCORE_BUILD_OK`；自检末行 `TMCORE_SELFTEST_OK orthodox_tm_core=tape+transition+head no_pc=1 no_alu=1 safe_rust=1 deps=0`。
- **关系纠偏**：`os\tm0` 是重建实验集合，其中 SUBLEQ、TM→SUBLEQ、SETUN-mini ISA 等是**指令机外围实验，不是核心**；纯图灵机部分（SEAL-TM、BB24 等 Zig 重建）后续迁入 `os\tmcore`。`os\tmcore` 核心 `StopDistance` 采用 Stop−XN 倒计时：`remaining=stop_at−consumed`，每步减 1；归零只强制停止，显式 halt_state 才有效停机，否则 BudgetExhausted/∅；另有意外提前到来=∅探针（stop=130 走1步遇 MissingRule，remaining=129，halted=false，落 Empty(MissingRule)，非 HaltState 非 BudgetExhausted）与 `subtraction.rs`（减法/差值语义：O8 减法质数 `n<3` 域外 ∅；`sub_mod` 纯反复减；`o8_prime` 无乘除取模；max=5000 O8 质数 668、筛法失配 0、孪生 126、三胞胎 1、四胞胎 10）与 `seal.rs`（SEAL-TM 五项平衡三进制 TM 任务：bt_inc 14/4、bt_dec -14/4、bb3 14/6、bb4 107/13、loop→∅ 5000；audit 5/5；T1 篡改 golden 外审 step 3 抓到）与 `shelter.rs` ∅ 小停机 + 清算层：错误/预算耗尽/缺规则等一律进 ∅ 收容，主循环不 break；主动停机前进行有界清算，实测 16 任务 9+2+5、最终 11 确定 + 5 ∅、`active_halt_allowed=true`、静默写 0 = 0。UEFI no_std 第一版已落 `os\tmcore\uefi\core_nostd.rs` 并链入 `os\system0\dist\BOOTX64.EFI`（见第 14 节）；完整内核集成仍未完。归档 `F:\O\图灵机实验` 未动。详见 `os\tmcore\README.md`、`os\system0\README.md`。

---

## 12. 总纲：一核多层大集成（2026-12-29 用户定调）

- **用户原话**：这些做的都是同一个东西——基于图灵机核心作为标准，然后在那个上面做一个大集成。
- **总纲文件**：`F:\O\zeno-tortoise\os\TURING_CORE_STANDARD.md`（语言无关正统图灵机核心标准：无限纸带 + δ + 头；减法/差值语义；∅ 小停机/清算；Stop−XN；有效主动停机；独立审计/封签）。
- **大集成清单**：`F:\O\zeno-tortoise\os\INTEGRATION_MANIFEST.md`（L0 标准 / L1 tmcore 安全 Rust / L2 模块 SEAL-TM、BB24、S4、SETUN、O8 减法质数、tt_*、core44、shelter、火星四步闭环 / L3 锻造交付；明确 SUBLEQ/SETUN-mini ISA 等指令机是外围不是核心）。
- **当前已落 L1**：`os\tmcore` 9 个 `.rs`，`dist\tmcore.exe` 974,848 B SHA256 `dfdc69e1643790c50739dc5f4c5c7ad279c2ff6028c42d1f794c6b01db1eab5d`，`TMCORE_BUILD_OK`；无限纸带/Stop−XN/意外=∅/shelter 16=9+2+5/SEAL 5 jobs/O8 减法质数 max5000/tt_unary_sub/tt_judge44/core44 全绿。
- **下一步**：按清单把 BB24、S4 四符号收容机、SETUN、减法质数全量模块迁入同一安全 Rust 核心；加有效主动停机证书；统一入口；`#![no_std]` 接 O-boot/O 内核。核心/归档/火星包彼此不乱动；`F:\O\图灵机实验` 原件 806/806 只读。

---

## 13. 2026-12-29 UEFI/系统插入审计（回答“这些东西是否能插进电脑系统”）

- **能插且已插进 UEFI 假控制台验证的部分**：`os\tm0\dist\OTM0.EFI`（280,064 B，SHA256 `ce8584fa42ce276dbbed80fd3443ca7777babdc9fab247df80744119d5fe2a66`）现跑 14 套件；PE32+ / Machine 0x8664 / Subsystem 10 EFI app / Import RVA 0；已含 SEAL-TM（clean 账本 483,979 B 与归档同哈希 `ae039944…`）、四态 shelter 16=9+2+5、SETUN、BB24 3,932,964 步、Stop−XN 倒计时、意外=∅（stop=130→remaining=129→Empty(MissingRule)）、O8 减法质数（max=5000→668，筛法失配 0）。UEFI 假控制台路径 `OTM0_UEFI_PATH_TEST_OK chars=12183 markers=29/29 crlf=1`。
- **目前插不进去的硬事实**：安全 Rust `os\tmcore\dist\tmcore.exe` 是 PE32+ **Subsystem 3（Windows CUI）**，导入 `KERNEL32.dll` 与 UCRT `api-ms-win-crt-*`，依赖 std::fs/args/BTreeMap/堆；内置 rustc 1.100.1 的 rustlib 只有 `x86_64-pc-windows-gnu`，`x86_64-unknown-uefi` 目录不存在。故它现在是宿主可运行的正统核心与 CLI，**不是可直接塞进 UEFI 的内核镜像**；要进固件必须走 `#![no_std]` + 自管/引导分配器 + UEFI 入口，或补齐 UEFI target 库后重编。
- **启动链缺口**：`os\boot0\dist\BOOTX64.EFI`（64,000 B，SHA256 `0e15b5d4…b1ddb`）只跑 O 差势图 21 项自检，无 SEAL/SHELTER/SETUN/O8/STOP 标记；`OTM0.EFI` 是独立 TM 套件应用；两者尚未合成“boot0 起动→加载 O-TM Core”的单一镜像。
- **不宜直接进内核的资产**：归档 C/Python/Linux ELF（只读参考，806/806）；`os\tm0` 的 SUBLEQ/SETUN-mini ISA/TM→SUBLEQ 是指令机外围不是正统核心；`F:\O\火星任务-独立包` 是 L2 控制层 Windows 独立 exe（清单 11/11 对、物理 1,323,277 B），四步闭环/预算退出思想可移植，但 exe 本身不进内核。
- **真机边界**：本机无 QEMU/OVMF/VirtualBox/VMware/WSL/Hyper-V；真实固件启动仍 `n/a`，只完成了 PE 校验与假 `SimpleTextOutput` 真实 UEFI 入口路径。

---

## 14. O-System 0：boot0→正统核心单一 UEFI 镜像（2026-12-29 用户“边界画出来就去做”）

- **边界决定**：不再等完整 OS/完整 Rust UEFI target；用现有 rustc 1.100.1 的 `x86_64-pc-windows-gnu` 把 `#![no_std] #![no_main]` Rust 核心编成 COFF 静态库（panic=abort、无堆、无 libc），由 Zig 的 `x86_64-uefi` 薄入口链接成单个 EFI。核心算法零 `unsafe {}` / `unsafe fn` / 裸指针；Rust 1.100 将 `#[no_mangle]` 归为 unsafe_code lint，本文件用 `#![deny(unsafe_code)]` + 仅对 8 个导出属性 `#[allow(unsafe_code)]`（构建硬检 `unsafe_ops=0`）；宿主 `os\tmcore` 仍 `#![forbid(unsafe_code)]`。
- **新实物**：`os\system0\dist\BOOTX64.EFI` **291,840 B**，SHA256 `ef611c3d31f64d4469b9a502b90b6429a796cd29e997985665f88b2e7fa065ed`；PE32+ / Machine 0x8664 / Subsystem 10 EFI app / ImageBase 0 / SizeOfImage 0x4a000 / Import RVA+Size 0 / 无 DLL 导入；ESP `os\system0\dist\ESP\EFI\BOOT\BOOTX64.EFI` 同哈希。
- **单一镜像两阶段**：Stage1 直接以 Zig 模块复用 `os\boot0\src\o_boot.zig`，21 条 O 差势图账本全过、最终 pin `72a5c95eb979435d` 不变；Stage2 调 no_std Rust 对象导出函数：正统核心转移表 δ + 双向无限逻辑稀疏纸带（物理池 `TAPE_CAP=1024` 非空格，耗尽=`Empty(TapeCapacity)` 不叫停机；追踪 `TRACE_CAP=1024` 步紧凑记录独立 `audit_replay`）；Stop−XN `remaining=stop_at−consumed`；意外提前=∅；binary_inc `00++00` 3 步 trace_fnv64 `5ca6e8e519973724` 与宿主一致；O8 max5000 668/126/1/10；shelter 16=9+2+5→11+5∅。
- **验证**：`os\system0\build-system0.ps1` → `OS0_BUILD_OK`；主机假 `SimpleTextOutput` 跑真实 `runWithConsole`（同一 Rust 静态库）得到 `OS0_UEFI_PATH_TEST_OK chars=4376 markers=12/12 rec_lines=21 crlf=1`。主机路径测试 exe 727,552 B SHA `85de765e…54ab`；Rust 构建中间库 `build\core_nostd.lib` 5,675,794 B SHA `1b965e1c…668d`（不随镜像运行）。
- **保留不动**：`os\boot0\dist\BOOTX64.EFI` 64,000 B `0e15b5d4…b1ddb`、`os\tm0\dist\OTM0.EFI` 280,064 B `ce8584fa…2a66` 未覆盖；`os\tmcore` 源与自检未改，重跑构建后 `tmcore.exe` 974,848 B 本次实测 SHA `dfdc69e1643790c50739dc5f4c5c7ad279c2ff6028c42d1f794c6b01db1eab5d`（rustc 链接元数据会变，判据看自检日志）。归档 806/806、火星包 11/11 未动。
- **仍未做/边界**：真实固件/QEMU/OVMF 启动 `n/a`；不是完整 OS（缺内存管理/中断/驱动/文件系统/调度器/系统 ABI/安装器/安全签名）；SEAL/BB24/SETUN/tt_* 还没接进 system0（仍在 OTM0/宿主 tmcore）；有效主动停机正式证书待定稿；Zig/Rust 仍只是锻造工具。详见 `os\system0\README.md`。
