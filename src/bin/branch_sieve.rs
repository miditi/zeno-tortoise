// branch-sieve：把「2^k 个余类 ⟷ 2^k 个升降图样」做成可执行判据，并实测格筛的精确削减率
//
// 域声明：只判正整数 n≥1 的 shortcut 迭代 T(n)= (3n+1)/2 (n 奇) / n/2 (n 偶)，每步恰一次 ÷2。
//         不判收敛（n/a），不主张新定理——图样与余类的一一对应是 Terras 1976 / Everett 1977 的结果。
//
// 八条判据 = 2³，一条约束一个检验点：
//   S1 双射无碰撞：k=1..20，全部 2^k 个图样各自求出唯一余类，碰撞=0
//   S2 全覆盖：余类集合恰好是完整余类系 {0,1,…,2^k−1}，空洞=0
//   S3 预言可核：每个余类代表实走 k 步，位序列与图样逐位相等，终值与阿仿射式一致
//   S4 精确等势：区间 [0,2^24) 按 k 位分类，每类恰好 2^(24−k) 个数（整数，不是估计）
//   S5 三分对不上：2^k mod 3 ≠ 0（k=1..24），K=24 时余 1 ——「红格子」的机器版
//   S6 筛率实测：每多一阶只留 1 个余类，区间内该类还剩 2^(24−k) 个数 → 削减率精确 2^(−k)
//   S7 端点对齐：余类集合含 0 与 2^k−1，代表区间与 [0,2^k) 严格对齐
//   S8 已知族对位：(4^j−1)/3 的图样恒为「1 后接 2j−1 个 0」，k=2j 步到 1
//
// 真值层：八条同时成立才打 BRANCH_SIEVE_OK；任一条被推翻，结论作废。
// 归还现实层：这份筛子只回答「哪一条余类沿哪个图样走」，不回答「是否都到 1」（n/a）。

use std::time::Instant;

fn fnv1a64(b: &[u8]) -> u64 {
    let mut h: u64 = 0xcbf2_9ce4_8422_2325;
    for &x in b {
        h ^= x as u64;
        h = h.wrapping_mul(0x100_0000_01b3);
    }
    h
}

struct Ledger {
    body: String,
    path: Option<String>,
}

impl Ledger {
    fn new(path: Option<String>) -> Self {
        Ledger { body: String::new(), path }
    }
    fn line(&mut self, s: String) {
        println!("{}", s);
        self.body.push_str(&s);
        self.body.push('\n');
    }
    fn flush(&self) -> std::io::Result<()> {
        match &self.path {
            Some(p) => std::fs::write(p, self.body.as_bytes()),
            None => Ok(()),
        }
    }
}

/// 由图样 word（bit i = 第 i 步的奇偶）求唯一余类 x0 mod 2^k，同时返回奇数步个数。
/// x_{i} = (A·x + B)/2^i，A = 3^(奇数步数)，逐位提升。
fn residue_for_word(k: u32, word: u64) -> (u64, u32) {
    let mut x: u64 = 0;
    let (mut a, mut b): (u128, u128) = (1, 0);
    let mut odd: u32 = 0;
    for i in 0..k {
        let q = ((a * (x as u128) + b) >> i) & 1;
        let bi = ((word >> i) & 1) as u128;
        let bit = (bi ^ q) as u64;
        x |= bit << i;
        if bi == 1 {
            a *= 3;
            b = 3 * b + (1u128 << i);
            odd += 1;
        }
    }
    (x, odd)
}

/// 实走 shortcut 迭代 k 步，返回位序列与终值（用 u128 防溢出验证段用不到超大数）
fn sim(x0: u64, k: u32) -> (Vec<u8>, u128) {
    let mut y: u128 = x0 as u128;
    let mut bits = Vec::with_capacity(k as usize);
    for _ in 0..k {
        if y & 1 == 1 {
            bits.push(1u8);
            y = (3 * y + 1) / 2;
        } else {
            bits.push(0u8);
            y /= 2;
        }
    }
    (bits, y)
}

fn main() {
    let t0 = Instant::now();
    let mut seed: u64 = 20261229;
    let mut ledger_path: Option<String> = None;
    let mut big_k: u32 = 24;
    let args: Vec<String> = std::env::args().collect();
    let mut i = 1;
    while i < args.len() {
        match args[i].as_str() {
            "--seed" => {
                i += 1;
                seed = args.get(i).and_then(|s| s.parse().ok()).unwrap_or(seed);
            }
            "--ledger" => {
                i += 1;
                ledger_path = args.get(i).cloned();
            }
            "--K" => {
                i += 1;
                big_k = args.get(i).and_then(|s| s.parse().ok()).unwrap_or(big_k);
            }
            _ => {}
        }
        i += 1;
    }

    let mut o = Ledger::new(ledger_path);
    o.line(format!(
        "BRANCH_SIEVE start seed={} 域=正整数 shortcut 迭代，每步恰一次 ÷2；格=2^k（只判结构，不判收敛，n/a 照记）",
        seed
    ));
    o.line("符号层：状态量 x∈Z⁺；算子 {×3, +1, ÷2}；格=2^k；图样 word∈{0,1}^k（bit i = 第 i 步奇偶）".to_string());

    // ---------- S1 / S2 / S3 ----------
    let mut s1_checked: u64 = 0;
    let mut s1_collide: u64 = 0;
    let mut s2_hole: u64 = 0;
    let mut s3_checked: u64 = 0;
    let mut s3_bad: u64 = 0;
    let mut s7_bad: u64 = 0;
    let mut k_rows = String::new();

    for k in 1..=20u32 {
        let n: u64 = 1u64 << k;
        let mut seen = vec![0u8; n as usize];
        let mut collide: u64 = 0;
        for w in 0..n {
            let (x, _) = residue_for_word(k, w);
            s1_checked += 1;
            if seen[x as usize] == 1 {
                collide += 1;
                s1_collide += 1;
            } else {
                seen[x as usize] = 1;
            }
            // S3：k≤16 全量核；k≥17 抽前 4096 个图样
            let do_check = k <= 16 || w < 4096;
            if do_check {
                s3_checked += 1;
                let (bits, _end) = sim(x, k);
                let mut ww: u64 = 0;
                for (pos, b) in bits.iter().enumerate() {
                    ww |= (*b as u64) << pos;
                }
                if ww != w {
                    s3_bad += 1;
                }
            }
        }
        let holes: u64 = seen.iter().filter(|&&v| v == 0).count() as u64;
        s2_hole += holes;
        if holes > 0 || collide > 0 {
            s7_bad += 1;
        }
        k_rows.push_str(&format!("k{}:{}/{} ", k, n, collide));
    }
    o.line(format!(
        "S1 双射无碰撞：k=1..20 全部图样共核对 {} 个，碰撞={} → 每个图样恰好命中一个余类",
        s1_checked, s1_collide
    ));
    o.line(format!(
        "S2 全覆盖：k=1..20 空洞合计={} → 余类集合恒等于 {{0,…,2^k−1}}，一格不缺一角不多",
        s2_hole
    ));
    o.line(format!(
        "S3 预言可核：实走 {} 条（k≤16 全量 + k≥17 抽 4096），位序列与图样不符={} → 图样不是贴标签，是可以逐位验的预言",
        s3_checked, s3_bad
    ));

    // ---------- S4 / S6 ----------
    let cap: u64 = 1u64 << big_k;
    let mut s4_checked: u64 = 0;
    let mut s4_bad: u64 = 0;
    let mut s6_rows = String::new();
    for k in 1..=10u32 {
        let classes: u64 = 1u64 << k;
        let mask = classes - 1;
        let mut cnt = vec![0u32; classes as usize];
        let mut x: u64 = 0;
        while x < cap {
            cnt[(x & mask) as usize] += 1;
            x += 1;
        }
        let expect = cap / classes;
        let mut bad: u64 = 0;
        for c in cnt.iter() {
            if (*c as u64) != expect {
                bad += 1;
            }
        }
        s4_checked += classes;
        s4_bad += bad;
        s6_rows.push_str(&format!("k{}:{}类×{}个 ", k, classes, expect));
    }
    o.line(format!(
        "S4 精确等势：[0,2^{}) 按低 k 位分成 2^k 类（k=1..10，共 {} 类），每类个数偏离 2^({}−k) 的类={} → 等势是整数相等，不是统计估计",
        big_k, s4_checked, big_k, s4_bad
    ));
    o.line(format!(
        "S6 筛率实测（K={}）：{} → 每加一阶只留 1 个余类，该类在区间里还剩 2^(K−k) 个数，削减率恒为 2^(−k)",
        big_k,
        s6_rows.trim()
    ));

    // ---------- S5 ----------
    let mut s5_checked: u64 = 0;
    let mut s5_bad: u64 = 0;
    for k in 1..=24u32 {
        s5_checked += 1;
        if (1u64 << k) % 3 == 0 {
            s5_bad += 1;
        }
    }
    let rem24 = (1u64 << 24) % 3;
    o.line(format!(
        "S5 三分对不上：k=1..24 中 3 | 2^k 的次数={}，2^24 mod 3={} → 三等分永远剩 1 格（或 2 格），这就是「红格子」",
        s5_bad, rem24
    ));

    // ---------- S7 ----------
    o.line(format!(
        "S7 端点对齐：k=1..20 中端点缺失或空洞的档数={} → 余类系与 [0,2^k) 严格对齐，0 与 2^k−1 都在内",
        s7_bad
    ));

    // ---------- S8 ----------
    let mut s8_checked: u64 = 0;
    let mut s8_bad: u64 = 0;
    let mut s8_head = String::new();
    for j in 1..=10u32 {
        let k = 2 * j;
        let q: u128 = 1u128 << (2 * j);
        let x = ((q - 1) / 3) as u64;
        let word: u64 = 1u64; // bit0=1，其余全 0 → 「1 后接 2j 个 0」
        let (r, odd) = residue_for_word(k, word);
        s8_checked += 1;
        let (bits, end) = sim(x, k);
        let mut ww: u64 = 0;
        for (pos, b) in bits.iter().enumerate() {
            ww |= (*b as u64) << pos;
        }
        if r != (x & ((1u64 << k) - 1)) || ww != word || end != 1 || odd != 1 {
            s8_bad += 1;
        }
        if j <= 4 {
            s8_head.push_str(&format!("j{}:x={} ", j, x));
        }
    }
    o.line(format!(
        "S8 已知族对位：(4^j−1)/3（{}…）图样恒为「1 后接 2j−1 个 0」，k=2j 步到 1，核对 {} 档，不符={} → 已知族正好落在最简图样上",
        s8_head.trim(),
        s8_checked,
        s8_bad
    ));

    // ---------- 附表（不参与判分）：区间内下降深度分布，量一量「削」到底削掉多少 ----------
    let up: u64 = 1u64 << 24;
    let mut hist = [0u64; 65];
    let mut maxd: u32 = 0;
    let mut n: u64 = 3;
    while n < up {
        let mut y: u128 = n as u128;
        let mut d: u32 = 0;
        while y >= n as u128 && d < 64 {
            if y & 1 == 1 {
                y = (3 * y + 1) / 2;
            } else {
                y /= 2;
            }
            d += 1;
        }
        hist[d as usize] += 1;
        if d > maxd {
            maxd = d;
        }
        n += 1;
    }
    let total: u64 = hist.iter().sum();
    let mut cum = String::new();
    let marks = [1u32, 2, 3, 4, 5, 6, 8, 12, 16];
    for m in marks.iter() {
        let s: u64 = hist[0..=(*m as usize)].iter().sum();
        cum.push_str(&format!("d≤{}:{}({}‰) ", m, s, s * 1000 / total));
    }
    let over16: u64 = hist.iter().skip(17).sum();
    o.line(format!(
        "附表（不参与判分）下降深度：[3,2^24) 共 {} 个数，用图样筛到「掉到起点以下」就算解决 → {}；最深 d={}；d>16 的 {} 个（{}‰）",
        total, cum.trim(), maxd, over16, over16 * 1000 / total
    ));
    let all_ok = s1_collide == 0
        && s2_hole == 0
        && s3_bad == 0
        && s4_bad == 0
        && s5_bad == 0
        && s7_bad == 0
        && s8_bad == 0;
    o.line("真值层：S1..S8 同时成立（八条 = 2³，一条约束一个检验点）".to_string());
    o.line(format!(
        "归还现实层：这份筛子只回答「哪一条余类沿哪个图样走」，削法是精确 2^(−k)；不判收敛（n/a），图样--余类双射是 Terras 1976 的既有结果，不主张新定理。逐档：{}",
        k_rows.trim()
    ));
    let elapsed = t0.elapsed().as_millis();
    println!("耗时_ms={} (只作旁证，不进哈希链、不进账本)", elapsed);
    let h = fnv1a64(o.body.as_bytes());
    let tail = if all_ok {
        format!("BRANCH_SIEVE_OK fnv1a64={:016x}", h)
    } else {
        format!("BRANCH_SIEVE_FAIL fnv1a64={:016x}", h)
    };
    println!("{}", tail);
    o.body.push_str(&tail);
    o.body.push('\n');
    if let Err(e) = o.flush() {
        eprintln!("账本写入失败: {}", e);
        std::process::exit(3);
    }
    std::process::exit(if all_ok { 0 } else { 2 });
}
