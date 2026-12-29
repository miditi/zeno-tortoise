# O-Forge · 四锤归一总工作台：约束 ↔ 检验 1:1 账本

> **一句话定义（指针）**：人只编辑 `F:\O\zeno-tortoise\model.o`（离散整数 O 坐标声明），敲一次 `.\forge.ps1`（或 `cargo run --release --offline`）由 `build.rs` 自动翻译并编译出 `o-forge.exe`（内嵌 Zig 静态库、链接单一 Haskell DLL、内嵌 Idris 证明凭据、含 Rust 断言），之后**无论是在批处理自检还是 `repl` 交互提示符 `O>` 里推演，都只有一个进程，零编译器子进程、零 Idris/Chez 外部进程**。
> **结论（死结论）**：「人在 4 个编译器里来回跑」的问题在工程上已经消除——实测只拷 `o-forge.exe` 与 `oforge_haskell.dll` 到空目录、`PATH` 剥到只剩 `C:\Windows\System32`，batch 16=2⁴ 格全绿 `exit 0`、REPL 指令序列 `exit 0`。全文定义体与账本留在本地本文件。

---

## 一、域声明（4 = 2² 四格，先于一切符号与结论使用）

| 域格 | 声明内容 |
|---|---|
| **D1 · 非概率模型与 `loss` 口径** | O model 与 O-Forge 是**确定性关系推演引擎**（差值势能图推演 + 关系符号套用 + 双册对账格律），**不是概率/统计语言模型、不预测下一个字符**。代码与账本中的 `loss` 是 Haskell 纯函数 `structLossPure` 算出的**结构对齐误差**（全对齐才给 `Real(0)`，存在缺关系/未决开口则总误差为 `∅` 不进数值求和，冲突给 `⊥` 指认 witness），不是交叉熵概率损失。 |
| **D2 · `∅` / `0` / `⊥` 与 `⊖` 符号口径** | `0` 是合法**离散整数真值零**（如合数判定 `0`、差值 `0`、全对齐结构误差 `Real(0)`）；`∅` 是**空 / 未定 / 域外**（`OValue::Void` 无数值字段，FFI 数值槽保持哨兵 `0xDEAD_BEEF` 不改写，严禁填 `0`）；`⊥` 是**冲突**（不取均值、拒落主账）；`Deferred` 是容量/预算保留位（不半写缓冲）。Idris 类型层 `TVoid ≠ TZero`（`∅ ≠ 0`）由 `Refl` 锁定。底本 `01`（`docs\矩阵空缺与势能差_完整版.md` L140）当前层重标定符号为 **`⊖`**（差异是减出来的）；本账本当前层只用减法差值语言 `Δ` / `-`，不在当前层使用旧中间层符号 `⊕` 做推演运算（提及 `1-0` 等写法一律按十进制整数算术减法语义理解；`Tri` 三态不可加性用 Idris 类型定理陈述）。 |
| **D3 · N1 减法质数定义域** | 本工程 **N1 减法质数定义域：`n < 3` 为域外（`0 / 1 / 2` 均拒）**，Zig `of_z_is_prime` 对 `n < 3` 返回 `-1`，Rust 映射为 `OStatus::Empty` / `∅`（`aux=-1`）。这与标准数论「2 是质数」**不同**，引用前必须先声明本域。合数（如 `9`）返回 `0` 是合法 `Real(0)`，`n=2` 返回 `∅` 不是 `0`，两者在 B04 同时实测验证。 |
| **D4 · `#0-010` 原域声明与格数口径** | `#0-010` 的原域是 **O12（模型活在 C++ 物理世界：类型=土地、编译器=重力，核心立场为基底自私性）**。本工程引用 `#0-010` 仅指**契约/类型约束跨基底同构迁移**——四种语言不再各自为政，类型不变量与预算/格数契约在编译期强制统一；**不宣称** O12 的 C++ 物理世界训练回路或阈值已在 O-Forge 实现，凡涉及该项一律标 `n/a`。格数口径：正交格与检验表取 `2^k`（四域 `4=2²`、batch `16=2⁴`、本账本约束↔检验 `32=2⁵`、保留位 `4=2²`）；未测量项一律标 `n/a`，不得填零冒充已测。 |

---

## 二、为什么「人在 4 个编译器里来回跑」被彻底消除

### 2.1 四锤分工与运行/构建边界

| 锤子 | 语言 / 版本 | 在 O-Forge 里的职责 | 在哪里跑 | 产物与 Rust 连接方式 |
|---|---|---|---|---|
| **铁砧** | **Rust** 1.100.1（`x86_64-pc-windows-gnu`） | 唯一入口、唯一人类声明解析后的常量集、`OModelNode` trait 统一调度、外部独立裁判 `external_judge`、桥提案两轮双册审计、守恒转移簿、batch 自检与 `O>` REPL | **构建期 + 运行期**（唯一运行进程） | 主可执行文件 `target\release\o-forge.exe` |
| **外壳锤** | **Idris 2** 0.8.0 + **Chez** 10.4.1 | `Cut nmax` 分母 `1≤d≤nmax`（`isLTE`）证明、`mapTag tag = Tri`（`Refl`）证明、`budget≥1`、`vocab_slots≥4` 凭据 | **仅构建期**（`build.rs` 调用一次） | `idris\OForgeContract.idr` → Chez 构建期核验凭据 4 行全过 → `rustc-env=OFORGE_IDRIS_RECEIPT` 固化成 Rust 编译期常量字符串；**运行期零 Idris/Chez 子进程、零 C FFI** |
| **裁判锤** | **Zig** 0.17.1 | `comptime` 校验 `budget∈1..=65536`、`vocab_slots` 为 `2^k` 且 `≥4`、`slots` 为 `2^k` 且 `≥4`；`comptime` 算死 2×2 整数势能矩阵 `M[i][j]=base*(i+j+1)`；预算剩余 `B(t)` 与 N1 纯减法质数判定 | **构建期 comptime 算矩阵 + 运行期静态库函数** | `zig\oforge.zig` + 生成 `zig\oforge_config.zig` → `zig build-lib` 静态库 `build\oforge_zig.lib`（导出 `of_z_*`），静态链入 `o-forge.exe` |
| **炼金锤** | **Haskell (GHC)** 9.8.4 | 差值 BFS 推演 `deriveDiffPure`、双册对账 `reconcilePure`、结构对齐误差 `structLossPure`、Z4 单轮关系闭包 `applyRulesPure`、合取格律 `meetPure` | **运行期**（进程内动态库调用） | `haskell\src\OForgeEngine.hs` **直接 `import OModel`** 复用既有纯函数 → GHC 两步编译隔离目录 → 单独动态库 `build\oforge_haskell.dll`（拷至 `target\release\`），导出 `om_fe_*` C ABI，由 Rust 调一次 `hs_init`、退出前调一次 `hs_exit` |

> **单 Haskell RTS 保证**：`o-forge.exe` 进程**只加载 `oforge_haskell.dll` 这一个 Haskell 动态库**。它**不链接**旧 `omodel_haskell.dll` 或旧 `haskell_core.dll`（避免同进程两个 Haskell DLL 各起一个 RTS 冲突）；`OForgeEngine.hs` 通过 GHC `--make` 把 `OModel.hs` 源码级编译进 `oforge_haskell.dll` 内部，纯函数代码共享但运行时只有一个 Haskell RTS。`oforge_haskell.dll` 自己也**不依赖** `omodel_haskell.dll` / `haskell_core.dll`（`objdump -p` 实测验证）。

---

## 三、三份参考稿：指针归档、借鉴点与工程修正（不照搬错误）

三份参考稿**原样字节级归档**在 `F:\O\zeno-tortoise\docs\参考\`（UTF-8 原字节、含原始 emoji/空格、末尾无换行），64 位 SHA256 已与原始附件逐一比对相等：

| 指针（相对仓库根） | 一句话定义 | 字节数 | SHA256（与原件逐字节相等） |
|---|---|---|---|
| `docs\参考\参考01_铁砧与锤子_O-Forge理念.md` | 「铁砧刚好是个 Rust，锤子还得在自己手上」的 O-Forge 理念稿：Rust 只做铁砧调度、其他三语各成锤子并经 `OModelNode` trait 归一。 | 6432 | `75910f64224bf3e1775179225007a9f17894b937d433c66d550a3232de4d0c17` |
| `docs\参考\参考02_Rust铁砧_Haskell锤子骨架.md` | 第一版 Rust 宿主 + Haskell 插件骨架：`evolve_state(state + delta_e)` 配 `libPlugin.a` / `HSrts` 静态链接示例。 | 3959 | `91d081769dc65b07cb411269c873aff0b9e7d526447a457559e0e36895a3a6e6` |
| `docs\参考\参考03_四锤归一骨架.md` | 「四锤归一」目录骨架稿：`src/main.rs` + `src/ffi.rs` + `zig_math` + `haskell_core` + `idris_proofs` 由 `build.rs` 总指挥的设想代码。 | 6220 | `9987a0d7342112e38fe2e5f4e0f7d85b56911016b3362fe6bcacdadec6afc90c` |

### 3.1 采纳的骨架思想

- **模型驱动（人只跟 O 模型对话）**：采纳并硬化为 `model.o` 单一声明文件——人写预算、分母割、词表/节点格、标签映射、初始差值边、目标查询、桥提案与旁证链、Z4 关系与规则、守恒四转移；**人不写 `.idr`、`.zig`、`.hs`、`.rs`**。
- **`src/bin/o-forge.rs` + `src/ffi.rs` + `trait OModelNode`**：采纳。`OModelNode` 统一 `name / evolve / verify` 三方法，`ZigReferee`、`HaskellAlchemist` 与 Idris 凭据包装 `IdrisBlueprint` 都实现它，Rust 调度层只面向 `OModelNode` 与 `ForgeAnvil` 铁砧。
- **`build.rs` 当锻造总指挥**：采纳。`build.rs` 读取 `model.o` → 生成 Idris 契约文件并跑通类型检查与凭据核验 → 生成 Zig 配置模块并编译静态库 → 编译 Haskell 纯函数桥动态库 → 生成 `OUT_DIR/oforge_model.rs` 常量与 `const _: () = assert!(...)` 编译期断言文件给 Rust `include!`。

### 3.2 四处关键工程错误修正（全部有实测依据）

| 编号 | 参考稿原写法 | 原写法的问题 | O-Forge 落地修正与实测证据 |
|---|---|---|---|
| **FIX-1** | 全链路 `f64` / `Double`（`state + delta_e*2.0`、`100.0 + 5.0*2.0 = 110.0`、`[2][2]f64`），并声称 `state + delta_e` 是「双射 / 守恒」。 | 违背 O model **离散整数**公理；浮点加法有舍入误差不满足结合律、一般加常数在整数状态格上也不保信息双射语义；把简单加法 `100+2*5=110` 当推演结果是空转。 | 全链路**整数** `i64` / `Integer` / `c_longlong` / Zig `i64`。Zig 矩阵 `M[i][j]=base*(i+j+1)` 为整数矩阵；Haskell `deriveDiffPure` 用整数 BFS 累加差值推演最短差值路径；守恒账本 `i64` 精确记账；解析器遇 `3.5` 直接拒锻（实测 FN4 命中 `禁止浮点`）。 |
| **FIX-2** | 参考稿 03 在 `build.rs` 用 `idris2 --codegen refc ... -o target/Conservation.c` 且注释「省略 gcc 编译步骤」，同时 `src/main.rs` 又在运行时 `ffi::verify_invariant(delta_e)` 调 Idris；参考稿 01 提议 Idris 生成 JSON/C 头或 FFI。 | 自相矛盾：既说「Idris 不参与运行、只在编译前看一眼」，又在 `main` 运行时调 `verify_invariant`；`refc` 只产 `.c` 不编译成 `.o` 就链接必失败；本机 Idris2 0.8.0 Chez 后端不支持 `%export` C 导出。 | **Idris 严格只在构建期守门**：`build.rs` 生成 `idris\OForgeContract.idr`（`Cut` 的 `isLTE`、`mapTag` 的 `Refl`、`budget_min1`、`vocab_min4` 类型证明），用 Idris 编译出构建期见证程序（Chez `.cmd`）并**在构建期执行一次核对 4 行凭据**，通过后用 `cargo:rustc-env=OFORGE_IDRIS_RECEIPT=...` 把凭据嵌进 Rust 二进制常量，并在生成的 Rust 文件里写编译期 `const` 断言。**运行期只读内嵌字符串常量，绝不启动 Idris、Chez 或任何子进程**。 |
| **FIX-3** | 参考稿 02/03 手写 `ar rcs libEngine.a Engine.o` 后直接 `cargo:rustc-link-lib=static=Plugin` / `static=Engine` 加 `dylib=HSrts`、`dylib=HSbase`，`main` 里直接调 `evolve_state` 不初始化 Haskell RTS；并用 `DELTA_E_MATRIX: [[f64;2];2]` 静态数组跨语言共享。 | ① GHC 编译出的 Haskell 代码依赖 RTS 与 `base` 等一堆依赖库初始化，不初始化 RTS 直接调 Haskell 函数必崩或段错误；② 只链 `HSrts`/`HSbase` 两个名字漏掉 GHC 版本后缀与传递依赖；③ `extern static [[f64;2];2]` 依赖链接器符号与内存布局约定，极脆；④ 若直接链已有两个 Haskell DLL 会双 RTS 同进程。 | 沿用本机已验证的 **GHC 两步编译成单一动态库 `oforge_haskell.dll` + `hs_init`/`hs_exit`**（`GHC 9.8.4` 产出完整自包含 Haskell DLL，包含 `OModel.hs` + `OForgeEngine.hs`，不依赖其他 Haskell DLL）。矩阵**不跨语言传数组指针**，改由 Rust 调 `of_z_matrix_at(i32) -> i64` **按整数标量读取**（越界返回 `-1` 域外码），彻底避开结构体/二维数组 ABI 布局风险。所有导出参数与返回值只用 `c_int` / `i64` 标量与 `*mut i64` 扁平缓冲。 |
| **FIX-4** | 参考稿 03 用 `zig build-obj ... -femit-bin=target/matrix.o` 却在 Rust 里链 `static=matrix`（静态库名）；`build.rs` 不写 `rerun-if-changed` 与自动重生成衔接，靠人自己改多语言文件；`evolve` 签名是 `(state, delta_e)` 跟模型声明脱节。 | 文件名 `matrix.o` 与 `rustc-link-lib=static=matrix` 期望的 `libmatrix.a` 不匹配；人还是得同时改 Zig/Haskell/Rust 三个地方，没解决「4 个编译器来回跑」的核心痛点。 | Zig 用 **`zig build-lib ... -femit-bin=build/oforge_zig.lib`** 直接产 Rust 需要的 `.lib` 静态库，符号用独立前缀 `of_z_*`，与旧 `omodel_zig.lib` 零冲突。`build.rs` 声明全部 `cargo:rerun-if-changed`（`model.o`、`OForgeEngine.hs`、`OModel.hs`、`oforge.zig` 等）并按输入生成 `oforge_config.zig`、`OForgeContract.idr`、`oforge_model.rs`。`OModelNode::evolve(&self, &NodeInput)` 接收的是结构化 `NodeInput`（坐标 `u,v`、查询类别 `extra`、边表 `edges`），不再是空泛浮点加数。 |

> **旁证：模型内「循环自证」陷阱也在本轮发现并修掉**。第一版 REPL 桥提案只用「裸主账」（本来就没有 `1→2` 那条边）去对账提案桥，结果永远判孤证 `∅`，桥永远落不了地——拿缺桥的账证明桥，是循环论证。现按 J10 正典改为**两轮双册**：第 1 轮拿提案册 B（单提案边推演）对照裸主账，第 2 轮对照**独立旁证链**（`model.o` 的 `via u mid v w1 w2`，默认 `via 1 4 2 1 3` 即 `1 -Δ1→ 4 -Δ3→ 2`，独立推出差值 `4`）。裁决优先级：**任何一轮判 `⊥`（冲突）即整体 `⊥` 拒落账；否则第 1 轮双证一致（裸主账独立同值）或第 2 轮双证一致（旁证链独立推出同值）才准予落桥；两轮都只是孤证则保持 `∅` 不落主账**。实测 `bridge 1 2 99` 被旁证链 `4` 判 `⊥` 拒绝，`bridge 1 2 4` 经第 2 轮旁证双证落桥后 `ask 0 2 = 7`、`ask 0 3 = 12`、`check` 总误差 `0`（真 `Real(0)`）。

---

## 四、人类唯一操作面

### 4.1 三条日常使用命令（在 `F:\O\zeno-tortoise` 下）

```powershell
# 1. 一键锻造 + 单 DLL 链接卫生检查 + 批量自检（自动配好本机工具链环境）
.\forge.ps1

# 2. 从零清掉全部中间产物重新锻造四语言并运行（实测 41.3 秒）
.\forge.ps1 -Clean

# 3. 进入交互铁砧（提示符 O>，运行期完全不调用任何编译器）
.\forge.ps1 -Repl
# 也可以直接 cargo 或双击/命令行运行（默认运行目标已设为 o-forge）：
cargo run --release --offline              # = cargo run --release --offline --bin o-forge
cargo run --release --offline -- repl      # 带 repl 参数进交互
.\target\release\o-forge.exe               # 直接跑自检（需同目录有 oforge_haskell.dll）
.\target\release\o-forge.exe repl          # 直接进交互（不依赖 PATH 里有 zig/ghc/idris2）
```

**拷到别的目录/电脑用**：只需同一目录里放两个文件 `o-forge.exe` 和 `oforge_haskell.dll`（Zig 已静态链接进 `.exe`，Idris 已固化为内嵌常量，Haskell RTS 在 `oforge_haskell.dll` 内）。目标机器 Windows 自带系统运行库即可运行，**不需要安装 Rust、Zig、GHC、Idris、Chez 中任何一个**。已在 `PATH=C:\Windows\System32` 的空目录实测通过。

### 4.2 `model.o` 指令参考（`#` 后注释，空行忽略，全部数值为离散整数）

| 指令语法 | 次数约束 | 含义与域限制 | 谁来强制守门 |
|---|---|---|---|
| `budget <B>` | 恰好 1 次 | 推演最大步数预算 `0..=65536`（`<1` 由 Idris/Zig 拒） | Idris `budget_min1` + Zig `comptime` |
| `vocab_k <K>` | 恰好 1 次 | 词表槽数为 `2^K`（`2≤K≤20`）。编译期 Zig 要求 `2^K ≥ 4`；运行期要求 `2^K ≥ 12`（否则 `o-forge.exe` 干净 `exit 2` 拒跑） | Zig `comptime`（≥4 / 2^k）+ Rust `main` 运行期门（≥12） |
| `nmax <N>` | 恰好 1 次 | 分母刻度上界 `1..=1000000` | Idris `Cut nmax` 类型参数 |
| `cut <k> <d>` | 恰好 1 次 | 声明割线 `k/d`（`k,d` 为非负整数），强制 `1 ≤ d ≤ nmax` | Idris `MkCut` 的 `isLTE` 自动证明（`LTE d nmax`） |
| `slots <S>` | 恰好 1 次 | 图节点槽数 `4..=1024` 且必须为 `2^k` | `build.rs` 解析检查 + Zig `comptime` |
| `matrix_base <b>` | 恰好 1 次 | 势能矩阵基数 `1..=1000000`，生成 `M[i][j]=b*(i+j+1)` | Zig `comptime` 算死矩阵 |
| `maptag <tag> <Tri>` | 恰好 1 次 | 标签映射：`<Tri>` ∈ `{TVoid, TZero, TPos, TNeg}`；要求 Idris 内建 `mapTag tag = <Tri>` 成立（默认 `stance=patrol` ↔ `TVoid`；若写未在 Idris `mapTag` 表内定义的新标签，`mapTag` 落默认分支 `TVoid`） | Idris `mapTag ... = ...` 的 `Refl` 证明 |
| `ledger <s0> <s1> <s2> <s3>` | 恰好 1 次 | 四象限初始金额（各 `0..=100000000`），守恒基准总额 `Σs` | Rust `TransferLedger`（`i64` 精确） |
| `bridge <u> <v> <w>` | 恰好 1 次 | 初始提案桥 `(u, v, w)`（节点 `0≤u,v<slots`、`u≠v`、`abs(w)≤10^6`） | `build.rs` 域检查 + Rust 两轮双册审计 |
| `via <u> <mid> <v> <w1> <w2>` | 0 或 1 次 | 桥提案的**独立旁证链**（`u,mid,v` 互不相同且在 `0..slots`，两端须等于 `bridge` 的 `u,v`）；生成独立子图 `(u,mid,w1)` 与 `(mid,v,w2)`。不写时第 2 轮退回对照裸主账 | `build.rs` 域检查 + Haskell `deriveDiffPure` / `reconcilePure` |
| `edge <u> <v> <w>` | **≥1 条** | 初始主账差值边（表示 `u→v` 差值 `w`；节点合法、禁自环、同一无序节点对不可重复） | `build.rs` 解析检查 + Rust 主账守门 |
| `goal <u> <v>` | **≥1 条** | 初始目标查询对 `(u,v)`（禁自环、不重复；**不用人填期望答案数值**，由参考结构推演给出） | Rust `goal` 去重域门 + 外部裁判 |
| `rel <src> <r> <dst>` | ≥0 条 | Z4 关系边 `(src, dst)` 的阶码 `r ∈ 0..3`（允许自指 `src=dst`） | `build.rs` 检查 `r∈0..3` |
| `rule <r1> <r2> <rout>` | ≥0 条 | Z4 阶码复合规则：`r1 ∘ r2 → rout`（均 `0..3`）。**只要写了至少 1 条 `rule` 就只按写下的规则集闭包；一条 `rule` 都不写时才自动生成全部 16 条 `(r1+r2) mod 4` 群乘法** | Haskell `applyRulesPure` |
| `xfer <kind> <dst> <amt> <fill>` | **恰好 4 条且 kind 集合恰为 `{0,1,2,3}`** | 四转移预算账：`kind` 0..3 对应四转移，`dst` 为目标象限 `0..3`，`amt≥1` 为划出额、`0≤fill≤amt` 为锚点未填平部分（4 笔初始金额不够扣则拒锻） | `build.rs` 结构完备检查 + Rust `TransferLedger` 运行期复核 |

### 4.3 REPL（提示符 `O>`）指令参考（全部运行期进程内完成，零子进程）

| 指令 | 作用 |
|---|---|
| `help` / `show` | 打印帮助 / 显示当前主账边表、提案桥、旁证链、四簿余额与锚点、预算余量 |
| `ask <u> <v>` | 推演 `u→v` 差值关系（走预算门 + Haskell BFS + Rust 独立 `external_judge` 复核，不改主账） |
| `add <u> <v> <w>` / `del <idx>` | 手工加/删主账边（加边禁自环、禁越界、禁同无序对重复；删除后可用 `ask` 观察关系从 `Real` 变 `∅`） |
| `bridge <u> <v> <w>` | 提交桥提案做**两轮双册审计**：展示册 B 推演值、第 1 轮（vs 裸主账）与第 2 轮（vs 独立旁证链）对账结果与 `why` 码、最终裁决（`Real` 准予落桥 / `Empty` 孤证不落 / `Fail` 冲突拒落） |
| `chain <u> <mid> <v> <w1> <w2>` / `chain clear` / `chain` | 设置 / 清空 / 查看当前会话的独立旁证链（只改会话审计用旁证子图，不动主账） |
| `check` | 对当前 `goal` 做结构对齐检查并打印 `aligned/void/defer/fail` 与 `total_err`（未全连通时不拿裸主账当裁判作弊，参考基准用 `初始边+提案桥`；全连通后用当前主账自洽基准并如实打印所用基准） |
| `rel <src> <r> <dst>` / `rule <r1> <r2> <rout>` | 查看/操作会话 Z4 关系与规则 |
| `close <cap>` | Z4 单轮闭包推演：需要的新槽数超过 `cap` 时返回 `Deferred` 保留位且不写半份结果 |
| `matrix` / `prime <n>` / `budget` | 读 Zig `comptime` 势能矩阵 / N1 域质数判定（`n<3` 给 `∅`）/ 查看预算余量 |
| `ledger` / `xfer <kind> <dst> <amt> <fill>` | 查看四象限账 / 执行一笔守恒转移（拒第 5 种 `kind`、拒超额、金额总额守恒） |
| `reset` / `quit`（或 `exit`） | 把会话主账/旁证/关系恢复为 `model.o` 初始声明 / 退出（打印 `exit code = 0`） |

---

## 五、约束 ↔ 检验 逐行 1:1 账本（32 = 2⁵ 格）

- **编号口径**：C01–C32 与 J01–J32 为 1 基显示编号，`C(k) ↔ J(k)` **逐行严格 1:1**（`C01↔J01` … `C32↔J32`），无跨行复用冒充独立检验：第一组 J01–J16 对应 `o-forge.exe` batch 的 **16=2⁴ 个独立断言点 B01–B16**（代码位于 `src\bin\o-forge.rs` `run_batch()`），第二组 J17–J32 为**外部进程级 / 编译期 / 工具链隔离 / 回归实测检验点**。
- **四相汇总**：**绿 = 32，黄 = 0，红 = 0，黑 = 0**。每一行都是本轮在 Windows 本机**真实执行过且结果符合预期**的检验点；未测量、未覆盖、跨域未实现的项**不进这 32 格充绿**，全部如实列入第七节 `n/a` 清单与第八节保留位。

### 第一组：运行期内部四锤契约自检（J01–J16 ↔ B01–B16，运行 `target\release\o-forge.exe` 实测全绿）

| 约束 | 约束条目 | 检验点（1:1） | 实测断言与结果 | 相位 |
|---|---|---|---|---|
| **C01** | Idris 证明凭据在编译期生成并内嵌为 Rust 常量，运行期只读凭据不自相矛盾 | **J01**（B01 `idris_blueprint_receipt`） | `blueprint.verify` 为真且 `env!("OFORGE_IDRIS_RECEIPT") == MODEL_IDRIS_EXPECTED`：默认凭据含 `contract_cut=proved_1_9_nmax_9`、`maptag_proof=PROVED`、`budget_min1=PROVED`、`vocab_min4=PROVED` | 绿 |
| **C02** | Zig `comptime` 把守的预算、词表 `2^k` 槽数、节点 `2^k` 格数与 `model.o` 完全一致 | **J02**（B02 `zig_comptime_slots_budget`） | `of_z_contract_ok()==1`，`max_steps=64`、`vocab=16 (2^4)`、`node_slots=8 (2^k)` 全等于 `model.o` 编译常量，`is_power_of_two()` 全通过 | 绿 |
| **C03** | 势能矩阵在编译期整数精确算死（零浮点），越界读取返回域外码而非未定义内存 | **J03**（B03 `zig_comptime_matrix_exact`） | 矩阵精确等于 `[3, 6, 6, 9]`（`base=3`），`of_z_matrix_at(-1) == -1` 且 `of_z_matrix_at(4) == -1` | 绿 |
| **C04** | N1 质数域 `n<3` 为 `∅`（含 `2`），与合数真值 `0` 分离；预算真 `0`（`t=B`）与域外 `∅`（`t>B`）分离 | **J04**（B04 `n1_domain_and_budget_sentinel`） | `n=0 → ∅`、`n=2 → ∅`（原码 `-1`、`raw_out[1]=SENTINEL`）、`n=3 → Real(1)`、`n=9 → Real(0)`；`B(64)=Real(0)`、`B(65)=∅` | 绿 |
| **C05** | 标签映射经 Idris `Refl` 锁定，Haskell `meet` 格律拒绝第 5 状态码且 `∅` 不当数值 `0` | **J05**（B05 `maptag_and_meet_lattice`） | `maptag "stance=patrol"` 凭据 `maptag_proof=PROVED`、映射 `TVoid`；`om_fe_meet(1,0)` 返回 `rc=1` 且状态 `Empty(∅)`、`om_fe_meet(1,1)` 返回 `Real`、状态码 `4` 返回 `rc=0`（域门拒） | 绿 |
| **C06** | Haskell 纯函数核作为 `OModelNode` 节点接入，遵守非 Real 不改写数值槽哨兵纪律 | **J06**（B06 `haskell_node_trait_sentinel`） | `HaskellAlchemist` 实现 `OModelNode`，自查询 `0→0 = 0`（合法 `Real(0)`），`verify` 哨兵核验通过 | 绿 |
| **C07** | 初始目标 `goals` 推演结果与 Rust 独立不动点外部裁判逐条一致，且查询绝不修改主账 | **J07**（B07 `initial_goals_external_judge`） | `goals` 实测：`0→1 = 3 (visited=2)`、`0→2 = ∅ (qt=(0,2))`、`0→3 = ∅ (qt=(0,3))`（缺桥时后两者确为 `∅` 非假造值），与 Rust `external_judge` 完全一致，`edges` 长度与内容不变 | 绿 |
| **C08** | 桥提案双册两轮审计服从对账律；反事实错账（偏差 +97）判 `⊥` 而不取均值 | **J08**（B08 `bridge_proposal_audit`） | 默认提案 `1→2=4`：第 1 轮（册B `4` vs 裸主账 `∅`）`∅(why=3)`，第 2 轮（册B `4` vs 独立旁证链 `4`）`4(why=1)` → 裁决 `Real` 准予落桥；注入 `4+97=101` 错账对账返回 `Fail(⊥)` `why=2` 且 `raw_out[1]==SENTINEL` | 绿 |
| **C09** | 双册对账四律独立成立：孤证 `∅`、同值双证 `Real`、异值冲突 `⊥`、一册 `⊥` 吸收 | **J09**（B09 `dual_book_four_laws`） | 四组独立调用全部命中：`Real(4)` vs `Empty` → `∅ why=3`；`4` vs `4` → `Real(4) why=1`；`4` vs `99` → `⊥ why=2`（不取均值 `51.5`）；`Fail` vs `Real` → `⊥ why=4`；三种非 Real 结果数值槽均保持哨兵 | 绿 |
| **C10** | 桥在隔离副本上推演不产生副作用，撤回副本后主账字节级不变 | **J10**（B10 `bridge_landing_copy_isolated`） | 副本合入 `(1,2,4)` 后目标推演 `0→1=3`、`0→2=7`、`0→3=12`，全部与 Rust 外部裁判一致；撤回副本后 `anvil.edges == before_snapshot`（仍为 2 条初始边） | 绿 |
| **C11** | 缺桥态结构对齐出现未闭合开口时，总误差为 `∅` 且不进求和、不填 `0`，并定位首个开口 | **J11**（B11 `loss_before_bridge_void_preserved`） | 缺桥态对齐 3 个目标样本：`aligned=1, void=2, defer=0, fail=0`，`total_err = ∅` 且 `raw_out[5] == SENTINEL`（不是 `0`），`first_open = Some(1)`，四态计数之和 `1+2=3` 守恒 | 绿 |
| **C12** | 桥落账后结构全对齐时才允许出现**真数值 `0`**（`Real(0)`，与 `∅` 严格区分） | **J12**（B12 `loss_after_bridge_true_zero`） | 合入参考桥后自洽对齐：`aligned=3/3, void=0, defer=0, fail=0`，`total_err = 0`（`Real(0)`），`first_open = None` | 绿 |
| **C13** | Z4 关系套用由 `model.o` 的 `rel`/`rule` 驱动并带母边见证；槽容量不足给 `Deferred` 且缓冲零半写 | **J13**（B13 `z4_closure_and_deferred_cap`） | `model.o` 写了 3 条 `rel` 与 1 条显式 `rule 1 1 2`（只有一条 `rule` 都不写时才自动生成 16 条群规则），按该规则闭包实测新增 **2** 条 `[(0, 2, 2), (1, 2, 3)]`（由母边对 `0-1→1` & `1-1→2`、`1-1→2` & `2-1→3` 套用 `1∘1→2` 合成并带母边索引见证）；容量设为 `cap = n_new - 1 = 1` 时返回 `Deferred`（`aux = 2` 报告所需槽数）且 `out_s/out_r/out_d` 全部保持预填哨兵 `-999` 零半写 | 绿 |
| **C14** | 铁砧边界守门：拒自环边、越界坐标、第 5 种转移、超额划转；翻转对合；拒绝时账本零改动 | **J14**（B14 `boundary_guards_and_involution`） | `commit_edge(0,0,5)`、`commit_edge(MAX,1,5)` 均 Err 且 `anvil.edges` 不变；`transfer(4,0,10,10)`（第 5 转移）与 `transfer(0,1,50,60)`（`fill>amt`）均拒；`LevelShift↔NumericShift`、`StanceMove↔SpacetimeMove` 翻转对合成立 | 绿 |
| **C15** | `model.o` 声明的 `4=2²` 笔守恒转移执行后总额严格守恒，未填平部分进独立锚点簿而非抹零 | **J15**（B15 `model_transfers_conservation`） | 初始总额 `400`，执行 4 笔 `xfer` 后总额仍 `400`（分毫不差），余额变为 `[100, 100, 85, 115]`，独立锚点簿为 `[0, 0, 15, 0]`（`85+15=100`、`115-15=100` 对账吻合） | 绿 |
| **C16** | 整个 batch 在单一进程内完成，预算余量按推进步数严格递减且不为负，不 spawn 任何编译器 | **J16**（B16 `single_process_zero_compiler_spawn`） | 批次结束时 `budget_left_now == MODEL_BUDGET - budget_used` 且 `>= 0`（刚复核实测推进 `6` 步、剩余预算 `58 = 64 - 6`，Idris 证明凭据内嵌 `87` 字符），Idris 证明凭据字符串已内嵌二进制，全程未启动任何外部进程 | 绿 |

### 第二组：外部独立实测（J17–J32，编译期拒锻 / 工具链隔离 / 全量重建 / 回归兼容）

证据主来源：`test-forge.ps1`（连续两轮 **11/11 PASS，脚本 exit 0**）、`forge.ps1 -Clean` 从零锻造、Cargo 默认目标实测、`objdump -p` 链接审计、J31 独立 REPL 实测、三套既有回归脚本。所有负例测试结束后均自动恢复 `model.o` 并字节级校验 SHA256。

| 约束 | 约束条目 | 检验点（1:1） | 实测命令与实测结果 | 相位 |
|---|---|---|---|---|
| **C17** | 割线分母超过刻度上界 `d > nmax`（或 `d=0`）必须在编译期被拒，不出二进制 | **J17**（`test-forge.ps1` FN1） | 临时改 `model.o` 为 `cut 1 11`（`N=9`）执行 `cargo build --release --offline --bin o-forge`：`exit = 101`，Idris 精确报错 `Can't find an implementation for LTE 11 9.`（同时 `MkCut 1 11` 未通过 `isLTE`） | 绿 |
| **C18** | `model.o` 声明的标签映射若与 Idris 类型层 `mapTag` 规则不符（谎报标签对应关系）必须拒锻 | **J18**（`test-forge.ps1` FN2） | 临时改 `maptag stance=patrol TZero`：编译 `exit = 101`，Idris 精确报 `Mismatch between: TZero and TVoid.`，且辅助证明 `specMapTagValEq` 同步报 `Mismatch between: Just 0 and Nothing`（双证 `∅ ≠ 0`） | 绿 |
| **C19** | 零预算 `budget 0` 在契约层拒绝（不允许零步预算引擎冒充可推演引擎） | **J19**（`test-forge.ps1` FN3） | 临时改 `budget 0`：Idris 编译本身不报错但生成的凭据打出 `budget_min1=FAIL`，`build.rs` 构建期凭据核验硬拒（`exit = 101`，错误文本含 `budget_min1=FAIL`）；Zig `max_steps==0` `comptime` 为第二道墙 | 绿 |
| **C20** | `model.o` 禁止浮点/非整数能量参数（`3.5` 这类输入进不了离散模型） | **J20**（`test-forge.ps1` FN4） | 临时改 `edge 0 1 3.5`：解析层拒绝，编译 `exit = 101`，精确报错含 `必须是离散整数（禁止浮点/非整数），收到 '3.5'`（针词 `禁止浮点`） | 绿 |
| **C21** | 节点槽数 `slots` 非 `2^k`（非 2 幂正交格）必须编译期拒锻 | **J21**（`test-forge.ps1` S1） | 临时改 `slots 6`：`exit = 101`，报错含 `2^k`（明确拒绝非 2 幂格，不四舍五入凑格） | 绿 |
| **C22** | 词表槽双层口径严格分离：Zig 编译期只查 `2^k 且 ≥4`，`<12` 最小可用词表由运行期干净拒绝（非 panic） | **J22**（`test-forge.ps1` S2） | 临时改 `vocab_k 3`（`vocab_slots=8`）：`cargo build` **exit = 0**（过 Zig `2^3=8≥4` 编译墙）；运行生成的 `o-forge.exe` 干净 **exit = 2**（非 panic 崩溃码 `101`/`-107374...`），输出含 `运行期词表槽域外` 与 `需 >=12` | 绿 |
| **C23** | **模型驱动四语联动**：人只改 `model.o` 不改任何 `.idr/.zig/.hs/.rs` 文件，四语言产物同步更新且可运行 | **J23**（`test-forge.ps1` P1） | 只改 `model.o` 三处：`matrix_base 3→7`、`budget 64→96`、`cut 1 9→cut 2 8`。源码四语言文件一字未动，重编 **exit = 0**，运行 `o-forge.exe` **exit = 0**（16 绿），输出同时含矩阵 `[7, 14, 14, 21]`、预算 `budget=96` 与 Idris 凭据 `2/8 ≤ N=9` | 绿 |
| **C24** | 负例/联动实验结束后工程可字节级复原，不残留污染 | **J24**（`test-forge.ps1` RESTORE） | 恢复备份后 `model.o` SHA256 = `73D22751A3E3AC7B6013DD5A83C905781C19DB5FEFA030050123D3EA55532C5E`（与实验前逐字节一致），重编并运行 `o-forge.exe` **exit = 0**（16 绿） | 绿 |
| **C25** | **运行时彻底脱离 4 个编译器与工具链 PATH**：只拷产物到干净目录即可自检与交互 | **J25**（`test-forge.ps1` ISO） | 空临时目录只拷 `o-forge.exe` 与 `oforge_haskell.dll`，把进程 `PATH` 设为**仅 `C:\Windows\System32`**（无 zig/ghc/idris2/chez/cargo）：运行 `o-forge.exe` **exit = 0**（`绿 = 16，红 = 0`）；运行 `o-forge.exe repl` 输入 12 条指令序列（`chain clear`、`bridge 1 2 4` 孤证 `∅`、`reset`、`bridge 1 2 99` 冲突 `⊥`、`bridge 1 2 4` 旁证落桥、`ask 0 2=7`、`ask 0 3=12`、`close 1` Deferred、`matrix`、`prime 2` N1 域外 `∅`、`xfer 4 0 10 10` 拒第 5 转移、`quit`）全部命中预期，**exit = 0** | 绿 |
| **C26** | 单 Haskell RTS / 零串库：O-Forge 进程不与 `omodel` 或旧龟的 Haskell DLL 混链，Zig 静态链接无需额外 DLL | **J26**（`test-forge.ps1` LINK_ISOLATION，`objdump -p`） | `objdump -p target\release\o-forge.exe` 的 DLL 导入表中，Haskell 相关**仅有 `oforge_haskell.dll`**（其余为 KERNEL32/ucrt/WS2_32/bcryptprimitives 等 Windows 系统库），**不含** `omodel_haskell.dll` 或 `haskell_core.dll`，且静态含 `of_z_*` 符号；反向核 `omodel.exe` **仅导入 `omodel_haskell.dll`**，不含 `oforge_haskell.dll` / `haskell_core.dll` | 绿 |
| **C27** | 从零状态（删掉全部生成物与编译缓存）一键脚本可自动重生成四份中间代码并锻造成功 | **J27**（`clean.ps1` + `forge.ps1`） | 先确认删除列表已含 `idris\OForgeContract.idr` 与 `zig\oforge_config.zig`（删后两者 `Test-Path` 均为 False），再执行 `.\clean.ps1`（同时清空 `target\`、`build\`）后运行 `.\forge.ps1`：总耗时 **41.3 秒**，构建、链接审计、运行全部成功，`o-forge.exe` **exit = 0**（16 绿） | 绿 |
| **C28** | Cargo 默认运行入口收敛为唯一铁砧 `o-forge`，人不用记多个 `--bin` 名字 | **J28**（`cargo run --release --offline` 实测） | `Cargo.toml` 设 `default-run = "o-forge"`。在项目根目录不带 `--bin` 执行 `cargo run --release --offline`：输出 `Running ...target\release\o-forge.exe`，直接执行 O-Forge 16 格自检并 **exit = 0** | 绿 |
| **C29** | 新接入 O-Forge 构建层与 `default-run` 修改后，既有 `omodel`（v0.1）正向流水线完整可用 | **J29**（`.\run-omodel.ps1` 回归） | 在 O-Forge 全部代码合入后执行 `.\run-omodel.ps1`：`exit = 0`，输出 `O MODEL 停机结果：ACCEPT · exit code = 0`（`omodel` 仍 14 绿 / 1 黄 / 0 红 / 1 黑，保持原设计相位） | 绿 |
| **C30** | 旧 O model 负例门禁、旧龟工作台与旧负例门禁不受 O-Forge 层影响（负例依旧全拒、默认恢复全过） | **J30**（`run.ps1` + 两套旧负例套件） | 同一轮实测：`.\run.ps1` **exit = 0**；`.\test-omodel-negative.ps1` **exit = 0**（`8/8` 编译期违约全被拒 + `1/1` 运行期域外拒绝 + 自动恢复正向 `exit 0`）；`.\test-negative.ps1` **exit = 0**（`6/6` 违约全被拒 + 默认恢复 `exit 0`）。跑完后单独执行 `F:\O\zeno-tortoise\target\release\o-forge.exe` **exit = 0** | 绿 |
| **C31** | 交互铁砧在零工具链环境下支持动态改旁证链、切换对账结论、手工增删边与边界拒绝且账目可复验 | **J31**（独立 REPL 实测，再次剥离 `PATH` 到 `System32` 的空目录） | 向 `o-forge.exe repl` 依次输入 10 条指令（与 J25 的 12 条指令完全不重合），进程 **exit = 0**，逐条实测输出：① `chain 1 5 2 1 99` → 已设旁证 `1 -Δ(1)→ 5 -Δ(99)→ 2`；② `bridge 1 2 4` → 第 2 轮旁证链独立推出 `100` 对提案 `4` 判 `⊥(why=2)` **拒落账**；③ `chain 1 5 2 1 3` → 旁证改回 `1+3`；④ `bridge 1 2 4` → 第 2 轮 `4 vs 4` `why=1` **准予落桥**（主账变为 3 条边）；⑤ `add 2 2 9` → `[拒绝] 差值关系禁止自环 u == v`；⑥ `add 0 99 5` → `[拒绝] 坐标 (0,99) 越界（slots=8）`；⑦ `close 0` → `状态 = Deferred，aux=2`（需 2 新槽，不半写）；⑧ `del 0` → `已移除边 #0: (0, 1, 3)，剩余 2 条`；⑨ `ask 0 1` → `∅（状态 ∅，aux=1，外部裁判复核 一致 ✓）`（删边后确实从 `Real(3)` 变为 `∅`）；⑩ `quit` → 正常停机 | 绿 |
| **C32** | 账本与模型中所有未测量/超域/跨域未实现项一律标 `n/a` 单列，不得填 `0` 或塞进绿格冒充已测 | **J32**（元账本与运行期 `n/a` 审计核对） | ① `o-forge.exe` B11/B12 实测输出中「参考超域目标」单列计数（当前 `goal` 为 `(0,1),(0,2),(0,3)`，`goal 0 1` 的参考边合法在样本内，参考超域目标实测为 `0` 个**合法真计数 0**，并非把 `∅` 填成 `0`），非 Real 数值槽实测保持哨兵；② 本账本 32 行检验点全部有真实执行记录，`n/a` 项全部隔离在第七节清单与第八节保留位，未计入上方「绿=32」的检验断言内容之外、也未把任何未测项写成 `0` 或 `PASS` | 绿 |

---

## 六、三份参考稿之外的其他本地指针

- 当前层底本唯一正本：`docs\矩阵空缺与势能差_完整版.md`（SHA256 `b08939a9be04a450e28973323b56172e62054cc3b9e526fff666b9f0aaec8635`）。
- O model v0.1 引擎定义与 `model.o` 复用的纯函数来源：`docs\O模型_约束与检验账本.md`（32=2⁵ 行账本）与 `haskell\src\OModel.hs`。
- 本工程复用的 O model 核心函数在 `OModel.hs` 中的精确签名（O-Forge 不重写数学，只做薄包装 `OForgeEngine.hs`）：
  - `deriveDiffPure :: Int -> [(Int,Int,Integer)] -> (Int,Int) -> OStatus Integer`
  - `reconcilePure :: OStatus Integer -> OStatus Integer -> Reconcile`
  - `applyRulesPure :: [(Int,Int,Int)] -> [(Int,Int,Int)] -> Int -> Z4Res`
  - `structLossPure :: [(Int,Integer,Integer)] -> (Int,Int,Int,Int,OStatus Integer,Maybe Int)`
  - `meetPure :: OStatus a -> OStatus a -> OStatus a`

---

## 七、`n/a` 清单（未测量 / 未覆盖 / 跨域未实现项，严禁填 0 冒充已测）

| `n/a` 编号 | 项目 | 为什么是 `n/a` 而不是绿/0 |
|---|---|---|
| **NA-01** | `#0-010` 的 O12 完整物理回路（C++ 基底自私性训练循环、训练超参阈值、黑相训练动力学） | 原域在 **O12 C++ 物理世界**，本轮 O-Forge 只做了契约/类型跨基底同构迁移与确定性关系推演。O-Forge **没有**训练回路、没有学习率或损失阈值超参，阈值一律记 `n/a`，不填 `0` 不记绿。 |
| **NA-02** | `o-forge.exe` 在高并发多线程同时调用 Haskell FFI 时的线程安全性 | 当前 `hs_init` 单次初始化、REPL 与 batch 均为**单线程顺序调用**；多线程并发 FFI（尤其 GHC 轻量线程与 OS 线程边界）**未测量**，性能与正确性均标 `n/a`。 |
| **NA-03** | 节点规模 `slots > 1024` 或边数达到 `10^6` 量级时的 BFS 运行时性能与内存峰值 | `model.o` 语法层已限制 `slots ∈ [4,1024]` 且为 `2^k`，但**尚未实测** `slots=1024` 密集图下的耗时分布与峰值内存，标 `n/a`（不编造毫秒数）。 |
| **NA-04** | 非 `x86_64-pc-windows-gnu` 平台（Linux `.so`、macOS `.dylib`、MSVC ABI）的交叉编译与运行 | 本轮全部验证均在 Windows 10/11 x64 + MinGW `gcc` + GHC 9.8.4 环境完成；`forge.ps1` 中 `objdump` 路径为 Windows 本机路径，跨平台运行**未测**，标 `n/a`。 |
| **NA-05** | Idris 对任意业务数学性质（例如「任意 `via` 链差值之和必等于最短路径」的一般性全称定理）的自动化证明 | 当前 Idris 构建期证明覆盖 `Cut` 分母域 `1≤d≤nmax`、`mapTag` 标签等式、预算/词表最小值四项硬契约；`reconcile`/`derive` 的运行正确性由 Haskell 纯函数 + Rust 独立外部裁判实测核验，**全称数学定理证明**未做，标 `n/a`。 |
| **NA-06** | Haskell `OModel.hs` 中针对极端大整数 `Integer` 超 `i64::MAX` 时的跨 FFI 截断行为 | C ABI 边界统一使用 `c_longlong`（64 位有符号整数）。Haskell 内部 `deriveDiffPure` 用 `Integer` 无界整数，但经 FFI 写回 `*mut CLLong` 时若中间路径和超出 `[-2^63, 2^63-1]` 会发生截断；当前 `model.o` 限制 `abs(w) ≤ 10^6` 且 `slots ≤ 1024` 使最大路径差 `≤ 10^9 ≪ 2^63`，常规域内不会触发，但**专门构造 `w` 逼近上限并多跳累加的溢出负例未单测**，标 `n/a`。 |
| **NA-07** | 新标签字符串（未写在 Idris `mapTag` 既有子句里的字符串）映射到非 `TVoid` 期望值的合法性 | Idris 源文件 `OModel.idr` 的 `mapTag` 内建表只定义了既有标签（`stance=patrol` 等映射到 `TVoid`），其余字符串落 `mapTag` 默认分支；因此自定义新标签只能合法声明 `TVoid`（声明 `TZero` 会被 `Refl` 拒锻，同 FN2 机理）。其他标签→非 `TVoid` 的新映射规则未在 `OModel.idr` 里扩展，标 `n/a`。 |

---

## 八、保留位（4 = 2² 格，每格带 Where / What / If / How 四格 + 坐标 / 预言 / 校验三段）

保留位是给后续迭代预留的**显式接口位**，不塞进本轮 32 格绿账、不填 `0`、不计入 `exit 0` 条件；触发未满足条件时返回 `Deferred`（容量/预算保留）或 `n/a`（未测保留）。

### 保留位 R01 —— O12 基底自私性训练回路跨域接入位（`n/a` 保留）

- **四格**：
  - **Where（落在哪）**：未来独立模块 `haskell/src/O12Bridge.hs`（或 Rust 新节点 `O12SubstrateNode`）与 `model.o` 可选指令 `train_goal <target>`（当前语法**不支持**该指令，写了会被解析器拒为「未知指令」，这是有意的硬隔离）。
  - **What（放什么）**：O12 `#0-010` 原域的「类型=土地、编译器=重力」训练回路接口与基底自私性约束参数；参数未标定前一律 `n/a`。
  - **If（触发/不触发条件）**：只有当 `#0-010` 原档在 O12 C++ 物理世界里的阈值与训练目标正式给出并通过独立检验时，才允许把接口从 `n/a` 转为可测绿；在此之前任何「已接通 O12 训练」的说法都判违规。
  - **How（怎么验）**：新增独立脚本 `test-o12-bridge.ps1`，走完整负例门禁（改坏阈值必拒）+ 外部裁判对账。
- **三段**：
  - **坐标**：`model.o` 保留字域扩展位 `R01`（指令索引位 1 号扩展槽，不占现有 0..14 指令索引；当前 `maptag` 格位 `TVoid` 即 `∅`）。
  - **预言**：在 NA-01 未闭环前，任何对 `R01` 的数值输出都只能是 `∅` 或 `n/a`，绝不可能是 `0` 或 `Real`。
  - **校验**：`cargo build --release --offline` 在 `model.o` 出现未注册 `train_goal` 指令时必须 `exit 101` 拒锻。

### 保留位 R02 —— 多路独立旁证（>2 册超图对账）扩展位

- **四格**：
  - **Where（落在哪）**：`ForgeAnvil::evaluate_bridge`（`src\bin\o-forge.rs`）与 `via` 指令扩展（当前 `via` 最多 1 条 `u - mid - v` 二段链，提供第 1 册裸主账 + 第 2 册旁证链 = 2 册正交位）。
  - **What（放什么）**：多旁证子图集合与多数决/全票一致对账策略配置（当前裁决固定为「冲突优先 `⊥` > 任一独立册双证一致 `Real` > 孤证 `∅`」）。
  - **If（触发/不触发条件）**：只有给出「多册部分互相冲突时取子集合取还是全域拒落」的形式化裁决规则并通过负例测试后才启用；当前多余 `via` 一律拒锻（保持单值无歧义）。
  - **How（怎么验）**：在 `test-forge.ps1` 扩展多旁证冲突子例，断言绝不静默取均值或忽略冲突册。
- **三段**：
  - **坐标**：`model.o` `via` 指令第 2 槽位（当前契约「最多 1 次 `via`」守门处）。
  - **预言**：在未扩展前，写入 2 行不同 `via` 必须 100% 编译失败（`exit 101`）并提示 `via` 重复。
  - **校验**：`build.rs` `parse_model_o` 对 `via.is_some()` 分支返回 `Err` 的既有检查。

### 保留位 R03 —— 跨平台打包与单文件静态分发位

- **四格**：
  - **Where（落在哪）**：`forge.ps1`（链接检查与拷贝逻辑）与 Haskell 链接方式（当前为 `oforge_haskell.dll` 外置双文件分发）。
  - **What（放什么）**：把 Haskell 静态运行时直接链进单个 `.exe` 或打包 `.zip` 绿色便携包（含自校验 SHA256 清单）。
  - **If（触发/不触发条件）**：在保持「单 Haskell RTS（`objdump` 只出现 1 个 Haskell 运行时实体）」前提下才能合并静态库；若静态链接导致 GHC 自动拖入第二份 RTS 或链接失败，保持当前双文件方案不退化。
  - **How（怎么验）**：在无工具链 `PATH` 隔离目录对打包产物重跑 J25 与 J31 全部指令断言。
- **三段**：
  - **坐标**：`forge.ps1` 链接审计段与发布目录 `dist\`（当前未建 `dist\`，标 `n/a`）。
  - **预言**：当前直接删除 `oforge_haskell.dll` 后双击 `o-forge.exe` 必因缺 DLL 启动失败（Windows 报错），证明 Haskell 确实走该单一动态库而非假链接。
  - **校验**：`objdump -p o-forge.exe` 中 DLL 列表含 `oforge_haskell.dll` 且不含 `omodel_haskell.dll`（已由 J26 实测）。

### 保留位 R04 —— 结构对齐误差 `loss` 的批间趋势账本与黄相接口位

- **四格**：
  - **Where（落在哪）**：`ForgeAnvil::structural_report` 与 batch 输出汇总段（当前 batch 是**模型内自检**，只有绿/红；外部探针值未回锚时保持 `∅` 不判铁砧故障）。
  - **What（放什么）**：跨多次推演记录 `structLossPure` 的时间序列轨迹与「外部探针尚未回锚」的**黄相**计数位（对齐 `omodel` v0.1 中 `K14` 黄相口径）。
  - **If（触发/不触发条件）**：当用户向铁砧提交一个来自外部、尚无第二独立册回锚的目标关系时，可标记黄相待核；在缺乏外部探针输入源时该计数保持未激活，不硬造黄相。
  - **How（怎么验）**：构造一条仅有孤证的外部探针目标，断言 `check` 给出 `∅`（孤证 `why=3`）而不把它当 `0` 误差或 `⊥` 冲突。
- **三段**：
  - **坐标**：batch 台账四相汇总行（当前固定 `黄 = 0，黑 = 0`，因为 batch 只跑内部自洽契约，不引入未回锚外部探针）与 `BridgeAudit` `rec_round1.why == 3` 分支。
  - **预言**：对未落桥的 `ask` 与 `check`，孤证必给 `∅`（哨兵不动）而非 `0`；只有当外部探针簿正式接入后黄相才允许非零。
  - **校验**：B09 中 `g_lonely`（`why=3`、`raw_out[1]==SENTINEL`）断言（J09 已实测绿）。
