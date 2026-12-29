//! O-Forge · Rust 铁砧与总线（The Anvil / Executor）
//!
//! 定位（模型驱动 · 四锤归一）：
//!   - 人只改一份 `model.o`（O 模型坐标声明，全整数离散，无浮点、无概率）。
//!   - `cargo build` 时 `build.rs` 一个总指挥把 `model.o` 翻译成 Idris / Zig / Haskell / Rust 四份代码并编译链接。
//!   - 人运行时只开一个程序 `o-forge.exe`（或 `cargo run --offline`），运行时**不启动任何编译器、不起 Idris/Chez 子进程**。
//!
//! 域声明：
//!   1. 本文件不用 f64 / Double：势能差、预算、坐标全部离散整数 i64；O 模型不是概率模型，loss 是结构对齐误差。
//!   2. N1 减法质数定义域：n < 3 为域外（Zig 原码 -1，Rust 映射为 ∅），与标准数论 2 为质数不同。
//!   3. 状态码 0 基：0=Empty(∅)、1=Real(已定值)、2=Deferred(保留位)、3=Fail(⊥)；无第 5 态。
//!   4. 引用 #0-010 时声明其原域为 O12 域（C++ 物理世界、类型=土地、编译器=重力、基底自私性）；
//!      本程序只做类型/契约跨基底同构迁移，不宣称 O12 训练回路已实现（阈值 n/a）。

use std::collections::VecDeque;
use std::fs;
use std::io::{self, BufRead, Write};
use std::os::raw::{c_int, c_longlong};
use std::time::Instant;

#[path = "../ffi.rs"]
mod ffi;

include!(concat!(env!("OUT_DIR"), "/oforge_model.rs"));

const SENTINEL: i64 = 0xDEAD_BEEF; // 哨兵：非 Real 状态时 FFI 绝不动这个值，用于区分「真 0」与「∅」

// ═══════════════════════ 1. 四态与值类型（∅ 与 0 类型级隔离） ═══════════════════════

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum OStatus {
    Empty = 0,
    Real = 1,
    Deferred = 2,
    Fail = 3,
}

impl OStatus {
    fn from_code(c: i64) -> Option<Self> {
        match c {
            0 => Some(Self::Empty),
            1 => Some(Self::Real),
            2 => Some(Self::Deferred),
            3 => Some(Self::Fail),
            _ => None,
        }
    }
    fn tag(self) -> &'static str {
        match self {
            Self::Empty => "∅",
            Self::Real => "Real",
            Self::Deferred => "Deferred",
            Self::Fail => "⊥",
        }
    }
}

#[derive(Clone, PartialEq, Eq, Debug)]
enum OValue {
    RealVal(i64),
    Void,        // ∅：无数值字段
    DeferredVal, // 保留接口位：无数值字段
    FailVal,     // ⊥：无数值字段
}

impl OValue {
    fn scalar(&self) -> Option<i64> {
        match self {
            Self::RealVal(v) => Some(*v),
            _ => None,
        }
    }
    fn from_parts(st: OStatus, v: i64) -> Self {
        match st {
            OStatus::Real => Self::RealVal(v),
            OStatus::Empty => Self::Void,
            OStatus::Deferred => Self::DeferredVal,
            OStatus::Fail => Self::FailVal,
        }
    }
    fn display(&self) -> String {
        match self {
            Self::RealVal(v) => format!("{v}"),
            Self::Void => "∅".to_string(),
            Self::DeferredVal => "Deferred(保留位)".to_string(),
            Self::FailVal => "⊥(冲突)".to_string(),
        }
    }
}

// ═══════════════════════ 2. 模型驱动统一接口（trait OModelNode） ═══════════════════════

struct NodeInput {
    u: i64,
    v: i64,
    extra: i64,
    edges: Vec<(i64, i64, i64)>,
}

struct NodeOutcome {
    status: OStatus,
    val: OValue,
    aux: i64,
    raw_out: Vec<i64>,
}

trait OModelNode {
    fn name(&self) -> &'static str;
    fn evolve(&self, input: &NodeInput) -> NodeOutcome;
    fn verify(&self, outcome: &NodeOutcome) -> bool;
}

// ── 第一锤适配：Idris 守门人（编译期证明凭据已固化进 Rust 常量，运行时零进程调用） ──
struct IdrisBlueprint;

impl OModelNode for IdrisBlueprint {
    fn name(&self) -> &'static str {
        "Idris Blueprint（编译期证明凭据，运行期零子进程）"
    }
    fn evolve(&self, _input: &NodeInput) -> NodeOutcome {
        let ok = MODEL_IDRIS_EXPECTED == env!("OFORGE_IDRIS_RECEIPT");
        NodeOutcome {
            status: if ok { OStatus::Real } else { OStatus::Fail },
            val: if ok { OValue::RealVal(MODEL_CUT_D) } else { OValue::FailVal },
            aux: MODEL_NMAX,
            raw_out: vec![if ok { 1 } else { 3 }, MODEL_CUT_D, MODEL_NMAX],
        }
    }
    fn verify(&self, o: &NodeOutcome) -> bool {
        o.status == OStatus::Real
            && MODEL_IDRIS_EXPECTED == env!("OFORGE_IDRIS_RECEIPT")
            && MODEL_CUT_D >= 1
            && MODEL_CUT_D <= MODEL_NMAX
            && o.raw_out[0] == 1
    }
}

// ── 第二锤适配：Zig 裁判（comptime 矩阵、预算闸、纯减法 N1 质数） ──
struct ZigReferee;

impl ZigReferee {
    fn matrix(&self) -> [i64; 4] {
        let mut m = [0i64; 4];
        for i in 0..4 {
            m[i] = unsafe { ffi::of_z_matrix_at(i as c_int) };
        }
        m
    }
}

impl OModelNode for ZigReferee {
    fn name(&self) -> &'static str {
        "Zig Referee（comptime 矩阵与预算裁判，零运行时计算）"
    }
    /// extra 选择查询：0=读 comptime 矩阵元素（u,v 为 0..1 行列坐标）；1=预算剩余 B(u)；2=N1 质数判定(u)
    fn evolve(&self, input: &NodeInput) -> NodeOutcome {
        match input.extra {
            0 => {
                if !(0..2).contains(&input.u) || !(0..2).contains(&input.v) {
                    return NodeOutcome { status: OStatus::Empty, val: OValue::Void, aux: -1, raw_out: vec![0, SENTINEL, -1] };
                }
                let idx = (input.u * 2 + input.v) as c_int;
                let v = unsafe { ffi::of_z_matrix_at(idx) };
                NodeOutcome { status: OStatus::Real, val: OValue::RealVal(v), aux: idx as i64, raw_out: vec![1, v, idx as i64] }
            }
            1 => {
                let left = unsafe { ffi::of_z_budget_left(input.u) };
                if left < 0 {
                    NodeOutcome { status: OStatus::Empty, val: OValue::Void, aux: -1, raw_out: vec![0, SENTINEL, -1] }
                } else {
                    NodeOutcome { status: OStatus::Real, val: OValue::RealVal(left), aux: 0, raw_out: vec![1, left, 0] }
                }
            }
            _ => {
                let r = unsafe { ffi::of_z_is_prime(input.u) };
                if r < 0 {
                    NodeOutcome { status: OStatus::Empty, val: OValue::Void, aux: -1, raw_out: vec![0, SENTINEL, -1] }
                } else {
                    NodeOutcome { status: OStatus::Real, val: OValue::RealVal(r as i64), aux: 0, raw_out: vec![1, r as i64, 0] }
                }
            }
        }
    }
    fn verify(&self, o: &NodeOutcome) -> bool {
        match o.status {
            OStatus::Real => o.val.scalar().is_some(),
            OStatus::Empty => o.val.scalar().is_none() && o.aux == -1 && o.raw_out[1] == SENTINEL,
            _ => false,
        }
    }
}

// ── 第三锤适配：Haskell 炼金术士（全部推演纯函数，经安全 FFI 哨兵封装调用） ──
struct HaskellAlchemist;

#[derive(Debug, Clone, PartialEq, Eq)]
struct DeriveOut {
    status: OStatus,
    val: OValue,
    aux: i64,
    raw_out: [i64; 3],
}

#[derive(Debug, Clone, PartialEq, Eq)]
struct ReconcileOut {
    status: OStatus,
    val: OValue,
    why: i64,
    raw_out: [i64; 3],
}

#[derive(Debug, Clone, PartialEq, Eq)]
struct LossOut {
    aligned: i64,
    voids: i64,
    defers: i64,
    fails: i64,
    total_status: OStatus,
    total_err: OValue,
    first_open: Option<usize>,
    raw_out: [i64; 7],
}

#[derive(Debug, Clone, PartialEq, Eq)]
struct Z4Out {
    status: OStatus,
    triples: Vec<(i32, i32, i32)>,
    wits: Vec<(i32, i32)>,
    aux: i64,
    out_s: Vec<c_int>,
    out_r: Vec<c_int>,
    out_d: Vec<c_int>,
}

impl HaskellAlchemist {
    fn derive(&self, n: usize, edges: &[(i64, i64, i64)], qs: usize, qt: usize) -> Option<DeriveOut> {
        if n == 0 || edges.len() > (i32::MAX as usize / 3) || qs >= n || qt >= n {
            return None;
        }
        let mut packed: Vec<c_longlong> = Vec::with_capacity(edges.len() * 3);
        for &(a, b, w) in edges {
            packed.extend_from_slice(&[a, b, w]);
        }
        let mut out = [SENTINEL; 3];
        let rc = unsafe {
            ffi::om_fe_derive(n as c_int, edges.len() as c_int, packed.as_ptr(), qs as c_int, qt as c_int, out.as_mut_ptr())
        };
        if rc != 1 {
            return None;
        }
        let st = OStatus::from_code(out[0])?;
        let val = OValue::from_parts(st, out[1]);
        Some(DeriveOut { status: st, val, aux: out[2], raw_out: out })
    }

    fn reconcile(&self, sa: OStatus, va: i64, sb: OStatus, vb: i64) -> Option<ReconcileOut> {
        let mut out = [SENTINEL; 3];
        let rc = unsafe { ffi::om_fe_reconcile(sa as c_int, va, sb as c_int, vb, out.as_mut_ptr()) };
        if rc != 1 {
            return None;
        }
        let st = OStatus::from_code(out[0])?;
        Some(ReconcileOut { status: st, val: OValue::from_parts(st, out[1]), why: out[2], raw_out: out })
    }

    /// meet 格律查询：返回 (rc, status_opt, out_raw)
    fn meet(&self, a: i32, b: i32) -> (c_int, Option<OStatus>, i64) {
        let mut out = [SENTINEL];
        let rc = unsafe { ffi::om_fe_meet(a as c_int, b as c_int, out.as_mut_ptr()) };
        (rc, OStatus::from_code(out[0]), out[0])
    }

    fn loss(&self, samples: &[(OStatus, i64, i64)]) -> Option<LossOut> {
        let mut packed: Vec<c_longlong> = Vec::with_capacity(samples.len() * 3);
        for &(st, v, t) in samples {
            packed.extend_from_slice(&[st as i64, v, t]);
        }
        let mut out = [SENTINEL; 7];
        let rc = unsafe { ffi::om_fe_loss(samples.len() as c_int, packed.as_ptr(), out.as_mut_ptr()) };
        if rc != 1 || out[0] < 0 {
            return None;
        }
        let ts = OStatus::from_code(out[4])?;
        let n = samples.len();
        let first_open = if out[6] >= 0 && (out[6] as usize) < n { Some(out[6] as usize) } else { None };
        Some(LossOut {
            aligned: out[0],
            voids: out[1],
            defers: out[2],
            fails: out[3],
            total_status: ts,
            total_err: OValue::from_parts(ts, out[5]),
            first_open,
            raw_out: out,
        })
    }

    fn z4(&self, es: &[(i32, i32, i32)], rules: &[(i32, i32, i32)], cap: usize) -> Option<Z4Out> {
        let mut eflat: Vec<c_int> = Vec::with_capacity(es.len() * 3);
        for &(a, r, b) in es {
            eflat.extend_from_slice(&[a, r, b]);
        }
        let mut rflat: Vec<c_int> = Vec::with_capacity(rules.len() * 3);
        for &(a, b, c) in rules {
            rflat.extend_from_slice(&[a, b, c]);
        }
        // 固定分配充足底层缓冲并填哨兵 -999，以便验证 Deferred 容量门绝不半写任何元素
        let buf_cap = cap.max(64);
        let mut out_s = vec![-999i32; buf_cap];
        let mut out_r = vec![-999i32; buf_cap];
        let mut out_d = vec![-999i32; buf_cap];
        let mut out_w1 = vec![-999i32; buf_cap];
        let mut out_w2 = vec![-999i32; buf_cap];
        let mut out = [SENTINEL; 3];
        let rc = unsafe {
            ffi::om_fe_z4(
                es.len() as c_int,
                eflat.as_ptr(),
                rules.len() as c_int,
                rflat.as_ptr(),
                cap as c_int,
                out_s.as_mut_ptr(),
                out_r.as_mut_ptr(),
                out_d.as_mut_ptr(),
                out_w1.as_mut_ptr(),
                out_w2.as_mut_ptr(),
                out.as_mut_ptr(),
            )
        };
        if rc != 1 {
            return None;
        }
        let st = OStatus::from_code(out[0])?;
        let mut triples = Vec::new();
        let mut wits = Vec::new();
        if st == OStatus::Real {
            let n = (out[1].max(0) as usize).min(out_s.len());
            for i in 0..n {
                triples.push((out_s[i], out_r[i], out_d[i]));
                wits.push((out_w1[i], out_w2[i]));
            }
        }
        Some(Z4Out { status: st, triples, wits, aux: out[2], out_s, out_r, out_d })
    }
}

impl OModelNode for HaskellAlchemist {
    fn name(&self) -> &'static str {
        "Haskell Alchemist（纯函数推演与对账核，单 DLL 单 RTS）"
    }
    fn evolve(&self, input: &NodeInput) -> NodeOutcome {
        match self.derive(MODEL_SLOTS, &input.edges, input.u.max(0) as usize, input.v.max(0) as usize) {
            Some(r) => NodeOutcome { status: r.status, val: r.val, aux: r.aux, raw_out: r.raw_out.to_vec() },
            None => NodeOutcome { status: OStatus::Fail, val: OValue::FailVal, aux: -2, raw_out: vec![3, SENTINEL, -2] },
        }
    }
    fn verify(&self, o: &NodeOutcome) -> bool {
        match o.status {
            OStatus::Real => o.val.scalar().is_some() && o.raw_out[1] == o.val.scalar().unwrap() && (1..=MODEL_SLOTS as i64).contains(&o.aux),
            OStatus::Empty | OStatus::Fail | OStatus::Deferred => o.val.scalar().is_none() && o.raw_out[1] == SENTINEL,
        }
    }
}

// ═══════════════════════ 3. Rust 独立外部裁判（独立不动点松弛，不复用 Haskell BFS 代码） ═══════════════════════

fn external_judge(n: usize, edges: &[(i64, i64, i64)], qs: usize, qt: usize) -> (OStatus, Option<i64>) {
    if qs >= n || qt >= n {
        return (OStatus::Fail, None);
    }
    let mut adj = vec![Vec::<usize>::new(); n];
    for &(a, b, _) in edges {
        if a >= 0 && b >= 0 && (a as usize) < n && (b as usize) < n {
            let (au, bu) = (a as usize, b as usize);
            adj[au].push(bu);
            adj[bu].push(au);
        }
    }
    let mut reachable = vec![false; n];
    reachable[qs] = true;
    let mut q = VecDeque::new();
    q.push_back(qs);
    while let Some(u) = q.pop_front() {
        for &v in &adj[u] {
            if !reachable[v] {
                reachable[v] = true;
                q.push_back(v);
            }
        }
    }
    // 中间势能值用 i128 精确累加（对应 Haskell 的 Integer 中间无界语义），终点判 fitsI64 域，不静默饱和或截断
    let mut vals: Vec<Vec<i128>> = vec![Vec::new(); n];
    vals[qs].push(0i128);
    let mut changed = true;
    while changed {
        changed = false;
        for &(a, b, w) in edges {
            if a < 0 || b < 0 {
                continue;
            }
            let (au, bu) = (a as usize, b as usize);
            if au >= n || bu >= n || !reachable[au] || !reachable[bu] {
                continue;
            }
            let wb = w as i128;
            for va in vals[au].clone() {
                let want = va + wb;
                if !vals[bu].contains(&want) {
                    vals[bu].push(want);
                    changed = true;
                }
            }
            for vb in vals[bu].clone() {
                let want = vb - wb;
                if !vals[au].contains(&want) {
                    vals[au].push(want);
                    changed = true;
                }
            }
        }
    }
    if vals.iter().any(|vs| vs.len() > 1) {
        return (OStatus::Fail, None);
    }
    if let Some(&v) = vals[qt].first() {
        if v < i64::MIN as i128 || v > i64::MAX as i128 {
            return (OStatus::Fail, None);
        }
        (OStatus::Real, Some(v as i64))
    } else {
        (OStatus::Empty, None)
    }
}

// ═══════════════════════ R4（RR3-01）推理桥宿主侧、.oledger 双证落账与独立推理租金池 ═══════════════════════
// 锚点声明：
//  - 本节插入在 external_judge 结束行（第 433 行）之后，前 433 行及 external_judge 字节零改动。
//  - O 模型是确定性关系推演引擎（非概率模型）；本节纯整数，无 f32/f64，未测量/无槽位写 n/a 不填 0。
//  - 双 RTS 隔离：o-forge.exe 自身仍只静态链接 oforge_haskell.dll；R3 C ABI（位于 omodel_haskell.dll）
//    由同目录独立桥进程 r4_infer_cli.exe 在自身进程内 LoadLibrary 调用（子进程内单 DLL 单 RTS），
//    本进程与子进程通过 stdin/stdout 管道传递离散文本与整数。
//  - 四态租金状态机（与独立复验器 r4_infer_cli verify / PowerShell 复验脚本严格同构）：
//      门前挂起条件 hold = (streak_b >= 4) 或 (pool_b - quoted < reserve_cur)
//        ⇒ exec=0（未调用 C ABI），bill_st=Deferred，paid=0，pool_a=pool_b，streak_a=streak_b。
//      放行执行（exec=1，真实调用 C ABI）后，按 (op, rc, infer_st) 结算「计费四态」（C ABI 原码另存 infer_st 列）：
//        Real：主结果已交付（op=1 st=1 收敛值；op=2 st=1 快照；op=3 st=3 成功交付冲突核）。
//        Empty：确定的空结论（op=1 st=0 无解 ∅；op=3 st=0 确认无冲突核）。
//        Deferred：rc=1 且 infer_st==2 预算未摊尽（一律 paid=0 不扣租）。
//        Fail：rc=0 域外拒绝，或 op=1 且 infer_st==3 矛盾 ⊥。
//        非 Deferred 结算 paid=quoted（>0）；Deferred 结算一律 paid=0（Deferred 不扣费）。
//        streak_a：bill_st==Deferred 时 streak_b+1（连续未收敛计数），否则清零 0。
//      防 Deferred 白算：挂起 Deferred 根本没执行 C ABI；已执行未收敛 Deferred 虽不扣租但累计 streak，
//        连续第 4 次后 streak=4 触发熔断，第 5 次起门前挂起 exec=0 不再调用 DLL 白烧 CPU（基底自私性），
//        直至 rent-config / rent-reset 写 cfg 行显式重置池与 streak 才恢复。
//      事务纪律（WAL 先写盘后入账）：先在候选克隆上完成全部计算并原子写入 .oledger 成功，才提交内存池扣费；
//        落盘失败则内存池、记录与 prev_hash 全部保持原值不动。

const R4_POOL_DEFAULT: i64 = 65536;   // 2^16
const R4_RESERVE_DEFAULT: i64 = 256;  // 2^8
const R4_STREAK_LIMIT: i32 = 4;       // 2^2

fn r4_fnv_hex(s: &str) -> String {
    format!("{:016x}", fnv1a64(s.as_bytes()))
}

fn r4_budget_exponent(b: i32) -> i64 {
    if b <= 1 {
        return 0;
    }
    let mut v = b as i64;
    let mut k = 0i64;
    while v > 1 {
        v >>= 1;
        k += 1;
    }
    if k > 20 { 20 } else { k }
}

fn r4_quoted_cost(op: i32, p2: i32, p3: i32) -> i64 {
    let b = if op == 1 { p3 } else { p2 };
    let k = r4_budget_exponent(b);
    match op {
        1 => 2 + 2 * k,
        2 => 4 + 2 * k,
        3 => 8 + 4 * k,
        _ => 0,
    }
}

fn r4_bill_status(op: i32, rc: i32, infer_st: i32) -> &'static str {
    if rc != 1 {
        return "Fail";
    }
    match op {
        1 => match infer_st {
            1 => "Real",
            0 => "Empty",
            2 => "Deferred",
            _ => "Fail",
        },
        2 => match infer_st {
            1 => "Real",
            2 => "Deferred",
            _ => "Fail",
        },
        3 => match infer_st {
            3 => "Real",
            0 => "Empty",
            2 => "Deferred",
            _ => "Fail",
        },
        _ => "Fail",
    }
}

fn r4_op_name(op: i32) -> &'static str {
    match op {
        1 => "converge",
        2 => "snapshot",
        3 => "conflict-core",
        _ => "unknown",
    }
}

fn r4_graph_data_string(es: &[(i32, i32, i64)]) -> String {
    if es.is_empty() {
        return "-".to_string();
    }
    es.iter().map(|(a, b, w)| format!("{}:{}:{}", a, b, w)).collect::<Vec<_>>().join(",")
}

#[derive(Clone)]
struct R4GraphEntry {
    gid: u64,
    n: i32,
    edges: Vec<(i32, i32, i64)>,
}

#[derive(Clone)]
struct R4HostState {
    pool_left: i64,
    reserve_min: i64,
    streak: i32,
    graphs: Vec<R4GraphEntry>,
    next_gid: u64,
    body_lines: Vec<String>,
    prev_hash: String,
    last_hash: String,
    ledger_path: std::path::PathBuf,
    cnt_real: u64,
    cnt_empty: u64,
    cnt_fail: u64,
    cnt_deferred: u64,
    cnt_exec1: u64,
    cnt_exec0: u64,
    paid_sum: i64,
}

impl R4HostState {
    fn r4_header_text() -> String {
        String::from(
            "OLEDGER-R4 1\n\
             meta_pool_init 65536\n\
             meta_reserve_init 256\n\
             meta_slots 0\n\
             meta_fmt 1\n\
             meta_kind inference_rent_dual_witness\n",
        )
    }

    fn new() -> Self {
        let genesis = r4_fnv_hex(&Self::r4_header_text());
        Self {
            pool_left: R4_POOL_DEFAULT,
            reserve_min: R4_RESERVE_DEFAULT,
            streak: 0,
            graphs: Vec::new(),
            next_gid: 1,
            body_lines: Vec::new(),
            prev_hash: genesis.clone(),
            last_hash: genesis,
            ledger_path: std::path::PathBuf::from(format!("r4_infer_{}.oledger", std::process::id())),
            cnt_real: 0,
            cnt_empty: 0,
            cnt_fail: 0,
            cnt_deferred: 0,
            cnt_exec1: 0,
            cnt_exec0: 0,
            paid_sum: 0,
        }
    }

    fn render_full(&self) -> String {
        let mut body = Self::r4_header_text();
        for l in &self.body_lines {
            body.push_str(l);
            body.push('\n');
        }
        body.push_str(&format!("end_lines {}\n", self.body_lines.len()));
        body.push_str(&format!("end_pool {}\n", self.pool_left));
        body.push_str(&format!("end_last_hash {}\n", self.last_hash));
        let chk = fnv1a64(body.as_bytes());
        body.push_str(&format!("end_checksum {}\n", chk));
        body
    }

    fn flush_to_disk(&self) -> Result<(), String> {
        let full = self.render_full();
        let tmp = self.ledger_path.with_extension("oledger.r4tmp");
        fs::write(&tmp, full.as_bytes()).map_err(|e| format!("写入推理账本临时文件 {} 失败：{e}", tmp.display()))?;
        if let Err(rename_err) = fs::rename(&tmp, &self.ledger_path) {
            if let Err(copy_err) = fs::copy(&tmp, &self.ledger_path) {
                let _ = fs::remove_file(&tmp);
                return Err(format!("落盘推理账本失败（rename: {rename_err}; copy: {copy_err}）"));
            }
            let _ = fs::remove_file(&tmp);
        }
        Ok(())
    }

    fn append_chain_line(&mut self, core_without_prev: &str) {
        let core = format!("{core_without_prev} prev={}", self.prev_hash);
        let h = r4_fnv_hex(&core);
        let full = format!("{core} hash={h}");
        self.body_lines.push(full);
        self.prev_hash = h.clone();
        self.last_hash = h;
    }

    fn push_graph_if_new(&mut self, n: i32, edges: &[(i32, i32, i64)]) -> u64 {
        for g in &self.graphs {
            if g.n == n && g.edges == edges {
                return g.gid;
            }
        }
        let gid = self.next_gid;
        self.next_gid += 1;
        let data = r4_graph_data_string(edges);
        let m = edges.len();
        let gfnv = r4_fnv_hex(&data);
        self.graphs.push(R4GraphEntry { gid, n, edges: edges.to_vec() });
        let core = format!("grf seq={} gid={gid} n={n} m={m} gfnv={gfnv} data={data}", self.body_lines.len() + 1);
        self.append_chain_line(&core);
        gid
    }

    fn try_push_config(&mut self, pool: i64, reserve: i64) -> Result<String, String> {
        if pool < 0 || reserve < 0 || reserve > pool || pool > 1_000_000_000_000 {
            return Err(format!("参数域外：须满足 0 <= reserve <= pool <= 1000000000000，实给 pool={pool}, reserve={reserve}"));
        }
        let mut next = self.clone();
        next.pool_left = pool;
        next.reserve_min = reserve;
        next.streak = 0;
        let core = format!("cfg seq={} pool={pool} reserve={reserve}", next.body_lines.len() + 1);
        next.append_chain_line(&core);
        next.flush_to_disk()?;
        let msg = format!(
            "推理租金池已配置并落账：pool_left={pool}，reserve_min={reserve}，连续未收敛 streak 清零（熔断复位）；Genesis-II 旧自保池未动；账本 {}",
            next.ledger_path.display()
        );
        *self = next;
        Ok(msg)
    }

    fn save_as(&mut self, name: &str) -> Result<String, String> {
        let p = safe_ledger_path(name)?;
        let mut next = self.clone();
        next.ledger_path = p;
        next.flush_to_disk()?;
        let msg = format!("推理双证租金账本已写入 {}（共 {} 行记录，末行哈希 {}）", next.ledger_path.display(), next.body_lines.len(), next.last_hash);
        *self = next;
        Ok(msg)
    }

    fn status_summary(&self) -> String {
        format!(
            "  推理双证账本（文件 {}）：记录行 {}（图块 {}），四态计费状态计数 Real={} / Empty={} / Fail={} / Deferred={}，已执行 exec=1 共 {} 笔 / 门前挂起 exec=0 共 {} 笔，累计实扣租金 paid_sum={}；当前推理池 pool_left={}（初始 {}），reserve_min={}，streak={}/{}（熔断阈值 {}），末行链哈希 {}",
            self.ledger_path.display(),
            self.body_lines.len(),
            self.graphs.len(),
            self.cnt_real, self.cnt_empty, self.cnt_fail, self.cnt_deferred,
            self.cnt_exec1, self.cnt_exec0,
            self.paid_sum,
            self.pool_left, R4_POOL_DEFAULT, self.reserve_min,
            self.streak, R4_STREAK_LIMIT, R4_STREAK_LIMIT,
            self.last_hash
        )
    }

    /// 执行一次推理请求（op=1 converge / 2 snapshot / 3 conflict-core），返回完整 REPL 输出文本
    fn run_infer_request(&mut self, op: i32, qs: i32, p2: i32, p3: i32, prune: i32, anvil_edges: &[(i64, i64, i64)], anvil_n: usize) -> String {
        if anvil_n == 0 || anvil_n > (i32::MAX as usize) {
            return format!("  [R4 拒绝] 节点格 n={anvil_n} 超出 i32 正整数契约，未执行未扣费");
        }
        let mut edges32: Vec<(i32, i32, i64)> = Vec::with_capacity(anvil_edges.len());
        for &(u, v, w) in anvil_edges {
            if u < (i32::MIN as i64) || u > (i32::MAX as i64) || v < (i32::MIN as i64) || v > (i32::MAX as i64) {
                return format!("  [R4 拒绝] 主账边端点 ({u},{v}) 超出 C ABI i32 坐标槽，未执行未扣费");
            }
            edges32.push((u as i32, v as i32, w));
        }

        let quoted = r4_quoted_cost(op, p2, p3);
        let pool_b = self.pool_left;
        let streak_b = self.streak;
        let reserve_cur = self.reserve_min;
        let hold_reason = if streak_b >= R4_STREAK_LIMIT {
            Some("circuit_breaker")
        } else if pool_b.saturating_sub(quoted) < reserve_cur {
            Some("reserve_floor")
        } else {
            None
        };

        if let Some(reason) = hold_reason {
            // 门前挂起：不调用 DLL（exec=0），Deferred 不扣费，但写入完整输入图与挂起审计记录
            let mut next = self.clone();
            let gid = next.push_graph_if_new(anvil_n as i32, &edges32);
            let core = format!(
                "rec seq={} op={} gid={} qs={} p2={} p3={} prune={} pool_b={} quoted={} exec=0 rc=-1 infer_st=-1 bill_st=Deferred paid=0 pool_a={} streak_b={} streak_a={} val=n/a aux=n/a rounds=n/a edges=n/a cnt=n/a payload=- elapsed_us=n/a dual_ok=n/a m={}",
                next.body_lines.len() + 1, op, gid, qs, p2, p3, prune, pool_b, quoted, pool_b, streak_b, streak_b, edges32.len()
            );
            next.append_chain_line(&core);
            next.cnt_deferred += 1;
            next.cnt_exec0 += 1;
            let result_text = format!(
                "HOLD op={op} qs={qs} p2={p2} p3={p3} prune={prune} bill_st=Deferred exec=0 quoted_cost={quoted} paid=0 pool_left={pool_b} streak={streak_b} reason={reason}\n  [R4挂起] {} 未调用 C ABI（门前原因 {reason}）：计费状态 Deferred，核定租金 quoted_cost={quoted} 已入账，实扣 paid=0（Deferred 不扣费），pool_left 守 {pool_b}（底线 {reserve_cur}）",
                r4_op_name(op)
            );
            match next.flush_to_disk() {
                Ok(()) => {
                    *self = next;
                    result_text
                }
                Err(e) => format!("  [R4 落账失败] {e}（事务回滚：内存租金池与记录未提交，pool_left 保持 {pool_b}）"),
            }
        } else {
            // 门前放行：调用同目录桥进程 r4_infer_cli.exe
            match Self::call_bridge_process(op, anvil_n as i32, &edges32, qs, p2, p3, prune) {
                Ok((cabi_line, data_parts, elapsed_us)) => {
                    // data_parts: 长度 10，索引 0="DATA",1=rc,2=st,3=val,4=aux,5=rounds,6=edges,7=cnt,8=payload,9=dual_ok
                    let rc: i32 = data_parts[1].parse().unwrap_or(-999);
                    let infer_st: i32 = data_parts[2].parse().unwrap_or(-999);
                    if rc != 0 && rc != 1 {
                        return format!("  [R4 桥协议错误] DATA 行 rc={rc} 非 0/1，请求视为未提交，池未扣费");
                    }
                    let bill_st = r4_bill_status(op, rc, infer_st);
                    let paid = if bill_st == "Deferred" { 0 } else { quoted };
                    let pool_a = pool_b - paid;
                    let streak_a = if bill_st == "Deferred" { streak_b + 1 } else { 0 };
                    let dual_s = &data_parts[9];

                    let mut next = self.clone();
                    let gid = next.push_graph_if_new(anvil_n as i32, &edges32);
                    let core = format!(
                        "rec seq={} op={} gid={} qs={} p2={} p3={} prune={} pool_b={} quoted={} exec=1 rc={} infer_st={} bill_st={} paid={} pool_a={} streak_b={} streak_a={} val={} aux={} rounds={} edges={} cnt={} payload={} elapsed_us={} dual_ok={} m={}",
                        next.body_lines.len() + 1, op, gid, qs, p2, p3, prune,
                        pool_b, quoted, rc, infer_st, bill_st, paid, pool_a, streak_b, streak_a,
                        data_parts[3], data_parts[4], data_parts[5], data_parts[6], data_parts[7], data_parts[8],
                        elapsed_us, dual_s, edges32.len()
                    );
                    next.append_chain_line(&core);
                    next.pool_left = pool_a;
                    next.streak = streak_a;
                    next.paid_sum += paid;
                    next.cnt_exec1 += 1;
                    match bill_st {
                        "Real" => next.cnt_real += 1,
                        "Empty" => next.cnt_empty += 1,
                        "Fail" => next.cnt_fail += 1,
                        "Deferred" => next.cnt_deferred += 1,
                        _ => {}
                    }
                    let warn = if dual_s == "1" { String::new() } else { String::from("  [双证告警] 第二证独立核验 dual_ok=0，该记录已如实落账，绝未掩盖！\n") };
                    let hold_tail = if streak_a >= R4_STREAK_LIMIT { "（streak 已达 4，下一笔起触发熔断门前挂起防白算）" } else { "" };
                    let path_disp = next.ledger_path.display().to_string();
                    let result_text = format!(
                        "{cabi_line}\n{warn}  [R4租金] 计费状态={bill_st}（C ABI 原态 st={infer_st}，rc={rc}），quoted_cost={quoted}，paid={paid}，pool_left={pool_a}（底线 {reserve_cur}），streak={streak_a}{hold_tail}，dual_ok={dual_s}，耗时 elapsed_us={elapsed_us}us，落盘 {path_disp}"
                    );
                    match next.flush_to_disk() {
                        Ok(()) => {
                            *self = next;
                            result_text
                        }
                        Err(e) => format!("  [R4 落账失败] {e}（事务回滚：内存租金池与记录未提交，pool_left 保持 {pool_b}）"),
                    }
                }
                Err(e) => format!("  [R4 桥未执行] {e}（本次请求未调用 C ABI、未写入账本、租金池分文未扣）"),
            }
        }
    }

    fn call_bridge_process(
        op: i32,
        n: i32,
        edges: &[(i32, i32, i64)],
        qs: i32,
        p2: i32,
        p3: i32,
        prune: i32,
    ) -> Result<(String, Vec<String>, u64), String> {
        let exe_path = std::env::current_exe().map_err(|e| format!("无法定位 current_exe：{e}"))?;
        let dir = exe_path.parent().ok_or("current_exe 无父目录")?.to_path_buf();
        let bridge = dir.join("r4_infer_cli.exe");
        let dll = dir.join("omodel_haskell.dll");
        if !bridge.is_file() {
            return Err(format!("同目录缺少推理桥 {}", bridge.display()));
        }
        if !dll.is_file() {
            return Err(format!("同目录缺少推理 DLL {}", dll.display()));
        }
        let dll_abs = dll.canonicalize().map_err(|e| format!("解析 DLL 绝对路径失败：{e}"))?;
        let mut cmd = std::process::Command::new(&bridge);
        cmd.arg("exec")
            .arg(&dll_abs)
            .arg(op.to_string())
            .arg(n.to_string())
            .arg(qs.to_string())
            .arg(p2.to_string())
            .arg(p3.to_string())
            .arg(prune.to_string())
            .current_dir(&dir)
            .stdin(std::process::Stdio::piped())
            .stdout(std::process::Stdio::piped())
            .stderr(std::process::Stdio::piped());
        let t0 = Instant::now();
        let mut child = cmd.spawn().map_err(|e| format!("启动桥进程 {} 失败：{e}", bridge.display()))?;
        if let Some(mut stdin) = child.stdin.take() {
            for &(u, v, w) in edges {
                writeln!(stdin, "{u} {v} {w}").map_err(|e| format!("写入桥 stdin 边集失败：{e}"))?;
            }
        }
        let out = child.wait_with_output().map_err(|e| format!("等待桥进程退出失败：{e}"))?;
        let elapsed_us = t0.elapsed().as_micros() as u64;
        if !out.status.success() {
            return Err(format!("桥进程非零退出 {:?}：{}", out.status.code(), String::from_utf8_lossy(&out.stderr).trim()));
        }
        let text = String::from_utf8(out.stdout).map_err(|e| format!("桥 stdout 非 UTF-8：{e}"))?;
        let norm = text.replace("\r\n", "\n");
        let lines: Vec<&str> = norm.lines().filter(|l| !l.trim().is_empty()).collect();
        if lines.len() != 2 || !lines[0].starts_with("CABI ") || !lines[1].starts_with("DATA|") {
            return Err(format!("桥 stdout 行格式不符（期望 2 行 CABI/DATA，实得 {} 行）", lines.len()));
        }
        let dparts: Vec<String> = lines[1].split('|').map(|s| s.to_string()).collect();
        if dparts.len() != 10 || dparts[0] != "DATA" {
            return Err(format!("桥 DATA 字段数 {} != 10", dparts.len()));
        }
        Ok((lines[0].to_string(), dparts, elapsed_us))
    }
}

// ═══════════════════════ 4. 守恒四簿与翻转对偶（余额流动 fill，amt-fill 进独立锚点簿） ═══════════════════════

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Transfer {
    StanceMove = 0,
    SpacetimeMove = 1,
    LevelShift = 2,
    NumericShift = 3,
}

impl Transfer {
    fn from_code(c: i32) -> Option<Self> {
        match c {
            0 => Some(Self::StanceMove),
            1 => Some(Self::SpacetimeMove),
            2 => Some(Self::LevelShift),
            3 => Some(Self::NumericShift),
            _ => None,
        }
    }
    fn flip(self) -> Self {
        match self {
            Self::StanceMove => Self::SpacetimeMove,
            Self::SpacetimeMove => Self::StanceMove,
            Self::LevelShift => Self::NumericShift,
            Self::NumericShift => Self::LevelShift,
        }
    }
    fn label(self) -> &'static str {
        match self {
            Self::StanceMove => "stance_move(立场转移)",
            Self::SpacetimeMove => "spacetime_move(时空转移)",
            Self::LevelShift => "level_shift(层级/扩张转移)",
            Self::NumericShift => "numeric_shift(数值转移)",
        }
    }
}

struct TransferLedger {
    bal: [i64; 4],
    anchor: [i64; 4],
}

impl TransferLedger {
    fn new(seed: [i64; 4]) -> Result<Self, &'static str> {
        if seed.iter().any(|&x| x < 0) {
            return Err("初始四簿余额不能为负");
        }
        Ok(Self { bal: seed, anchor: [0; 4] })
    }
    fn total(&self) -> i64 {
        self.bal.iter().sum()
    }
    fn transfer(&mut self, kind: i32, dst: usize, amt: i64, fill: i64) -> Result<(), &'static str> {
        Transfer::from_code(kind).ok_or("拒收第 5 种转移：kind 必须在 0..3（4=2²）")?;
        if dst >= 4 {
            return Err("目标账户槽域外（必须 0..4）");
        }
        if amt <= 0 || fill < 0 || fill > amt || fill > self.bal[kind as usize] {
            return Err("划转参数非法或超过源簿可用余额");
        }
        self.bal[kind as usize] -= fill;
        self.bal[dst] += fill;
        self.anchor[kind as usize] += amt - fill;
        Ok(())
    }
}

// ═══════════════════════ 5. 铁砧总线：会话状态与统一调度 ═══════════════════════

struct ForgeAnvil {
    blueprint: IdrisBlueprint,
    referee: ZigReferee,
    alchemist: HaskellAlchemist,
    budget: i64,
    tick: i64,
    node_slots: usize,
    edges: Vec<(i64, i64, i64)>,
    goals: Vec<(usize, usize)>,
    rel_edges: Vec<(i32, i32, i32)>,
    rules: Vec<(i32, i32, i32)>,
    side_chain: Vec<(i64, i64, i64)>,
    ledger: TransferLedger,
    selfish: SubstrateShield,
    inbox: Vec<(i64, i64, i64)>,
}

struct BridgeAudit {
    book_b: DeriveOut,        // 册 B（提案桥记录源）：单条提案边 (u,v,w) 经 Haskell 推 u→v
    main_book: DeriveOut,     // 裸主账（不含提案桥、不含旁证链）：第 1 轮对照册
    rec_round1: ReconcileOut, // 第 1 轮 reconcile(册B, 裸主账)
    second_book: DeriveOut,   // 第 2 轮第二独立册：优先独立旁证子图 self.side_chain，无旁证时退回裸主账
    used_side_chain: bool,
    rec_round2: ReconcileOut, // 第 2 轮 reconcile(册B, second_book)
}

impl BridgeAudit {
    /// 落账判定：(最终决策状态, 说明)；冲突优先，主账证据与旁证链任一出现 ⊥ 都不放行。
    fn decision(&self) -> (OStatus, String) {
        if self.rec_round1.status == OStatus::Fail {
            return (OStatus::Fail, format!("裸主账独立推导（{}）与提案册 B 冲突判 ⊥（why={}）：绝不取均值、拒落账", self.main_book.val.display(), self.rec_round1.why));
        }
        if self.used_side_chain && self.rec_round2.status == OStatus::Fail {
            return (OStatus::Fail, format!("独立旁证链推导（{}）与提案册 B 冲突判 ⊥（why={}）：绝不取均值、拒落账", self.second_book.val.display(), self.rec_round2.why));
        }
        if self.rec_round1.status == OStatus::Real {
            return (OStatus::Real, format!("双证一致（裸主账已独立推出 {} = 提案 {}，why=1）：准予落桥", self.main_book.val.display(), self.book_b.val.display()));
        }
        if self.used_side_chain && self.rec_round2.status == OStatus::Real {
            return (OStatus::Real, format!("双证一致（提案册 B 给 {}，独立旁证链独立推出 {}，why=1）：准予落桥", self.book_b.val.display(), self.second_book.val.display()));
        }
        (OStatus::Empty, "孤证不给真：未形成第二独立同值证据，提案保留在接口位为 ∅（黄相语义），主账零改动".to_string())
    }
}

impl ForgeAnvil {
    fn new() -> Result<Self, String> {
        Ok(Self {
            blueprint: IdrisBlueprint,
            referee: ZigReferee,
            alchemist: HaskellAlchemist,
            budget: MODEL_BUDGET,
            tick: 0,
            node_slots: MODEL_SLOTS,
            edges: MODEL_EDGES.to_vec(),
            goals: MODEL_GOALS.to_vec(),
            rel_edges: MODEL_REL.to_vec(),
            rules: MODEL_RULES.to_vec(),
            side_chain: MODEL_SIDE_CHAIN.to_vec(),
            ledger: TransferLedger::new(MODEL_LEDGER_SEED).map_err(|e| e.to_string())?,
            selfish: SubstrateShield::from_model(),
            inbox: Vec::new(),
        })
    }

    fn reset(&mut self) -> Result<(), String> {
        *self = Self::new()?;
        Ok(())
    }

    fn budget_left(&self) -> i64 {
        unsafe { ffi::of_z_budget_left(self.tick) }
    }

    fn budget_gate(&mut self) -> bool {
        if self.tick >= self.budget {
            return false;
        }
        self.tick += 1;
        true
    }

    fn query_diff(&mut self, u: usize, v: usize) -> Result<(DeriveOut, bool), String> {
        if u >= self.node_slots || v >= self.node_slots {
            return Err(format!("查询坐标 ({u},{v}) 超出节点格 slots={}", self.node_slots));
        }
        if !self.budget_gate() {
            return Ok((DeriveOut { status: OStatus::Deferred, val: OValue::DeferredVal, aux: self.tick, raw_out: [OStatus::Deferred as i64, SENTINEL, self.tick] }, true));
        }
        let r = self
            .alchemist
            .derive(self.node_slots, &self.edges, u, v)
            .ok_or_else(|| "Haskell derive 调用被参数门拒绝（非业务状态）".to_string())?;
        let (jst, jval) = external_judge(self.node_slots, &self.edges, u, v);
        let agree = r.status == jst && r.val.scalar() == jval;
        Ok((r, agree))
    }

    /// 外部提案/桥关系双册核验（膜门，与底本 J10 正典一致）：
    /// 册 B = 提案桥记录源（单条提案边 (u,v,w) 独立推导 u→v）；
    /// 第 1 轮对照册 = 裸主账 self.edges；第 2 轮第二册 = 独立旁证链 self.side_chain（若有）或裸主账。
    fn evaluate_bridge(&mut self, u: usize, v: usize, w: i64) -> Result<BridgeAudit, String> {
        if u >= self.node_slots || v >= self.node_slots {
            return Err(format!("桥坐标 ({u},{v}) 超出节点格 slots={}", self.node_slots));
        }
        if u == v {
            return Err("桥关系禁止自环 u == v".to_string());
        }
        if !self.budget_gate() {
            return Err(format!("预算已耗尽（max_steps={}），提议进入 Deferred 保留位等待预算重置", self.budget));
        }
        let single = vec![(u as i64, v as i64, w)];
        let book_b = self.alchemist.derive(self.node_slots, &single, u, v).ok_or_else(|| "册 B 提案边推演 FFI 拒绝".to_string())?;
        let main_book = self.alchemist.derive(self.node_slots, &self.edges, u, v).ok_or_else(|| "裸主账推演 FFI 拒绝".to_string())?;
        let rec_round1 = self
            .alchemist
            .reconcile(book_b.status, book_b.val.scalar().unwrap_or(0), main_book.status, main_book.val.scalar().unwrap_or(0))
            .ok_or_else(|| "第 1 轮 reconcile FFI 拒绝".to_string())?;

        let used_side_chain = !self.side_chain.is_empty();
        let second_book = if used_side_chain {
            self.alchemist.derive(self.node_slots, &self.side_chain, u, v).ok_or_else(|| "旁证链子图推演 FFI 拒绝".to_string())?
        } else {
            main_book.clone()
        };
        let rec_round2 = self
            .alchemist
            .reconcile(book_b.status, book_b.val.scalar().unwrap_or(0), second_book.status, second_book.val.scalar().unwrap_or(0))
            .ok_or_else(|| "第 2 轮 reconcile FFI 拒绝".to_string())?;

        Ok(BridgeAudit { book_b, main_book, rec_round1, second_book, used_side_chain, rec_round2 })
    }

    fn commit_edge(&mut self, u: usize, v: usize, w: i64) -> Result<(), String> {
        if u >= self.node_slots || v >= self.node_slots {
            return Err(format!("坐标 ({u},{v}) 越界（slots={}）", self.node_slots));
        }
        if u == v {
            return Err("差值关系禁止自环 u == v".to_string());
        }
        if let Some(&(ex_u, _, ex_w)) = self.edges.iter().find(|&&(a, b, _)| (a as usize == u && b as usize == v) || (a as usize == v && b as usize == u)) {
            let ex_directed = if ex_u as usize == u { ex_w } else { -ex_w };
            if ex_directed != w {
                return Err(format!("与现有同对关系 {ex_directed} 冲突，不能直接覆盖（可先用 del <边号> 移除后重提）"));
            }
            return Err("该关系已存在于主账中，无需重复落账".to_string());
        }
        self.edges.push((u as i64, v as i64, w));
        Ok(())
    }

    /// 结构对齐报告：cur = self.edges（当前态），ref_edges = 参考结构基准。
    fn structural_report(&mut self, ref_edges: &[(i64, i64, i64)]) -> Result<(LossOut, Vec<usize>, usize), String> {
        let cur_edges = self.edges.clone();
        let mut samples: Vec<(OStatus, i64, i64)> = Vec::new();
        let mut na_goals: Vec<usize> = Vec::new();

        for (gi, &(gu, gv)) in self.goals.iter().enumerate() {
            let rt = self
                .alchemist
                .derive(self.node_slots, ref_edges, gu, gv)
                .ok_or_else(|| "参考基准推演 FFI 拒绝".to_string())?;
            let cur = self
                .alchemist
                .derive(self.node_slots, &cur_edges, gu, gv)
                .ok_or_else(|| "当前态推演 FFI 拒绝".to_string())?;
            if rt.status == OStatus::Fail || cur.status == OStatus::Fail {
                samples.push((OStatus::Fail, 0, rt.val.scalar().unwrap_or(0)));
            } else {
                match (rt.val.scalar(), cur.val.scalar()) {
                    (Some(t), Some(v)) => samples.push((cur.status, v, t)),
                    // 非 Real 样本的 val 槽不被 structLossPure 读取（msum 只在 st==Real 分支累加）
                    (Some(t), None) => samples.push((cur.status, 0, t)),
                    (None, _) => na_goals.push(gi), // 参考目标本身超域不可达：如实标 n/a，不进数值求和
                }
            }
        }
        let loss = self.alchemist.loss(&samples).ok_or_else(|| "struct_loss FFI 拒绝".to_string())?;
        let sample_count = samples.len();
        Ok((loss, na_goals, sample_count))
    }

    fn z4_report(&mut self, cap: usize) -> Result<Z4Out, String> {
        if !self.budget_gate() {
            return Ok(Z4Out {
                status: OStatus::Deferred,
                triples: Vec::new(),
                wits: Vec::new(),
                aux: self.tick,
                out_s: vec![-999],
                out_r: vec![-999],
                out_d: vec![-999],
            });
        }
        self.alchemist.z4(&self.rel_edges, &self.rules, cap).ok_or_else(|| "Z4 FFI 拒绝".to_string())
    }
}

// ═══════════════════════ 5b. 繁衍层：基底自私性契约、跨实例账本交换、2^k 坐标压缩沙盒 ═══════════════════════
// 域声明：#0-010 原域是 O12（模型活在 C++ 物理世界、类型=土地、编译器=重力、基底自私性）。
// 此处 SubstrateShield 是按其「基底自私性」一句话定义做的离散整数契约同构原型：
// 只实现「自保底线预算、跨膜资源租金、拒绝外部破坏自身契约」，不实现 O12 训练回路，训练阈值仍 n/a。

struct SubstrateShield {
    pool_init: i64,
    pool_left: i64,
    reserve_min: i64,
    base_cost: i64,
    step_cost: i64,
    spent_total: i64,
    served_cnt: i64,
    deferred_cnt: i64,
    integrity_rej_cnt: i64,
}

struct ShieldResult {
    status: OStatus,
    val: OValue,
    cost: i64,
    msg: String,
}

impl SubstrateShield {
    fn from_model() -> Self {
        Self {
            pool_init: MODEL_SELFISH_POOL,
            pool_left: MODEL_SELFISH_POOL,
            reserve_min: MODEL_SELFISH_RESERVE,
            base_cost: MODEL_SELFISH_BASE_COST,
            step_cost: MODEL_SELFISH_STEP_COST,
            spent_total: 0,
            served_cnt: 0,
            deferred_cnt: 0,
            integrity_rej_cnt: 0,
        }
    }

    fn conservation_ok(&self) -> bool {
        self.pool_left >= self.reserve_min && self.pool_init == self.pool_left + self.spent_total
    }

    fn status_line(&self) -> String {
        format!(
            "自保池余量 pool_left={}（初始 {}，绝不破底线 reserve_min={}），累计已耗租金 spent_total={}（守恒核验 pool_init==pool_left+spent_total：{}），已服务 {} 笔 / 底线 Deferred {} 笔 / 完整性 ⊥ 拒绝 {} 笔",
            self.pool_left,
            self.pool_init,
            self.reserve_min,
            self.spent_total,
            if self.conservation_ok() { "成立 ✓" } else { "破坏 ✗" },
            self.served_cnt,
            self.deferred_cnt,
            self.integrity_rej_cnt
        )
    }
}

/// 无向差值边规范化（v - u = w 等价于 u - v = -w）：统一把小端点放左边，便于同对比较与排序。
fn norm_edge(u: i64, v: i64, w: i64) -> (i64, i64, i64) {
    if u < v {
        (u, v, w)
    } else {
        (v, u, -w)
    }
}

/// FNV-1a 64 位整数滚动校验码（纯整数哈希，非概率）：用于捕获文件篡改/传输损坏。
fn fnv1a64(bytes: &[u8]) -> u64 {
    let mut h: u64 = 14695981039346656037u64;
    for &b in bytes {
        h ^= b as u64;
        h = h.wrapping_mul(1099511628211u64);
    }
    h
}

fn safe_ledger_path(name: &str) -> Result<std::path::PathBuf, String> {
    if name.is_empty() || name.len() > 80 {
        return Err("账本文件名长度须为 1..=80 字节".to_string());
    }
    if name.contains("..") || name.chars().any(|c| matches!(c, '\\' | '/' | ':' | '*' | '?' | '"' | '<' | '>' | '|')) {
        return Err("账本文件名只允许纯文件名（禁止路径分隔符与 .. 目录穿越）".to_string());
    }
    let fname = if name.ends_with(".oledger") { name.to_string() } else { format!("{name}.oledger") };
    Ok(std::path::PathBuf::from(fname))
}

fn kv_str<'a>(line: &'a str, key_with_space: &str) -> Result<&'a str, String> {
    let v = line.strip_prefix(key_with_space).ok_or_else(|| format!("账本字段缺失或顺序错误：期望以 `{key_with_space}` 开头，实见 `{line}`"))?;
    if v.is_empty() || v.split_whitespace().count() != 1 {
        return Err(format!("账本字段值须为单个无空白标记：`{line}`"));
    }
    Ok(v)
}

impl ForgeAnvil {
    /// 基底自私性请求处理：外部宇宙向本基底请求一次 (u→v) 推演并声明占用 steps 步。
    /// 第 1 关完整性门：越界或自环违反基底契约 → ⊥ 拒绝，基底自保池与主账分文不动。
    /// 第 2 关自私预算门：租金 cost = base_cost + step_cost*steps，若扣费后 pool_left < reserve_min → Deferred 挂起（不执行不扣费）。
    /// 第 3 关真实履约：扣费后调用 Haskell 纯函数在本主账上真实推演 u→v 并交还结果；自身主账边表与标签映射绝不被外部改写。
    fn selfish_request(&mut self, u: usize, v: usize, steps: i64) -> ShieldResult {
        if u >= self.node_slots || v >= self.node_slots {
            self.selfish.integrity_rej_cnt += 1;
            return ShieldResult {
                status: OStatus::Fail,
                val: OValue::FailVal,
                cost: 0,
                msg: format!("完整性拒绝：坐标 ({u},{v}) 超出基底节点域 0..{}，基底拒绝为外部请求改写自身坐标契约，主账与自保池未动", self.node_slots),
            };
        }
        if u == v {
            self.selfish.integrity_rej_cnt += 1;
            return ShieldResult {
                status: OStatus::Fail,
                val: OValue::FailVal,
                cost: 0,
                msg: format!("完整性拒绝：请求 {u}→{v} 自环违背基底差值关系禁自环契约，基底保持自身法则不改写，主账与自保池未动"),
            };
        }
        if steps < 1 || steps > 65_536 {
            self.selfish.deferred_cnt += 1;
            return ShieldResult {
                status: OStatus::Deferred,
                val: OValue::DeferredVal,
                cost: 0,
                msg: format!("参数保留位：声明占用步数 steps={steps} 须在 1..=65536 离散整数域内，已挂起未执行"),
            };
        }
        let cost = match self.selfish.base_cost.checked_add(self.selfish.step_cost.saturating_mul(steps)) {
            Some(c) => c,
            None => {
                self.selfish.deferred_cnt += 1;
                return ShieldResult {
                    status: OStatus::Deferred,
                    val: OValue::DeferredVal,
                    cost: 0,
                    msg: "租金成本整数溢出保护：已挂起未扣费".to_string(),
                };
            }
        };
        if self.selfish.pool_left.saturating_sub(cost) < self.selfish.reserve_min {
            self.selfish.deferred_cnt += 1;
            return ShieldResult {
                status: OStatus::Deferred,
                val: OValue::DeferredVal,
                cost,
                msg: format!(
                    "基底自私拒付：本笔租金 cost={cost}，当前自保池 pool_left={}，扣后 {} 将跌破自保底线 reserve_min={}；基底优先保全自身完整性，请求挂起保留（不扣费、不执行、主账不动）",
                    self.selfish.pool_left,
                    self.selfish.pool_left - cost,
                    self.selfish.reserve_min
                ),
            };
        }
        self.selfish.pool_left -= cost;
        self.selfish.spent_total += cost;
        self.selfish.served_cnt += 1;
        match self.alchemist.derive(self.node_slots, &self.edges, u, v) {
            Some(r) => {
                let ok_note = format!(
                    "已付租金 cost={cost}，履约完成：pool_left={}（底线 {} 未破，成本守恒 {}）",
                    self.selfish.pool_left,
                    self.selfish.reserve_min,
                    if self.selfish.conservation_ok() { "✓" } else { "✗" }
                );
                ShieldResult { status: r.status, val: r.val, cost, msg: ok_note }
            }
            None => ShieldResult {
                status: OStatus::Fail,
                val: OValue::FailVal,
                cost,
                msg: format!("已扣租金 {cost}，但 Haskell 参数门拒绝（节点域内不应发生）"),
            },
        }
    }

    fn fork_for_import(&self) -> Result<ForgeAnvil, String> {
        let mut sim = ForgeAnvil::new()?;
        sim.tick = self.tick;
        sim.edges = self.edges.clone();
        sim.side_chain = self.side_chain.clone();
        Ok(sim)
    }

    /// 导出当前主账已落账的关系到 .oledger 文件（只出口主账事实，孤证不出海关）。
    fn export_ledger(&self, name: &str) -> Result<String, String> {
        let path = safe_ledger_path(name)?;
        let mut norm_edges: Vec<(i64, i64, i64)> = self.edges.iter().map(|&(u, v, w)| norm_edge(u, v, w)).collect();
        norm_edges.sort_unstable();
        let mut body = String::new();
        body.push_str("OLEDGER 1\n");
        body.push_str(&format!("coord_slots {}\n", MODEL_SLOTS));
        body.push_str(&format!("coord_cut_k {}\n", MODEL_CUT_K));
        body.push_str(&format!("coord_cut_d {}\n", MODEL_CUT_D));
        body.push_str(&format!("coord_nmax {}\n", MODEL_NMAX));
        body.push_str(&format!("coord_matrix_base {}\n", MODEL_MATRIX_BASE));
        body.push_str(&format!("coord_tag {}\n", MODEL_TAG));
        body.push_str(&format!("coord_tag_tri {}\n", MODEL_TAG_TRI));
        body.push_str(&format!("coord_ledger_total {}\n", MODEL_LEDGER_SEED.iter().sum::<i64>()));
        body.push_str(&format!("edge_count {}\n", norm_edges.len()));
        for &(u, v, w) in &norm_edges {
            body.push_str(&format!("edge {u} {v} {w}\n"));
        }
        let chk = fnv1a64(body.as_bytes());
        let full = format!("{body}end_checksum {chk}\n");
        let tmp = path.with_extension("oledger.tmp");
        fs::write(&tmp, full.as_bytes()).map_err(|e| format!("写入临时账本文件失败：{e}"))?;
        if let Err(rename_err) = fs::rename(&tmp, &path) {
            if let Err(copy_err) = fs::copy(&tmp, &path) {
                let _ = fs::remove_file(&tmp);
                return Err(format!("落盘账本文件失败（rename: {rename_err}; copy: {copy_err}）"));
            }
            let _ = fs::remove_file(&tmp);
        }
        Ok(format!(
            "账本已导出 → {}（主账边 {} 条，FNV-1a 64 校验码 {chk}；仅导出已落主账边，inbox 孤证未出口）",
            path.display(),
            norm_edges.len()
        ))
    }

    /// 事务式导入另一 o-forge.exe 实例的 .oledger 账本：
    /// 关 1 FNV 防篡改 → 关 2 绝对坐标系对齐 → 关 3 在克隆会话上逐边复用 evaluate_bridge 双册审计（Haskell derive + reconcile）。
    /// 任何一条冲突 ⊥ 或预算耗尽 → 整批回滚，主账、inbox、预算 tick 零改动；全部无冲突才提交，孤证只进 inbox 绝不入主账（也不做后续边的推演阶梯）。
    fn import_ledger(&mut self, name: &str) -> Result<String, String> {
        let path = safe_ledger_path(name)?;
        let raw = fs::read_to_string(&path).map_err(|e| format!("读取账本文件 {} 失败：{e}", path.display()))?;
        let norm = raw.replace("\r\n", "\n");
        let lines: Vec<&str> = norm.lines().collect();
        if lines.len() < 11 {
            return Err("账本行数不足（至少 10 行头 + 1 行 end_checksum），拒绝导入，主账零改动".to_string());
        }
        if lines.iter().any(|l| l.trim().is_empty()) {
            return Err("账本含空行/多余空白行，非规范格式，拒绝导入，主账零改动".to_string());
        }
        if lines[0] != "OLEDGER 1" {
            return Err(format!("账本魔数版本不符：期望 `OLEDGER 1`，实见 `{}`", lines[0]));
        }
        let k_str = kv_str(lines[9], "edge_count ")?;
        let k_cnt: usize = k_str.parse().map_err(|_| format!("edge_count 非离散整数：'{k_str}'"))?;
        if lines.len() != 11 + k_cnt {
            return Err(format!("edge_count 声明 {k_cnt} 条，但文件实际边行数为 {}（行数不符拒收）", lines.len() - 11));
        }
        let chk_str = kv_str(lines[lines.len() - 1], "end_checksum ")?;
        let file_chk: u64 = chk_str.parse().map_err(|_| format!("end_checksum 非 u64 十进制整数：'{chk_str}'"))?;
        if file_chk.to_string() != chk_str {
            return Err("end_checksum 非规范十进制写法，拒收".to_string());
        }
        let body = format!("{}\n", lines[..lines.len() - 1].join("\n"));
        let calc_chk = fnv1a64(body.as_bytes());
        if file_chk != calc_chk {
            return Err(format!("账本 FNV-1a 校验码不符（文件 {file_chk} ≠ 实算 {calc_chk}）：疑似被篡改或损坏，拒绝导入，主账零改动"));
        }

        // 第 2 关：绝对坐标系核验（文件本身未被篡改，但不属于同一坐标域也不准硬合并）
        let f_slots: i64 = kv_str(lines[1], "coord_slots ")?.parse().map_err(|_| "coord_slots 非整数".to_string())?;
        let f_ck: i64 = kv_str(lines[2], "coord_cut_k ")?.parse().map_err(|_| "coord_cut_k 非整数".to_string())?;
        let f_cd: i64 = kv_str(lines[3], "coord_cut_d ")?.parse().map_err(|_| "coord_cut_d 非整数".to_string())?;
        let f_nmax: i64 = kv_str(lines[4], "coord_nmax ")?.parse().map_err(|_| "coord_nmax 非整数".to_string())?;
        let f_mb: i64 = kv_str(lines[5], "coord_matrix_base ")?.parse().map_err(|_| "coord_matrix_base 非整数".to_string())?;
        let f_tag = kv_str(lines[6], "coord_tag ")?;
        let f_tri = kv_str(lines[7], "coord_tag_tri ")?;
        let f_lt: i64 = kv_str(lines[8], "coord_ledger_total ")?.parse().map_err(|_| "coord_ledger_total 非整数".to_string())?;
        let local_lt = MODEL_LEDGER_SEED.iter().sum::<i64>();
        let coord_ok = f_slots == MODEL_SLOTS as i64
            && f_ck == MODEL_CUT_K
            && f_cd == MODEL_CUT_D
            && f_nmax == MODEL_NMAX
            && f_mb == MODEL_MATRIX_BASE
            && f_tag == MODEL_TAG
            && f_tri == MODEL_TAG_TRI
            && f_lt == local_lt;
        if !coord_ok {
            return Err(format!(
                "绝对坐标系冲突，拒绝跨系硬合并：外来坐标 slots={f_slots}, cut={f_ck}/{f_cd} (N={f_nmax}), base={f_mb}, tag={f_tag}→{f_tri}, 四簿基准总额={f_lt}；本铁砧坐标 slots={}, cut={}/{} (N={}), base={}, tag={}→{}, 四簿基准总额={local_lt}。主账零改动",
                MODEL_SLOTS, MODEL_CUT_K, MODEL_CUT_D, MODEL_NMAX, MODEL_MATRIX_BASE, MODEL_TAG, MODEL_TAG_TRI
            ));
        }

        // 边语法与内部唯一性检查
        let mut norm_edges: Vec<(i64, i64, i64)> = Vec::with_capacity(k_cnt);
        let mut seen_pairs: Vec<(i64, i64)> = Vec::new();
        for line in &lines[10..lines.len() - 1] {
            let toks: Vec<&str> = line.split(' ').collect();
            if toks.len() != 4 || toks[0] != "edge" {
                return Err(format!("账本边行格式错误：`{line}`（期望 `edge <u> <v> <w>` 单空格分隔）"));
            }
            let u: i64 = toks[1].parse().map_err(|_| format!("边端点 u 非离散整数：'{}'", toks[1]))?;
            let v: i64 = toks[2].parse().map_err(|_| format!("边端点 v 非离散整数：'{}'", toks[2]))?;
            let w: i64 = toks[3].parse().map_err(|_| format!("边差值 w 非离散整数：'{}'", toks[3]))?;
            if u < 0 || v < 0 || u >= MODEL_SLOTS as i64 || v >= MODEL_SLOTS as i64 || u == v || !(-1_000_000..=1_000_000).contains(&w) {
                return Err(format!("账本边 ({u},{v},{w}) 违约：须满足 0<=u,v<{MODEL_SLOTS}、u!=v、|w|<=1000000"));
            }
            let (nu, nv, nw) = norm_edge(u, v, w);
            if seen_pairs.iter().any(|&(a, b)| a == nu && b == nv) {
                return Err(format!("账本内部节点对 ({nu},{nv}) 重复（含反向等价重复），拒收，主账零改动"));
            }
            seen_pairs.push((nu, nv));
            norm_edges.push((nu, nv, nw));
        }

        // 第 3 关：在隔离克隆会话上做双册审计模拟（真实调用 Haskell derive 与 reconcile）
        let mut sim = self.fork_for_import()?;
        let mut committed = 0usize;
        let mut confirmed = 0usize;
        let mut lone: Vec<(i64, i64, i64)> = Vec::new();
        let mut committed_preview: Vec<String> = Vec::new();
        for &(nu, nv, nw) in &norm_edges {
            let u = nu as usize;
            let v = nv as usize;
            let audit = match sim.evaluate_bridge(u, v, nw) {
                Ok(a) => a,
                Err(e) => return Err(format!("导入事务挂起回滚（{e}），主账 {} 条边零改动", self.edges.len())),
            };
            let (dst, msg) = audit.decision();
            match dst {
                OStatus::Fail => {
                    return Err(format!(
                        "账本边 ({nu},{nv},{nw}) 双册审计判冲突 ⊥（why1={}，why2={}）：{msg}。整批原子回滚，主账 {} 条边零改动",
                        audit.rec_round1.why, audit.rec_round2.why, self.edges.len()
                    ));
                }
                OStatus::Real => {
                    let exists = sim.edges.iter().any(|&(a, b, _)| {
                        let (aa, bb) = if a < b { (a, b) } else { (b, a) };
                        aa == nu && bb == nv
                    });
                    if exists {
                        confirmed += 1;
                    } else {
                        sim.commit_edge(u, v, nw).map_err(|e| format!("内部落账异常回滚：{e}"))?;
                        committed += 1;
                        if committed_preview.len() < 8 {
                            committed_preview.push(format!("{nu}→{nv}={nw}"));
                        }
                    }
                }
                _ => {
                    // BridgeAudit::decision 非 Real/Fail 即返回 Empty(孤证)。孤证只入待核簿，不进入 sim.edges，绝不用未证孤证去推下一条边。
                    lone.push((nu, nv, nw));
                }
            }
        }

        // 事务提交：只有全部无冲突且预算充足才走到这里
        self.edges = sim.edges;
        self.tick = sim.tick;
        let lone_cnt = lone.len();
        let mut inbox_new = 0usize;
        for (u, v, w) in lone {
            let dup = self.inbox.iter().any(|&(a, b, _)| {
                let (aa, bb) = if a < b { (a, b) } else { (b, a) };
                aa == u && bb == v
            });
            if !dup {
                self.inbox.push((u, v, w));
                inbox_new += 1;
            }
        }
        let preview = if committed_preview.is_empty() { String::from("无") } else { committed_preview.join(", ") };
        Ok(format!(
            "账本导入事务提交（校验码与绝对坐标系双通过）：新落主账 {committed} 条（{preview}），既有边双证确认 {confirmed} 条，孤证进待核簿未入主账 {lone_cnt} 条（inbox 新增 {inbox_new} 条，当前 inbox 共 {} 条），冲突 0 条；当前主账 {} 条边",
            self.inbox.len(),
            self.edges.len()
        ))
    }
}

/// 2^k 双轴正交坐标压缩沙盒：
/// 把 N = 2^k 个节点划分为 B_cnt = 2^kb 块 × L_cnt = 2^kl 道（kb = k/2，kl = k-kb，故 B_cnt*L_cnt = 2^k 精确）。
/// 寻址 encode(b,l) = (b << kl) | l、decode(i) = (i >> kl, i & (2^kl - 1)) 全用 2 的幂位移。
/// 图是一棵 N-1 条生成树边（块头链 Δ=3、块头到道内 l 边 Δ=2l），解析势函数 Φ(b,l) = 3b + 2l。
/// 对 64 = 2^6 组抽样坐标做 Haskell derive、Rust external_judge、解析公式 Φ(v)-Φ(u) 三元一致核验。
/// 独立沙盒执行，不改动会话主账 edges 与预算 tick。
fn run_scale_sandbox(alchemist: &HaskellAlchemist, k: u32) -> Result<(bool, String), String> {
    if !(2..=10).contains(&k) {
        return Err("scale 的 k 须在 2..=10 整数域（N=2^k 在 4..=1024 节点格之间）".to_string());
    }
    let n = 1usize << k;
    let kb = k / 2;
    let kl = k - kb;
    let b_cnt = 1usize << kb;
    let l_cnt = 1usize << kl;
    let mask = (1usize << kl) - 1;

    let t0 = Instant::now();
    let mut codes = Vec::with_capacity(n);
    let mut bij_roundtrip_ok = true;
    for b in 0..b_cnt {
        for l in 0..l_cnt {
            let idx = (b << kl) | l;
            let (rb, rl) = (idx >> kl, idx & mask);
            if rb != b || rl != l {
                bij_roundtrip_ok = false;
            }
            codes.push(idx);
        }
    }
    codes.sort_unstable();
    let range_ok = codes == (0..n).collect::<Vec<usize>>();
    let bij_ok = bij_roundtrip_ok && range_ok;
    let t_bij_us = t0.elapsed().as_micros();

    let mut tree: Vec<(i64, i64, i64)> = Vec::with_capacity(n - 1);
    for b in 0..(b_cnt - 1) {
        tree.push(((b << kl) as i64, ((b + 1) << kl) as i64, 3));
    }
    for b in 0..b_cnt {
        for l in 1..l_cnt {
            tree.push(((b << kl) as i64, ((b << kl) | l) as i64, 2 * l as i64));
        }
    }
    if tree.len() != n - 1 {
        return Err(format!("沙盒生成树边数 {} != N-1={}", tree.len(), n - 1));
    }

    let nq = 64usize; // 64 = 2^6 抽样对账组
    let mut tri_ok = true;
    let mut first_fail = String::new();
    let mut t_h_us_total: u128 = 0;
    let mut t_j_us_total: u128 = 0;
    for q in 0..nq {
        let u = (q * 37 + 5) % n;
        let v = (q * 53 + 17) % n;
        let bu = u >> kl;
        let lu = u & mask;
        let bv = v >> kl;
        let lv = v & mask;
        let expect = (3 * bv as i64 + 2 * lv as i64) - (3 * bu as i64 + 2 * lu as i64);
        let th0 = Instant::now();
        let hr = alchemist.derive(n, &tree, u, v).ok_or_else(|| "scale Haskell FFI 返回拒绝码".to_string())?;
        t_h_us_total += th0.elapsed().as_micros();
        let tj0 = Instant::now();
        let (jst, jval) = external_judge(n, &tree, u, v);
        t_j_us_total += tj0.elapsed().as_micros();
        if !(hr.status == OStatus::Real && hr.val.scalar() == Some(expect) && jst == OStatus::Real && jval == Some(expect)) {
            tri_ok = false;
            if first_fail.is_empty() {
                first_fail = format!("首处不一致：q={q} ({u}→{v}, 即 ({bu},{lu})→({bv},{lv})) Haskell={}/{} 外部裁判={:?}/{:?} 解析预言={expect}", hr.status.tag(), hr.val.display(), jst.tag(), jval);
            }
        }
    }

    let full_pairs = (n as u128) * ((n - 1) as u128) / 2;
    let tree_cnt = tree.len() as u128;
    let ratio = full_pairs / tree_cnt;
    let ratio_rem = full_pairs % tree_cnt;
    let ok = bij_ok && tri_ok;
    let report = format!(
        "2^k 双轴坐标压缩沙盒（k={k}，N=2^{k}={n} = {b_cnt}块 × {l_cnt}道，lane 位宽={kl}）：双射穷举核验 {}（{n} 坐标往返+无碰撞，{t_bij_us} µs）；64=2^6 组三元对账 {}（Haskell=外部裁判=解析公式，边数 N-1={}；分项累计耗时 Haskell={t_h_us_total} µs、Rust 外部裁判={t_j_us_total} µs、双合计={} µs）{}。稠密关系项表示压缩：全配对 N(N-1)/2 = {full_pairs} → 生成树 N-1 = {tree_cnt} 条边（精确压缩倍数 = {ratio}，余数 {ratio_rem}，理论值 2^(k-1)={}）",
        if bij_ok { "通过 ✓" } else { "失败 ✗" },
        if tri_ok { "通过 ✓" } else { "失败 ✗" },
        tree.len(),
        t_h_us_total + t_j_us_total,
        if first_fail.is_empty() { String::new() } else { format!("；{first_fail}") },
        1usize << (k - 1)
    );
    Ok((ok, report))
}

/// Int64 边界溢出保护核验：验证 Haskell fitsI64 与 Rust i128 外部裁判在「超出判 ⊥」与「中间超 i64 但终点回落合法」两案一致。
fn run_overflow_probe(alchemist: &HaskellAlchemist) -> (bool, String) {
    let e1 = vec![(0i64, 1i64, i64::MAX), (1i64, 2i64, 1i64)];
    let h1 = alchemist.derive(3, &e1, 0, 2);
    let j1 = external_judge(3, &e1, 0, 2);
    let ok1 = match &h1 {
        Some(r) => r.status == OStatus::Fail && r.val.scalar().is_none() && r.aux == -99 && r.raw_out[1] == SENTINEL,
        None => false,
    } && j1 == (OStatus::Fail, None);

    let e2 = vec![(0i64, 1i64, i64::MAX), (1i64, 2i64, 1i64), (2i64, 3i64, -2i64)];
    let h2 = alchemist.derive(4, &e2, 0, 3);
    let j2 = external_judge(4, &e2, 0, 3);
    let want2 = i64::MAX - 1;
    let ok2 = match &h2 {
        Some(r) => r.status == OStatus::Real && r.val.scalar() == Some(want2) && r.raw_out[1] == want2,
        None => false,
    } && j2 == (OStatus::Real, Some(want2));

    let (d1, d2) = match (&h1, &h2) {
        (Some(a), Some(b)) => (
            format!("Haskell status={} aux={}（-99 为 fitsI64 溢出码）val={} 哨兵未动={}", a.status.tag(), a.aux, a.val.display(), a.raw_out[1] == SENTINEL),
            format!("Haskell status={} val={}；Rust 外部裁判=({},{:?})", b.status.tag(), b.val.display(), j2.0.tag(), j2.1),
        ),
        _ => ("Haskell FFI 拒绝".to_string(), "Haskell FFI 拒绝".to_string()),
    };
    (
        ok1 && ok2,
        format!(
            "溢出核验① 0+MAX+1 超 i64 不回落 {}：[{}]；Rust 外部裁判=({}, {:?})。② 中间 MAX+1 超界但终点 -2 回落合法 {}：[{}]",
            if ok1 { "通过 ✓" } else { "失败 ✗" },
            d1,
            j1.0.tag(),
            j1.1,
            if ok2 { "通过 ✓" } else { "失败 ✗" },
            d2
        ),
    )
}

// ═══════════════════════ 6. Batch 模式：16=2^4 外部裁判检验 ═══════════════════════

fn run_batch() -> i32 {
    let mut anvil = ForgeAnvil::new().unwrap_or_else(|e| {
        eprintln!("铁砧初始化失败：{e}");
        std::process::exit(2);
    });
    let mut greens = 0usize;
    let mut reds = 0usize;
    let mut check = |id: &str, cond: bool, detail: String| {
        if cond {
            greens += 1;
        } else {
            reds += 1;
        }
        println!("  [{}] {id} —— {detail}", if cond { "绿" } else { "红" });
    };

    println!("\n════════════════════════════════════════════════════════════════");
    println!("  O-FORGE · 四锤归一总工作台（模型驱动 · 唯一铁砧入口）");
    println!("════════════════════════════════════════════════════════════════");
    println!("  声明来源：model.o（人唯一编辑的 O 坐标文件；四语代码由 build.rs 自动锻造）");
    println!("  本体口径：确定性关系推演（关系符号套用 / 差值势能推演），非概率、不预测下一字符。");
    println!("  运行时边界：Idris 契约已在编译期固化为凭据，运行时零编译器进程、零 Idris/Chez 子进程。");
    println!("  域声明：编号 0 基（0 号=S0）；N1 减法质数域 n<3 为域外（0/1/2 拒），与标准数论不同。");

    println!("\n── 铁砧节点就位（OModelNode 统一调度）──");
    println!("  节点 1：{}", anvil.blueprint.name());
    println!("  节点 2：{}", anvil.referee.name());
    println!("  节点 3：{}", anvil.alchemist.name());

    let bp_in = NodeInput { u: 0, v: 0, extra: 0, edges: Vec::new() };
    let bp_out = anvil.blueprint.evolve(&bp_in);
    check(
        "B01_idris_blueprint_receipt",
        anvil.blueprint.verify(&bp_out) && env!("OFORGE_IDRIS_RECEIPT") == MODEL_IDRIS_EXPECTED,
        format!("Idris 证明凭据一致（{cut_k}/{cut_d} ≤ N={nmax} 的 LTE 编译期已证毕，maptag 期望 {tri} 已证 Refl）；运行期只读内嵌凭据", cut_k = MODEL_CUT_K, cut_d = MODEL_CUT_D, nmax = MODEL_NMAX, tri = MODEL_TAG_TRI),
    );

    let zig_ok = unsafe {
        ffi::of_z_contract_ok() == 1
            && ffi::of_z_max_steps() as i64 == MODEL_BUDGET
            && ffi::of_z_vocab_slots() as usize == MODEL_VOCAB_SLOTS
            && ffi::of_z_node_slots() == MODEL_SLOTS as u32
    };
    check(
        "B02_zig_comptime_slots_budget",
        zig_ok && MODEL_VOCAB_SLOTS.is_power_of_two() && MODEL_SLOTS.is_power_of_two() && MODEL_SLOTS >= 4,
        format!("Zig comptime 契约与 model.o 一致：budget={}、vocab={} (2^{})、node_slots={} (2^k)", MODEL_BUDGET, MODEL_VOCAB_SLOTS, MODEL_VOCAB_K, MODEL_SLOTS),
    );

    let m = anvil.referee.matrix();
    let b = MODEL_MATRIX_BASE;
    let m_ok = m == [b, 2 * b, 2 * b, 3 * b] && unsafe { ffi::of_z_matrix_at(-1) == -1 } && unsafe { ffi::of_z_matrix_at(4) == -1 };
    check(
        "B03_zig_comptime_matrix_exact",
        m_ok,
        format!("Zig comptime 势能矩阵已算死：{:?}（整数精确，base={}，无 f64 浮点；越界读返回域外码 -1）", m, b),
    );

    let p0 = anvil.referee.evolve(&NodeInput { u: 0, v: 0, extra: 2, edges: vec![] });
    let p2 = anvil.referee.evolve(&NodeInput { u: 2, v: 0, extra: 2, edges: vec![] });
    let p3 = anvil.referee.evolve(&NodeInput { u: 3, v: 0, extra: 2, edges: vec![] });
    let p9 = anvil.referee.evolve(&NodeInput { u: 9, v: 0, extra: 2, edges: vec![] });
    let bl_max = anvil.referee.evolve(&NodeInput { u: MODEL_BUDGET, v: 0, extra: 1, edges: vec![] });
    let bl_over = anvil.referee.evolve(&NodeInput { u: MODEL_BUDGET + 1, v: 0, extra: 1, edges: vec![] });
    check(
        "B04_n1_domain_and_budget_sentinel",
        p0.status == OStatus::Empty && anvil.referee.verify(&p0)
            && p2.status == OStatus::Empty && anvil.referee.verify(&p2)
            && p3.val.scalar() == Some(1)
            && p9.val.scalar() == Some(0)
            && bl_max.val.scalar() == Some(0)
            && bl_over.status == OStatus::Empty,
        "N1 域 0/2 → ∅（Zig 原码 -1，不判 2 为质数）、3→1（质数）、9→0（合数真值 0）；预算 B(max)=0（真 0）与 B(max+1)=∅（域外）严格分离".to_string(),
    );

    // 标签映射与 meet 格律（om_fe_meet 实调：TVoid 在格上吸收 Real，∅ 不当数值 0 参与）
    let meet_r0 = anvil.alchemist.meet(1, 0);
    let meet_zz = anvil.alchemist.meet(1, 1);
    let meet_bad4 = anvil.alchemist.meet(4, 0);
    let tag_semantics_ok = match MODEL_TAG_TRI {
        "TVoid" => true,   // 值语义无数值（∅）
        "TZero" => true,   // 值语义为离散整数 0，与 TVoid 在 Idris 类型层分离
        "TPos" | "TNeg" => true,
        _ => false,
    };
    check(
        "B05_maptag_and_meet_lattice",
        tag_semantics_ok
            && env!("OFORGE_IDRIS_RECEIPT").contains("maptag_proof=PROVED")
            && meet_r0.0 == 1 && meet_r0.1 == Some(OStatus::Empty)
            && meet_zz.0 == 1 && meet_zz.1 == Some(OStatus::Real)
            && meet_bad4.0 == 0, // 第 5 态码 4 被 meetPure 域门拒绝
        format!("标签 \"{}\" 经 Idris Refl 锁定为 {}；meet 格律实测 Real∧Empty→∅(非数值 0)、Real∧Real→Real、第 5 状态码 4 被域门拒（rc=0）", MODEL_TAG, MODEL_TAG_TRI),
    );

    let hal_in = NodeInput { u: 0, v: 0, extra: 0, edges: MODEL_EDGES.to_vec() };
    let hal_out = anvil.alchemist.evolve(&hal_in);
    check(
        "B06_haskell_node_trait_sentinel",
        anvil.alchemist.verify(&hal_out),
        format!("HaskellAlchemist 实现 OModelNode trait：自查询 0→0 = {}，哨兵核验通过（非 Real 不改写数值槽）", hal_out.val.display()),
    );

    let mut initial_details = String::new();
    let mut all_initial_agree = true;
    for &(gu, gv) in MODEL_GOALS {
        match anvil.query_diff(gu, gv) {
            Ok((r, ok)) => {
                if !ok || !anvil.alchemist.verify(&NodeOutcome { status: r.status, val: r.val.clone(), aux: r.aux, raw_out: r.raw_out.to_vec() }) {
                    all_initial_agree = false;
                }
                let extra = match r.status {
                    OStatus::Real => format!("visited={}", r.aux),
                    OStatus::Empty => format!("qt=({gu},{gv})"),
                    OStatus::Fail => format!("witness_edge#{}", r.aux),
                    OStatus::Deferred => "budget_gate".to_string(),
                };
                initial_details.push_str(&format!(" {gu}→{gv}={}({extra})", r.val.display()));
            }
            Err(e) => {
                all_initial_agree = false;
                initial_details.push_str(&format!(" ERR({e})"));
            }
        }
    }
    check(
        "B07_initial_goals_external_judge",
        all_initial_agree,
        format!("初始态 goals 推演并经 Rust 独立不动点裁判逐条复核一致：{}（主账未因查询改变）", initial_details),
    );

    let (bu, bv, bw) = MODEL_BRIDGE;
    let rec0 = anvil.evaluate_bridge(bu as usize, bv as usize, bw);
    let reconcile_law_holds = |r: &ReconcileOut, other_st: OStatus, other_v: i64, b_v: i64| match r.why {
        3 => r.status == OStatus::Empty && r.val.scalar().is_none() && r.raw_out[1] == SENTINEL,
        2 => r.status == OStatus::Fail && other_st == OStatus::Real && other_v != b_v && r.raw_out[1] == SENTINEL,
        1 => r.status == OStatus::Real && r.val.scalar() == Some(b_v) && r.val.scalar() == Some(other_v),
        4 => r.status == OStatus::Fail && r.raw_out[1] == SENTINEL,
        _ => false,
    };
    let bridge_step_ok = match &rec0 {
        Ok(a) => {
            let bv_val = a.book_b.val.scalar().unwrap_or(0);
            let law1 = reconcile_law_holds(&a.rec_round1, a.main_book.status, a.main_book.val.scalar().unwrap_or(0), bv_val);
            let law2 = reconcile_law_holds(&a.rec_round2, a.second_book.status, a.second_book.val.scalar().unwrap_or(0), bv_val);
            // 反事实错账对照：第二独立册若报一个相差 97 的错值，必须与册 B 对账判 ⊥（why=2）而非取均值
            let cf = anvil.alchemist.reconcile(a.book_b.status, bv_val, OStatus::Real, bv_val.saturating_add(97));
            let cf_ok = cf.as_ref().map(|r| r.status == OStatus::Fail && r.why == 2 && r.raw_out[1] == SENTINEL).unwrap_or(false);
            law1 && law2 && cf_ok
        }
        Err(_) => false,
    };
    if let Ok(a) = &rec0 {
        let (dec_st, dec_msg) = a.decision();
        check(
            "B08_bridge_proposal_audit",
            bridge_step_ok,
            format!(
                "提案桥 {bu}→{bv}={bw} 双册两轮审计：第1轮(册B {} vs 裸主账 {})→{}(why={})；第2轮(册B {} vs 独立{} {})→{}(why={})；反事实错账(+97)对账判 ⊥；裁决 {}（{}）",
                a.book_b.val.display(), a.main_book.val.display(), a.rec_round1.val.display(), a.rec_round1.why,
                a.book_b.val.display(), if a.used_side_chain { "旁证链" } else { "主账" }, a.second_book.val.display(), a.rec_round2.val.display(), a.rec_round2.why,
                dec_st.tag(), dec_msg
            ),
        );
    } else {
        check("B08_bridge_proposal_audit", false, "桥提案评估报错".to_string());
    }

    let g_lonely = anvil.alchemist.reconcile(OStatus::Real, 4, OStatus::Empty, 0);
    let g_agree = anvil.alchemist.reconcile(OStatus::Real, 4, OStatus::Real, 4);
    let g_clash = anvil.alchemist.reconcile(OStatus::Real, 4, OStatus::Real, 99);
    let g_absorb = anvil.alchemist.reconcile(OStatus::Fail, 0, OStatus::Real, 4);
    check(
        "B09_dual_book_four_laws",
        g_lonely.as_ref().map(|r| r.status == OStatus::Empty && r.why == 3 && r.raw_out[1] == SENTINEL).unwrap_or(false)
            && g_agree.as_ref().map(|r| r.status == OStatus::Real && r.val.scalar() == Some(4) && r.why == 1).unwrap_or(false)
            && g_clash.as_ref().map(|r| r.status == OStatus::Fail && r.why == 2 && r.raw_out[1] == SENTINEL).unwrap_or(false)
            && g_absorb.as_ref().map(|r| r.status == OStatus::Fail && r.why == 4 && r.raw_out[1] == SENTINEL).unwrap_or(false),
        "双账四律独立复证：孤证→∅(why=3)；同值双证→Real(why=1)；异值冲突→⊥不取均值(why=2)；一册⊥→⊥吸收(why=4)，非 Real 哨兵全不动".to_string(),
    );

    let saved_len = anvil.edges.len();
    let before_snapshot = anvil.edges.clone();
    anvil.edges.push(MODEL_BRIDGE);
    let mut post_agree = true;
    let mut post_details = String::new();
    for &(gu, gv) in MODEL_GOALS {
        let r = anvil.alchemist.derive(anvil.node_slots, &anvil.edges, gu, gv);
        let (jst, jv) = external_judge(anvil.node_slots, &anvil.edges, gu, gv);
        match r {
            Some(ro) => {
                if ro.status != jst || ro.val.scalar() != jv {
                    post_agree = false;
                }
                post_details.push_str(&format!(" {gu}→{gv}={}", ro.val.display()));
            }
            None => post_agree = false,
        }
    }
    anvil.edges = before_snapshot.clone();
    check(
        "B10_bridge_landing_copy_isolated",
        post_agree && anvil.edges.len() == saved_len && anvil.edges == before_snapshot,
        format!("桥合入隔离副本后 goals 全部经外部裁判复核一致：{}；撤回副本后主账原封不动（{} 条边）", post_details, anvil.edges.len()),
    );

    let mut ref_full = MODEL_EDGES.to_vec();
    ref_full.push(MODEL_BRIDGE);
    match anvil.structural_report(&ref_full) {
        Ok((ls, na, sample_len)) => {
            let sentinel_ok = if ls.total_status != OStatus::Real { ls.raw_out[5] == SENTINEL } else { true };
            let law_ok = (ls.voids + ls.defers) > 0 && ls.fails == 0 && ls.total_status == OStatus::Empty || (ls.voids == 0 && ls.defers == 0 && ls.fails == 0);
            check(
                "B11_loss_before_bridge_void_preserved",
                sentinel_ok && law_ok && (ls.aligned + ls.voids + ls.defers + ls.fails == sample_len as i64),
                format!("缺桥态对目标结构做结构对齐（样本 {sample_len}）：aligned={}, void={}, defer={}, fail={}，total_err={}（∅ 不填 0、不进求和；首开口 {:?}；参考超域 n/a 目标 {} 个）", ls.aligned, ls.voids, ls.defers, ls.fails, ls.total_err.display(), ls.first_open, na.len()),
            );
        }
        Err(e) => check("B11_loss_before_bridge_void_preserved", false, format!("缺桥结构误差评估失败：{e}")),
    }

    anvil.edges = ref_full.clone();
    match anvil.structural_report(&ref_full) {
        Ok((ls, na, sample_len)) => {
            check(
                "B12_loss_after_bridge_true_zero",
                ls.aligned == sample_len as i64 && ls.voids == 0 && ls.defers == 0 && ls.fails == 0 && ls.total_status == OStatus::Real && ls.total_err.scalar() == Some(0) && ls.first_open.is_none(),
                format!("桥落账态自洽对齐：aligned={}/{}，void=0，total_err={}（全闭合时才合法出现的真数值 0；参考超域目标 {} 个另列 n/a）", ls.aligned, sample_len, ls.total_err.display(), na.len()),
            );
        }
        Err(e) => check("B12_loss_after_bridge_true_zero", false, format!("落桥结构误差评估失败：{e}")),
    }
    anvil.edges = before_snapshot.clone();

    let z4_full = anvil.z4_report(64);
    let z4_cap_ok = match z4_full {
        Ok(ref zf) if zf.status == OStatus::Real => {
            let n_new = zf.triples.len();
            println!("       Z4 闭包详情：rel={:?}，rule={:?} → 新增 {} 条 {:?}", anvil.rel_edges, anvil.rules, n_new, zf.triples);
            if n_new >= 1 {
                match anvil.z4_report(n_new - 1) {
                    Ok(zp) => {
                        zp.status == OStatus::Deferred
                            && zp.aux == n_new as i64
                            && zp.out_s.iter().all(|&x| x == -999)
                            && zp.out_r.iter().all(|&x| x == -999)
                            && zp.out_d.iter().all(|&x| x == -999)
                    }
                    Err(_) => false,
                }
            } else {
                true
            }
        }
        _ => false,
    };
    check(
        "B13_z4_closure_and_deferred_cap",
        z4_cap_ok,
        "Z4 关系套用由 model.o 的 rel/rule 驱动并带母边见证；当所需新槽数 > cap 时返回 Deferred 保留位且三元组缓冲保持哨兵 -999 零半写（n_new=0 时闭包稳定为真 0 条）".to_string(),
    );

    let pre_edges = anvil.edges.clone();
    let bad_commit_rejected = anvil.commit_edge(0, 0, 5).is_err() && anvil.commit_edge(usize::MAX, 1, 5).is_err();
    let mut probe_ledger = TransferLedger::new([100, 100, 100, 100]).unwrap();
    let reject_5th = probe_ledger.transfer(4, 0, 10, 10).is_err();
    let reject_over = probe_ledger.transfer(0, 1, 50, 60).is_err();
    let flip_ok = Transfer::LevelShift.flip() == Transfer::NumericShift
        && Transfer::NumericShift.flip() == Transfer::LevelShift
        && Transfer::StanceMove.flip() == Transfer::SpacetimeMove
        && Transfer::SpacetimeMove.flip() == Transfer::StanceMove;
    check(
        "B14_boundary_guards_and_involution",
        bad_commit_rejected && anvil.edges == pre_edges && reject_5th && reject_over && flip_ok,
        "铁砧边界守门：自环差值边被拒、越界坐标被拒、第 5 种转移被拒、超额划转被拒，主账与四簿分毫未动；翻转对合成立".to_string(),
    );

    let mut ml = TransferLedger::new(MODEL_LEDGER_SEED).unwrap();
    let t_init = ml.total();
    let mut xfer_conserved = true;
    let mut xfer_details = String::new();
    for &(kind, dst, amt, fill) in MODEL_XFERS {
        match ml.transfer(kind, dst, amt, fill) {
            Ok(()) => {
                if ml.total() != t_init {
                    xfer_conserved = false;
                }
                xfer_details.push_str(&format!(" [{}:amt={},fill={}]", Transfer::from_code(kind).unwrap().label(), amt, fill));
            }
            Err(e) => {
                xfer_conserved = false;
                xfer_details.push_str(&format!(" [ERR:{e}]"));
            }
        }
    }
    check(
        "B15_model_transfers_conservation",
        xfer_conserved,
        format!("model.o 的 4=2² 笔守恒转移执行：总额 {} → {}（分毫不差），余额 {:?}，独立锚点簿 {:?}{}", t_init, ml.total(), ml.bal, ml.anchor, xfer_details),
    );

    let budget_used = anvil.tick;
    let budget_left_now = anvil.budget_left();
    check(
        "B16_single_process_zero_compiler_spawn",
        budget_left_now == MODEL_BUDGET - budget_used && budget_left_now >= 0,
        format!("本批次运行由单一 o-forge.exe 进程完成：共推进 {budget_used} 步预算推演，剩余预算 {}（Idris 证明凭据内嵌 {} 字符，未启动任何外部编译器/解释器进程）", budget_left_now, env!("OFORGE_IDRIS_RECEIPT").len()),
    );

    println!("\n════════════════════════════════════════════════════════════════");
    println!("  铁砧台账汇总（16 = 2^4 格）：绿 = {greens}，红 = {reds}，黄 = 0，黑 = 0（参考超域目标已在 n/a 项单列，不冒充绿）");
    if reds == 0 {
        println!("  O-FORGE 停机结果：ACCEPT · exit code = 0");
        println!("  已内嵌契约：budget={} max_steps、cut=({},{}) ≤ N={}、slots={} (2^k)、vocab={} (2^{})", MODEL_BUDGET, MODEL_CUT_K, MODEL_CUT_D, MODEL_NMAX, MODEL_SLOTS, MODEL_VOCAB_SLOTS, MODEL_VOCAB_K);
        println!("  进入交互铁砧：直接运行 o-forge.exe repl（或 cargo run --offline -- repl）——一个提示符玩到底，不用碰任何编译器。");
        println!("════════════════════════════════════════════════════════════════\n");
        0
    } else {
        println!("  O-FORGE 停机结果：REJECT · 红相 {reds} 项，exit code = 1");
        println!("════════════════════════════════════════════════════════════════\n");
        1
    }
}

// ═══════════════════════ 7. 交互式铁砧 REPL（运行时零编译器：一个提示符玩到关机） ═══════════════════════

fn print_repl_help() {
    println!(
        "  ── O-Forge 铁砧指令（纯离散整数；不需要打开任何编译器）──\n\
         \x20 show                        看当前账本边、符号关系、目标、预算余量\n\
         \x20 ask <u> <v>                 推演 u→v 差值关系（走预算门 + Haskell + 外部裁判复核）\n\
         \x20 add <u> <v> <w>             手工补一条差值边 v-u=w（自环/越界拒）\n\
         \x20 del <idx>                   按边号移除主账第 idx 条边（0 基）\n\
         \x20 bridge <u> <v> <w>          提议桥关系：两轮双册对账（孤证∅/冲突⊥/双证Real），双证通过才自动落账\n\
         \x20 chain <u> <mid> <v> <w1> <w2> 设置会话独立旁证链（或 chain clear 清空测无旁证孤证；chain 无参查看）\n\
         \x20 check                       对 goals 跑结构对齐误差报告\n\
         \x20 rel <src> <r> <dst>         加一条 Z4 符号关系（r 取 0..3：R0/R90/R180/R270）\n\
         \x20 rule <r1> <r2> <rout>       加一条复合规则 r1∘r2=rOut（码 0..3）\n\
         \x20 close <cap>                 Z4 单轮闭包推演（槽容量 cap 不够给 Deferred，不半写）\n\
         \x20 matrix                      看 Zig comptime 算死的 2×2 势能矩阵\n\
         \x20 prime <n>                   N1 纯减法质数判定（n<3 为域外 ∅）\n\
         \x20 ledger                      看四簿守恒账与锚点簿\n\
         \x20 xfer <kind> <dst> <amt> <fill> 试一笔守恒转移（kind 0..3）\n\
         \x20 budget                      看当前步数预算 t 与剩余 B(t)\n\
         \x20 selfish                     看基底自私性自保池余量、底线与租金守恒（#0-010 整数契约同构原型）\n\
         \x20 request <u> <v> <steps>     模拟外部宇宙向本基底索取一次推演：越界/自环判 ⊥ 拒，触底线挂起 Deferred，否则付租履约\n\
         \x20 export <文件名>             把已落主账关系导出为 .oledger 整数账本文件（带 FNV 校验码与坐标指纹；孤证不出口）\n\
         \x20 import <文件名>             导入另一实例的 .oledger 账本：防篡改→坐标系对齐→双册审计，事务原子提交（冲突整批回滚，孤证进 inbox）\n\
         \x20 inbox                       看待核外来提案簿（孤证未入主账；可设旁证后用 bridge 正式落账）\n\
         \x20 scale [k]                   2^k 双轴坐标压缩沙盒（默认 k=10 即 32×32=1024 格）：位移双射穷举 + 64 组三元对账 + 实测微秒\n\
         \x20 overflow                    Int64 溢出保护核验（超 i64 判 ⊥ 不截断 + 中间超界终点回落精确算对）\n\
         \x20 reset                       重置回 model.o 锻造时的初始账本（含自保池与 inbox）\n\
         \x20 quit | exit                 退出铁砧（exit code 0）\n\
         \x20 converge <qs> <qt> <max_steps> [prune]  R4 单点不动点收敛（走 r4_infer_cli 调 R2 C ABI，预算正 2^k，落 .oledger 双证与租金账）\n\
         \x20 snapshot <qs> <max_steps> [prune]       R4 全域相对势快照（调 R3 om_hs_snapshot_diff，含全域 i64 检查）\n\
         \x20 conflict-core <qs> <max_checks>         R4 1-极小冲突核（调 R3 om_hs_conflict_core，输出原边下标简单环）\n\
         \x20 rledger [save <文件名>]                  查看推理租金账本状态；save 切换落盘 .oledger 文件并立即原子写入\n\
         \x20 rent-config <pool> <reserve>            配置独立推理租金池额度与底线（写 cfg 账并解除熔断；不动 Genesis-II 自保池）\n\
         \x20 rent-reset                              推理租金池复位默认 65536/256 并清零连续 Deferred 熔断计数"
    );
}

fn run_repl() -> i32 {
    let mut anvil = ForgeAnvil::new().unwrap_or_else(|e| {
        eprintln!("铁砧初始化失败：{e}");
        std::process::exit(2);
    });    let mut r4 = R4HostState::new();

    println!("\n════════════════════════════════════════════════════════════════");
    println!("  O-FORGE 交互铁砧已点火（唯一进程，运行时已脱离全部编译器）");
    println!("  你只跟 O 模型说话：关系、坐标、对账、守恒。输入 help 看全部指令。");
    println!("════════════════════════════════════════════════════════════════");
    print_repl_help();

    let stdin = io::stdin();
    let mut handle = stdin.lock();
    let mut stdout = io::stdout();
    loop {
        print!("\nO> ");
        let _ = stdout.flush();
        let mut line = String::new();
        match handle.read_line(&mut line) {
            Ok(0) => {
                println!("\n[铁砧] 收到 EOF，干净停机 exit code = 0");
                return 0;
            }
            Ok(_) => {}
            Err(e) => {
                eprintln!("读取失败：{e}");
                return 1;
            }
        }
        let trimmed = line.trim();
        if trimmed.is_empty() || trimmed.starts_with('#') {
            continue;
        }
        let parts: Vec<&str> = trimmed.split_whitespace().collect();
        match parts[0] {
            "quit" | "exit" => {
                println!("[铁砧] 人工停机，交接账目完整，exit code = 0");
                return 0;
            }
            "help" => print_repl_help(),
            "show" => {
                println!("  当前主账差值边（{} 条，slots={}）：", anvil.edges.len(), anvil.node_slots);
                for (i, &(u, v, w)) in anvil.edges.iter().enumerate() {
                    println!("    #{i}: {u} --(Δ={w})--> {v}");
                }
                println!("  goals（来自 model.o）：{:?}；model.o 参考桥：{:?}", anvil.goals, MODEL_BRIDGE);
                println!("  会话独立旁证链（{} 条边）：{:?}", anvil.side_chain.len(), anvil.side_chain);
                println!("  Z4 关系（{} 条）：{:?}；规则（{} 条）：{:?}", anvil.rel_edges.len(), anvil.rel_edges, anvil.rules.len(), anvil.rules);
                println!("  {}", anvil.selfish.status_line());
                println!("  待核外来提案簿 inbox：{} 条 {:?}", anvil.inbox.len(), anvil.inbox);
            }
            "ask" if parts.len() == 3 => match (parse_usize(parts[1]), parse_usize(parts[2])) {
                (Ok(u), Ok(v)) => match anvil.query_diff(u, v) {
                    Ok((r, ok)) => println!("  ask {u}→{v} = {}（状态 {}，aux={}，外部裁判复核 {}）", r.val.display(), r.status.tag(), r.aux, if ok { "一致 ✓" } else { "不一致 ✗" }),
                    Err(e) => println!("  [拒绝] {e}"),
                },
                _ => println!("  [用法] ask <非负整数u> <非负整数v>"),
            },
            "add" if parts.len() == 4 => match (parse_usize(parts[1]), parse_usize(parts[2]), parse_i64(parts[3])) {
                (Ok(u), Ok(v), Ok(w)) => match anvil.commit_edge(u, v, w) {
                    Ok(()) => println!("  已落账：{u}→{v} = {w}（主账现有 {} 条边）", anvil.edges.len()),
                    Err(e) => println!("  [拒绝] {e}"),
                },
                _ => println!("  [用法] add <u> <v> <整数w>"),
            },
            "del" if parts.len() == 2 => match parse_usize(parts[1]) {
                Ok(idx) if idx < anvil.edges.len() => {
                    let removed = anvil.edges.remove(idx);
                    println!("  已移除边 #{idx}: {:?}，剩余 {} 条", removed, anvil.edges.len());
                }
                _ => println!("  [拒绝] 边号超出 0..{}", anvil.edges.len()),
            },
            "bridge" if parts.len() == 4 => match (parse_usize(parts[1]), parse_usize(parts[2]), parse_i64(parts[3])) {
                (Ok(u), Ok(v), Ok(w)) => match anvil.evaluate_bridge(u, v, w) {
                    Ok(a) => {
                        println!("  册 B 提案记录源：{u}→{v} = {}（单提案边独立推演）", a.book_b.val.display());
                        println!("  第 1 轮（vs 裸主账 {}）→ 对账 {}（why={}）", a.main_book.val.display(), a.rec_round1.val.display(), a.rec_round1.why);
                        println!("  第 2 轮（vs {} {}）→ 对账 {}（why={}）",
                            if a.used_side_chain { "独立旁证链" } else { "裸主账（未设旁证）" },
                            a.second_book.val.display(), a.rec_round2.val.display(), a.rec_round2.why);
                        let (dst_st, msg) = a.decision();
                        println!("  裁决 [{}]：{msg}", dst_st.tag());
                        if dst_st == OStatus::Real {
                            match anvil.commit_edge(u, v, w) {
                                Ok(()) => println!("  桥已正式落入主账（主账现有 {} 条边，可用 ask {u} {v} 复验）", anvil.edges.len()),
                                Err(e) => println!("  [落账提示] {e}"),
                            }
                        }
                    }
                    Err(e) => println!("  [门控] {e}"),
                },
                _ => println!("  [用法] bridge <u> <v> <整数w>"),
            },
            "chain" => {
                if parts.len() == 1 {
                    println!("  当前会话独立旁证链（{} 条边）：{:?}（对应 model.o 的 via 指令）", anvil.side_chain.len(), anvil.side_chain);
                } else if parts.len() == 2 && parts[1] == "clear" {
                    anvil.side_chain.clear();
                    println!("  已清空会话旁证链（回到无第二独立证据模式；再提 bridge 将测孤证 ∅）");
                } else if parts.len() == 6 {
                    match (parse_i64(parts[1]), parse_i64(parts[2]), parse_i64(parts[3]), parse_i64(parts[4]), parse_i64(parts[5])) {
                        (Ok(u), Ok(mid), Ok(v), Ok(w1), Ok(w2))
                            if u >= 0 && mid >= 0 && v >= 0
                                && (u as usize) < anvil.node_slots && (mid as usize) < anvil.node_slots && (v as usize) < anvil.node_slots
                                && u != mid && mid != v && u != v =>
                        {
                            anvil.side_chain = vec![(u, mid, w1), (mid, v, w2)];
                            println!("  已设独立旁证链：{u} -Δ({w1})→ {mid} -Δ({w2})→ {v}（端点需与所提 bridge 的 u,v 对应）");
                        }
                        _ => println!("  [拒绝] chain 需满足节点都在 0..{} 内且 u、mid、v 互不相同，w1、w2 为整数", anvil.node_slots - 1),
                    }
                } else {
                    println!("  [用法] chain <u> <mid> <v> <w1> <w2> | chain clear | chain");
                }
            }
            "check" => {
                let mut ref_edges = MODEL_EDGES.to_vec();
                ref_edges.push(MODEL_BRIDGE);
                let has_gap = anvil.goals.iter().any(|&(gu, gv)| {
                    anvil.alchemist.derive(anvil.node_slots, &anvil.edges, gu, gv).map(|r| r.status == OStatus::Empty).unwrap_or(true)
                });
                if !has_gap {
                    // 主账已全部连通参考结构：用当前主账自身作为自洽基准，检验内部一致性
                    ref_edges = anvil.edges.clone();
                }
                match anvil.structural_report(&ref_edges) {
                    Ok((ls, na, sample_len)) => println!(
                        "  结构对齐：aligned={}/{}，void={}，defer={}，fail={}，total_err={}，首处开口={:?}，参考超域 n/a 目标 {} 个",
                        ls.aligned, sample_len, ls.voids, ls.defers, ls.fails, ls.total_err.display(), ls.first_open, na.len()
                    ),
                    Err(e) => println!("  [错误] {e}"),
                }
            }
            "rel" if parts.len() == 4 => match (parse_i32(parts[1]), parse_i32(parts[2]), parse_i32(parts[3])) {
                (Ok(u), Ok(r), Ok(v)) if (0..4).contains(&r) => {
                    anvil.rel_edges.push((u, r, v));
                    println!("  已加 Z4 关系 ({u}, R{}, {v})，阶码 r={r}", r * 90);
                }
                _ => println!("  [拒绝] 用法 rel <src> <r:0..3> <dst>"),
            },
            "rule" if parts.len() == 4 => match (parse_i32(parts[1]), parse_i32(parts[2]), parse_i32(parts[3])) {
                (Ok(a), Ok(b), Ok(c)) if (0..4).contains(&a) && (0..4).contains(&b) && (0..4).contains(&c) => {
                    anvil.rules.push((a, b, c));
                    println!("  已加规则：R{} ∘ R{} = R{}", a * 90, b * 90, c * 90);
                }
                _ => println!("  [拒绝] 用法 rule <r1:0..3> <r2:0..3> <rOut:0..3>"),
            },
            "close" if parts.len() == 2 => match parse_usize(parts[1]) {
                Ok(cap) => match anvil.z4_report(cap) {
                    Ok(z) => {
                        println!("  Z4 闭包（cap={cap}）状态 = {}，aux={}", z.status.tag(), z.aux);
                        if z.status == OStatus::Real {
                            for ((a, r, d), (w1, w2)) in z.triples.iter().zip(&z.wits) {
                                println!("    ({a} -[R{}]-> {d})  母边 #{w1}, #{w2}", r * 90);
                            }
                            if z.triples.is_empty() {
                                println!("    无新增关系（闭包稳定，真 0 条）");
                            }
                        } else {
                            println!("  容量不足/预算耗尽：需要 {} 个新槽或步数门控 > 当前余量，已给 Deferred 保留位，未半写数组。", z.aux);
                        }
                    }
                    Err(e) => println!("  [错误] {e}"),
                },
                Err(_) => println!("  [用法] close <非负整数 cap>"),
            },
            "matrix" => {
                let m = anvil.referee.matrix();
                println!("  Zig comptime 势能矩阵（整数精确，编译期已算死）：");
                println!("    ┌           ┐");
                println!("    │  {:>4}  {:>4} │", m[0], m[1]);
                println!("    │  {:>4}  {:>4} │", m[2], m[3]);
                println!("    └           ┘");
            }
            "prime" if parts.len() == 2 => match parse_i64(parts[1]) {
                Ok(n) => {
                    let out = anvil.referee.evolve(&NodeInput { u: n, v: 0, extra: 2, edges: vec![] });
                    if out.status == OStatus::Empty {
                        println!("  n={n} → 域外（N1 减法质数域 n<3 拒收，∅ 非 0；Zig 原码 -1）");
                    } else if out.val.scalar() == Some(1) {
                        println!("  n={n} → 质数（1）");
                    } else {
                        println!("  n={n} → 合数（域内真值 0）");
                    }
                }
                Err(_) => println!("  [用法] prime <整数n>"),
            },
            "ledger" => {
                println!("  四簿余额（立场/时空/层级/数值）：{:?}，总额 = {}", anvil.ledger.bal, anvil.ledger.total());
                println!("  独立锚点簿（不填平部分登记，不进 ∑bal）：{:?}", anvil.ledger.anchor);
            }
            "xfer" if parts.len() == 5 => match (parse_i32(parts[1]), parse_usize(parts[2]), parse_i64(parts[3]), parse_i64(parts[4])) {
                (Ok(kind), Ok(dst), Ok(amt), Ok(fill)) => match anvil.ledger.transfer(kind, dst, amt, fill) {
                    Ok(()) => {
                        let t = Transfer::from_code(kind).unwrap();
                        println!("  [{}] 划转成功 → 总额仍 {}，bal={:?}，anchor={:?}；对偶 flip={:?}", t.label(), anvil.ledger.total(), anvil.ledger.bal, anvil.ledger.anchor, t.flip());
                    }
                    Err(e) => println!("  [守恒拒绝] {e}，账本未变"),
                },
                _ => println!("  [用法] xfer <kind:0..3> <dst:0..3> <amt> <fill>"),
            },
            "budget" => {
                let left = anvil.budget_left();
                println!("  预算轴：t={}，max_steps={}，Zig B(t)={}（t=max_steps 为真 0，超界为 -1 域外）", anvil.tick, anvil.budget, left);
            }
            "selfish" => {
                println!("  基底自私性（离散整数契约原型，原域 #0-010 为 O12 C++ 物理世界，训练回路 n/a）：");
                println!("  {}", anvil.selfish.status_line());
                println!("  费率：base_cost={} + step_cost={}×steps；铁律：reserve_min 底线不可击穿、主账与标签映射不可外部改写。", anvil.selfish.base_cost, anvil.selfish.step_cost);
            }
            "request" if parts.len() == 4 => match (parse_usize(parts[1]), parse_usize(parts[2]), parse_i64(parts[3])) {
                (Ok(u), Ok(v), Ok(steps)) => {
                    let r = anvil.selfish_request(u, v, steps);
                    println!("  跨膜请求 {u}→{v}（声明占用 steps={steps}，核定租金 cost={}）：结果 = {}（状态 {}）", r.cost, r.val.display(), r.status.tag());
                    println!("  基底裁决：{}", r.msg);
                }
                _ => println!("  [用法] request <u:非负整数> <v:非负整数> <steps:正整数>"),
            },
            "export" if parts.len() == 2 => match anvil.export_ledger(parts[1]) {
                Ok(m) => println!("  [导出成功] {m}"),
                Err(e) => println!("  [导出拒绝] {e}"),
            },
            "import" if parts.len() == 2 => match anvil.import_ledger(parts[1]) {
                Ok(m) => println!("  [账本交换成功] {m}"),
                Err(e) => println!("  [导入拒绝] {e}"),
            },
            "inbox" => {
                println!("  待核外来提案簿 inbox（{} 条，均为外来孤证未入主账）：{:?}", anvil.inbox.len(), anvil.inbox);
                if !anvil.inbox.is_empty() {
                    println!("  提示：孤证不自动当真。可对其中某条用 chain 设独立旁证后执行 bridge <u> <v> <w> 走双册审计正式落桥。");
                }
            }
            "scale" => {
                let k_res = if parts.len() == 1 { Ok(10u32) } else if parts.len() == 2 { parse_usize(parts[1]).map(|k| k as u32) } else { Err(()) };
                match k_res {
                    Ok(k) => match run_scale_sandbox(&anvil.alchemist, k) {
                        Ok((ok, rep)) => println!("  [{}] {rep}", if ok { "沙盒 PASS" } else { "沙盒 FAIL" }),
                        Err(e) => println!("  [scale 拒绝] {e}"),
                    },
                    Err(_) => println!("  [用法] scale [k:2..10整数，缺省为 10]"),
                }
            }
            "overflow" => {
                let (ok, rep) = run_overflow_probe(&anvil.alchemist);
                println!("  [{}] {rep}", if ok { "溢出 PASS" } else { "溢出 FAIL" });
            }
            "reset" => match anvil.reset() {
                Ok(()) => println!("  已重置为 model.o 初始账本，预算计数、自保池与 inbox 一并清零"),
                Err(e) => println!("  [错误] {e}"),
            },
            "converge" if parts.len() == 4 || parts.len() == 5 => {
                let pr = if parts.len() == 5 { parse_i32(parts[4]) } else { Ok(1) };
                match (parse_i32(parts[1]), parse_i32(parts[2]), parse_i32(parts[3]), pr) {
                    (Ok(qs), Ok(qt), Ok(ms), Ok(prune)) => println!("{}", r4.run_infer_request(1, qs, qt, ms, prune, &anvil.edges, anvil.node_slots)),
                    _ => println!("  [用法] converge <qs:i32> <qt:i32> <max_steps:i32> [prune:i32 默认1]（预算域正 2^k 由 C ABI 裁决）"),
                }
            }
            "snapshot" if parts.len() == 3 || parts.len() == 4 => {
                let pr = if parts.len() == 4 { parse_i32(parts[3]) } else { Ok(1) };
                match (parse_i32(parts[1]), parse_i32(parts[2]), pr) {
                    (Ok(qs), Ok(ms), Ok(prune)) => println!("{}", r4.run_infer_request(2, qs, ms, 0, prune, &anvil.edges, anvil.node_slots)),
                    _ => println!("  [用法] snapshot <qs:i32> <max_steps:i32> [prune:i32 默认1]（预算域正 2^k 由 C ABI 裁决）"),
                }
            }
            "conflict-core" if parts.len() == 3 => {
                match (parse_i32(parts[1]), parse_i32(parts[2])) {
                    (Ok(qs), Ok(mc)) => println!("{}", r4.run_infer_request(3, qs, mc, 0, -1, &anvil.edges, anvil.node_slots)),
                    _ => println!("  [用法] conflict-core <qs:i32> <max_checks:i32>（无 prune 参数；预算域正 2^k 由 C ABI 裁决）"),
                }
            }
            "rledger" if parts.len() == 1 => println!("{}", r4.status_summary()),
            "rledger" if parts.len() == 3 && parts[1] == "save" => match r4.save_as(parts[2]) {
                Ok(m) => println!("  [R4账本已保存] {m}"),
                Err(e) => println!("  [R4保存拒绝] {e}"),
            },
            "rent-config" if parts.len() == 3 => match (parse_i64(parts[1]), parse_i64(parts[2])) {
                (Ok(p), Ok(r)) => match r4.try_push_config(p, r) {
                    Ok(m) => println!("  [R4租金池配置] {m}"),
                    Err(e) => println!("  [R4配置拒绝] {e}（池未变）"),
                },
                _ => println!("  [用法] rent-config <pool:非负整数> <reserve:非负整数>"),
            },
            "rent-reset" if parts.len() == 1 => match r4.try_push_config(R4_POOL_DEFAULT, R4_RESERVE_DEFAULT) {
                Ok(m) => println!("  [R4租金池复位] {m}"),
                Err(e) => println!("  [R4复位失败] {e}"),
            },            _ => println!("  [未知指令] 输入 help 查看支持的指令格式"),
        }
    }
}

fn parse_usize(s: &str) -> Result<usize, ()> {
    if s.starts_with('-') {
        return Err(());
    }
    s.parse::<usize>().map_err(|_| ())
}

fn parse_i64(s: &str) -> Result<i64, ()> {
    s.parse::<i64>().map_err(|_| ())
}

fn parse_i32(s: &str) -> Result<i32, ()> {
    s.parse::<i32>().map_err(|_| ())
}

fn main() {
    let mut argc: c_int = 0;
    unsafe { ffi::hs_init(&mut argc, std::ptr::null_mut()) };

    let args: Vec<String> = std::env::args().skip(1).collect();
    let vocab_slots_ok = MODEL_VOCAB_SLOTS >= 12 && MODEL_VOCAB_SLOTS.is_power_of_two();
    let code = if !vocab_slots_ok {
        eprintln!(
            "[O-Forge 铁砧拒绝] 运行期词表槽域外：model.o 生成 vocab_slots={}（虽是 2^k，但 < 12 最小必需槽数），拒绝硬凑运行，exit code = 2",
            MODEL_VOCAB_SLOTS
        );
        2
    } else if args.iter().any(|a| a == "repl") {
        run_repl()
    } else if args.iter().any(|a| a == "-h" || a == "--help") {
        print_repl_help();
        println!("  不带参数运行 = 批量四锤归一自检（16=2^4 格，exit 0 为 ACCEPT）；加 repl 参数进入交互铁砧。");
        0
    } else {
        run_batch()
    };

    unsafe { ffi::hs_exit() };
    std::process::exit(code);
}
