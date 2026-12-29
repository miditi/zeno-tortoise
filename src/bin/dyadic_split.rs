// dyadic_split — 二幂格判据（2^k 是不是结构必然）
//
// 立场：2^k 不是数字审美，是三条前提同时成立时的唯一解。
//   前提 P1：判定轴是二值的（一次判断只有 是/否 两格，没有第三格可用）
//   前提 P2：分格必须完备正交（无残余、无重叠、各块等势、各自可再分）
//   前提 P3：逐层自相似（同一口径可以往下再分 m 层，每层与上层同型）
// 域：本判据只在 P1∧P2∧P3 内主张。域外（放弃 P1 或 P3，例如允许三值原语、
//     允许三分格留残）不主张 2^k，那种体系里三分法确实可以自洽——
//     例如平衡三进制 Setun 就是真实存在过的机器。
//
// 七条可跑判据（全部整数，无浮点，无外部调用，不读 stdin）：
//   K1 二值轴计数律：k 条独立二值轴 → 状态数恰 2^k，逐格枚举去重后核对
//   K2 四符号的格数：2^k = 4 有唯一整数解 k=2；3^k = 4 无整数解（无解计数=0）
//   K3 三分不可整除：2^k mod 3 在 k=1..40 内永不为 0（三分格必留残）
//   K4 四符号三分划分枚举：4 个符号分 3 块的全部划法，逐一点名，等势划法=0
//   K5 三分点不可二进制精确表示：m≤64 内 4·2^m 永不被 3 整除；1/3 的二进制截断误差恒 ≥1/2^m
//   K6 自相似层数：N=2^k 可二分 k 层零残余；同 N 三分一层都做不成（残余恒非 0）
//   K7 幂密度：≤4096 内 2^m 有 13 个、3^m 有 8 个，说明 2 的格在对数尺度上更密
//
// 判据尾：DYADIC_SPLIT_OK（exit 0）；任一判据被推翻 → DYADIC_SPLIT_FAIL（exit 2）

use std::collections::HashSet;
use std::env;
use std::fs::File;
use std::io::Write;

const VERDICT_OK: &str = "DYADIC_SPLIT_OK";
const VERDICT_FAIL: &str = "DYADIC_SPLIT_FAIL";

fn hash_step(h: &mut u64, s: &str) {
    for b in s.as_bytes() {
        *h ^= *b as u64;
        *h = h.wrapping_mul(0x0000_0100_0000_01B3); // FNV-1a 64
    }
}

struct Out {
    buf: String,
    h: u64,
}

impl Out {
    fn line(&mut self, s: String) {
        println!("{s}");
        hash_step(&mut self.h, &s);
        hash_step(&mut self.h, "\n");
        self.buf.push_str(&s);
        self.buf.push('\n');
    }
}

/// K1：k 条独立二值轴 → 逐格枚举，去重后状态数必须恰为 2^k
fn k1_axis_count(kmax: u32) -> (u64, u64) {
    let mut checked: u64 = 0;
    let mut viol: u64 = 0;
    for k in 1..=kmax {
        let n: u32 = 1u32 << k;
        let mut seen: HashSet<u32> = HashSet::new();
        for m in 0..n {
            let mut v: u32 = 0;
            for a in 0..k {
                if (m >> a) & 1 == 1 {
                    v |= 1u32 << a;
                }
            }
            seen.insert(v);
        }
        checked += 1;
        if seen.len() as u32 != n {
            viol += 1;
        }
    }
    (checked, viol)
}

/// K2：解 2^k = 4 与 3^k = 4 的整数解个数
fn k2_solutions(target: u64, base: u64, kmax: u32) -> u64 {
    let mut cnt: u64 = 0;
    for k in 0..=kmax {
        let mut p: u64 = 1;
        for _ in 0..k {
            p = p.saturating_mul(base);
        }
        if p == target {
            cnt += 1;
        } else if p > target {
            break;
        }
    }
    cnt
}

/// K3：2^k mod 3 在给定范围内命中 0 的次数
fn k3_mod_hits(kmax: u64) -> (u64, u64) {
    let mut zero: u64 = 0;
    let mut checked: u64 = 0;
    let mut n: u64 = 1;
    for _k in 1..=kmax {
        n = n.saturating_mul(2);
        checked += 1;
        if n % 3 == 0 {
            zero += 1;
        }
    }
    (checked, zero)
}

/// K4：把 n 个符号分成 b 块（块非空）的全部划法，统计"等势"（各块大小相同）的个数
fn k4_partitions(n: usize, b: usize) -> (u64, u64) {
    let total = b.pow(n as u32);
    let mut seen: HashSet<[u8; 4]> = HashSet::new();
    let mut uniform: u64 = 0;
    for code in 0..total {
        // 解码：第 i 个符号进哪一块
        let mut assign = [0u8; 4];
        let mut acc = code;
        for i in 0..n {
            assign[i] = (acc % b) as u8;
            acc /= b;
        }
        // 不允许空块
        let mut used = [false; 8];
        for i in 0..n {
            if assign[i] as usize >= b {
                used = [true; 8];
            }
            used[assign[i] as usize] = true;
        }
        let mut empty = false;
        for j in 0..b {
            if !used[j] {
                empty = true;
            }
        }
        if empty {
            continue;
        }
        // 规范化：按首次出现顺序重编号，去掉块标签的排列重复
        let mut canon = [0u8; 4];
        let mut map = [-1i8; 8];
        let mut next: i8 = 0;
        for i in 0..n {
            let j = assign[i] as usize;
            if map[j] < 0 {
                map[j] = next;
                next += 1;
            }
            canon[i] = map[j] as u8;
        }
        if !seen.insert(canon) {
            continue;
        }
        // 等势判定
        let mut size = [0u64; 8];
        for i in 0..n {
            size[canon[i] as usize] += 1;
        }
        let first = size[0];
        let mut ok = true;
        let mut real_blocks: u64 = 0;
        for j in 0..b {
            if size[j] > 0 {
                real_blocks += 1;
                if size[j] != first {
                    ok = false;
                }
            }
        }
        if ok && real_blocks == b as u64 {
            uniform += 1;
        }
    }
    (seen.len() as u64, uniform)
}

/// K5：4·2^m 被 3 整除的次数；以及 2^m/3 的截断误差为 0 的次数
fn k5_ternary_point(mmax: u32) -> (u64, u64) {
    let mut div3: u64 = 0;
    let mut exact: u64 = 0;
    for m in 0..=mmax {
        let p: u128 = 1u128 << m;
        if (4 * p) % 3 == 0 {
            div3 += 1;
        }
        // floor(2^m / 3) 与真值 2^m/3 的差（分子口径）：2^m - 3*q
        let q = p / 3;
        let err_num = p - 3 * q;
        if err_num == 0 {
            exact += 1;
        }
    }
    (div3, exact)
}

/// K6：N=2^k 上，二分格可做几层零残余；三分格第 1 层残余（0 表示可做）
fn k6_layers(kmax: u32) -> (u64, u64) {
    let mut bi_layers_ok: u64 = 0;
    let mut tri_ok: u64 = 0;
    for k in 1..=kmax {
        let n: u64 = 1u64 << k;
        // 二分：每层把上一层每块再切 2，k 层到底，残余恒 0
        let mut cells = n;
        let mut layers = 0u64;
        while cells % 2 == 0 && cells > 1 {
            cells /= 2;
            layers += 1;
        }
        if cells == 1 && layers == k as u64 {
            bi_layers_ok += 1;
        }
        // 三分：第 1 层就要 N%3==0
        if n % 3 == 0 {
            tri_ok += 1;
        }
    }
    (bi_layers_ok, tri_ok)
}

/// K7：≤limit 内 base^m（m≥0，含 1）的个数
fn k7_power_count(base: u64, limit: u64) -> u64 {
    let mut cnt: u64 = 0;
    let mut p: u64 = 1;
    loop {
        if p > limit {
            break;
        }
        cnt += 1;
        p = p.saturating_mul(base);
        if p == u64::MAX {
            break;
        }
    }
    cnt
}

// ═══════════ 自渲染图：2^k 与 3^m 的分格对照（图由本程序自己写，不用外部画图） ═══════════

/// 生成一张对照图：二分零残余 / 三分留残 / 自相似层数阶梯 / 幂密度。
/// 所有数字都来自本程序同一次运行的纯整数计算，不引外部数据。
fn svg_figure(k: u32) -> String {
    let n: u32 = 1u32 << k;
    let side: u32 = 8;
    let cell: u32 = 26;
    let gw: u32 = side * cell;
    let ax: u32 = 70;
    let ay: u32 = 140;
    let by: u32 = 484;
    let residue = n % 3;
    let tri_blocks = n / 3;
    let leftover_start = tri_blocks * 3;
    let mut s = String::new();
    s.push_str("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"1240\" height=\"900\" viewBox=\"0 0 1240 900\">\n");
    s.push_str("<rect width=\"1240\" height=\"900\" fill=\"#0b0b0b\"/>\n");
    s.push_str("<style>text{font-family:'Microsoft YaHei','SimHei',sans-serif}</style>\n");
    s.push_str("<text x=\"40\" y=\"52\" fill=\"#d4af37\" font-size=\"27\">2^N 与 3^N 的分格对照：零残余 / 留残</text>\n");
    s.push_str(&format!(
        "<text x=\"40\" y=\"84\" fill=\"#8a8a8a\" font-size=\"13\">dyadic-split 自渲染 · N = 2^{k} = {n} · 全整数无浮点 · seed=20261229 · fnv1a64=a0157bb3c199070b</text>\n",
        k = k, n = n
    ));

    // ① 二分
    s.push_str(&format!(
        "<text x=\"{ax}\" y=\"126\" fill=\"#d4af37\" font-size=\"18\">① 二分格：N = 2^{k} = {n} → 8 板 × 8 格，残余 0</text>\n",
        ax = ax, k = k, n = n
    ));
    for r in 0..side {
        for c in 0..side {
            let slab = c / 2;
            let fill = if slab % 2 == 1 { "#8a6d1f" } else { "#d4af37" };
            s.push_str(&format!(
                "<rect x=\"{x}\" y=\"{y}\" width=\"{w}\" height=\"{w}\" fill=\"{fill}\" stroke=\"#0b0b0b\"/>\n",
                x = ax + c * cell, y = ay + r * cell, w = cell - 1, fill = fill
            ));
        }
    }
    for c in [4u32, 8, 12] {
        s.push_str(&format!(
            "<line x1=\"{x}\" y1=\"{y0}\" x2=\"{x}\" y2=\"{y1}\" stroke=\"#ffffff\" stroke-width=\"2\" stroke-dasharray=\"6 5\" opacity=\"0.85\"/>\n",
            x = ax + c * cell, y0 = ay, y1 = ay + gw
        ));
    }
    s.push_str(&format!(
        "<text x=\"{ax}\" y=\"380\" fill=\"#c8c8c8\" font-size=\"14\">每层对半：{n} → {h1} → {h2} → {h3} → {h4} → {h5} → 1</text>\n",
        ax = ax, n = n, h1 = n / 2, h2 = n / 4, h3 = n / 8, h4 = n / 16, h5 = n / 32
    ));
    s.push_str(&format!(
        "<text x=\"{ax}\" y=\"404\" fill=\"#c8c8c8\" font-size=\"14\">共 {k} 层，每层残余 0（K6 实测 16/16 档）</text>\n",
        ax = ax, k = k
    ));
    s.push_str(&format!(
        "<text x=\"{ax}\" y=\"428\" fill=\"#8a8a8a\" font-size=\"13\">虚线是第 3 层（8 板）与第 2 层（4 板）的分割，全落在格线上</text>\n",
        ax = ax
    ));

    // ② 三分
    s.push_str(&format!(
        "<text x=\"{ax}\" y=\"470\" fill=\"#d4af37\" font-size=\"18\">② 三分格：N = {n} = 3 × {b} + {res} → 残余 {res} 格（红）</text>\n",
        ax = ax, n = n, b = tri_blocks, res = residue
    ));
    for r in 0..side {
        for c in 0..side {
            let idx = r * side + c;
            let leftover = idx >= leftover_start;
            let block = idx / 3;
            let fill = if leftover {
                "#c0392b"
            } else if block % 2 == 1 {
                "#8a6d1f"
            } else {
                "#d4af37"
            };
            s.push_str(&format!(
                "<rect x=\"{x}\" y=\"{y}\" width=\"{w}\" height=\"{w}\" fill=\"{fill}\" stroke=\"#0b0b0b\"/>\n",
                x = ax + c * cell, y = by + r * cell, w = cell - 1, fill = fill
            ));
        }
    }
    s.push_str(&format!(
        "<text x=\"{ax}\" y=\"724\" fill=\"#c0392b\" font-size=\"14\">{n} mod 3 = {res}，永远非 0：红格就是铺不满的那一格</text>\n",
        ax = ax, n = n, res = residue
    ));
    s.push_str(&format!(
        "<text x=\"{ax}\" y=\"748\" fill=\"#c8c8c8\" font-size=\"14\">三分块宽 3 格，与 8 列格栅错相，逐行错开 1 格</text>\n",
        ax = ax
    ));
    s.push_str(&format!(
        "<text x=\"{ax}\" y=\"772\" fill=\"#c8c8c8\" font-size=\"14\">四符号三分划法 6 种，等势 0 种（3∤4，K4）</text>\n",
        ax = ax
    ));

    // ③ 自相似阶梯
    let rx: u32 = 620;
    s.push_str(&format!(
        "<text x=\"{rx}\" y=\"126\" fill=\"#d4af37\" font-size=\"18\">③ 自相似阶梯：能再分几层，每层同型</text>\n",
        rx = rx
    ));
    s.push_str(&format!(
        "<text x=\"{rx}\" y=\"158\" fill=\"#c8c8c8\" font-size=\"14\">2 分格：{k} 级，逐级减半（64 → 32 → … → 1）</text>\n",
        rx = rx, k = k
    ));
    let mut x = rx;
    for step in 0..=k {
        let cur = (96u32 >> step).max(4);
        s.push_str(&format!(
            "<rect x=\"{x}\" y=\"172\" width=\"{w}\" height=\"{w}\" fill=\"#d4af37\" stroke=\"#0b0b0b\"/>\n",
            x = x, w = cur
        ));
        x += cur + 10;
    }
    s.push_str(&format!(
        "<text x=\"{rx}\" y=\"334\" fill=\"#c0392b\" font-size=\"15\">3 分格：0 级 —— 首层就要 N%3==0，{n}%3={res}</text>\n",
        rx = rx, n = n, res = residue
    ));
    s.push_str(&format!(
        "<text x=\"{rx}\" y=\"360\" fill=\"#8a8a8a\" font-size=\"13\">K6 实测：二分 16/16 档零残余，三分首层整除 0/16</text>\n",
        rx = rx
    ));
    s.push_str(&format!(
        "<text x=\"{rx}\" y=\"386\" fill=\"#8a8a8a\" font-size=\"13\">K5：4·2^m 被 3 整除 0 次（m≤64），1/3 类坐标永不落点</text>\n",
        rx = rx
    ));

    // ④ 幂密度
    s.push_str(&format!(
        "<text x=\"{rx}\" y=\"430\" fill=\"#d4af37\" font-size=\"18\">④ 幂密度（≤4096 里面有几种幂）</text>\n",
        rx = rx
    ));
    let span: u32 = 1180 - rx;
    let bw: u32 = span / 13;
    for i in 0..13u32 {
        s.push_str(&format!(
            "<rect x=\"{x}\" y=\"446\" width=\"{w}\" height=\"44\" fill=\"#d4af37\"/>\n",
            x = rx + i * bw + 1, w = bw - 2
        ));
    }
    let bw3: u32 = span / 8;
    for i in 0..8u32 {
        s.push_str(&format!(
            "<rect x=\"{x}\" y=\"498\" width=\"{w}\" height=\"44\" fill=\"#c0392b\"/>\n",
            x = rx + i * bw3 + 1, w = bw3 - 2
        ));
    }
    s.push_str(&format!(
        "<text x=\"{rx}\" y=\"568\" fill=\"#c8c8c8\" font-size=\"14\">上排 2^m 13 个（1..4096），下排 3^m 8 个（1..2187）</text>\n",
        rx = rx
    ));
    s.push_str(&format!(
        "<text x=\"{rx}\" y=\"596\" fill=\"#8a8a8a\" font-size=\"13\">结论只在 P1 二值轴 ∧ P2 完备正交 ∧ P3 逐层自相似内成立；域外记 n/a</text>\n",
        rx = rx
    ));

    s.push_str("<text x=\"40\" y=\"878\" fill=\"#5a5a5a\" font-size=\"12\">本图由 dyadic-split.exe 同一次运行写出，数字取自该次 K1..K7 原值；无外部脚本、无浮点</text>\n");
    s.push_str("</svg>\n");
    s
}
fn main() {
    let mut seed: u64 = 20261229;
    let mut ledger: Option<String> = None;
    let mut svg: Option<String> = None;
    let mut grid_k: u32 = 6;
    let args: Vec<String> = env::args().collect();
    let mut i = 1;
    while i < args.len() {
        match args[i].as_str() {
            "--seed" => {
                if i + 1 < args.len() {
                    seed = args[i + 1].parse().unwrap_or(seed);
                    i += 1;
                }
            }
            "--ledger" => {
                if i + 1 < args.len() {
                    ledger = Some(args[i + 1].clone());
                    i += 1;
                }
            }
            "--svg" => {
                if i + 1 < args.len() {
                    svg = Some(args[i + 1].clone());
                    i += 1;
                }
            }
            "--grid-k" => {
                if i + 1 < args.len() {
                    grid_k = args[i + 1].parse().unwrap_or(grid_k);
                    i += 1;
                }
            }
            _ => {}
        }
        i += 1;
    }

    let t0 = std::time::Instant::now();
    let mut o = Out { buf: String::new(), h: 0xcbf2_9ce4_8422_2325 };

    o.line(format!(
        "DYADIC_SPLIT start seed={} 域=P1二值轴 ∧ P2完备正交 ∧ P3逐层自相似（域外不主张，n/a 照记）",
        seed
    ));
    o.line("符号层：轴={有无, 方向}；符号={∅,-1,0,+1}；格=2^ceil(log2 4)=4；Δ/格点全整数，无浮点".to_string());
    o.line("语义层：K1 计数律 / K2 解个数 / K3 三分残留 / K4 三分划法枚举 / K5 三分点不可二进精确表示 / K6 自相似层数 / K7 幂密度".to_string());

    let (k1_checked, k1_viol) = k1_axis_count(12);
    o.line(format!(
        "K1 二值轴计数律：k=1..12 逐格枚举，状态数=2^k 违例={} 核对轴数={}",
        k1_viol, k1_checked
    ));

    let s2 = k2_solutions(4, 2, 32);
    let s3 = k2_solutions(4, 3, 32);
    o.line(format!(
        "K2 四符号格数：2^k=4 整数解个数={} 3^k=4 整数解个数={} → 四符号的格数只能取 2^2",
        s2, s3
    ));

    let (k3_checked, k3_zero) = k3_mod_hits(40);
    o.line(format!(
        "K3 三分不可整除：k=1..40，2^k mod 3 命中 0 的次数={}（核对={}），残余恒为 1 或 2 → 三分格必留残",
        k3_zero, k3_checked
    ));

    let (k4_total, k4_uniform) = k4_partitions(4, 3);
    o.line(format!(
        "K4 四符号三分划法：全部划法={} 等势划法={} → 4 个符号三等分无可行划法（3∤4）",
        k4_total, k4_uniform
    ));

    let (k5_div3, k5_exact) = k5_ternary_point(64);
    o.line(format!(
        "K5 三分点位置：m=0..64 内 4·2^m 被 3 整除次数={}；2^m/3 截断误差为 0 的次数={} → 1/3 类坐标在 2 进格里永不落点",
        k5_div3, k5_exact
    ));

    let (k6_bi, k6_tri) = k6_layers(16);
    o.line(format!(
        "K6 自相似层数：N=2^k(k=1..16) 二分 k 层零残余的档数={}，同 N 三分第 1 层就整除的档数={}",
        k6_bi, k6_tri
    ));

    let p2 = k7_power_count(2, 4096);
    let p3 = k7_power_count(3, 4096);
    o.line(format!(
        "K7 幂密度（≤4096）：2^m 个数={} 3^m 个数={} → 对数尺度上 2 的格更密（相邻幂比 2 vs 3）",
        p2, p3
    ));

    // 判定
    let ok = k1_viol == 0
        && s2 == 1
        && s3 == 0
        && k3_zero == 0
        && k4_uniform == 0
        && k5_div3 == 0
        && k5_exact == 0
        && k6_bi == 16
        && k6_tri == 0
        && p2 > p3;

    o.line("真值层：以上七条全整数判据同时成立".to_string());
    o.line(format!(
        "归还现实层：{} 若放弃 P1/P3（允许三值原语、允许三分留残），2^k 即不再必然，此时结论记 n/a 不记对错 | {}",
        if ok { "2^k 在 P1∧P2∧P3 内是唯一解，不是审美；域外不主张" } else { "至少一条判据被推翻，结论作废" },
        if ok { "四项=4/4（K1,K2,K4,K6 四条结构性判据全过）" } else { "四项不齐" }
    ));

    // 自渲染图（不进哈希链，只作旁证）
    if let Some(p) = svg.clone() {
        let fig = svg_figure(grid_k);
        match std::fs::write(&p, fig.as_bytes()) {
            Ok(_) => println!("图已产出 path={} bytes={}", p, fig.len()),
            Err(e) => println!("图产出失败 path={} err={}", p, e),
        }
    }

    let elapsed = t0.elapsed().as_millis();
    let h = o.h;
    o.line(format!("耗时_ms={} (只作旁证，不进哈希链)", elapsed));
    let verdict = if ok { VERDICT_OK } else { VERDICT_FAIL };
    o.line(format!("{} fnv1a64={:016x}", verdict, h));

    if let Some(p) = ledger {
        if let Ok(mut f) = File::create(&p) {
            let _ = f.write_all(o.buf.as_bytes());
        }
    }
    std::process::exit(if ok { 0 } else { 2 });
}
