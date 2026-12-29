# O 模型（omodel）设计定义体与约束↔检验账本（1:1）

> **一句话定义（指针）**：O 模型是以 `F:\O\zeno-tortoise` 为唯一合集根目录、由 **Idris 2 证明壳 + Zig comptime 契约眼 + Haskell 纯函数推演核 + Rust 身体/外部裁判**四层构成的**确定性关系推演引擎**；定义体全文留本地（本文件与四份源码），交接只发本指针。
> 源码坐标：`idris/OModel.idr`、`zig/omodel.zig`、`haskell/src/OModel.hs`、`src/bin/omodel.rs`，构建编排 `build.rs`。
> 复跑入口：`.\run-omodel.ps1`（正向）与 `.\test-omodel-negative.ps1`（负例对撞）。

---

## 〇、域声明与口径边界（引用前必读，缺声明即越域）

1. **`#0-010` 原域声明（O12 域）**：`#0-010` 的正本属于 **O12 域**——模型活在 **C++ 物理世界**（类型 = 土地、编译器 = 重力、生命周期 = 空气），立场核心是**基底自私性**；其 §4「基底自私性训练回路」原档明写**未开工、阈值 `n/a`**。
   - 本次工作是**跨基底同构迁移**：只把「类型即物理、契约即重力、封装不可逆拆」的结构律迁移到本合集的四语言类型层 / comptime / Rust 私有封装里。
   - **不改写 `#0-010` 正本状态**，不宣称 O12 的 C++ 训练回路已开工或已测。
2. **O 编号纪律**：遵守 O17 规矩「只保留 O17 编号，内部加段在 `9-…` 排队，不开 O18」。因此 O model 作为本合集内的子二进制 **`omodel`** 落地（`Cargo.toml` 中 `default-run = "omodel"`），**不占新 O 编号、不改 `F:\O\O17` 下任何文件**。
3. **O 模型本体论口径**：O 模型是**确定性关系推演引擎**（自指结构、关系符号套用），**不是概率模型、不是统计语言模型**；禁止用「预测下一个字符」「概率分布」「交叉熵」定义它。它的 `loss` 是**结构对齐误差**（全对齐才给出真数值 `Real(0)`；缺关系为 `∅` 且不进求和；矛盾为 `⊥`），不是概率损失。
4. **N1 减法质数定义域声明**：本工程沿用 **O8 减法质数定义域：`n < 3` 为域外（0、1、2 一律拒绝，返回 `-1`）**，这与标准数论「2 是质数」不同。本文件及代码中所有「质数桶 / 质数判定」均在此域内成立，引用前必须先声明该域。
5. **当前层符号声明（`⊖` 非 `⊕`）**：当前层唯一正本底本 `01`（`docs\矩阵空缺与势能差_完整版.md`，第十节）明写**「弃 `⊕` 用 `⊖`」**：`⊖` 是**重标定 / 翻面**，差异是从一段未分之物里**减**出来的（`1-0=∅`、`1-∅`），不是两项并置合多一份（`⊕` 的「合」暗示会让 `∅` 混进 `∑ΔE` 求和、破坏守恒）。
   - `01` 原文中仅存的 3 处 `⊕` 字符全部是「弃 `⊕`」的元说明，不是活动算符。
   - 档案 `02_中间层_观察也是刀版.md` 里的 7 处 `⊕` 属旧中间层原版：**按底本「每走到 1，1 降中间层」降中间层，不被推翻，原样封存不改字**。
6. **四相台账与未测纪律**：
   - **绿（Green）= 已证**：外部裁判实跑核验通过（`exit 0` / 预期违约被编译器拒绝）。
   - **黄（Yellow）= 待核**：局部事实已隔离或已证，但关系值缺少第二独立证据回锚，孤证不给真。
   - **红（Red）= 判负**：外部裁判判定违约/断言失败（任一红相即 `omodel.exe` 输出 `REJECT` 并非零退出）。
   - **黑（Black）= 未到的路**：未开工 / 未证项，标 `n/a` 或 `∅` 占位，**绝不填 0 冒充已测**。
   - O-WIKI `open-self-purpose`（模型自发为自己写代码）当前状态为**未证 `∅`**，本工程任何文档与运行输出均不得宣称已实现。

---

## 一、为什么以前「我一弄它就收不过来了」——四个死根因与硬修法

死结论：不是模型玄学收不住，而是**物理散落 + 多正本 + 环境错配 + 永不收口的契约 + 本机 Cargo 遍历假死**叠在一起。现已逐条用代码和目录硬约束钉死。

| # | 根因（实测铁证） | 后果 | 本次落地的硬修法（已实测） |
|---|---|---|---|
| 1 | **跨环境错位 + 工具链未标定**：压缩包内 `04` 铁证上一棒在**断外网 Linux 沙箱**里做，Rust/Zig/Idris/Haskell 四套工具链一套都没装，退回用 `g++` 写了 `zeno_probe.cpp`（`05`）并自标「工具链未标定」 | 在一台机器上写定义，在另一台没编译器的机器上假装验证，两边结果永远合不拢 | 全部收拢回本机 Windows `F:\O\zeno-tortoise`，直接用本机已装好的 **Rust 1.100.1 / Zig 0.17.1 / Idris 2 0.8.0 / GHC 9.8.4** 真编译、真链接、真运行；`04`、`05` 作为历史实况归档进 `docs\档案\`，不再冒充四语言验证 |
| 2 | **多份文本谁是正本不清**：zip 内 `01` 是当前层底本，`02` 是旧 `⊕` 中间层，`03` 是 7 条不进账补录，`README` 是角色表；档案 README 又要求「回看只翻 `01`」 | 改的时候不知道改哪份，把补录或旧中间层并进了主定义，越弄越散 | **唯一正本原则**：实测 `01` 的 SHA256（`b08939a9…`）与合集已有 `docs\矩阵空缺与势能差_完整版.md` **64 位完全一致**，故 `01` 正本只留在 `docs\矩阵空缺与势能差_完整版.md` **不复制第二份**；`02/03/04/05/README` 五个文件原样进 `docs\档案\`（字节哈希与 zip 完全一致，正文一字未改）。查当前定义只翻 `docs\矩阵空缺与势能差_完整版.md` |
| 3 | **原演示永不收口**：旧工作台在象限 Ⅰ 固定 `T(n)=n^c` 下恒判「预算内不可填平 → 交付失败」 | 跑多少次都是「交付失败」，看起来永远收不回来 | O model 改为**预算硬上界 + 有限步内必然停机**（`max_steps=64` 由 Zig comptime 把守，倒计时门 `B(t)` 只减不增），停机时必交四类清楚账目之一：`Real` 定值 / `∅` 精确缝坐标 / `⊥` 冲突 witness 边号 / `Deferred` 保留接口位；**`∅` 绝不填 0** |
| 4 | **本机 `cargo build` 假死十几分钟 + 工程封装/链接暗伤** | ① 实测根因：项目不在有效 git 仓库，Cargo 计算包源文件列表时**递归扫描了包内 `tools/`（4.18GB 工具链、十几万小文件）**，表现为 `cargo build` 0 字节输出假死 25 分钟以上；② Rust「子模块可见父模块私有字段」导致外层能偷改 `Membrane.inner`；③ `build.rs` 全局 `rustc-link-lib` 会把两个 Haskell DLL 混链进同一 exe，造成双 Haskell RTS 同进程隐患 | ① `Cargo.toml` 加 `exclude` 排除 `tools/**` 等重目录 + 全程 `cargo build --offline`：**`target\` 与 `build\` 全删后从零四语言全量构建仅 32.7 秒完成**；② `Core` / `Membrane` / `VoidPort` 整体收进私有模块 `membrane_layer`，外层只能走受控方法（负例 `ONR2` 实测外部写 `inner` 触发 `E0616` 编译拒绝）；③ 删除 `build.rs` 全局 `rustc-link-lib`，改为各 bin 自己 `#[link(...)]` 精准挂库，`run-omodel.ps1` 用 `objdump` 强制核验 `omodel.exe` 只链 `omodel_haskell.dll`、绝不链 `haskell_core.dll` |

---

## 二、四引擎编号与符号编码（0 基，本工程定义）

> 说明：以下 **0..3 四个引擎编号为本工程（O model 在芝诺的龟合集内）的明确定义**，**不是**底本附三里「蒸发」掉的裸编号；本模型没有 4 号引擎（`engineName(4) = Nothing`，Zig/Rust 同步验证）。

| 槽位（0 基） | 引擎名 | 干什么（确定性规则） | 代码锚点 |
|---|---|---|---|
| **0** | 前缀减法 `⊖`（N3 排序与预算门控） | 在 `max_steps` 硬预算内按 N3 三序（**质数桶 > Strategy**；**同桶 Strategy > 最长匹配**；**同条件 0 基 id 小者优先**）切前缀；每刀扣倒计时 `B(t)`；字节守恒；切不动交出精确缝字节坐标与 `∅` | Rust `cut_once` / `prefix_subtract` + Zig `om_z_prime_pref` / `om_z_countdown_gate` + Idris `subTake`/`subDrop` 长度守恒定理 |
| **1** | 关系符号套用与差值势能推演 | Z4 整数模 4 阶码关系复合（单轮闭包，去重字典序，附母边下标对）+ 差值势能 BFS（整数精确、Int64 保护）；缓冲超 `cap` 给 `Deferred` 不半写；不可达给 `∅` | Haskell `om_hs_apply_rules`、`om_hs_derive_diff` + Idris `Tri` / `meet` |
| **2** | 对账审计 | 双账 reconcile：**孤证不给真**（`why=3` 返回 `∅`）；**双证同值**才给 `Real`（`why=1`）；**双证冲突判 `⊥`**（`why=2`）绝不取均值；单册 `⊥` 透传 `why=4`；坏边由 `witness` 指认具体边号 | Haskell `om_hs_reconcile`、`om_hs_derive_diff`（`outAux`=witness 边号） |
| **3** | 结构对齐误差与守恒转移 | `struct_loss` 汇总目标差值对齐情况：全对齐 → `Real(0)`；存在 `∅`/`Deferred` 开口 → 总误差为 `∅` 不进求和、记首处开口下标；存在 `⊥` → `Fail(3)`。守恒转移恰好 4 种（`2^2`），金额双边记账总额恒定，填不平记独立锚点簿，翻转对合 | Haskell `om_hs_struct_loss` + Rust `TransferLedger` + Idris `TransferKind` 与 `flipT` 对合定理 |

**Z4 关系阶码（模 4 整数群，不用浮点虚数陪跑）**：

| 阶码 | 符号 | 模 4 意义 | 复合示例 |
|---|---|---|---|
| `0` | `R0` | `1` | `R90 ∘ R90 = R180`（`1 + 1 = 2 (mod 4)`），本次实跑推出 `(0 -[R180]-> 2)`、`(1 -[R180]-> 3)` |
| `1` | `R90` | `i` | 阶码编码是关系算子阶码，不是普通数值加减 |
| `2` | `R180` | `-1` | 域外阶码（`<0` 或 `>3`）由 Zig/Rust 层拒绝 |
| `3` | `R270` | `-i` | `meet` 状态码同样是 `0..3` 四态，无第 5 态 |

**`meet` 四态合流格律（Zig × Haskell × Rust 三表 16 组交叉核对 0 不一致）**：状态码 `0=Empty(∅)`、`1=Real`、`2=Deferred`、`3=Fail(⊥)`。规则：任一为 `Fail` → `Fail`（吸收一切）；无 `Fail` 时任一为 `Empty` 且另一方为 `Real` 或 `Deferred` → `Empty`（`∅` 不跟值凑合）；`Deferred` 遇 `Real`/`Deferred` → `Deferred`；`Real` 遇 `Real` → `Real`。（具体以 Idris `meet` 16 分支定义及三端 16 组实测表为准。）

---

## 三、四语言职责、运行时连接与工程硬边界

| 层 | 语言 / 版本 | 在 O model 中的职责 | 源文件 / 产物 | 与 Rust 主程序的连接方式（如实标注） |
|---|---|---|---|---|
| 壳（证明） | **Idris 2 0.8.0**（Chez Scheme 10.4.1 后端） | `Tri` 与 `mapTag`（`stance=patrol → TVoid`，且证 `TVoid` 非 `TZero`）；`OStatus` 四态与 `meet` 16 分支格律定理；`subTake/subDrop` 长度守恒；`TransferKind` 四转移完备与 `flipT` 对合；`Cut nmax` 的 `1≤d≤nmax` 类型证明；`Phase` 四相；`engineName` 0..3 无 4 | `idris/OModel.idr` → `build/om_idris/exec/omodel_proof.cmd` | **C ABI FFI：`n/a`**（Idris2 0.8.0 的 `%export` 只支持 JS 后端，Chez 后端无 C 导出，不做假 FFI）。采用**双硬门禁**：① `build.rs` 调 `idris2` 编译，类型证明不过则 `cargo build` 直接失败；编译后自动执行 `omodel_proof.cmd`，其 16 行输出与 `OM_EXPECTED` 逐字核对，不一致即拒建；② `omodel.exe` 运行期再次调起该进程，核对 16 行见证一致（`J01`） |
| 眼（契约） | **Zig 0.17.1** | `comptime` 硬拦 `max_steps==0`（且 ≤65536）、`vocab_slots` 非 `2^k` 或 `<4`、`state_slots != 4`、`transfer_slots != 4`；纯减法循环判 N1 质数域（`n<3 → -1`）；倒计时门 `B(t)` 每步减 1；`meet` 表导出 | `zig/omodel.zig` + `zig/om_config.zig`（`build.rs` 自动生成）→ `build/omodel_zig.lib` | **真 C ABI 静态库 FFI**：`#[link(name = "omodel_zig", kind = "static")]`（仅 `omodel` bin 挂载） |
| 神经（核算） | **Haskell (GHC) 9.8.4** | 5 个纯函数内核：`meet`、差值 BFS、双账 reconcile、Z4 单轮闭包（容量门 `Deferred`）、结构对齐 `struct_loss`（折后统一判 `totalStatus`）；`hs_init`/`hs_exit` 管 RTS | `haskell/src/OModel.hs` → `build/omodel_haskell.dll`（拷至 `target/release/`） | **真 C ABI 动态库 FFI**：`#[link(name = "omodel_haskell", kind = "dylib")]`；`hs_init` 最先调、`hs_exit` 最后调。**统一 FFI 纪律**：返回码 `1` 只代表函数调用执行了；业务状态走 `outStatus`（`0/1/2/3`）；`outVal` **只在 `outStatus==1 (Real)` 时写入**，其余状态保持调用方哨兵 `0xDEADBEEF` 不动 |
| 腿（身体/裁判） | **Rust 1.100.1**（gnu） | 主流程编排、词表 16 槽（含 0 号 `S0` 与 12..15 保留槽）构建与 `≥12` 运行期容量门、N3 排序与预算倒计时门、私有封装 `mod membrane_layer`（`Core` / `Membrane` / 私有 `VoidPort`）、`OValue` 非 Real 变体无数值字段、`TransferLedger`、16 格四相台账与外部裁判 exit code | `src/bin/omodel.rs` → `target/release/omodel.exe` | 主程序；与旧工作台 `src/main.rs`（`zeno-tortoise.exe`）同 crate 双 bin 共存、各自只链自己的 Haskell 库（单 RTS 隔离） |

**`∅` 与 `0` 的三重硬隔离**：
1. **类型层（Idris + Rust）**：Idris `TVoid` 不能造 `IsZero` / `TZero` 证人；Rust `OValue` 的非 `Real` 变体不携带数值字段，写 `OValue + 1` 直接 `E0369` 编译失败。
2. **值语义层（FFI 哨兵）**：`∅` / `Deferred` / `⊥` 时 `outVal` 保持 `0xDEADBEEF` 哨兵不动，「真算出来是 0」与「根本没值是 `∅`」物理可区分。
3. **求和隔离**：`struct_loss` 里 `void_count>0` 或 `defer_count>0` 时总误差返回 `Nothing`（状态 `∅`），`∑` 只累加对齐项而总额状态标 `∅`，绝不拿部分和冒充闭合。

---

## 四、约束条目 ↔ 检验点 逐行 1:1 主账本（32 = 2^5 格）

- 格数：`32 = 2^5`（`2^k` 完备正交格纪律，基准 `4=2^2` 双轴四分，拒绝非 2 幂三分法）。
- 编号纪律：左起 `C01↔J01` 至 `C32↔J32` **逐行严格 1:1**（第 `k` 行约束 `C_k` 只对应第 `k` 行检验点 `J_k`）。
- 「工程内检验锚点」列给出该检验点在源码/脚本里的真实标识；其中第 1–16 行与 `omodel.exe` 自打印的 16 格相位台账一一对应（源码内部 14 个绿相标签名为 `J01…J14`，黄相标签名为 `K14_external_probe_value_unanchored`，黑相标签名为 `K15_substrate_selfish_training_loop`）。
- **实测汇总（2026-12-23，本机 Windows）**：**绿 = 29，黄 = 1（第 15 行），红 = 0，黑 = 2（第 16、17 行）**，合计 `29+1+0+2 = 32`。**黄相与黑相绝不计入绿测通过数，未测项标 `n/a` / `∅` 不填零。**

| 行号 | 约束↔检验（1:1） | 约束条目（硬约束） | 工程内检验锚点 | 检验方法（可复跑） | 本轮实测证据 | 相态 |
|---|---|---|---|---|---|---|
| 1 | C01 ↔ J01 | Idris 壳证明全部 `total`/定理成立，构建期与运行期 16 项见证逐字一致 | `omodel` 源码 `J01_idris_type_proofs` + `build.rs::gen_om_idris` | `.\run-omodel.ps1`（内部自动编 Idris 并跑见证） | Idris 编译与见证进程 `exit=0`，16 行（`domain_and_s0` … `cut_9_1_11=out_of_domain_na`）与 `OM_EXPECTED` 完全一致 | 绿 |
| 2 | C02 ↔ J02 | Zig comptime 格数与预算契约：`vocab_slots` 为 `2^k` 且 ≥4、`state_slots=4`、`transfer_slots=4`、`max_steps>0` | `omodel` 源码 `J02_zig_2k_contracts` | `.\run-omodel.ps1` | 实测 `vocab_slots=16 (2^4)`、`state_slots=4`、`transfer_slots=4`、`max_steps=64` | 绿 |
| 3 | C03 ↔ J03 | 四态 `meet` 格律在 Zig、Haskell、Rust 三端 4×4=16 组结果必须全等 | `omodel` 源码 `J03_triple_meet_lattice` | `.\run-omodel.ps1` | 三份表 16 组交叉核对，不一致数 = `0` | 绿 |
| 4 | C04 ↔ J04 | N1 减法质数域 `n<3` 为域外：`0/1/2` 返回 `-1`（禁止把 2 判成质数），质数与合数判定正确 | `omodel` 源码 `J04_n1_prime_domain` | `.\run-omodel.ps1` | `[(0,-1),(1,-1),(2,-1),(3,1),(5,1),(7,1),(9,0),(11,1)]` 全中 | 绿 |
| 5 | C05 ↔ J05 | 前缀减法 `⊖` 守 N3 三序 + UTF-8 字节守恒 + 预算倒计时门 | `omodel` 源码 `J05_prefix_sub_complete_and_n3` | `.\run-omodel.ps1` | 句 A（27 字节）4 刀 `老张 ⊖ 把差值 ⊖ 减了 ⊖ 三次` Real 闭合；三条 N3 断言全绿：`'把差值'(s=9)` 胜 `'把差'(s=1)`、`'清单'(2字,s=1)` 胜 `'清单核了'(4字,s=5)`、`id=7` 胜 `id=20` | 绿 |
| 6 | C06 ↔ J06 | 切不动交出精确 `∅` 缝坐标与缝文本，未编码标签 `TVoid` 标量 = `None`（≠ `TZero` 的 `Some(0)`） | `omodel` 源码 `J06_unmapped_tag_is_void_not_zero` | `.\run-omodel.ps1` | 句 B `"老张把差值保家卫国减了三次"` 停在 `byte=15`（`"老张把差值"` 为 15 字节），交出 `∅` 与 `"保家卫国减了三次"`；`stance=patrol → TVoid (None)` | 绿 |
| 7 | C07 ↔ J07 | 膜方向律 `A=A+M(A)`：`M(A)` 从 `Core` 构造、外部不可直写 `inner`、毒标签进不来内核 | `omodel` 源码 `J07_membrane_void_port_isolation` | `.\run-omodel.ps1` | 向 `port#0` 灌 `"stance=保家卫国"` → `TVoid`，接口裁决 `Empty(∅)`，内核边数 `2 -> 2` 不变 | 绿 |
| 8 | C08 ↔ J08 | 缺关系桥时差值为 `∅`、总结构误差为 `∅` 不进求和，FFI 哨兵 `0xDEADBEEF` 不被改写 | `omodel` 源码 `J08_missing_bridge_gives_void_loss` | `.\run-omodel.ps1` | 主账 `[(0,1,3),(2,3,5)]`：`0→1=3`，`0→2=∅`，`0→3=∅`，`total_err=∅`，哨兵未动 | 绿 |
| 9 | C09 ↔ J09 | Z4 复合用整数模 4 阶码并带母边见证；输出缓冲不足给 `Deferred` 且不半写边数组 | `omodel` 源码 `J09_z4_relation_compose_and_deferred_cap` | `.\run-omodel.ps1` | 3 条 R90 边单轮推出 2 条 R180 新边（`(0->2, 母#0,#1)`、`(1->3, 母#1,#2)`）；`cap=1` 触发 `Deferred(2)`，`outAux=2`（所需槽数），不半写、哨兵不动 | 绿 |
| 10 | C10 ↔ J10 | 孤证不给真、双证同值才给真、冲突判 `⊥` 不取均值 | `omodel` 源码 `J10_dual_book_no_lonely_truth_no_mean` | `.\run-omodel.ps1` | B 册孤证 `1→2=4` 对 A 册 `∅` → `∅ (why=3)`；独立链 `1→5→2` 双证 `4=4` → `Real(4) (why=1)`；反事实 `99≠4` → `⊥ (why=2)`，绝不平均成 51.5 | 绿 |
| 11 | C11 ↔ J11 | 所有目标关系全对齐时，结构误差唯一合法真数值 `Real(0)` 才允许出现 | `omodel` 源码 `J11_aligned_loss_true_zero` | `.\run-omodel.ps1` | 双证落桥后 `0→1=3, 0→2=7, 0→3=12`，`aligned=3/3`，`total_err=Real(0)` 且状态码 `1` | 绿 |
| 12 | C12 ↔ J12 | 混入冲突坏边返回 `⊥` 并精确指认 `witness` 边号，原主账零污染 | `omodel` 源码 `J12_witness_edge_audit_no_pollution` | `.\run-omodel.ps1` | 污染副本追加坏边下标 3（`len()-1`）后返回 `⊥@witness_edge#3`；原主账 `0→2` 仍为 `7` | 绿 |
| 13 | C13 ↔ J13 | 外部目标无证据时总误差保持 `∅`（哨兵不动）并给出首处开口下标 | `omodel` 源码 `J13_external_probe_keeps_loss_void` | `.\run-omodel.ps1` | 含外部探针 `0→4` 的目标集：`aligned=3/4, void=1, total_err=∅`，首处开口下标 = `Some(3)` | 绿 |
| 14 | C14 ↔ J14 | 四种守恒转移总额恒定、填不平进锚点簿、对偶翻转对合、第 5 种转移拒绝 | `omodel` 源码 `J14_four_transfer_conservation` | `.\run-omodel.ps1` | 初始 `[100,100,100,100]` 总额 400；四笔后 `bal=[100,100,85,115]`、`anchor=[0,0,15,0]`，总额恒为 400；翻转对合成立，请求 `kind=4` 被拒 | 绿 |
| 15 | C15 ↔ J15 | 外部探针 `0→4` 已隔离登记在接口槽，但在第二独立证据回锚前其关系值不得计入已标定集合 | `K14_external_probe_value_unanchored`（坐标 `port#1`） | `.\run-omodel.ps1` | 探针 `0→4` 已登记于接口槽 `#1`（状态 `∅`）并如实打出黄相；关系值回锚证据不足，保持待核 | **黄** |
| 16 | C16 ↔ J16 | `#0-010`（O12 域）§4 基底自私性训练回路原档未开工、阈值 `n/a`，不得冒充已实装已测 | `K15_substrate_selfish_training_loop` | `.\run-omodel.ps1` | 台账黑相如实声明「训练回路本身仍 `n/a`」；训练回路本身未实现、未测 | **黑（`n/a`）** |
| 17 | C17 ↔ J17 | O-WIKI `open-self-purpose`（模型自发为自己写代码）未证，必须标 `∅`/`n/a` 不得宣称实现 | `omodel` 末段「未测保留（n/a / 黑相）」输出审计 | `.\run-omodel.ps1` | 实跑输出明写「自发为自己写代码同属未证 `∅`（O-WIKI open-self-purpose），均不冒充已证」；该能力本身未实现 | **黑（未证 `∅` / `n/a`）** |
| 18 | C18 ↔ J18 | 禁止给 `∅`（`TVoid`）谎造 `TZero` 数值证人 | `test-omodel-negative.ps1` `ONC1` | `.\test-omodel-negative.ps1` | Idris `--check` 拒绝，`exit=1`：`Mismatch between: TZero and TVoid` | 绿 |
| 19 | C19 ↔ J19 | 禁止在分母上限 `N=9` 下构造 `1/11` 域外刻度类型项 | `ONC2` | `.\test-omodel-negative.ps1` | Idris 拒绝，`exit=1`：`Can't find an implementation for LTE 11 9` | 绿 |
| 20 | C20 ↔ J20 | `OStatus` 匹配必须 `total` 完备，禁止漏掉 `Deferred` 保留接口态 | `ONC3` | `.\test-omodel-negative.ps1` | Idris 拒绝，`exit=1`：`bad is not covering` | 绿 |
| 21 | C21 ↔ J21 | 预算 `max_steps` 不得为 0（禁止 0 预算冒充已标定） | `ONZ1` | `.\test-omodel-negative.ps1` | 临时将 `max_steps=0` 写入 `om_config.zig` 测试，Zig `@compileError` 拒绝（cargo `exit=1`），测后字节级恢复 | 绿 |
| 22 | C22 ↔ J22 | 词表槽数必须是 `≥4` 的 `2^k`，`vocab_slots=6` 违约 | `ONZ2` | `.\test-omodel-negative.ps1` | Zig comptime `error: 词表结构律违反：槽数 6 不是 >=4 的 2^k`，cargo `exit=1` | 绿 |
| 23 | C23 ↔ J23 | 转移槽数必须恒为 `4=2^2`，`transfer_slots=8` 违约 | `ONZ3` | `.\test-omodel-negative.ps1` | Zig comptime `error: 转移格违约`，cargo `exit=1` | 绿 |
| 24 | C24 ↔ J24 | 含 `∅` 的 Rust `OValue` 不得直接做数值加法（如 `+ 1`） | `ONR1` | `.\test-omodel-negative.ps1` | `rustc` 编译拒绝，`E0369: cannot add {integer} to OValue` | 绿 |
| 25 | C25 ↔ J25 | 外层/兄弟模块不得私有写 `Membrane.inner` 逆拆换芯（`M(A)+A=A`） | `ONR2`（兄弟模块 `outside` 写私有字段测试） | `.\test-omodel-negative.ps1` | `rustc` 编译拒绝，`E0616: field inner of struct membrane_layer::Membrane is private` | 绿 |
| 26 | C26 ↔ J26 | 运行期词表槽容量 `<12`（最小必需槽数）时必须干净退出码拒绝，不得 panic 或截断凑合 | `RUNTIME_GATE`（`OM_VOCAB_K=2`） | `.\test-omodel-negative.ps1` | `vocab_slots=4=2^2` 过了 Zig `2^k` 契约但 `<12`，`omodel.exe` 返回 `exit=2` 且输出含「词表槽域外拒绝」 | 绿 |
| 27 | C27 ↔ J27 | 接入 O model 后旧工作台 `zeno-tortoise.exe` 正向功能不受影响 | `run.ps1` 端到端运行 | `.\run.ps1` | 本轮实测 `.\run.ps1` `exit=0`，`zeno-tortoise.exe` 与 `omodel.exe` 均在 `target\release\` 正常产出 | 绿 |
| 28 | C28 ↔ J28 | 旧工作台 6 项编译期契约负例（NC1–NC4、Z1–Z2）仍须全部拒绝并自动恢复默认 | `test-negative.ps1` 套件 | `.\test-negative.ps1`（已加 `--offline`） | 本轮实测 `NEGATIVE SUITE PASS（6/6 违约均被拒绝，默认构建已恢复 exit 0）`，脚本 `exit=0` | 绿 |
| 29 | C29 ↔ J29 | `omodel.exe` 必须链接 `omodel_haskell.dll` 且严禁链入旧 `haskell_core.dll`（单 RTS 隔离） | `run-omodel.ps1` 内 `objdump -p` DLL 审计 | `.\run-omodel.ps1` | `objdump` 实测只挂 `omodel_haskell.dll`、不挂 `haskell_core.dll`（旧 `zeno-tortoise.exe` 独立挂 `haskell_core.dll`） | 绿 |
| 30 | C30 ↔ J30 | Rust 主体零警告编译；库链接用各 bin `#[link]` 局部声明，不用 `build.rs` 全局 `rustc-link-lib` 污染所有 target | `cargo build --release --offline` 编译输出审计 | `.\build.ps1` / `.\run-omodel.ps1` | 清零全量编译 `Finished release profile`，Rust `warning` 数 = `0` | 绿 |
| 31 | C31 ↔ J31 | `Cargo.toml` `exclude` 必须排除 `tools/**`、`build/**`、`target*/**` 等重目录，构建走 `--offline`，防止非 git 环境下 Cargo 递归扫描 4.18GB `tools/` 假死 | 清零全量构建计时与完成度实测 | `.\clean.ps1` 后 `.\run-omodel.ps1 -Clean` | 删除 `target\` 与 `build\` 后从零四语言全量构建 + 链接审计 + 运行总耗时 **32.7s**，最终 `ACCEPT · exit code = 0` | 绿 |
| 32 | C32 ↔ J32 | 底本 `01` 唯一正本不双写；归档 `02/03/04/05/README` 字节哈希与压缩包原件完全一致；测试后 `om_config.zig` 恢复默认 | SHA256 逐文件对账 + `om_config.zig` 读回核对 | `Get-FileHash -Algorithm SHA256` + `Get-Content zig\om_config.zig` | 下表 6 个文件 SHA256 与源端 64 位全等；`om_config.zig` 已恢复 `max_steps=64, vocab_k=4, vocab_slots=16, state_slots=4, transfer_slots=4` | 绿 |

---

## 五、档案与底本归档索引（唯一正本 + 字节级哈希）

来源：`zeno-tortoise-档案.zip`（UTF-8 文件名，在 Linux vm 解包修正 cp437/gbk 文件名乱码后按原字节提取，逐文件 SHA256 核对后落盘 Windows）。

| zip 内编号 | 角色（按档案自带 README 口径） | 落盘位置（Windows `F:\O\zeno-tortoise\`） | 字节数 | SHA256（64 位全等已核） |
|---|---|---|---|---|
| `01` 底本完整版 | **当前层唯一正本**（弃 `⊕` 用 `⊖`）。正本已有，不复制第二份 | `docs\矩阵空缺与势能差_完整版.md` | 19,362 | `b08939a9be04a450e28973323b56172e62054cc3b9e526fff666b9f0aaec8635`（与 zip `01` 完全一致） |
| `02` 中间层 | 「观察也是刀」旧版（含 `⊕`），降中间层保留对照，不被推翻 | `docs\档案\02_中间层_观察也是刀版.md` | 16,717 | `664bea78ecfc01046fab6beff482b24fb1ca454eea41c7c75147c72228abb52d` |
| `03` 补录 | 七条补录：不进完整版、不进账、不新开章节 | `docs\档案\03_补录_命题与老账.md` | 7,658 | `07d470eb23c148aaa364deab003606e1667f122a5cc99dcf39ad18e03b40c0ea` |
| `04` 域外记录 | 旧 Linux 沙箱 5 链接解析失败与 `g++` 验证实况 | `docs\档案\04_域外未标定_链接与工具链.md` | 2,890 | `a84b381d9f020a8f36a68663205059d007d972573f9bd0c462a3a801f47e0d71` |
| `05` 验证源码 | 旧沙箱 `zeno_probe.cpp`（可 `-DVIOLATE` 自测） | `docs\档案\05_验证源码_zeno_probe.cpp` | 2,203 | `06e2cbea2d48cb7cc61ecb06a272e03bee147cfcb9c310c60793d21e8b939a09` |
| 档案 `README.md` | 档案自带角色表（「回看只翻 `01`」）。**只放 `docs\档案\README.md`，绝不覆盖合集根目录 `README.md`** | `docs\档案\README.md` | 1,495 | `0884c5f073c2d44ce563555e20f038880faf75915eec8aa7f4529e7ff0f9ac8d` |

> 注：跟着 `docs\档案\README.md` 说「回看只翻 `01`」时，`01` 的实体就在上一级目录 `docs\矩阵空缺与势能差_完整版.md`（哈希见上表第一行，与 zip 内 `01_底本_完整版.md` 逐字节相同）。`docs\档案\` 目录内只放上述 5 个归档文件，不塞额外文件以免破坏原包清单一致性。
> 教训记录（诚实入账）：跨 Linux vm → Windows 搬运时，首次手工誊抄 21,576 字符 zip base64 在 `03` 压缩流处错了一位，而 .NET `ZipFile.ExtractToDirectory` 默认**不校验 CRC32**，静默解出了长度相同但内容错的 `03`；靠逐文件 SHA256 对账当场抓出，已改为 gzip + GzipStream（带 CRC 强校验）+ SHA256 双验证重传 `03`，现哈希 100% 一致。

---

## 六、保留位四格（Where / What / If / How）+【坐标 · 预言 · 校验】三段（4 = 2^2 组）

> 结构律：保留位不删、不填伪词、不填 0 冒充真值；每个保留位都写全 `Where`（在哪）/`What`（留的是什么）/`If`（什么条件下升格）/`How`（怎么核验升格）四格，并配齐**坐标、预言、校验**三段。

| 组（0..3） | 四格：Where / What / If / How | 三段：【坐标 · 预言 · 校验】 |
|---|---|---|
| **R0 词表保留槽族** | **Where**：词表 `slot#12`、`slot#13`、`slot#14`、`slot#15`（16=2^4 槽中的最后 4=2^2 槽）。**What**：4 个保留空集槽（当前无已登记共识 token，不塞假词）。**If**：新词提案具备 `consensus≥1` 并通过双证核验（`why=1`）。**How**：由构建期生成默认词表并实跑 `run-omodel.ps1`，校验 N3 排序与 UTF-8 字节长度守恒。 | **坐标**：`vocab[12..15]`（0 基槽下标 12, 13, 14, 15）。**预言**：未升格前对未登记词切分返回 `∅` 缝而非强行匹配槽位；升格后同词在同一槽位稳定命中且 N3 结果确定。**校验**：`omodel.exe` `J05` / `J06`（N3 三序断言 + 句 B `byte=15` `∅` 断言）+ `ONZ2`（槽数非 `2^k` 编译拒）。 |
| **R1 外部探针接口槽** | **Where**：∅ 接口槽 `port#1`（外部探针 `0→4` 登记位）。**What**：外部目标关系 `0→4` 的候选关系值及其来源（当前 `∅@((0->4),visited=4)`）。**If**：拿到第二条**独立**关系链/册给出同一值并对账得 `why=1`（双证一致）。**How**：跑 `om_hs_reconcile` 双证对账 + 重新计算 `struct_loss`（`J11` 门）确认全对齐后才给 `Real`。 | **坐标**：`port#1`、关系三元组 `(src=0, dst=4)`、首处开口下标 `3`。**预言**：无第二证据时值恒为 `∅`（黄相），若出现冲突第二证据则判 `⊥ (why=2)` 而非均值；只有双证同值才变 `Real`。**校验**：`J10`（why=1/2/3 三态实测）+ `J13`（哨兵未动）+ 黄相 `K14` 台账行。 |
| **R2 未编码文本缝** | **Where**：句 B `"老张把差值保家卫国减了三次"` 的字节偏移 `byte=15` 之后。**What**：缝文本 `"保家卫国减了三次"`（当前整体状态 `∅`）。**If**：「保家卫国」作为有共识的结构关系被正式登记进词表（占用 R0 保留槽之一）且其前后关系边通过双证核验。**How**：重跑前缀减法 `prefix_subtract` 检查切分步数 ≤ `max_steps`、字节和守恒、缝坐标归零。 | **坐标**：`seam_byte = Some(15)`（UTF-8 下 `"老张把差值"` = `3+3+3+3+3 = 15` 字节）。**预言**：在「保家卫国」未登记前重跑结果确定不变，永远停在 `byte=15` 交 `∅`，不抖动不猜词。**校验**：`J06`（缝坐标 = 15、缝文本精确匹配）+ Idris `subTake/subDrop` 长度守恒定理。 |
| **R3 Z4 闭包容量保留位** | **Where**：`om_hs_apply_rules` 的缓冲容量参数 `cap` 门（负例测试坐标 `cap=1`，新关系产出边列表）。**What**：单轮闭包已推出但暂因槽位不足未写入的新关系三元组（如 `(0 -[R180]-> 2)`、`(1 -[R180]-> 3)`）。**If**：调用方提供 `cap ≥ outAux`（所需槽数 `nNew`）再重调。**How**：重跑 `om_hs_apply_rules` 核对 `outStatus == 1 (Real)`、写入条数 = `nNew`、母边下标对仍指向原母边。 | **坐标**：输入边数 3、所需新关系槽数 `nNew=2`、当前 `cap=1`。**预言**：`cap < nNew` 时 `outStatus = 2 (Deferred)`、`outAux = nNew = 2`、输出边数组保持原哨兵不被半写；`cap ≥ 2` 时一次写全 2 条。**校验**：`J09`（`Deferred` 不半写断言 + `cap` 充足时 2 条 R180 精确比对）+ `ONC3`（`OStatus` 漏 `Deferred` 编译拒）。 |

---

## 七、`n/a` 与未证清单（未测量项一律标 `n/a` 或 `∅`，禁止填 0 冒充）

| 项 | 状态 | 原因与边界 |
|---|---|---|
| Idris 2 直接 C ABI FFI 调用 | **`n/a`**（机制不适用） | Idris2 0.8.0 `%export` 仅 JS 后端支持，Chez 后端无 C 导出。本工程用「构建期类型检查 + 见证进程比对」双门禁替代，并已实测有效；不谎称它是 C ABI 动态链接 |
| `#0-010`（O12 域）基底自私性训练回路 | **`n/a`（黑相，未开工未测）** | 原档明写未开工、阈值 `n/a`；本次只迁移类型/契约/封装同构结构，未触碰 `F:\O\O17`，未改 `#0-010` 正本状态 |
| 模型自发为自己写代码（O-WIKI `open-self-purpose`） | **未证 `∅` / `n/a`（黑相）** | 当前系统由人类/助手写代码，模型内核只做确定性关系推演与对账，不具备自发生产并提交自身代码的闭环 |
| 外部探针 `0→4` 的关系值 | **未回锚（`∅`，黄相待核）** | 已隔离登记在 `port#1`，缺第二独立证据；当前结构对齐误差因它保持 `∅` 而不是 0 |
| 完整人话自然语言语义理解 / 未登记词的自动归纳 | **`n/a`** | 本模型是确定性关系推演引擎，只处理已登记共识词表内的结构关系与显式 `∅` 缝；对未编码标签返回 `TVoid`（`∅`），不做概率猜词 |
| P vs NP 形式化证明 / 对 DPLL、CDCL 的下界定理 | **`n/a`（域外声明）** | 底本自标「工程元模型，不是证明」；O model 是该元模型的确定性记账与关系推演实现，不宣称复杂度类分离 |
| 关系规则的「多轮全闭包迭代到不动点」性能标定 | **`n/a`** | 本轮 `om_hs_apply_rules` 明确实现并实测的是**单轮闭包**（避免无界推导，配合 `cap` 容量门保证停机）；多轮迭代由外层预算门控逐轮调用，其复杂业务策略未在本轮标定，标 `n/a` |

---

## 八、一键复跑清单（PowerShell 7，本机 Windows）

```powershell
cd F:\O\zeno-tortoise

# 1. O model 正向：四语言构建 + objdump 单 RTS 审计 + omodel.exe（预期 14 绿 1 黄 0 红 1 黑，ACCEPT，exit 0）
.\run-omodel.ps1

# 2. 从零清零全量验证（删除 target\ 与 build\ 后四语言全量重编；预期 exit 0，本轮实测 32.7 秒）
.\run-omodel.ps1 -Clean

# 3. O model 负例套件：8/8 编译期违约被拒 + 1/1 运行期域外拒绝 + 自动恢复默认正向 exit 0
.\test-omodel-negative.ps1

# 4. 旧「芝诺的龟」工作台回归（互不干扰，各自链接各自 Haskell 库）
.\run.ps1
.\test-negative.ps1
```

### 参数表（O model 专用，`build.rs` 读取）

| 环境变量 | 默认 | 作用域与硬约束 |
|---|---|---|
| `OM_MAX_STEPS` | `64` | Zig comptime 检查：`1 ≤ max_steps ≤ 65536`；为 `0` 直接 `@compileError`（`ONZ1`）。也是前缀减法的最大刀数硬上界 |
| `OM_VOCAB_K` | `4` | `build.rs` 生成 `vocab_slots = 2^OM_VOCAB_K`（`K ≤ 20` 上限保护）。Zig comptime 要求 `vocab_slots ≥ 4`；Rust 运行期进一步要求 `vocab_slots ≥ 12`（0 号 `S0` + 11 个共识 token），否则 `exit(2)` 干净拒绝（`RUNTIME_GATE`） |
| `ZENO_FORCE_OM_HASKELL` | 未设 | 设为 `1` 时无视时间戳缓存强制重编 `OModel.hs` 动态库 |
| `ZENO_FORCE_OM_IDRIS` | 未设 | 设为 `1` 时无视缓存强制重编 `OModel.idr` 证明壳与见证程序 |

> **重要维护警告**：`Cargo.toml` 里的 `exclude = ["tools/**", "build/**", "target/**", ...]` **一行都不能删**。删掉后，在非有效 git 仓库环境下 `cargo build` 会递归枚举 4.18GB 的 `tools/` 工具链目录而假死十几分钟（本项目实测踩过并定位的根因）。同理 `cargo build` 请加 `--offline`（工程无外部 crates 依赖，离线秒过，不连外网更新索引）。
