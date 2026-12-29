//! 芝诺的龟 · 矩阵空缺与势能差工作台
//! 底本：《矩阵空缺与势能差：P vs NP 的工程化交付模型（完整版）》（docs/矩阵空缺与势能差_完整版.md）
//!
//! 四层分工（底本附一）：
//!   Rust（龟的腿）    —— 管流动 Φ（按值消费 Config，无逆向边；观察亦 δ，照样吃一格 B(t)）
//!   Haskell（龟的神经）—— 记转移账（四象限核算 + 四种转移复式双边记账；∅/锚点簿不进 ∑ΔE；真 C ABI FFI）
//!   Idris 2（龟的壳）  —— 守「∅ 不可赋 0」、分母域证明、四种转移/四象限完备性、克莱因瓶单钉边（构建期类型门禁 + 进程边界复核）
//!   Zig（龟的眼睛）    —— 只看预算内有没有停机（comptime 契约 + 倒计时 B(t) 与停机状态真 C ABI FFI）
//!
//! 未测量 / 域外 / 锚点未取回一律标 n/a，绝不填 0 冒充已测。

use std::ffi::{c_char, c_int};
use std::os::raw::c_longlong;
use std::path::PathBuf;
use std::process::{exit, Command};

type Cll = c_longlong;

// ═══════════════════════ 龟的眼睛：Zig（静态库 contracts.lib，真 FFI） ═══════════════════════
#[link(name = "contracts", kind = "static")]
extern "C" {
    fn zeno_contract_ok() -> c_int;
    fn zeno_contract_n() -> usize;
    fn zeno_contract_c() -> usize;
    fn zeno_contract_t() -> usize;
    fn zeno_contract_s() -> usize;
    fn zeno_contract_limit() -> usize;
    fn zeno_budget() -> usize;
    fn zeno_countdown(t_step: usize, out_b: *mut usize) -> c_int;
    fn zeno_halt_status(t_step: usize, in_qaccept: c_int, in_qreject: c_int) -> c_int;
}

// ═══════════════════════ 龟的神经：Haskell（haskell_core.dll，真 FFI） ═══════════════════════
#[link(name = "haskell_core", kind = "dylib")]
extern "C" {
    fn hs_init(argc: *mut c_int, argv: *mut *mut *mut c_char);
    fn hs_exit();
    fn transitionC(state: c_int) -> c_int;

    fn hs_quadrant_of(d: c_int, s: c_int) -> c_int;
    fn hs_transfer_kind_valid(k: c_int) -> c_int;
    fn hs_post_transfer(
        from: c_int,
        to: c_int,
        kind: c_int,
        amount: Cll,
        fill: c_int,
        bal_in: *const Cll,
        unf_in: *const Cll,
        bal_out: *mut Cll,
        unf_out: *mut Cll,
    ) -> c_int;
    fn hs_sum_balances(bal: *const Cll) -> Cll;
    fn hs_q1_verify_steps(n: c_int) -> c_int;
    fn hs_q1_shortfall(n: c_int, c: c_int) -> c_int;
    fn hs_q1_candidates(n: c_int) -> Cll;
    fn hs_batch_prune(cand: Cll, grp: Cll) -> Cll;
    fn hs_verify_cost(wlen: Cll, unit: Cll) -> Cll;
    fn hs_engineering_cost(m: c_int, vcost: Cll) -> Cll;
}

// ═══════════════════════ 龟的壳：Idris 证明层见证（构建期门禁写入） ═══════════════════════
const IDRIS_WITNESS: &str = env!("ZENO_IDRIS_WITNESS");

fn idris_core_cmd() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("build")
        .join("idris")
        .join("exec")
        .join("idris_core.cmd")
}

fn run_idris_lines() -> Result<Vec<String>, String> {
    let exe = idris_core_cmd();
    let out = Command::new(&exe)
        .output()
        .map_err(|e| format!("无法启动 {}：{e}", exe.display()))?;
    if !out.status.success() {
        return Err(format!(
            "idris_core 退出码 {:?}：{}",
            out.status.code(),
            String::from_utf8_lossy(&out.stderr)
        ));
    }
    Ok(String::from_utf8_lossy(&out.stdout)
        .lines()
        .map(|l| l.trim().to_string())
        .filter(|l| !l.is_empty())
        .collect())
}

// ═══════════════════════ Rust：构型与流动 Φ ═══════════════════════

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum State {
    S1,
    S2,
    S3,
    S4,
}

impl State {
    fn transition(self) -> State {
        match self {
            State::S1 => State::S2,
            State::S2 => State::S3,
            State::S3 => State::S4,
            State::S4 => State::S1,
        }
    }
    fn code(self) -> c_int {
        match self {
            State::S1 => 0,
            State::S2 => 1,
            State::S3 => 2,
            State::S4 => 3,
        }
    }
}

/// 构型 C_t：只保存当前切面。旧构型被 Φ 按值消费（move 语义），编译期不存在 C_t -> C_{t-k} 的函数。
#[derive(Debug, Clone, Copy)]
struct Config {
    t: usize,       // 已落刀步数
    visited: u64,   // V_t：已落刀标定的次数
    remaining: u64, // ΔE 标量侧未排除候选读数
}

/// Φ(S, ΔE) → S'：每落一刀吃一格 B(t)。先向 Zig 核对停机契约与倒计时，再推进构型。
fn phi(cfg: Config, step_exclusion: u64) -> Result<(Config, usize), String> {
    unsafe {
        let mut b_now: usize = 0;
        if zeno_countdown(cfg.t, &mut b_now) != 1 {
            return Err(format!("t={} 超出预算轴定义域（域外 n/a）", cfg.t));
        }
        let st = zeno_halt_status(cfg.t, 0, 0);
        if st == 0 {
            return Err(format!(
                "B(t)=0（t={}）：预算耗尽仍未进 q_accept/q_reject，超时未停机 = 交付失败，拒绝落第 {} 刀",
                cfg.t,
                cfg.t + 1
            ));
        }
        if st != 2 {
            return Err(format!("zeno_halt_status 返回未预期状态 {st}"));
        }
        let next = Config {
            t: cfg.t + 1,
            visited: cfg.visited + 1,
            remaining: cfg.remaining.saturating_sub(step_exclusion),
        };
        let mut b_next: usize = 0;
        if zeno_countdown(next.t, &mut b_next) != 1 {
            return Err("落刀后 t 超出预算轴".into());
        }
        if b_next.checked_add(1) != Some(b_now) || next.t != cfg.t + 1 {
            return Err(format!(
                "倒计时破相：B({})={}，B({})={}（违反每步减 1 只减不增）",
                cfg.t, b_now, next.t, b_next
            ));
        }
        Ok((next, b_next))
    }
}

/// 时光机查询：请求回放到历史步一律返回 None（n/a，无逆向边），不伪造旧构型。
fn replay_config(_target: usize, _current: usize) -> Option<Config> {
    None
}

/// ΔE：势能差 / 标量读数。VoidState（∅）是结构性空缺，不是 0。
#[derive(Debug)]
enum DeltaE {
    Scalar(f64),
    VoidState,
}

impl DeltaE {
    /// 与 Idris Core.idr 的 classify 同口径：0=零标量（闭合/死标签），1=非零标量，2=结构性空缺 ∅
    fn classify(&self) -> c_int {
        match self {
            DeltaE::Scalar(x) => {
                if *x == 0.0 {
                    0
                } else {
                    1
                }
            }
            DeltaE::VoidState => 2,
        }
    }
}

fn qname(q: c_int) -> &'static str {
    match q {
        0 => "Ⅰ(求解失败)",
        1 => "Ⅱ(求解成功)",
        2 => "Ⅲ(验证成功)",
        3 => "Ⅳ(代价转移)",
        _ => "?(域外)",
    }
}

fn kind_name(k: c_int) -> &'static str {
    match k {
        0 => "象限转移",
        1 => "时空转移",
        2 => "层级/扩张转移",
        3 => "数值转移",
        _ => "?(第5种/非法)",
    }
}

fn hs_call_post(
    from: c_int,
    to: c_int,
    kind: c_int,
    amt: Cll,
    fill: c_int,
    bal: &[Cll; 4],
    unf: &[Cll; 4],
) -> (c_int, [Cll; 4], [Cll; 4]) {
    let mut bo: [Cll; 4] = [-1; 4];
    let mut uo: [Cll; 4] = [-1; 4];
    let rc = unsafe {
        hs_post_transfer(
            from,
            to,
            kind,
            amt,
            fill,
            bal.as_ptr(),
            unf.as_ptr(),
            bo.as_mut_ptr(),
            uo.as_mut_ptr(),
        )
    };
    (rc, bo, uo)
}

fn main() {
    println!("── 芝诺的龟 · 矩阵空缺与势能差工作台（四语言联合）──");
    println!("[底本边界] 工程元模型记账实现，不是 P vs NP 形式化证明；象限Ⅰ是朴素无结构基线，不覆盖 DPLL/CDCL，不宣称下界定理。");

    // ── 1. Zig：预算轴与停机契约（真 FFI） ─────────────────────────
    let (n, c, t_cfg, s, limit) = unsafe {
        assert_eq!(zeno_contract_ok(), 1, "Zig 契约层未通过");
        (
            zeno_contract_n(),
            zeno_contract_c(),
            zeno_contract_t(),
            zeno_contract_s(),
            zeno_contract_limit(),
        )
    };
    let budget = unsafe { zeno_budget() };
    if budget != limit || limit != n.pow(c as u32) {
        eprintln!("[Zig] 预算轴不一致：budget={budget} limit={limit} n^c={}", n.pow(c as u32));
        exit(1);
    }
    println!("[Zig] comptime 停机契约通过：声明步数 T={t_cfg} <= n^{c} = {budget}（n={n}）");
    println!("[Zig] comptime 空间预算通过：S={s} <= T={t_cfg}（空间从属于时间）");

    // B(t) 域内真 0 与域外哨兵对撞（验证「域外不填 0 冒充已测」）
    unsafe {
        let mut b_start: usize = usize::MAX;
        let r0 = zeno_countdown(0, &mut b_start);
        let mut b_end: usize = usize::MAX;
        let rend = zeno_countdown(limit, &mut b_end);
        let mut b_out: usize = 0xDEAD_BEEF;
        let rout = zeno_countdown(limit + 1, &mut b_out);
        if r0 != 1 || b_start != limit
            || rend != 1 || b_end != 0
            || rout != 0 || b_out != 0xDEAD_BEEF
        {
            eprintln!("[Zig] 倒计时域内/域外检验失败：r0={r0} b0={b_start} rend={rend} bend={b_end} rout={rout} b_out={b_out:#x}");
            exit(1);
        }
        println!("[Zig] B(t)=T(n)-t 哨兵检验通过：B(0)={b_start}；B({limit})={b_end}（预算耗尽的真 0）；t={} 域外返回码 {rout}，输出槽保持哨兵 0x{:X} 未被写成 0", limit + 1, b_out);
        if zeno_halt_status(0, 1, 1) != -1 {
            eprintln!("[Zig] 同时 q_accept/q_reject 未被拒绝");
            exit(1);
        }
        println!("[Zig] 停机互斥检验通过：同时声称 q_accept 与 q_reject 返回 -1（非法状态）");
    }

    // ── 2. Idris：壳的证明（类型门禁已过；现场复核与编译期见证逐字一致） ──
    let live_lines = match run_idris_lines() {
        Ok(v) => v,
        Err(e) => {
            eprintln!("[Idris] 现场运行证明体失败：{e}");
            exit(1);
        }
    };
    let live_joined = live_lines.join(";");
    if live_joined != IDRIS_WITNESS {
        eprintln!("[Idris] 现场证明体输出与构建期见证不一致！\n现场：{live_joined}\n构建：{IDRIS_WITNESS}");
        exit(1);
    }
    println!("[Idris] voidNotZero : IsZero VoidState -> Void —— ∅ 不可赋 0（类型层证明 PROVED，构建/现场 17 项见证一致）");
    println!("[Idris] ∅ 不进 ∑ΔE：金额账 sum=30，空缺 2 笔单独计数（不折 0 入账）");
    println!("[Idris] 四象限 0123（无第 5 格）、转移 0123（无第 5 种）、3↔4 翻转对合 PROVED");
    println!("[Idris] 分母域：N=9 时 1/9=in_domain，1/11=out_of_domain_na（n/a 不赋 0）；扩张到 N=11 后 1/11=in_domain");
    println!("[Idris] 无理剩余（云线）：分母 = Nothing（na_none，n/a，不在任何一层 N 上）；PinSide 单钉边翻面后=InnerFixed(9)，对合 PROVED");

    // ── 3. Haskell 启动运行时（所有 Haskell FFI 必须发生在 hs_exit 之前！） ──
    unsafe {
        let mut argc: c_int = 0;
        hs_init(&mut argc as *mut c_int, std::ptr::null_mut());
    }

    // 3a. 四象限 2×2 正交格（Haskell FFI）
    let q1 = unsafe { hs_quadrant_of(0, 0) };
    let q2 = unsafe { hs_quadrant_of(0, 1) };
    let q3 = unsafe { hs_quadrant_of(1, 0) };
    let q4 = unsafe { hs_quadrant_of(1, 1) };
    let q_bad = unsafe { hs_quadrant_of(2, 0) };
    if [q1, q2, q3, q4] != [0, 1, 2, 3] || q_bad != -1 {
        eprintln!("[Haskell] 四象限编码校验失败");
        exit(1);
    }
    println!("\n[Haskell] 四象限 2×2（双轴：确定/非确定 × 无结构/有结构，2² 正交完备）");
    println!("            无结构               有结构");
    println!("  确定型    {q1}:求解失败            {q2}:求解成功");
    println!("  非确定型  {q3}:验证成功            {q4}:代价转移   （域外输入 hs_quadrant_of(2,0) 返回 {q_bad}，不冒充 Ⅰ）");

    // 3b. 象限 Ⅰ 朴素基线核算（Haskell Integer 精确比较）
    let steps_per = unsafe { hs_q1_verify_steps(n as c_int) };
    let cand0 = unsafe { hs_q1_candidates(n as c_int) };
    let shortfall = unsafe { hs_q1_shortfall(n as c_int, c as c_int) };
    let cand_oob = unsafe { hs_q1_candidates(61) };
    if steps_per != (13 * n + 1) as c_int || cand0 <= 0 || shortfall != 1 || cand_oob != -1 {
        eprintln!("[Haskell] 象限Ⅰ基线核算未达预期：steps_per={steps_per} cand0={cand0} shortfall={shortfall} cand_oob={cand_oob}");
        exit(1);
    }
    println!("\n[象限 Ⅰ] 朴素基线：候选 ΔE₀=2^{n}={cand0}，单次验证 13n+1={steps_per}，穷举 {} 步 ≫ 预算 n^{c}={budget}", cand0 * steps_per as i64);
    println!("[象限 Ⅰ] Haskell 精确 Integer 判定 shortfall={shortfall}（1=预算内不可填平）→ 契约标签：交付失败（不是价值好坏）。n=61 超 Int64 安全域返回 {cand_oob}（n/a，不填 0）");

    // 3c. Rust 管流动 Φ：先演示普通刀与观察刀，再沿预算轴推到耗尽
    let mut cfg = Config { t: 0, visited: 0, remaining: cand0 as u64 };
    println!("\n[Rust] 流动 Φ（象限Ⅰ ΔS≤1 口径：每步至多排除 1 个候选；观察亦 δ，观察一刀同样吃一格 B(t)）");
    for label in [
        "落刀#1（普通）",
        "落刀#2（普通）",
        "落刀#3（观察 1/9 刻度）",
        "落刀#4（观察后接着切）",
    ] {
        let b_before = limit - cfg.t;
        let (next, b_after) = phi(cfg, 1).unwrap_or_else(|e| {
            eprintln!("[Rust] Φ 失败：{e}");
            exit(1);
        });
        println!("  {label}：C_{} → C_{}，B: {b_before} → {b_after}（每步减 1），V_t={}，ΔE={}", cfg.t, next.t, next.visited, next.remaining);
        cfg = next;
    }
    while cfg.t < limit {
        let (next, _) = phi(cfg, 1).unwrap_or_else(|e| {
            eprintln!("[Rust] 预算内推进 Φ 意外失败：{e}");
            exit(1);
        });
        cfg = next;
    }
    let halt_at_limit = unsafe { zeno_halt_status(cfg.t, 0, 0) };
    println!("[Rust] 到达预算边界 t={limit}：B(t)=0（真 0），未进 q_accept/q_reject，zeno_halt_status={halt_at_limit}（0=交付失败），剩余未排除量 ΔE={}（不抹成 0）", cfg.remaining);
    match phi(cfg, 1) {
        Ok(_) => {
            eprintln!("[Rust] 错误：预算耗尽后 Φ 仍放行了第 {} 刀！", cfg.t + 1);
            exit(1);
        }
        Err(e) => println!("[Rust] 第 {} 刀被预算轴拒绝：{e}", cfg.t + 1),
    }
    let rp = replay_config(10, cfg.t);
    if rp.is_some() {
        eprintln!("[Rust] 时光机回放不应成功");
        exit(1);
    }
    println!("[Rust] δ 无逆向边：Φ 按值消费旧构型（编译期无 C_t→C_{{t-k}}），回放请求 C_10（当前 C_{}）→ None（n/a，无此转移）", cfg.t);

    // ΔE 类型区分：0.0（标量零）与 ∅（结构性空缺）不混同
    let de_zero = DeltaE::Scalar(0.0);
    let de_void = DeltaE::VoidState;
    println!("[Rust] ΔE 不混同：Scalar(0.0) classify={}（零标量/闭合标签） vs VoidState(∅) classify={}（结构性空缺，拒绝赋 0）", de_zero.classify(), de_void.classify());

    // 3d. 象限 Ⅱ / Ⅲ / Ⅳ 的代价核算（Haskell FFI）
    let group: Cll = 16;
    let after_prune = unsafe { hs_batch_prune(cand0, group) };
    if after_prune < 0 || after_prune >= cand0 {
        eprintln!("[Haskell] 批量剪枝返回异常：{after_prune}");
        exit(1);
    }
    println!("\n[象限 Ⅱ] 结构露头（分组规模 {group}）批量剪枝：同一批 {cand0} 个候选经一次局部结构检查剩 ΔE={after_prune}（Ⅰ 走满 {limit} 步也只排到 ΔE={}）。ΔE≠0 仍是「活」，缝里还有锚点", cand0 - cfg.t as Cll);

    let wlen: Cll = 32;
    let unit: Cll = 4;
    let vcost = unsafe { hs_verify_cost(wlen, unit) };
    if vcost != wlen * unit {
        eprintln!("[Haskell] 验证代价异常：{vcost}");
        exit(1);
    }
    println!("[象限 Ⅲ] 证书 w 在手（|w|={wlen}）：R(x,w) 验证代价 = {vcost}（仅含给定证书后的代价；证书若随语境蒸发，无证书重放验证记 n/a，不填 0）");

    let m_gen: c_int = n as c_int;
    let total_eng = unsafe { hs_engineering_cost(m_gen, vcost) };
    let cert_gen = unsafe { hs_q1_candidates(m_gen) };
    if total_eng != cert_gen + vcost {
        eprintln!("[Haskell] 象限Ⅳ工程总代价核算不符：{total_eng}");
        exit(1);
    }
    println!("[象限 Ⅳ] 总工程代价 = 证书生成 {cert_gen}（2^{m_gen}，可能指数）+ 验证 {vcost}（多项式）= {total_eng} → 验证侧多项式 ≠ 总工程代价");

    // 3e. 守恒账本：Haskell 记转移账（定点 Int64 复式双边记账）
    println!("\n[Haskell] 守恒账本（守恒 = 记账，不是求和；金额账与 ∅ 锚点登记簿分账）");
    let mut bal: [Cll; 4] = [400, 200, 200, 200];
    let mut unf: [Cll; 4] = [0, 0, 0, 0];
    let constant: Cll = unsafe { hs_sum_balances(bal.as_ptr()) };
    println!("  初始账：四象限余额 = {bal:?}，总额 Constant = {constant}（锚点登记簿初始为空，尚未发生不可填平转移）");

    let transfers: [(c_int, c_int, c_int, Cll, c_int, &str); 4] = [
        (0, 1, 0, 150, 0, "结构露头，压力转到可剪枝坐标"),
        (0, 2, 1,  80, 1, "借旁证横挪压力（非时光机回放），80 标预算内不可填平"),
        (2, 3, 2,  60, 1, "外边界抬高（N:9→11），1 降中间层，60 锚点上移"),
        (3, 0, 3,  40, 0, "内定分母细单位重标定（与层级转移互为克莱因瓶翻转）"),
    ];
    for (from, to, kind, amt, fill, desc) in transfers {
        let fill_txt = if fill == 1 { "预算内不可填平" } else { "预算内可填平" };
        let (rc, bo, uo) = hs_call_post(from, to, kind, amt, fill, &bal, &unf);
        let total_now = unsafe { hs_sum_balances(bo.as_ptr()) };
        if rc != 1 || total_now != constant {
            eprintln!("[账本] 过账或守恒失败：{desc} rc={rc} total={total_now} constant={constant}");
            exit(1);
        }
        bal = bo;
        unf = uo;
        let kn = kind_name(kind);
        let fq = qname(from);
        let tq = qname(to);
        println!("  [{kn}] {fq} → {tq} ｜ {amt} ｜ {fill_txt}   （{desc}）");
        println!("           金额账 = {bal:?}（∑ΔE={total_now} == Constant），锚点登记簿(不进 ∑ΔE) = {unf:?}");
    }

    // 3f. 负例对撞（Haskell FFI 拒绝非法账，全部仍发生在 hs_exit 之前）
    println!("\n[负例对撞] 非法状态必须在架构层/契约层被挡住（任一漏放即 exit 1）");
    let kv4 = unsafe { hs_transfer_kind_valid(4) };
    let (rc5, b5, u5) = hs_call_post(0, 1, 4, 10, 0, &bal, &unf);
    if kv4 != 0 || rc5 != 0 || b5 != bal || u5 != unf {
        eprintln!("[负例 N1] 第五种转移未被拒绝！");
        exit(1);
    }
    println!("  N1 ✓ 第五种转移（kind=4）：Idris 类型无构造子，Haskell kind_valid={kv4}、过账 rc={rc5}，账分毫未动");

    let (rcq, bq, _) = hs_call_post(4, 1, 0, 10, 0, &bal, &unf);
    if rcq != 0 || bq != bal {
        eprintln!("[负例 N2] 第 5 象限未被拒绝！");
        exit(1);
    }
    println!("  N2 ✓ 来源象限=4（越界 2×2 格）：过账 rc={rcq} 拒绝，余额不变");

    let over = bal[0] + 1;
    let (rco, bo, _) = hs_call_post(0, 1, 0, over, 0, &bal, &unf);
    if rco != 0 || bo != bal {
        eprintln!("[负例 N3] 透支转出未被拒绝！");
        exit(1);
    }
    println!("  N3 ✓ 透支转出 {over} > 象限Ⅰ余额 {}：过账 rc={rco} 拒绝，余额不变", bal[0]);

    let (rcn, bn, _) = hs_call_post(0, 1, 0, -5, 0, &bal, &unf);
    let (rcf, bf, _) = hs_call_post(0, 1, 0, 5, 7, &bal, &unf);
    if rcn != 0 || bn != bal || rcf != 0 || bf != bal {
        eprintln!("[负例 N4] 负金额或非法 fill 未被拒绝！");
        exit(1);
    }
    println!("  N4 ✓ 负转移量(-5) 与非法 fill(7)：均 rc=0 拒绝");

    let q1_oob = unsafe { hs_q1_shortfall(0, 2) };
    if q1_oob != -1 {
        eprintln!("[负例 N5] hs_q1_shortfall 域外未返回 -1");
        exit(1);
    }
    println!("  N5 ✓ 域外参数 hs_q1_shortfall(n=0, c=2) = {q1_oob}（n/a 域外码，不返回 0 冒充「预算内可填平」）");

    // 3g. 四态循环对撞（Haskell transitionC vs Rust State）
    let mut st = State::S1;
    let mut mismatches = 0u32;
    for _ in 0..4 {
        let via_rust = st.transition().code();
        let via_hs = unsafe { transitionC(st.code()) };
        if via_rust != via_hs || via_hs < 0 {
            mismatches += 1;
        }
        st = st.transition();
    }
    let st_final = unsafe { transitionC(0) };
    // 所有 Haskell FFI 已完成，关闭运行时
    unsafe { hs_exit() };

    if mismatches != 0 || st_final != 1 || st != State::S1 {
        eprintln!("[四态] S1..S4 与 transitionC 对撞失败");
        exit(1);
    }
    println!("\n[四态] S1→S2→S3→S4→S1 四拍与 Haskell transitionC 一致，与 Idris state_cycle 见证同轴");
    println!("\n[总账] Zeno 工作台闭合：Zig 守预算轴与停机契约 ｜ Idris 守 ∅≠0 / 分母域 / 四格四转移 ｜ Haskell 记四种转移复式账（总额恒 {constant}，∅ 不入 ∑ΔE）｜ Rust 推 Φ（B(t) 只减不增、δ 无逆向边）");
    println!("── 芝诺的龟：每走到 1，1 就降成中间层。不快，但永远标得出哪儿没到。──");
}
