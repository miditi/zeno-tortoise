# zeno-tortoise · O 模型四腿工作台

一个**拿编译器当重力**的离散推演工作台：人只改一份 `model.o`（全整数坐标声明），
`cargo build` 时 `build.rs` 把它翻成 Idris / Zig / Haskell / Rust 四份代码，编译链接成单一入口
`o-forge.exe`。运行时**不启动任何编译器、不起 Idris/Chez 子进程**。

对标的是「到手就能跑」这件事：像 Python 一样拿来即用，但执行语义相反——
**缺位、越界、域外在第 0 公里就被拒收，不是运行到一半才抛异常。**

## 四条腿（各管一件事，不重复）

| 腿 | 版本钉死 | 管什么 |
|---|---|---|
| Rust | 1.100.1（x86_64-pc-windows-gnu） | 铁砧与总线、账本、REPL、总装 |
| Zig | 0.17.1 | 编译期契约：`comptime` 硬拦非法参数、算死势能矩阵、N1 纯减法质数、倒计时门 |
| Haskell | 9.8.4 | 变换层 / 收敛核（不动点、冲突核），编译成 DLL 挂载 |
| Idris 2 | 0.8.0（Chez 后端） | 证明层：长度守恒、`∅ ≠ 0` 类型级隔离 |

## 域声明（引用前必须先声明，不得默默沿用标准数论）

- **N1 减法质数定义域**：`n < 3` 为**域外**（`0/1/2` 均拒，返回 `∅` / Zig 原码 `-1`）。
  这与标准数论「2 是质数」**不同**。合数（如 `9`）返回 `0` 是合法真值零，`n=2` 返回 `∅` **不是** `0`。
- **状态码 0 基**：`0=Empty(∅)`、`1=Real`、`2=Deferred`、`3=Fail(⊥)`，无第 5 态。
- **整型口径**：不用 `f64`；势能差、预算、坐标全部离散整数。本工作台不是概率模型，
  loss 是结构对齐误差，不是概率。

## 快速上手

源码仓**不含** `tools/`（5.7 GB 四语言工具链）。两条路：

**A. 用集成包（推荐）**：把带 `tools/` 的完整目录拷来，`.\build.ps1` → `.\run.ps1` → `.\集成包自检.ps1`，
末行 `INTEGRATED_PACKAGE_OK` 才算成立（该自检把 PATH 剥到只剩 `C:\Windows\System32;C:\Windows`
再强制四腿重建，证明不靠外部工具链）。

**B. 自装工具链**：按上表版本装齐 rustc(GNU) / zig / ghc / idris2 / gcc，`. .\env.ps1` 后 `cargo build --offline`。

**只验火星任务（不用装任何编译器）**：

```
cd mars-task
.\火星任务.exe --seed 20261229 --profile mars
.\火星任务自检.ps1     # 末行 MARS_TASK_STANDALONE_OK
```

## 已实测的门（Windows 本机，2026-12-29）

| 门 | 结果 |
|---|---|
| 包自检（8 门） | `PASS=8 FAIL=0` → `OMODEL_PACKAGE_SELF_CHECK_OK` |
| 理解验收（16 门） | `PASS=16 FAIL=0` → `OMODEL_COMPREHENSION_OK` |
| Gate0 接手认知 | 行为 8/0、自述 4/0 → `GATE0_HANDOVER_OK` |
| 集成包自检 | 剥 PATH、pwsh 不可达，四腿重建 47 s → `INTEGRATED_PACKAGE_OK` |
| 火星任务独立包 | pwsh 7 与 Windows 自带 5.1 各 `PASS=8 FAIL=0` → `MARS_TASK_STANDALONE_OK` |
| R4 边界 | `PASS=32 FAIL=0`（656.85 s） |

## 火星任务（`mars-task/`）

固定行为模式：读起点 `S0` → 走 `L = 2^N`（本例 `N=2`，四步）→ 步 1..3 各出一次**小回头**
（只比上一节点与当前节点，压上下文留趋势，趋势就地决定下一步动作）→ 第 4 步出**大回头**
（只比 `S0` 与 `S4`，算 `Δ`，本步局部差值明确降为次要）→ 块末三项组合判据
（面积加权均值 / P95 / 超限面积比例）→ 分档与换方案 → 预算封顶自主退出。

标准档实跑：`mean 590‰ → 121‰`，三块十二步，三项全过，`MARS_TASK_OK`；
不可达档（每步落尘 260‰ 起）第 2 块判 `unreachable`，`exit=2`。
同 seed 两次运行 `fnv1a64` 相同（`4876aaa92bb6b74a`），计时**不进**哈希链。

## 诚实边界（没做到就写 n/a，不填 0 冒充已测）

- 源码仓不含 `tools/`，单独 clone 后**必须**自装工具链或改用集成包；`n/a`：单文件自带编译器。
- 火星任务四个阈值（180/380/450/50‰）是**实例参数**，不是物理真值；真实火星尘积速率无数据支撑，`n/a`。
- 传感器漂移 / 执行器故障只有分层诊断入口，无故障注入器，`n/a`。
- 构造性还原（割圆 / 多边形夹逼 / 蒙特卡洛）未接进面积加权，本例用 `80 × 25 dm²` 解析面积，`n/a`。
- 账本终哈希不能当跨机比对锚点（`elapsed_us` 曾入链导致漂移），只用业务字段 + `concat_fnv`，已在 `test-r4-boundary` 钉住。

## 目录

```
src/            Rust 主线（main / omodel / o-forge / svg_probe / mars_task）
zig/            Zig 契约腿（oforge.zig / omodel.zig）
haskell/        变换层与收敛核（OModel.hs / OConverge.hs / OInfer.hs / Lib.hs）
idris/          证明层
docs/           账本与实录（R1–R4 边界契约、四锤归一、约束与检验、集成包说明）
mars-task/      火星任务独立包（exe + 自检 + 账本 + 源码 + SHA256SUMS）
model.o         人改的那一份坐标声明
build.rs        四腿总指挥
test-*.ps1      边界契约测试脚本
```
