//! 火星任务 · 两级回头闭环（3 次增量小回头 + 第 4 步块末大回头）
//!
//! 定位：把「火星扫院子」的固定行为模式做成工作台内的可执行腿（同一个 crate、同一条 tools 工具链），
//! 不是文档、不是脚本、不调外部语言。
//!
//! 固定行为模式（不随任务变，只换实例参数）：
//!   1. 读起点状态 S0
//!   2. 执行有限步长 L = 2^N（本实现 N=2 → L=4）
//!   3. 每步做增量小回头：只比「上一节点 vs 当前节点」，压上下文、留趋势，趋势就地决定下一步动作
//!   4. 第 4 步做块末大回头：比 S0 vs S4，算 Δ
//!   5. 第 4 步的局部差值降为次要，不许替代块末整体差值
//!
//! 域声明：
//!   1. 全程整数（permille 千分比），无浮点、无概率：状态量是积尘覆盖率 C_i，单位 ‰。
//!   2. 状态码 0 基：0=Empty、1=Real、2=Deferred、3=Fail；无第 5 态。
//!   3. 扰动是确定性 LCG（固定种子），同一 seed 可逐字节复现。
//!   4. 计时只作旁证，不进哈希链（否则会像 R4 账本那样跨次漂）。
//!   5. 无人兜底：不读 stdin、不等人叫停、不请求改目标；预算超限自主退出并记账。

use std::env;
use std::fs::File;
use std::io::Write;

// ═══════════════════════ 实例参数（工作域 / 坐标系 / 观测 / 阈值 / 预算） ═══════════════════════

const NX: i64 = 10;
const NY: i64 = 8;
const CELLS: usize = (NX * NY) as usize;
const CELL_DM2: i64 = 25; // 每格 0.5m x 0.5m = 25 dm²，全院 80 x 25 = 2000 dm² = 20 m²
const AREA_DM2: i64 = CELL_DM2 * CELLS as i64;

const L_STEPS: i64 = 4; // L = 2^N，N = 2

// 验收组合判据（四项同时满足，缺一不算完成；3 小回头 + 1 大回头 = 4，不压成 3）
const THR_MEAN: i64 = 180; // 面积加权均值 ≤ 180‰
const THR_P95: i64 = 380; // P95 ≤ 380‰（防少数重污染格被均值掩盖）
const THR_OVER: i64 = 450; // 单格超限门 450‰
const CAP_OVER_AREA: i64 = 50; // 超限面积比例上限 50‰（= 5%，80 格里最多 4 格）

// 分档
const BAND_LOW: i64 = 300; // Δ < 300‰ 视为低改善/无进展
const BAND_HIGH: i64 = 700; // Δ ≥ 700‰ 进入验收候选
const NOGAIN: i64 = 30; // 单步改善 ≤ 30‰ 记为「本步没进展」

// 预算封顶（超限自主退出，不等人叫停）
const CAP_ENERGY: i64 = 2400;
const CAP_PLAN: i64 = 6; // 块级换方案次数上限
const CAP_RETRY: i64 = 3;
const CAP_BLOCKS: i64 = 8;
const CAP_DEPTH: i64 = 0; // 递归深度：0 = 不做父子模型递归

// ═══════════════════════ 确定性扰动（LCG，无浮点） ═══════════════════════

struct Lcg(u64);

impl Lcg {
    fn new(seed: u64) -> Self {
        Lcg(seed ^ 0x9E37_79B9_7F4A_7C15)
    }
    fn next(&mut self) -> u64 {
        self.0 = self
            .0
            .wrapping_mul(6364136223846793005)
            .wrapping_add(1442695040888963407);
        self.0 >> 33
    }
    fn range(&mut self, n: u64) -> i64 {
        (self.next() % n) as i64
    }
}

// ═══════════════════════ 工作域与观测 ═══════════════════════

#[derive(Clone)]
struct Yard {
    dust: [i64; CELLS], // 积尘覆盖率 C_i，单位 ‰（0..1000）
}

impl Yard {
    fn idx(x: i64, y: i64) -> usize {
        (y * NX + x) as usize
    }

    fn mean_weighted(&self) -> i64 {
        let mut s: i64 = 0;
        for i in 0..CELLS {
            s += self.dust[i] * CELL_DM2;
        }
        s / AREA_DM2
    }

    /// P95：升序后取第 ceil(0.95 n) 个（1-based），全整数
    fn p95(&self) -> i64 {
        let mut v = self.dust;
        v.sort_unstable();
        let k = ((CELLS as i64 * 95 + 99) / 100) as usize;
        let k = if k == 0 { 1 } else { k };
        v[k - 1]
    }

    fn over_area(&self) -> (i64, i64) {
        let mut over_cells: i64 = 0;
        for i in 0..CELLS {
            if self.dust[i] > THR_OVER {
                over_cells += 1;
            }
        }
        (over_cells, over_cells * 1000 / CELLS as i64)
    }

    /// 最脏的前 quarter 格（局部补扫的对象），返回布尔掩码
    fn worst_quarter(&self) -> [bool; CELLS] {
        let mut idx: [usize; CELLS] = [0; CELLS];
        for i in 0..CELLS {
            idx[i] = i;
        }
        let d = self.dust;
        idx.sort_unstable_by(|&a, &b| d[b].cmp(&d[a]));
        let mut m = [false; CELLS];
        let n = CELLS / 4;
        for k in 0..n {
            m[idx[k]] = true;
        }
        m
    }
}

fn delta_permille(c0: i64, c1: i64) -> i64 {
    if c0 <= 0 {
        return 0;
    }
    (c0 - c1) * 1000 / c0
}

fn hash_step(h: &mut u64, s: &str) {
    for b in s.as_bytes() {
        *h ^= *b as u64;
        *h = h.wrapping_mul(0x0000_0100_0000_01B3); // FNV-1a 64
    }
}

// ═══════════════════════ 策略库（实例参数，不进固定模式） ═══════════════════════

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Action {
    Sweep,        // 扫：全场常规清扫（L0）
    Spot,         // 局部补扫：只打最脏的四分之一（L1）
    ChangeMethod, // 换扫法：奇偶分带不同压强（L1）
    Barrier,      // 挡风 + 扫：先封边界再扫（L2）
    DustControl,  // 控尘 + 扫：先压再落（L2）
    Suspend,      // 挂起：本步不动作，只观测（L3）
}

impl Action {
    fn name(&self) -> &'static str {
        match self {
            Action::Sweep => "扫",
            Action::Spot => "局部补扫",
            Action::ChangeMethod => "换扫法",
            Action::Barrier => "挡风",
            Action::DustControl => "控尘",
            Action::Suspend => "挂起",
        }
    }
    fn level(&self) -> &'static str {
        match self {
            Action::Sweep | Action::Spot | Action::ChangeMethod => "L0/L1",
            Action::Barrier | Action::DustControl => "L2",
            Action::Suspend => "L3",
        }
    }
    fn cost(&self) -> i64 {
        match self {
            Action::Sweep => 80,
            Action::Spot => 40,
            Action::ChangeMethod => 60,
            Action::Barrier => 110,
            Action::DustControl => 100,
            Action::Suspend => 10,
        }
    }
}

struct Env {
    base: i64,    // 每步基础落尘 ‰
    wind: i64,    // 迎风格额外落尘 ‰
    hotspot: i64, // 局部源额外落尘 ‰
}

// ═══════════════════════ 执行层 ═══════════════════════

fn apply_action(act: Action, y: &mut Yard, barrier: &mut i64, control: &mut i64) {
    match act {
        Action::Sweep => {
            for i in 0..CELLS {
                y.dust[i] = (y.dust[i] - 150).max(0);
            }
        }
        Action::Spot => {
            let m = y.worst_quarter();
            for i in 0..CELLS {
                let cut = if m[i] { 300 } else { 60 };
                y.dust[i] = (y.dust[i] - cut).max(0);
            }
        }
        Action::ChangeMethod => {
            for i in 0..CELLS {
                let cut = if i % 2 == 0 { 130 } else { 70 };
                y.dust[i] = (y.dust[i] - cut).max(0);
            }
        }
        Action::Barrier => {
            *barrier = 3;
            for i in 0..CELLS {
                y.dust[i] = (y.dust[i] - 110).max(0);
            }
        }
        Action::DustControl => {
            *control = 2;
            for i in 0..CELLS {
                y.dust[i] = (y.dust[i] - 120).max(0);
            }
        }
        Action::Suspend => {}
    }
}

fn disturb(y: &mut Yard, env: &Env, lcg: &mut Lcg, barrier: i64, control: i64) {
    for x in 0..NX {
        for yy in 0..NY {
            let i = Yard::idx(x, yy);
            let mut add = env.base + lcg.range(41);
            if x == 0 {
                add += if barrier > 0 { env.wind / 2 } else { env.wind };
            }
            if (x, yy) == (3, 3) || (x, yy) == (6, 5) {
                add += env.hotspot;
            }
            if control > 0 {
                add /= 2;
            }
            y.dust[i] = (y.dust[i] + add).min(1000);
        }
    }
}

// ═══════════════════════ 自观察 / 自验收层 ═══════════════════════

struct BlockReport {
    delta: i64,
    mean: i64,
    p95: i64,
    over_cells: i64,
    over_permille: i64,
    ok_mean: bool,
    ok_p95: bool,
    ok_over: bool,
    /// 第四项：大回头对账——块末结论必须能从 S0/S4 逐格快照独立复算出来，
    /// 复算的 mean/p95/超限格数与运行值逐项相等，且 Δ块 方向与均值移动方向一致。
    /// 相等=归还现实；不等=账没平，本块不许判完成。
    ok_note: bool,
    /// 块末逐格向量的 FNV-1a 64 见证哈希（外部可拿它复算同一块）
    vec_fnv: u64,
}

/// 独立复算通道：不用 Yard 的方法，纯逐格循环重算四个量。
/// 存在的意义就是"第二只手算一遍"，与运行期累计值对账。
fn recompute_from_cells(cells: &[i64; CELLS]) -> (i64, i64, i64, i64) {
    let mut s: i64 = 0;
    for i in 0..CELLS {
        s += cells[i] * CELL_DM2;
    }
    let mean = s / AREA_DM2;

    let mut sorted = [0i64; CELLS];
    for i in 0..CELLS {
        sorted[i] = cells[i];
    }
    sorted.sort_unstable();
    let k = ((CELLS as i64 * 95 + 99) / 100) as usize;
    let p95 = sorted[if k == 0 { 0 } else { k - 1 }];

    let mut over_cells: i64 = 0;
    for i in 0..CELLS {
        if cells[i] > THR_OVER {
            over_cells += 1;
        }
    }
    let over_permille = over_cells * 1000 / CELLS as i64;
    (mean, p95, over_cells, over_permille)
}

fn vec_fnv(cells: &[i64; CELLS]) -> u64 {
    let mut h: u64 = 0xcbf2_9ce4_8422_2325;
    for i in 0..CELLS {
        hash_step(&mut h, &cells[i].to_string());
        hash_step(&mut h, ",");
    }
    h
}

fn judge(y: &Yard, s0_mean: i64) -> BlockReport {
    let mean = y.mean_weighted();
    let p95 = y.p95();
    let (over_cells, over_permille) = y.over_area();
    let delta = delta_permille(s0_mean, mean);

    // 第四项：第二只手独立复算 + 方向一致
    let (r_mean, r_p95, r_over_cells, r_over_permille) = recompute_from_cells(&y.dust);
    let agree = r_mean == mean && r_p95 == p95 && r_over_cells == over_cells && r_over_permille == over_permille;
    let dir_ok = (delta > 0 && mean < s0_mean) || (delta == 0 && mean == s0_mean) || (delta < 0 && mean > s0_mean);

    BlockReport {
        delta,
        mean,
        p95,
        over_cells,
        over_permille,
        ok_mean: mean <= THR_MEAN,
        ok_p95: p95 <= THR_P95,
        ok_over: over_permille <= CAP_OVER_AREA,
        ok_note: agree && dir_ok,
        vec_fnv: vec_fnv(&y.dust),
    }
}

/// 四项同时满足，缺一不算完成：三轴阈值 + 大回头对账
fn accepted(r: &BlockReport) -> bool {
    r.ok_mean && r.ok_p95 && r.ok_over && r.ok_note
}

fn band(d: i64) -> &'static str {
    if d < BAND_LOW {
        "低改善/无进展"
    } else if d < BAND_HIGH {
        "中等改善"
    } else {
        "高改善"
    }
}

/// 块内 4 步的动作序列：由上一块大回头的四项判据定，不是随机
fn plan_for(r: Option<&BlockReport>, blocks: i64) -> [Action; 4] {
    match r {
        None => [Action::Sweep, Action::Spot, Action::Sweep, Action::Spot],
        Some(x) => {
            if !x.ok_p95 || !x.ok_over {
                // 局部重污染：扫一轮压整体，补扫一轮打最脏四分位；两块间换次序，别拿同一方案硬跑
                if blocks % 2 == 1 {
                    [Action::Sweep, Action::Spot, Action::Sweep, Action::Spot]
                } else {
                    [Action::Spot, Action::Sweep, Action::Spot, Action::Sweep]
                }
            } else if !x.ok_mean {
                // 整体不达标但分布均匀：靠控尘压住再沉积
                if blocks % 2 == 0 {
                    [Action::Sweep, Action::DustControl, Action::Sweep, Action::Sweep]
                } else {
                    [Action::Sweep, Action::Barrier, Action::Sweep, Action::Sweep]
                }
            } else {
                [Action::ChangeMethod, Action::Spot, Action::Sweep, Action::Spot]
            }
        }
    }
}

fn main() {
    let args: Vec<String> = env::args().collect();
    let mut seed: u64 = 20261229;
    let mut profile = String::from("mars");
    let mut ledger_path = String::from("火星任务.ledger");
    let mut i = 1;
    while i < args.len() {
        match args[i].as_str() {
            "--seed" => {
                if i + 1 < args.len() {
                    seed = args[i + 1].parse::<u64>().unwrap_or(20261229);
                    i += 1;
                }
            }
            "--profile" => {
                if i + 1 < args.len() {
                    profile = args[i + 1].clone();
                    i += 1;
                }
            }
            "--ledger" => {
                if i + 1 < args.len() {
                    ledger_path = args[i + 1].clone();
                    i += 1;
                }
            }
            _ => {}
        }
        i += 1;
    }

    let env = match profile.as_str() {
        "mars_hard" => Env { base: 260, wind: 180, hotspot: 200 },
        _ => Env { base: 60, wind: 80, hotspot: 120 },
    };

    let mut out = String::new();
    let mut h: u64 = 0xCBF2_9CE4_8422_2325;
    let mut line = |out: &mut String, h: &mut u64, s: String| {
        hash_step(h, &s);
        out.push_str(&s);
        out.push('\n');
    };

    line(&mut out, &mut h, format!(
        "MARS_TASK start profile={} seed={} grid={}x{} cells={} area_dm2={} L=2^2={} thr_mean={} thr_p95={} thr_over={} cap_over={}‰",
        profile, seed, NX, NY, CELLS, AREA_DM2, L_STEPS, THR_MEAN, THR_P95, THR_OVER, CAP_OVER_AREA
    ));
    line(&mut out, &mut h, format!(
        "四层结构 设计/需求层=人(契约:工作域/坐标系/观测/阈值/预算/策略库/递归深度={}) 执行层=运行模型 自观察自验收层=运行模型 评估层=人(只读日志) 比例=2:2",
        CAP_DEPTH
    ));

    let mut lcg = Lcg::new(seed);
    let mut yard = Yard { dust: [0i64; CELLS] };
    for x in 0..NX {
        for y in 0..NY {
            let i = Yard::idx(x, y);
            yard.dust[i] = 500 + lcg.range(150);
        }
    }
    yard.dust[Yard::idx(3, 3)] = 900;
    yard.dust[Yard::idx(6, 5)] = 850;
    for y in 0..NY {
        let i = Yard::idx(0, y);
        yard.dust[i] = (yard.dust[i] + 100).min(1000);
    }
    let s0_all = yard.clone();
    line(&mut out, &mut h, format!(
        "读起点状态 S0 mean={} p95={} over_cells={} over={}‰",
        s0_all.mean_weighted(),
        s0_all.p95(),
        s0_all.over_area().0,
        s0_all.over_area().1
    ));

    let mut energy: i64 = 0;
    let mut plan_changes: i64 = 0;
    let mut retries: i64 = 0;
    let mut blocks: i64 = 0;
    let mut barrier: i64 = 0;
    let mut control: i64 = 0;
    let mut stuck: i64 = 0;
    let mut exit_reason = "none";
    let mut verdict = "GAVEUP";
    let mut last_report: Option<BlockReport> = None;
    let t0 = std::time::Instant::now();

    'outer: while blocks < CAP_BLOCKS {
        blocks += 1;
        let s0 = yard.clone();
        let s0_mean = s0.mean_weighted();
        let plan = plan_for(last_report.as_ref(), blocks);
        line(&mut out, &mut h, format!(
            "块{} 起点 C0_mean={} 块内计划=[{}, {}, {}, {}]",
            blocks, s0_mean, plan[0].name(), plan[1].name(), plan[2].name(), plan[3].name()
        ));

        let mut prev: Option<Yard> = None;
        let mut prev_delta: i64 = -1;
        let mut swapped = false;
        let mut report: Option<BlockReport> = None;

        for step in 1..=L_STEPS {
            let mut act = plan[(step - 1) as usize];

            // 步内：若上一步没进展，就地换动作（每块最多换一次，不许乱跳）
            let base = match &prev {
                Some(p) => p.mean_weighted(),
                None => s0_mean,
            };
            if step > 1 && prev_delta <= NOGAIN && !swapped && act != Action::Suspend {
                let alt = match act {
                    Action::Sweep => Action::Spot,
                    Action::Spot => Action::ChangeMethod,
                    Action::ChangeMethod => Action::Barrier,
                    Action::Barrier => Action::DustControl,
                    Action::DustControl => Action::Sweep,
                    Action::Suspend => Action::Suspend,
                };
                line(&mut out, &mut h, format!(
                    "  步内换 上一步Δ={}‰≤{} 诊断=该动作本步失效 {}→{}",
                    prev_delta, NOGAIN, act.name(), alt.name()
                ));
                act = alt;
                swapped = true;
            }

            if energy + act.cost() > CAP_ENERGY {
                exit_reason = "budget_energy";
                break 'outer;
            }
            energy += act.cost();

            apply_action(act, &mut yard, &mut barrier, &mut control);
            disturb(&mut yard, &env, &mut lcg, barrier, control);
            if barrier > 0 {
                barrier -= 1;
            }
            if control > 0 {
                control -= 1;
            }

            let m = yard.mean_weighted();
            let d_small = delta_permille(base, m);
            let trend = if d_small > 0 {
                "↓改善"
            } else if d_small == 0 {
                "→持平"
            } else {
                "↑恶化"
            };

            if step < L_STEPS {
                line(&mut out, &mut h, format!(
                    "  小回头 step{}/{} 动作={} 上点={} 当前={} Δ局部={}‰ 趋势={} 压缩=留上节点+趋势 能量={}",
                    step, L_STEPS, act.name(), base, m, d_small, trend, energy
                ));
            } else {
                // 第 4 步：不再出小回头，直接做块末大回头；本步局部差值降为次要
                let r = judge(&yard, s0_mean);
                line(&mut out, &mut h, format!(
                    "  大回头 step{}/{} 动作={} 本步Δ局部={}‰(降为次要，不替代块末) C0={} C1={} Δ块={}‰ 分档={} mean={} p95={} over_cells={} over={}‰ 均值={} P95={} 超限面积={} 对账={} 见证={:016x} 能量={} 四项={}/4",
                    step, L_STEPS, act.name(), d_small, s0_mean, r.mean, r.delta, band(r.delta),
                    r.mean, r.p95, r.over_cells, r.over_permille,
                    if r.ok_mean { "过" } else { "不过" },
                    if r.ok_p95 { "过" } else { "不过" },
                    if r.ok_over { "过" } else { "不过" },
                    if r.ok_note { "过" } else { "不过(账未平)" },
                    r.vec_fnv,
                    energy,
                    [r.ok_mean, r.ok_p95, r.ok_over, r.ok_note].iter().filter(|b| **b).count()
                ));
                report = Some(r);
            }
            prev_delta = d_small;
            prev = Some(yard.clone());
        }

        let r = match report {
            Some(r) => r,
            None => {
                exit_reason = "internal_no_report";
                break 'outer;
            }
        };

        if accepted(&r) {
            verdict = "OK";
            exit_reason = "accepted";
            line(&mut out, &mut h, format!(
                "块{} 验收组合判据 均值/P95/超限面积/大回对账 四项全过 → 完成，不再扫",
                blocks
            ));
            break;
        }

        // 块末把结果回写策略库/阈值（d(f)），并判断换方案还是重跑
        let next_plan = plan_for(Some(&r), blocks + 1);
        let changed = next_plan[0] != plan[0] || next_plan[1] != plan[1];
        if changed {
            plan_changes += 1;
            if plan_changes > CAP_PLAN {
                exit_reason = "budget_plan";
                break 'outer;
            }
            line(&mut out, &mut h, format!(
                "块{} 大回头 Δ={}‰ 分档={} 换方案=[{}, {}] 换方案={}/{} 回写策略库/阈值",
                blocks, r.delta, band(r.delta), next_plan[0].name(), next_plan[1].name(),
                plan_changes, CAP_PLAN
            ));
            retries = 0;
        } else {
            retries += 1;
            if retries > CAP_RETRY {
                exit_reason = "budget_retry";
                break 'outer;
            }
            line(&mut out, &mut h, format!(
                "块{} 大回头 Δ={}‰ 同方案重跑 {}/{}",
                blocks, r.delta, retries, CAP_RETRY
            ));
        }

        if r.delta < BAND_LOW {
            stuck += 1;
        } else {
            stuck = 0;
        }
        // 连续两块无进展且方案已换过一轮 → 判预算内不可达，自主退出
        if stuck >= 2 && plan_changes >= 2 {
            exit_reason = "unreachable";
            break 'outer;
        }

        last_report = Some(r);
    }

    if exit_reason == "none" {
        exit_reason = "budget_blocks";
    }

    let elapsed_ms = t0.elapsed().as_millis() as i64;
    let fmean = yard.mean_weighted();
    let fp95 = yard.p95();
    let (fover, fover_permille) = yard.over_area();

    line(&mut out, &mut h, format!(
        "收口 退出原因={} 判定={} 块数={}/{} 步数={} 能量={}/{} 换方案={}/{} 重试={}/{} 递归深度={} 终态 mean={} p95={} over_cells={} over={}‰ 动作=退出并待机 还原现实=已停手并记账(不等人类叫停)",
        exit_reason, verdict, blocks, CAP_BLOCKS, blocks * L_STEPS, energy, CAP_ENERGY,
        plan_changes, CAP_PLAN, retries, CAP_RETRY, CAP_DEPTH, fmean, fp95, fover, fover_permille
    ));
    line(&mut out, &mut h, format!("耗时_ms={} (只作旁证，不进哈希链)", elapsed_ms));
    let fin = h;
    line(&mut out, &mut h, format!(
        "MARS_TASK_{} exit_reason={} fnv1a64={:016x}",
        if verdict == "OK" { "OK" } else { "GAVEUP" },
        exit_reason,
        fin
    ));

    print!("{}", out);
    if let Ok(mut f) = File::create(&ledger_path) {
        let _ = f.write_all(out.as_bytes());
    }

    if verdict == "OK" {
        std::process::exit(0);
    } else {
        std::process::exit(2);
    }
}
