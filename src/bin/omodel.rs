//! O 模型主核（四语言合集 `omodel` 二进制）
//!
//! 定位声明（铁律）：
//! - O 模型 = 确定性关系推演引擎（自指结构、关系符号套用），不是概率模型、不预测下一字符。
//! - 结构对齐误差 = Σ|推演值-目标值|，只在全部样本为 Real 时才给出数值；只要有 `∅` 总误差即 `∅`，绝不填 0。
//! - 跨语言数值通道分离：Haskell C ABI 返回码只表示「调用是否执行」，结果状态走 outStatus，
//!   outVal 只在 status==Real(1) 时写入（其余保持调用方预置的 0xDEADBEEF 哨兵）。
//! - 编号 0 起编；所有状态/字母表/转移/相位槽数为 4=2^2，词表槽数 16=2^4；未测项写 n/a，空位为 `∅`。

use std::collections::BTreeSet;
use std::ffi::{c_char, c_int};
use std::os::raw::c_longlong;
use std::process::{exit, Command};

type Cll = c_longlong;
const SENTINEL: Cll = 0xDEAD_BEEF;

#[link(name = "omodel_zig", kind = "static")]
extern "C" {
    fn om_z_meet(a: c_int, b: c_int) -> c_int;
    fn om_z_is_prime(n: Cll) -> c_int;
    fn om_z_prime_pref(len: usize) -> c_int;
    fn om_z_countdown_gate(t: usize, limit: usize, out_rem: *mut usize) -> c_int;
    fn om_z_max_steps() -> usize;
    fn om_z_vocab_slots() -> usize;
    fn om_z_contract_ok() -> c_int;
}

#[link(name = "omodel_haskell", kind = "dylib")]
extern "C" {
    fn hs_init(argc: *mut c_int, argv: *mut *mut *mut c_char);
    fn hs_exit();
    fn om_hs_meet(a: c_int, b: c_int, out_status: *mut c_int, out_val: *mut Cll, out_aux: *mut c_int) -> c_int;
    fn om_hs_derive_diff(
        n: c_int, m: c_int, a_ptr: *const c_int, b_ptr: *const c_int, k_ptr: *const Cll,
        qs: c_int, qt: c_int, out_status: *mut c_int, out_val: *mut Cll, out_aux: *mut c_int,
    ) -> c_int;
    fn om_hs_reconcile(
        sa: c_int, va: Cll, sb: c_int, vb: Cll,
        out_status: *mut c_int, out_val: *mut Cll, out_aux: *mut c_int,
    ) -> c_int;
    fn om_hs_apply_rules(
        m: c_int, s_ptr: *const c_int, r_ptr: *const c_int, d_ptr: *const c_int,
        p: c_int, r1_ptr: *const c_int, r2_ptr: *const c_int, rout_ptr: *const c_int,
        cap: c_int,
        out_s: *mut c_int, out_r: *mut c_int, out_d: *mut c_int,
        out_w1: *mut c_int, out_w2: *mut c_int,
        out_status: *mut c_int, out_val: *mut Cll, out_aux: *mut c_int,
    ) -> c_int;
    fn om_hs_struct_loss(
        cnt: c_int, st_ptr: *const c_int, val_ptr: *const Cll, tar_ptr: *const Cll,
        out_al: *mut c_int, out_vo: *mut c_int, out_df: *mut c_int, out_fa: *mut c_int,
        out_tot_st: *mut c_int, out_tot_err: *mut Cll, out_first: *mut c_int,
    ) -> c_int;
}

// ═══════════════════════ 0. 差值域类型（编译期消灭把 ∅ 当 0） ═══════════════════════

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum OStatus {
    Empty = 0,
    Real = 1,
    Deferred = 2,
    Fail = 3,
}

impl OStatus {
    fn code(self) -> c_int {
        self as c_int
    }
    fn from_code(c: c_int) -> Option<Self> {
        match c {
            0 => Some(Self::Empty),
            1 => Some(Self::Real),
            2 => Some(Self::Deferred),
            3 => Some(Self::Fail),
            _ => None,
        }
    }
    fn short(self) -> &'static str {
        match self {
            Self::Empty => "∅",
            Self::Real => "Real",
            Self::Deferred => "Deferred",
            Self::Fail => "⊥",
        }
    }
}

/// Rust 层强类型值：`Void` / `Deferred` / `Conflict` 变体里根本没有数值字段。
/// 想给 `∅` 做加减、或写 `value.0` 取值，连 rustc 这一关都过不了（见 test-omodel-negative.ps1）。
#[derive(Clone, Debug, PartialEq, Eq)]
enum OValue {
    Real(i64),
    Void { at_coord: String },
    Deferred { port_coord: usize },
    Conflict { witness_edge: usize },
}

impl OValue {
    fn status(&self) -> OStatus {
        match self {
            Self::Real(_) => OStatus::Real,
            Self::Void { .. } => OStatus::Empty,
            Self::Deferred { .. } => OStatus::Deferred,
            Self::Conflict { .. } => OStatus::Fail,
        }
    }
    /// 唯一合法的数值读取口：非 Real 返回 None，绝不返回 0 冒充
    fn scalar(&self) -> Option<i64> {
        match self {
            Self::Real(v) => Some(*v),
            _ => None,
        }
    }
    fn display(&self) -> String {
        match self {
            Self::Real(v) => format!("{v}"),
            Self::Void { at_coord } => format!("∅@({at_coord})"),
            Self::Deferred { port_coord } => format!("Deferred@port#{port_coord}"),
            Self::Conflict { witness_edge } => format!("⊥@witness_edge#{witness_edge}"),
        }
    }
}

/// Tri 字母表：坐标 0=`∅`（TVoid），1=`0`（TZero），2=`+1`（TPos），3=`-1`（TNeg）
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Tri {
    TVoid = 0,
    TZero = 1,
    TPos = 2,
    TNeg = 3,
}

impl Tri {
    fn scalar(self) -> Option<i32> {
        match self {
            Tri::TVoid => None,
            Tri::TZero => Some(0),
            Tri::TPos => Some(1),
            Tri::TNeg => Some(-1),
        }
    }
    fn from_str_tag(s: &str) -> Self {
        match s {
            "pos" | "+1" => Tri::TPos,
            "zero" | "0" => Tri::TZero,
            "neg" | "-1" => Tri::TNeg,
            _ => Tri::TVoid, // 未编码进字母表的人话语义标签一律 ∅，不是 0
        }
    }
}

// ═══════════════════════ 1. 引擎 0：前缀减法 ⊖ 与词表共识槽 ═══════════════════════

struct TokenSlot {
    id: usize,              // 0 基槽坐标；0 号位恒为 S0 空集位
    surface: &'static str,  // 空串 = S0 或保留空集槽
    strategy: i32,
    consensus: usize,       // 共识基底数（=0 未登记，不可立 token）
    is_s0: bool,
    is_reserved: bool,
}

impl TokenSlot {
    fn is_active(&self) -> bool {
        !self.is_s0 && !self.is_reserved && self.consensus >= 1 && !self.surface.is_empty()
    }
}

fn build_vocab(expected_slots: usize) -> Result<Vec<TokenSlot>, String> {
    if !expected_slots.is_power_of_two() || expected_slots < 12 {
        return Err(format!(
            "词表槽域外拒绝：vocab_slots={expected_slots}（必须为非零 2 的幂且 ≥12 = 1(S0)+11(共识单元)），不删共识单元也不伪造空位"
        ));
    }
    let mut v = Vec::with_capacity(expected_slots);
    v.push(TokenSlot {
        id: 0, surface: "", strategy: 99, consensus: 0, is_s0: true, is_reserved: false,
    });
    let defs: [(&str, i32); 11] = [
        ("老张", 1),
        ("把差值", 1),
        ("把差", 5),   // 同桶时 strategy=1 的 "把差值" 优先于 strategy=5 的 "把差"
        ("减了", 2),
        ("三次", 3),
        ("清单", 2),
        ("空了", 4),
        ("对账", 1),
        ("账本", 2),
        ("核了", 3),
        ("象限", 2),
    ];
    for (i, (s, st)) in defs.into_iter().enumerate() {
        v.push(TokenSlot {
            id: i + 1, surface: s, strategy: st, consensus: 3, is_s0: false, is_reserved: false,
        });
    }
    // 槽 12..expected_slots：保留空集槽（不删、不填伪 token）
    for i in 12..expected_slots {
        v.push(TokenSlot {
            id: i, surface: "", strategy: 99, consensus: 0, is_s0: false, is_reserved: true,
        });
    }
    Ok(v)
}

struct CutOutcome {
    status: OStatus,
    tokens: Vec<(usize, String)>,
    steps: usize,
    seam_byte: Option<usize>,
    seam_text: Option<String>,
}

/// 单次前缀减法：按 N3（质数偏好 → 显式 Strategy → TieBreak 0基id）排序，禁止最长匹配优先
fn cut_once<'a>(remaining: &str, vocab: &'a [TokenSlot]) -> Option<(usize, usize, &'static str)> {
    let mut cands: Vec<&TokenSlot> = vocab
        .iter()
        .filter(|u| u.is_active() && remaining.starts_with(u.surface))
        .collect();
    cands.sort_by_key(|u| {
        let cp_len = u.surface.chars().count();
        // 调 Zig 纯减法质数偏好桶；cp_len<3 在 om_z_is_prime 内是 N1 域外(-1)，落普通桶 1，不拒准入
        let pref = unsafe { om_z_prime_pref(cp_len) };
        (pref, u.strategy, u.id)
    });
    let chosen = cands.first()?;
    Some((chosen.id, chosen.surface.len(), chosen.surface))
}

/// 前缀减法整句推演：硬预算由 Zig `om_z_countdown_gate` 把关，有限步内必然停机
fn prefix_subtract(input: &str, vocab: &[TokenSlot], max_steps: usize) -> CutOutcome {
    let limit = max_steps.min(unsafe { om_z_max_steps() });
    let mut pos: usize = 0;
    let mut tokens: Vec<(usize, String)> = Vec::new();
    let mut steps = 0usize;
    loop {
        if pos == input.len() {
            // 守恒自检：切下长度之和 == 原文长度
            let sum_bytes: usize = tokens.iter().map(|(_, s)| s.len()).sum();
            assert_eq!(sum_bytes, input.len(), "前缀减法长度守恒违约");
            return CutOutcome {
                status: OStatus::Real, tokens, steps,
                seam_byte: None, seam_text: None,
            };
        }
        let mut rem_budget: usize = usize::MAX;
        let gate = unsafe { om_z_countdown_gate(steps, limit, &mut rem_budget) };
        if gate != 1 {
            // 预算耗尽（gate==2）或超界：有限步内停机，交出缝坐标，不硬吞字节
            return CutOutcome {
                status: OStatus::Empty, tokens, steps,
                seam_byte: Some(pos), seam_text: Some(input[pos..].to_string()),
            };
        }
        match cut_once(&input[pos..], vocab) {
            Some((id, bytes, surface)) => {
                pos += bytes;
                steps += 1;
                tokens.push((id, surface.to_string()));
            }
            None => {
                // 遇到无共识标签的未标定串：停在精确字节缝，返回 ∅
                return CutOutcome {
                    status: OStatus::Empty, tokens, steps,
                    seam_byte: Some(pos), seam_text: Some(input[pos..].to_string()),
                };
            }
        }
    }
}

// ═══════════════════════ 2. 膜 M(A)：独立模块封装（单向 A=A+M(A)、∅ 接口槽、读写不可逆） ═══════════════════════
// 注意：故意放进独立子模块 membrane_layer，不放在 crate 根！
// Rust 可见性铁律：子模块可见父模块私有项，但父模块/兄弟模块不可见子模块私有项。
// 因此把 Membrane 收进独立模块后，外层 main 与任何外部模块在编译期都碰不到私有字段 inner，
// 「先有 A 才能长出 M(A)，运行期不可逆向拆膜换芯 M(A)+A=A」才真正受 rustc 强制执行。
mod membrane_layer {
    use super::{derive_diff_wrapper, OStatus, OValue, Tri};

    pub struct Core {
        nodes: usize,
        edges: Vec<(usize, usize, i64)>,
    }

    impl Core {
        pub fn new(nodes: usize, edges: Vec<(usize, usize, i64)>) -> Result<Self, &'static str> {
            if nodes == 0 || edges.iter().any(|(a, b, _)| *a >= nodes || *b >= nodes) {
                return Err("边端点超出节点定义域");
            }
            Ok(Self { nodes, edges })
        }

        /// 合法方向 A = A + M(A)：由已经构造好的 Core（A）生成膜包装
        pub fn attach_membrane(self, port_count: usize) -> Membrane<Core> {
            assert!(port_count > 0 && port_count.is_power_of_two(), "接口槽数须为 2^k");
            let snapshot = format!("base_A: nodes={} edges={}", self.nodes, self.edges.len());
            let ports = (0..port_count)
                .map(|i| VoidPort {
                    state: OValue::Deferred { port_coord: i },
                    incoming_label: None,
                })
                .collect();
            Membrane {
                inner: self,
                initial_a: snapshot,
                void_ports: ports,
                access_log: vec!["A=A+M(A) legal: constructed FROM Core, direction locked".to_string()],
            }
        }
    }

    struct VoidPort {
        state: OValue,
        incoming_label: Option<String>,
    }

    pub struct Membrane<T> {
        inner: T,
        initial_a: String,
        void_ports: Vec<VoidPort>,
        access_log: Vec<String>,
    }

    impl Membrane<Core> {
        /// 外部唯一写通道：经膜上的 ∅ 接口位与共识映射门；未编码标签读到 ∅ 直接拦在膜外，不改内核边表
        pub fn ingest_via_port(&mut self, port_coord: usize, external_text: &str) -> OStatus {
            if port_coord >= self.void_ports.len() {
                return OStatus::Fail;
            }
            let tri = Tri::from_str_tag(external_text);
            self.access_log.push(format!(
                "membrane filter port#{port_coord}: input='{external_text}' -> Tri={tri:?} (scalar={:?})",
                tri.scalar()
            ));
            match tri.scalar() {
                None => {
                    self.void_ports[port_coord].incoming_label = Some(external_text.to_string());
                    self.void_ports[port_coord].state = OValue::Void {
                        at_coord: format!("port#{port_coord},input='{external_text}'"),
                    };
                    OStatus::Empty
                }
                Some(_) => {
                    self.void_ports[port_coord].state = OValue::Deferred { port_coord };
                    OStatus::Deferred
                }
            }
        }

        pub fn query(&self, qs: usize, qt: usize) -> OValue {
            self.inner.derive_one(qs, qt)
        }

        pub fn kernel_edge_count(&self) -> usize {
            self.inner.edges.len()
        }

        pub fn port_state(&self, port: usize) -> Option<&OValue> {
            self.void_ports.get(port).map(|p| &p.state)
        }

        /// 内部核验完成后登记探针读数到接口槽（只接收已封装的 OValue，不接收裸整数）
        pub fn record_probe_on_port(&mut self, port: usize, val: OValue) -> bool {
            if port >= self.void_ports.len() {
                return false;
            }
            self.void_ports[port].state = val;
            true
        }

        pub fn access_log(&self) -> &[String] {
            &self.access_log
        }

        pub fn commit_verified_edge(&mut self, edge: (usize, usize, i64)) {
            if edge.0 < self.inner.nodes && edge.1 < self.inner.nodes {
                self.inner.edges.push(edge);
                self.access_log.push(format!("dual-verified bridge committed: {:?}", edge));
            }
        }

        pub fn initial_a_snapshot(&self) -> &str {
            &self.initial_a
        }
    }

    impl Core {
        fn derive_one(&self, qs: usize, qt: usize) -> OValue {
            derive_diff_wrapper(self.nodes, &self.edges, qs, qt)
        }
    }
}

use membrane_layer::Core;

// ═══════════════════════ 3. Haskell FFI 薄封装（哨兵校验：非 Real 绝不改 outVal） ═══════════════════════

fn derive_diff_wrapper(n: usize, edges: &[(usize, usize, i64)], qs: usize, qt: usize) -> OValue {
    let ap: Vec<c_int> = edges.iter().map(|e| e.0 as c_int).collect();
    let bp: Vec<c_int> = edges.iter().map(|e| e.1 as c_int).collect();
    let kp: Vec<Cll> = edges.iter().map(|e| e.2 as Cll).collect();
    let mut st: c_int = -1;
    let mut val: Cll = SENTINEL;
    let mut aux: c_int = -1;
    let rc = unsafe {
        om_hs_derive_diff(
            n as c_int, edges.len() as c_int,
            ap.as_ptr(), bp.as_ptr(), kp.as_ptr(),
            qs as c_int, qt as c_int,
            &mut st, &mut val, &mut aux,
        )
    };
    assert_eq!(rc, 1, "derive_diff FFI 调用执行失败");
    let status = OStatus::from_code(st).expect("非法状态码");
    match status {
        OStatus::Real => OValue::Real(val as i64),
        OStatus::Empty => {
            assert_eq!(val, SENTINEL, "严重违约：∅ 竟然改写了 outVal 数值槽！");
            OValue::Void { at_coord: format!("({qs}->{qt}),visited={aux}") }
        }
        OStatus::Fail => {
            assert_eq!(val, SENTINEL, "严重违约：⊥ 竟然改写了 outVal 数值槽！");
            OValue::Conflict { witness_edge: aux as usize }
        }
        OStatus::Deferred => OValue::Deferred { port_coord: aux as usize },
    }
}

fn reconcile_wrapper(a: &OValue, b: &OValue) -> (OValue, c_int) {
    // 非 Real 的数值参数传 0 是无害占位（Haskell 侧对非 Real 的 va/vb 绝不读取）
    let va = a.scalar().unwrap_or(0) as Cll;
    let vb = b.scalar().unwrap_or(0) as Cll;
    let mut st: c_int = -1;
    let mut val: Cll = SENTINEL;
    let mut why: c_int = 0;
    let rc = unsafe {
        om_hs_reconcile(
            a.status().code(), va, b.status().code(), vb,
            &mut st, &mut val, &mut why,
        )
    };
    assert_eq!(rc, 1, "reconcile FFI 调用执行失败");
    let status = OStatus::from_code(st).expect("非法状态码");
    let out = match status {
        OStatus::Real => OValue::Real(val as i64),
        OStatus::Empty => {
            assert_eq!(val, SENTINEL);
            OValue::Void { at_coord: format!("reconcile_why#{why}") }
        }
        OStatus::Fail => {
            assert_eq!(val, SENTINEL);
            // reconcile 的 Fail 由 why 码解释原因（2=双证不等、4=某册含⊥），不冒充边下标
            OValue::Conflict { witness_edge: 0 }
        }
        OStatus::Deferred => OValue::Deferred { port_coord: 0 },
    };
    (out, why)
}

fn fmt_reconcile(v: &OValue, why: c_int) -> String {
    match v.status() {
        OStatus::Fail => format!("⊥(reconcile 冲突原因码 why={why})"),
        _ => v.display(),
    }
}

struct LossReport {
    aligned: usize,
    voids: usize,
    defers: usize,
    fails: usize,
    total: OValue,
    first_open: Option<usize>,
}

fn struct_loss_wrapper(sts: &[OStatus], vals: &[Option<i64>], tars: &[i64]) -> LossReport {
    let st_codes: Vec<c_int> = sts.iter().map(|s| s.code()).collect();
    // Haskell 只在 st==Real(1) 时读 vals[i]；非 Real 位置的占位数值不会被读取
    let val_nums: Vec<Cll> = vals.iter().map(|v| v.unwrap_or(0) as Cll).collect();
    let tar_nums: Vec<Cll> = tars.iter().map(|&t| t as Cll).collect();
    let mut al = 0;
    let mut vo = 0;
    let mut df = 0;
    let mut fa = 0;
    let mut tot_st = -1;
    let mut tot_err: Cll = SENTINEL;
    let mut first: c_int = -1;
    let rc = unsafe {
        om_hs_struct_loss(
            sts.len() as c_int,
            st_codes.as_ptr(), val_nums.as_ptr(), tar_nums.as_ptr(),
            &mut al, &mut vo, &mut df, &mut fa, &mut tot_st, &mut tot_err, &mut first,
        )
    };
    assert_eq!(rc, 1, "struct_loss FFI 调用执行失败");
    let ts = OStatus::from_code(tot_st).expect("非法总状态");
    let total = match ts {
        OStatus::Real => OValue::Real(tot_err as i64),
        OStatus::Empty => {
            assert_eq!(tot_err, SENTINEL, "严重违约：结构有未闭合缝时总误差竟然被写成数值！");
            OValue::Void { at_coord: "struct_total_err(S0)".to_string() }
        }
        OStatus::Fail => {
            assert_eq!(tot_err, SENTINEL);
            OValue::Conflict { witness_edge: first.max(0) as usize }
        }
        OStatus::Deferred => OValue::Deferred { port_coord: 0 },
    };
    LossReport {
        aligned: al as usize,
        voids: vo as usize,
        defers: df as usize,
        fails: fa as usize,
        total,
        first_open: if first >= 0 { Some(first as usize) } else { None },
    }
}

// ═══════════════════════ 4. 四种守恒转移账本（Rust 侧，2 格×4 簿，钱额总额不变） ═══════════════════════

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Transfer {
    StanceMove = 0,   // 立场转移
    SpacetimeMove = 1,// 时空转移
    LevelShift = 2,   // 层级/扩张转移
    NumericShift = 3, // 数值转移
}

impl Transfer {
    fn from_code(c: i32) -> Option<Self> {
        match c {
            0 => Some(Self::StanceMove),
            1 => Some(Self::SpacetimeMove),
            2 => Some(Self::LevelShift),
            3 => Some(Self::NumericShift),
            _ => None, // 4 拒收：没有第五种转移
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
    fn name(self) -> &'static str {
        match self {
            Self::StanceMove => "stance_move(立场转移)",
            Self::SpacetimeMove => "spacetime_move(时空转移)",
            Self::LevelShift => "level_shift(层级/扩张转移)",
            Self::NumericShift => "numeric_shift(数值转移)",
        }
    }
}

struct TransferLedger {
    bal: [i64; 4],      // [立场簿, 时空簿, 层级簿, 数值簿]
    anchor: [i64; 4],   // 不可填平残差记入锚点簿（不填 0 冒充平账）
}

impl TransferLedger {
    fn new(seed: [i64; 4]) -> Self {
        assert!(seed.iter().all(|&x| x >= 0), "初始能量非负");
        Self { bal: seed, anchor: [0; 4] }
    }
    fn total(&self) -> i64 {
        self.bal.iter().sum()
    }
    /// 从源簿划转 amt 到目标簿；填不平的部分 amt-fill 记入源簿锚点，账户余额保持精确守恒
    fn transfer(&mut self, kind: i32, dst: usize, amt: i64, fill: i64) -> Result<(), &'static str> {
        Transfer::from_code(kind).ok_or("拒收第 5 种转移：转移码必须在 0..3（2^2）")?;
        if dst >= 4 {
            return Err("目标账户槽域外");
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

// ═══════════════════════ 5. 相位台账（2²=4 格：绿/黄/红/黑） ═══════════════════════

#[derive(Clone, Copy, PartialEq, Eq)]
enum Phase {
    Green = 0,  // 已证：外部工具（编译器/解释器/FFI）实测通过
    Yellow = 1, // 待核：已有孤证但未完成双证对账
    Red = 2,    // 判负：实测失败
    Black = 3,  // 未到的路：未测占位 n/a，不冒充已测
}

// ═══════════════════════ 主流程 ═══════════════════════

fn banner(t: &str) {
    println!("\n════════════════════════════════════════════════════════════════");
    println!("  {t}");
    println!("════════════════════════════════════════════════════════════════");
}

fn main() {
    // hs_init 必须在所有 Haskell FFI 调用之前；hs_exit 必须在所有 Haskell 调用之后最后执行
    let mut argc: c_int = 0;
    unsafe { hs_init(&mut argc, std::ptr::null_mut()) };

    let mut phases: Vec<(&str, Phase, String)> = Vec::new();
    let mut record = |name: &'static str, cond: bool, detail: String| {
        let p = if cond { Phase::Green } else { Phase::Red };
        println!("  [{}] {} —— {}", if cond { "绿" } else { "红" }, name, detail);
        phases.push((name, p, detail));
    };

    banner("O MODEL v0.1 · 确定性关系推演引擎（四语言合集内核）");
    println!("  定位：确定性关系推演（关系符号套用 / 差值势能推演），非概率模型、不预测下一字符。");
    println!("  底座：Idris2（证明壳）+ Zig（comptime 契约与纯减法眼）+ Haskell（纯函数推演/对账核）+ Rust（身体/FFI/外部裁判）。");
    println!("  纪律：编号 0 起编；S0 在 0 号位；格数 2^k；未测 n/a；∅ 不进求和；模型不自评，只认 exit code。");

    // ── 0. S0、2^k、Idris 类型证明见证（外部裁判：idris2 编译 + 程序运行） ──
    banner("S0 · 起点位与 Idris 壳证明见证");
    let wit_env = env!("OMODEL_IDRIS_WITNESS");
    let proof_cmd = std::path::Path::new("build/om_idris/exec/omodel_proof.cmd");
    let out = Command::new(proof_cmd)
        .output()
        .expect("无法运行 build/om_idris/exec/omodel_proof.cmd");
    let lines: Vec<String> = String::from_utf8_lossy(&out.stdout)
        .lines().map(|l| l.trim().to_string()).filter(|l| !l.is_empty()).collect();
    let ok_idris = out.status.success() && lines.join(";") == wit_env;
    record(
        "J01_idris_type_proofs",
        ok_idris,
        format!("Idris2 实跑 exit={}，{} 项证明见证与构建期锁定一致（含 void≠zero、立场标签→∅、meet 格律、守恒、无第5转移）",
                out.status.code().unwrap_or(-1), lines.len()),
    );
    for l in &lines {
        println!("     {l}");
    }

    // Zig comptime 契约运行期复核 + 三语言 meet 格律 16 组交叉核对（Zig FFI vs Haskell FFI vs Rust 公式）
    let contract_ok = unsafe { om_z_contract_ok() } == 1;
    let max_steps = unsafe { om_z_max_steps() };
    let vocab_slots = unsafe { om_z_vocab_slots() };
    record(
        "J02_zig_2k_contracts",
        contract_ok && vocab_slots.is_power_of_two() && vocab_slots >= 4 && max_steps > 0,
        format!("Zig 契约通过：vocab_slots={vocab_slots}(2^k), state_slots=4=2^2, transfer_slots=4=2^2, max_steps={max_steps}"),
    );

    let mut meet_mismatch = 0;
    for a in 0..4 {
        for b in 0..4 {
            let z = unsafe { om_z_meet(a, b) };
            let mut hs_st = -1;
            let mut hs_v: Cll = SENTINEL;
            let mut hs_aux = -1;
            let rc = unsafe { om_hs_meet(a, b, &mut hs_st, &mut hs_v, &mut hs_aux) };
            // Rust 本地参照：⊥(3) 吸收一切；否则 ∅(0) 吸收一切（含 Deferred 2）；否则 Deferred(2)；否则 Real(1)
            let expected = if a == 3 || b == 3 {
                3
            } else if a == 0 || b == 0 {
                0
            } else if a == 2 || b == 2 {
                2
            } else {
                1
            };
            let ok = rc == 1 && z == expected && hs_st == expected;
            if !ok {
                meet_mismatch += 1;
                println!("     meet({a},{b}) 不一致：Zig={z}, Haskell={hs_st}, expected={expected}");
            }
        }
    }
    record(
        "J03_triple_meet_lattice",
        meet_mismatch == 0,
        format!("Zig × Haskell × Rust 三份格律表 4×4=16 组全交叉核对：不一致数 = {meet_mismatch}（含 Deferred 一格）"),
    );

    // N1 域：0,1,2 域外（-1）；3,5,7 质数(1)；9 合数(0)。附 1/11 分母撞墙见证
    let n1_samples: Vec<(i64, c_int)> = [0i64, 1, 2, 3, 5, 7, 9, 11]
        .into_iter().map(|n| (n, unsafe { om_z_is_prime(n) })).collect();
    let n1_ok = n1_samples == vec![(0, -1), (1, -1), (2, -1), (3, 1), (5, 1), (7, 1), (9, 0), (11, 1)];
    record(
        "J04_n1_prime_domain",
        n1_ok,
        format!("N1 纯减法质数域（0/1/2 域外 -1）：{:?}", n1_samples),
    );

    // ── 引擎 0：前缀减法 ⊖ ──
    banner("引擎 0（槽位 0）：前缀减法 ⊖ · N3 排序 · 预算门控停机");
    let vocab = match build_vocab(vocab_slots) {
        Ok(v) => v,
        Err(msg) => {
            println!("  [运行期域外拒绝] {msg}");
            unsafe { hs_exit() };
            exit(2); // 明确的运行期域外拒绝码（非 panic），不进入推演
        }
    };
    println!("  词表 {vocab_slots} 槽（2^k）：0 号槽 S0；1..=11 号槽为已登记共识 token；12..={} 号槽为 {} 个保留空集槽（不删不填伪词）。",
             vocab_slots - 1, vocab_slots - 12);
    for r in &vocab[12..] {
        println!(
            "     保留位四格：Where=slot#{} | What=待新共识 token(consensus≥1) | If=提案过双证核验则升格为正式 token | How=重跑 run-omodel.ps1 校验 N3 与长度守恒",
            r.id
        );
    }

    // N3 三层优先级硬检验（不猜、用 cut_once 实跑证明）：
    // (1) 质数偏好桶压过显式 Strategy：A="把差值"(len=3质数桶0, strategy=9) vs B="把差"(len=2域外桶1, strategy=1) → 选 A
    // (2) 同桶下 Strategy 压过最长匹配（短串必须赢过长串！）：C="清单"(len=2桶1, strategy=1) vs D="清单核了"(len=4桶1, strategy=5) → 选短串 C
    // (3) 同桶同 Strategy 时 TieBreak 比 0 基 id：E(id=20) vs F(id=7) 同 surface="清单" → 选 id=7
    let mk_test_slot = |id: usize, surface: &'static str, strategy: i32| TokenSlot {
        id, surface, strategy, consensus: 3, is_s0: false, is_reserved: false,
    };
    let n3_case1 = cut_once("把差值", &[mk_test_slot(1, "把差值", 9), mk_test_slot(2, "把差", 1)]).unwrap();
    let n3_case2 = cut_once("清单核了", &[mk_test_slot(3, "清单核了", 5), mk_test_slot(4, "清单", 1)]).unwrap();
    let n3_case3 = cut_once("清单", &[mk_test_slot(20, "清单", 1), mk_test_slot(7, "清单", 1)]).unwrap();
    println!("  N3 排序律实跑三条铁证：");
    println!("     ① 质数桶 > Strategy：'把差值'(strategy=9) 胜 '把差'(strategy=1) → 选中 '{}'", n3_case1.2);
    println!("     ② 同桶 Strategy > 最长匹配：'清单'(2字) 胜 '清单核了'(4字) → 选中 '{}'", n3_case2.2);
    println!("     ③ TieBreak 比 0 基 id：id=7 胜 id=20");
    let n3_ok = n3_case1.0 == 1 && n3_case2.0 == 4 && n3_case3.0 == 7;

    let sent_a = "老张把差值减了三次";
    let cut_a = prefix_subtract(sent_a, &vocab, max_steps);
    println!("  句 A 输入：\"{sent_a}\"（{} 字节）", sent_a.len());
    println!("     推演结果：status={}，{} 刀切完：{}",
             cut_a.status.short(), cut_a.steps,
             cut_a.tokens.iter().map(|(id, s)| format!("#{id}:{s}")).collect::<Vec<_>>().join(" ⊖ "));
    record(
        "J05_prefix_sub_complete_and_n3",
        cut_a.status == OStatus::Real && cut_a.seam_byte.is_none() && n3_ok,
        "句 A 在有限步内闭合为 Real 且字节守恒；N3 三序（质数桶>Strategy>0基id，非最长匹配）全部实跑成立".to_string(),
    );

    // 含人话语义标签 "保家卫国" 的句子：词表没编码它 → 停在精确字节缝，交出 ∅ 和缝坐标
    let sent_b = "老张把差值保家卫国减了三次";
    let cut_b = prefix_subtract(sent_b, &vocab, max_steps);
    let map_stance = Tri::from_str_tag("stance=patrol");
    println!("  句 B 输入：\"{sent_b}\"");
    println!("     已切前缀：{}（{} 字节）",
             cut_b.tokens.iter().map(|(_, s)| s.as_str()).collect::<Vec<_>>().join(" + "),
             cut_b.seam_byte.unwrap_or(0));
    println!("     缝坐标 seam_byte = {:?}，缝内容 = {:?}，整体状态 = {}（不硬吞、不猜、不补词）",
             cut_b.seam_byte, cut_b.seam_text, cut_b.status.short());
    println!("     同一人话标签过 Tri 映射门：\"stance=patrol\" -> {:?}，数值标量 = {:?}（是 ∅ 不是 0）",
             map_stance, map_stance.scalar());
    let expected_seam_b = "老张把差值".len();
    record(
        "J06_unmapped_tag_is_void_not_zero",
        cut_b.status == OStatus::Empty
            && cut_b.seam_byte == Some(expected_seam_b)
            && map_stance.scalar().is_none()
            && Tri::TZero.scalar() == Some(0),
        format!("未编码标签在 byte={expected_seam_b} 停机交出 ∅ 缝坐标，且 TVoid.scalar()=None 与 TZero.scalar()=Some(0) 严格分离"),
    );

    // ── 膜 A=A+M(A) 与 ∅ 接口槽方向律实测 ──
    banner("膜 M(A) · 读方向 A=A+M(A) · ∅ 接口槽隔离");
    let core_init = Core::new(6, vec![(0, 1, 3), (2, 3, 5)]).expect("初始主账合法");
    let mut membrane = core_init.attach_membrane(4); // 4 个 ∅ 接口槽 = 2^2
    let ports_before = membrane.kernel_edge_count();
    let st_ingest_bad = membrane.ingest_via_port(0, "stance=保家卫国");
    let ports_after = membrane.kernel_edge_count();
    let port0_state = membrane.port_state(0).expect("0 号接口槽存在").clone();
    println!("  内核初始快照：{}；外部试图把 \"stance=保家卫国\" 直灌 0 号 ∅ 接口槽", membrane.initial_a_snapshot());
    println!("     接口槽裁决 = {}，接口槽状态 = {}；内核边数 {} -> {}（未变，有毒语义进不来）",
             st_ingest_bad.short(), port0_state.display(), ports_before, ports_after);
    record(
        "J07_membrane_void_port_isolation",
        st_ingest_bad == OStatus::Empty && ports_before == ports_after && port0_state.scalar().is_none(),
        "M(A) 选择透过：未编码标签被 ∅ 接口槽拦下，内核边表零污染；类型层 M(A) 无私有 inner 逆拆构造器".to_string(),
    );
    for log_line in membrane.access_log() {
        println!("     膜审计日志：{log_line}");
    }

    // ── 引擎 1：关系套用（差值势能 + Z4 符号复合） ──
    banner("引擎 1（槽位 1）：关系符号套用与差值势能推演");
    // (a) 断开主账：e0: 0->1(k=3)，e1: 2->3(k=5)
    let mut book_a = vec![(0usize, 1usize, 3i64), (2usize, 3usize, 5i64)];
    let probes = [(0usize, 1usize, 3i64), (0, 2, 7), (0, 3, 12)];
    let mut sts1 = Vec::new();
    let mut vals1 = Vec::new();
    let tars1: Vec<i64> = probes.iter().map(|p| p.2).collect();
    println!("  初始主账 A（缺 1→2 桥）：{book_a:?}");
    for &(qs, qt, tar) in &probes {
        let v = derive_diff_wrapper(4, &book_a, qs, qt);
        println!("     问 {qs}→{qt}：得 {}（目标期望 {tar}）", v.display());
        sts1.push(v.status());
        vals1.push(v.scalar());
    }
    let loss1 = struct_loss_wrapper(&sts1, &vals1, &tars1);
    println!("     结构对齐报告：aligned={}/3, void_count={}, defer_count={}, fail_count={}, total_err={}（∅ 不进求和，总误差是 ∅ 不是 0！）",
             loss1.aligned, loss1.voids, loss1.defers, loss1.fails, loss1.total.display());
    record(
        "J08_missing_bridge_gives_void_loss",
        loss1.voids == 2 && loss1.aligned == 1 && loss1.defers == 0 && loss1.fails == 0 && loss1.total.status() == OStatus::Empty,
        "断两段时 0→2、0→3 均为 ∅，总结构误差为 ∅（哨兵未动），绝不拿 0 冒充闭合".to_string(),
    );

    // (b) Z4 旋转算子复合：整数阶码 0=R0,1=R90(i),2=R180(-1),3=R270(-i)，格数 4=2^2；规则表 16=4×4 完整格
    let init_rel_s = vec![0, 1, 2];
    let init_rel_r = vec![1, 1, 1]; // 三条连续的 R90 边：0→1→2→3
    let init_rel_d = vec![1, 2, 3];
    let mut r1_tab = Vec::new();
    let mut r2_tab = Vec::new();
    let mut rout_tab = Vec::new();
    for r1 in 0..4 {
        for r2 in 0..4 {
            r1_tab.push(r1);
            r2_tab.push(r2);
            rout_tab.push((r1 + r2) % 4);
        }
    }
    let mut out_s = vec![0; 32];
    let mut out_r = vec![0; 32];
    let mut out_d = vec![0; 32];
    let mut out_w1 = vec![0; 32];
    let mut out_w2 = vec![0; 32];

    // 先用过小缓冲 cap=1 测试 Deferred：2 条新关系需要 2 槽，cap=1 不够 → 不写数组、不写 outVal
    let mut st_cap = -1;
    let mut val_cap: Cll = SENTINEL;
    let mut aux_cap = -1;
    let pre_s = out_s.clone();
    let rc_cap = unsafe {
        om_hs_apply_rules(
            init_rel_s.len() as c_int, init_rel_s.as_ptr(), init_rel_r.as_ptr(), init_rel_d.as_ptr(),
            16, r1_tab.as_ptr(), r2_tab.as_ptr(), rout_tab.as_ptr(), 1,
            out_s.as_mut_ptr(), out_r.as_mut_ptr(), out_d.as_mut_ptr(),
            out_w1.as_mut_ptr(), out_w2.as_mut_ptr(),
            &mut st_cap, &mut val_cap, &mut aux_cap,
        )
    };
    assert_eq!(rc_cap, 1);
    let cap_deferred_ok = st_cap == 2 && val_cap == SENTINEL && aux_cap == 2 && out_s == pre_s;
    println!("  Z4 关系套用容量门：缓冲 cap=1 不足时 → status={}（Deferred 保留接口位，不半写、不溢出，需 {} 槽）",
             OStatus::from_code(st_cap).unwrap().short(), aux_cap);

    // 再用足够缓冲正式推演闭包
    let mut st_cl = -1;
    let mut val_cl: Cll = SENTINEL;
    let mut aux_cl = -1;
    unsafe {
        om_hs_apply_rules(
            init_rel_s.len() as c_int, init_rel_s.as_ptr(), init_rel_r.as_ptr(), init_rel_d.as_ptr(),
            16, r1_tab.as_ptr(), r2_tab.as_ptr(), rout_tab.as_ptr(), 32,
            out_s.as_mut_ptr(), out_r.as_mut_ptr(), out_d.as_mut_ptr(),
            out_w1.as_mut_ptr(), out_w2.as_mut_ptr(),
            &mut st_cl, &mut val_cl, &mut aux_cl,
        );
    }
    let n_new = val_cl as usize;
    let new_rel: Vec<String> = (0..n_new)
        .map(|i| format!("({} -[R{}]-> {}, 母边#{},#{})", out_s[i], out_r[i] * 90, out_d[i], out_w1[i], out_w2[i]))
        .collect();
    let has_r90_sq_r180 = (0..n_new).any(|i| out_s[i] == 0 && out_r[i] == 2 && out_d[i] == 2);
    println!("  Z4 闭包新增 {} 条关系（全整数模 4 阶码，无 e^{{iπ}} 浮点虚部陪跑）：", n_new);
    for s in &new_rel {
        println!("     {s}");
    }
    record(
        "J09_z4_relation_compose_and_deferred_cap",
        cap_deferred_ok && st_cl == 1 && has_r90_sq_r180,
        format!("R90∘R90=R180 整数阶码已推出且带母边见证；容量不足 Deferred 不半写={cap_deferred_ok}"),
    );

    // (c) 双账对账：孤证不给真 → 第二独立链双证 → 坏边冲突不取均值
    // 册 B（独立记录源）含桥 1->2 (k=4)；另给一条独立链 1->5(k=1), 5->2(k=3) 交叉验证
    let book_b = vec![(0usize, 1usize, 3i64), (2, 3, 5), (1, 2, 4)];
    let side_chain = vec![(1usize, 5usize, 1i64), (5, 2, 3i64)];
    let in_b = derive_diff_wrapper(4, &book_b, 1, 2);
    let in_a = derive_diff_wrapper(4, &book_a, 1, 2);
    let (rec_lonely, why_lonely) = reconcile_wrapper(&in_b, &in_a);
    println!("  对账第 1 轮：册 B 给 1→2 得 {}，册 A 给 1→2 得 {} → 对账 {}，why 码={}（孤证不给真！）",
             in_b.display(), in_a.display(), fmt_reconcile(&rec_lonely, why_lonely), why_lonely);
    let lonely_ok = rec_lonely.status() == OStatus::Empty && why_lonely == 3;

    let from_side = derive_diff_wrapper(6, &side_chain, 1, 2);
    let (rec_dual, why_dual) = reconcile_wrapper(&in_b, &from_side);
    println!("  对账第 2 轮：册 B(桥 4) vs 独立链 1→5→2(1+3={}) → 对账 {}，why 码={}（双证确认同值）",
             from_side.scalar().unwrap(), rec_dual.display(), why_dual);
    let dual_ok = rec_dual == OValue::Real(4) && why_dual == 1;

    // 反事实冲突对照：若第二条独立链给出 k=99（错账），reconcile 判 ⊥ 而不是求均值 51.5
    let bad_chain_val = OValue::Real(99);
    let (rec_conflict, why_conflict) = reconcile_wrapper(&in_b, &bad_chain_val);
    println!("  反事实对照：若独立链给 k=99 → 与 4 对账得 {}，why 码={}（判 ⊥ 指认冲突，绝不平均成 51.5）",
             fmt_reconcile(&rec_conflict, why_conflict), why_conflict);
    let conflict_ok = rec_conflict.status() == OStatus::Fail && why_conflict == 2;
    record(
        "J10_dual_book_no_lonely_truth_no_mean",
        lonely_ok && dual_ok && conflict_ok,
        "孤证（B有A无）→ ∅(why=3)；双证同值 → Real(4)(why=1)；冲突 4≠99 → ⊥(why=2)，绝不取均值".to_string(),
    );

    // 双证通过 → 落桥 (1,2,4)，重新推演与结构对齐
    book_a.push((1, 2, 4));
    membrane.commit_verified_edge((1, 2, 4));
    let mut sts2 = Vec::new();
    let mut vals2 = Vec::new();
    for &(qs, qt, _) in &probes {
        let v = membrane.query(qs, qt);
        println!("     落桥后问 {qs}→{qt}：得 {}", v.display());
        sts2.push(v.status());
        vals2.push(v.scalar());
    }
    let loss2 = struct_loss_wrapper(&sts2, &vals2, &tars1);
    println!("     结构对齐报告：aligned={}/3, void={}, defer={}, fail={}, total_err={}（全闭合时真数值 0 首次合法出现）",
             loss2.aligned, loss2.voids, loss2.defers, loss2.fails, loss2.total.display());
    record(
        "J11_aligned_loss_true_zero",
        loss2.total == OValue::Real(0) && loss2.voids == 0 && loss2.defers == 0 && loss2.fails == 0 && loss2.aligned == 3,
        "双证落桥后 0→1=3、0→2=7、0→3=12 全对齐，total_err=Real(0) 且状态码为 Real(1)".to_string(),
    );

    // ── 引擎 2：对账审计与 witness 指认（坏边污染不得入库） ──
    banner("引擎 2（槽位 2）：对账审计 · witness 边号指认");
    let mut polluted = book_a.clone();
    polluted.push((1, 2, 99)); // 假设混入一条与桥 1->2=4 冲突的坏边
    let bad_idx = polluted.len() - 1;
    let v_bad = derive_diff_wrapper(4, &polluted, 0, 2);
    println!("  混入坏边 #{bad_idx} (1→2,k=99) 后问 0→2 → 得 {}（含 witness 边号）", v_bad.display());
    let bad_witness = match &v_bad {
        OValue::Conflict { witness_edge } => Some(*witness_edge),
        _ => None,
    };
    // 逐边审计坏边：拿坏边单条推出的 1→2=99 去对账独立册 B 的 1→2=4
    let bad_single_edge = derive_diff_wrapper(4, &[(1, 2, 99)], 1, 2);
    let (rec_bad_edge, why_bad_edge) = reconcile_wrapper(&bad_single_edge, &in_b);
    let audit_ok = bad_witness == Some(bad_idx) && rec_bad_edge.status() == OStatus::Fail && why_bad_edge == 2;
    println!("  逐边审计坏边 #{bad_idx}：单条边给 1→2={}，册 B 给 1→2={} → 对账 {}，确认边 #{bad_idx} 为坏边，拒入内核",
             bad_single_edge.display(), in_b.display(), fmt_reconcile(&rec_bad_edge, why_bad_edge));
    let still_clean = derive_diff_wrapper(4, &book_a, 0, 2);
    record(
        "J12_witness_edge_audit_no_pollution",
        audit_ok && still_clean == OValue::Real(7),
        format!("污染副本返回 ⊥ 且 witness 指认边 #{bad_idx}；原主账未变（0→2 仍为 {}）", still_clean.display()),
    );

    // ── 引擎 3：结构对齐总误差 + 四种守恒转移记账 + 外部探针 Deferred 移交 ──
    banner("引擎 3（槽位 3）：结构对齐误差与守恒转移");
    // 外部探针：问 0→4（节点 4 在主账无路径，且作为外部未接入目标）
    let probe_ext = membrane.query(0, 4);
    let ext_sts = [sts2[0], sts2[1], sts2[2], probe_ext.status()];
    let ext_vals = [vals2[0], vals2[1], vals2[2], probe_ext.scalar()];
    let ext_tars = [3i64, 7, 12, 999]; // 外部给目标 999 但未给任何关系证据
    let loss_ext = struct_loss_wrapper(&ext_sts, &ext_vals, &ext_tars);
    println!("  含外部探针 0→4 的目标集：aligned={}/4, void={}, defer={}, fail={}, total_err={}，首处开口下标 = {:?}",
             loss_ext.aligned, loss_ext.voids, loss_ext.defers, loss_ext.fails, loss_ext.total.display(), loss_ext.first_open);
    record(
        "J13_external_probe_keeps_loss_void",
        loss_ext.total.status() == OStatus::Empty && loss_ext.voids == 1 && loss_ext.defers == 0 && loss_ext.fails == 0 && loss_ext.first_open == Some(3),
        "外部目标 0→4 无关系证据时总误差保持 ∅（哨兵未动），并精确定位首处开口下标 3".to_string(),
    );

    // 四种守恒转移：4 格 = 2^2，码 4 拒收
    let mut ledger = TransferLedger::new([100, 100, 100, 100]);
    let t0 = ledger.total();
    let transfer_ops: [(i32, usize, i64, i64, &str); 4] = [
        (Transfer::StanceMove as i32, 1, 20, 20, "立场簿拨 20 到时空簿（观测位置移动）"),
        (Transfer::SpacetimeMove as i32, 0, 20, 20, "时空簿拨 20 回立场簿（回到原参照位置）"),
        (Transfer::LevelShift as i32, 3, 40, 25, "层级簿拨 40 到数值簿：25 填平，15 填不平进锚点簿"),
        (Transfer::NumericShift as i32, 2, 10, 10, "数值簿拨 10 回层级簿（重标定坐标名）"),
    ];
    for &(kind, dst, amt, fill, note) in &transfer_ops {
        let tname = Transfer::from_code(kind).unwrap().name();
        ledger.transfer(kind, dst, amt, fill).expect("四种守恒转移执行合法");
        println!("     [{}] {}：amt={}，fill={}，未填平={} → {}", tname, note, amt, fill, amt - fill, "OK");
    }
    let reject_5th = ledger.transfer(4, 0, 10, 10).is_err();
    let flip_ok = Transfer::LevelShift.flip() == Transfer::NumericShift
        && Transfer::NumericShift.flip() == Transfer::LevelShift
        && Transfer::StanceMove.flip() == Transfer::SpacetimeMove
        && Transfer::SpacetimeMove.flip() == Transfer::StanceMove;
    let ledger_balanced = ledger.total() == t0;
    println!("  四种守恒转移台账（坐标 0..3）：初始总额 {}，四笔划转后总额 {}，余额表 {:?}，锚点簿 {:?}", t0, ledger.total(), ledger.bal, ledger.anchor);
    println!("  翻转对偶：LevelShift↔NumericShift 与 StanceMove↔SpacetimeMove 对合成立 = {}；请求第 4 号第五种转移被拒 = {}", flip_ok, reject_5th);
    record(
        "J14_four_transfer_conservation",
        ledger_balanced && reject_5th && flip_ok && ledger.anchor[2] == 15,
        format!("总额恒定 {}（分毫不差），填不平 15 记入锚点簿而非凭空捏造，第 5 种转移类型层拒绝", t0),
    );

    // 外部探针 0→4 作为 ∅ 登记在膜保留接口槽（不删不填 0）
    membrane.record_probe_on_port(1, probe_ext);
    let unclosed_open = membrane.query(0, 4).status() == OStatus::Empty;
    println!("  外部探针 0→4 已登记于 ∅ 接口槽 #1（状态 {}，保留位坐标 port#1）",
             membrane.port_state(1).map(|v| v.display()).unwrap_or_default());

    // ── 相位总台账：2^4 = 16 格（14 项实测绿 + 1 项黄待核 + 1 项黑 n/a） ──
    banner("相位总台账（16=2^4 格，外部裁判标准）");
    // 第 14 格（0 基 13）如实判黄：外部探针 0→4 的「∅ 不冒充真」性质已证绿（见 J13），
    // 但外部探针自身的关系值要等外部数据回锚——孤证/未对账前按 O-WIKI term-four-phase 保持黄相，绝不擅自转绿。
    phases.push((
        "K14_external_probe_value_unanchored",
        Phase::Yellow,
        "外部探针 0→4 已隔离登记在接口槽#1，其关系值在第二条独立证据回锚前保持黄相（待核），不计入已标定集合".to_string(),
    ));
    // 第 15 格（0 基 14）如实判黑：基底自私性训练回路未开工（#0-010 §4 原档明写阈值 n/a）。
    phases.push((
        "K15_substrate_selfish_training_loop",
        Phase::Black,
        "#0-010 §4 基底自私性训练回路：原档明写「未开工，阈值 n/a」，本次跨基底迁移类型/契约结构律，训练回路本身仍 n/a".to_string(),
    ));

    assert_eq!(phases.len(), 16, "相位总台账条目数必须为 16=2^4");
    let mut cnt_green = 0;
    let mut cnt_yellow = 0;
    let mut cnt_red = 0;
    let mut cnt_black = 0;
    for (idx, (name, ph, detail)) in phases.iter().enumerate() {
        let tag = match ph {
            Phase::Green => { cnt_green += 1; "绿" }
            Phase::Yellow => { cnt_yellow += 1; "黄" }
            Phase::Red => { cnt_red += 1; "红" }
            Phase::Black => { cnt_black += 1; "黑" }
        };
        if *ph != Phase::Green {
            println!("  [{idx:02}] [{}] {name}: {detail}", tag);
        }
    }
    println!("\n  四相汇总：绿(Green 已证)={} / 黄(Yellow 待核)={} / 红(Red 判负)={} / 黑(Black 未测 n/a)={}，合计 = {}",
              cnt_green, cnt_yellow, cnt_red, cnt_black, phases.len());

    // 记账编号门禁：0 号位 S0、4 状态、4 相位、4 引擎、4 转移，没有 4 号之外的第五编码混入
    let s0_slot_ok = vocab[0].is_s0 && !vocab[0].is_active();
    let s0_edge_distinct: BTreeSet<usize> = vocab.iter().map(|u| u.id).collect();
    println!("  编号纪律复核：S0 槽=slot#0（未启用={}），词表槽坐标集大小={}，引擎编号 0..3 共 4 个（4 号引擎不存在）",
             !s0_slot_ok, s0_edge_distinct.len());
    if !unclosed_open || !s0_slot_ok {
        exit(1);
    }

    // hs_exit 最后调用：此后不再调用任何 Haskell 导出函数
    unsafe { hs_exit() };

    println!("\n════════════════════════════════════════════════════════════════");
    if cnt_red == 0 {
        println!("  O MODEL 停机结果：ACCEPT · exit code = 0");
        println!("  已标定：主账桥 1→2=4 双证落账，0→1=3, 0→2=7, 0→3=12 结构误差=0");
        println!("  已定位未标定：'保家卫国' 缝坐标 byte={expected_seam_b}（∅）；外部探针 0→4（∅@接口槽#1）");
        println!("  未测保留（n/a / 黑相）：基底自私性训练回路（阈值 n/a 未开工）；自发为自己写代码同属未证 ∅（O-WIKI open-self-purpose），均不冒充已证");
        println!("  待回锚（黄相）：外部探针 0→4 的外部关系值（孤证不给真，待独立第二证据）");
    } else {
        println!("  O MODEL 停机结果：REJECT · 存在 {cnt_red} 项红相判负");
    }
    println!("════════════════════════════════════════════════════════════════");
    exit(if cnt_red == 0 { 0 } else { 1 });
}
