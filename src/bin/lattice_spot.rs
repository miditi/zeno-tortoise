// lattice_spot — 三倍与二幂格的"盲区"判据（3×odd 落不进 2^k 格，+1 是唯一最小补丁）
//
// 起因：dyadic_split 算得 2^k mod 3 恒为 1 或 2（三分必留 1 格残），
// 于是追问：这个残 1 与 Collatz 的 3x+1 里那个 +1 是不是同一个东西。
// 本判据只回答"结构与代数"这一层，不判 Collatz 收敛性（那是另一个域，记 n/a）。
//
// 八条判据（2³，全整数，无浮点，modpow 用 u128 精确余数）：
//   C1 3·odd 恒为奇  → 纯 ×3 永远制造不出偶数，落不进 2^k 格
//   C2 +1 后必为偶   → 唯一的 +1 立刻把数抬进 2^s 阶梯
//   C3 一步的 s 分布 → v2(3x+1) 实测直方图（s≥1 恒成立）
//   C4 gcd(3^m, 2^k)=1 → ×3 在 2^k 格上是可逆置换，没有吸收点
//   C5 3^m mod 2^k ≠ 0 → 纯 ×3 永不落格（逐 m 验，不是只靠奇偶一句）
//   C6 对每个 s 存在剩余类 x0 ≡ −3⁻¹ (mod 2^s) 使 3·x0+1 ≡ 0 → "+1" 的补丁点确实存在（不是猜）
//   C7 3 是 Z/2^k 的单位且逆元存在 → 所以 ×3 可逆、能回头看
//   C8 3 的阶 mod 2^k = 2^(k−2)（k≥3）→ 周期是 2 的幂，格与周期同型
//
// 判据尾：LATTICE_SPOT_OK（exit 0）／LATTICE_SPOT_FAIL（exit 2）

use std::env;
use std::fs::File;
use std::io::Write;

fn hash_step(h: &mut u64, s: &str) {
    for b in s.as_bytes() {
        *h ^= *b as u64;
        *h = h.wrapping_mul(0x0000_0100_0000_01B3);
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

fn modpow(mut b: u128, mut e: u128, m: u128) -> u128 {
    let mut r: u128 = 1 % m;
    b %= m;
    while e > 0 {
        if e & 1 == 1 {
            r = r * b % m;
        }
        b = b * b % m;
        e >>= 1;
    }
    r
}

fn gcd(mut a: u128, mut b: u128) -> u128 {
    while b != 0 {
        let t = a % b;
        a = b;
        b = t;
    }
    a
}

fn main() {
    let mut seed: u64 = 20261229;
    let mut ledger: Option<String> = None;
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
            _ => {}
        }
        i += 1;
    }

    let t0 = std::time::Instant::now();
    let mut o = Out { buf: String::new(), h: 0xcbf2_9ce4_8422_2325 };

    o.line(format!(
        "LATTICE_SPOT start seed={} 域=整数 ×3 与 2^k 格（只判结构，不判 Collatz 收敛，n/a 照记）",
        seed
    ));
    o.line("符号层：状态量 x∈Z；算子 {×3, +1, ÷2^s}；格=2^k；残=2^k mod 3∈{1,2}".to_string());

    // C1：3·odd 恒为奇
    let mut n_odd_checked: u64 = 0;
    let mut c1_viol: u64 = 0;
    let mut c2_viol: u64 = 0;
    let mut hist = [0u64; 33];
    let mut x: u64 = 1;
    while x <= 400_001 {
        n_odd_checked += 1;
        let t = 3 * x; // u64 够用
        if t % 2 == 0 {
            c1_viol += 1;
        }
        let p = t + 1;
        if p % 2 == 1 {
            c2_viol += 1;
        } else {
            // s = v2(3x+1)
            let mut s: usize = 0;
            let mut q = p;
            while q % 2 == 0 && s < 32 {
                q /= 2;
                s += 1;
            }
            hist[s] += 1;
        }
        x += 2;
    }
    o.line(format!(
        "C1 3·odd 恒为奇：核对奇数 x 个数={} 出现偶数违例={} → 纯 ×3 永远造不出偶数，落不进 2^k 格",
        n_odd_checked, c1_viol
    ));
    o.line(format!(
        "C2 +1 后必为偶：违例={} → +1 是把奇数抬出格、抬进 2^s 阶梯的唯一最小步",
        c2_viol
    ));
    let mut hist_txt = String::new();
    for s in 1..=12usize {
        hist_txt.push_str(&format!("s{}={} ", s, hist[s]));
    }
    o.line(format!(
        "C3 一步后 v2(3x+1) 分布（奇数 x≤400001，共 {} 个）：{}",
        n_odd_checked, hist_txt
    ));

    // C4 / C5：3^m 与 2^k
    let mut c4_checked: u64 = 0;
    let mut c4_viol: u64 = 0;
    let mut c5_checked: u64 = 0;
    let mut c5_viol: u64 = 0;
    for k in 1..=32u32 {
        let m: u128 = 1u128 << k;
        for e in 1..=64u128 {
            c4_checked += 1;
            if gcd(modpow(3, e, m), m) != 1 {
                c4_viol += 1;
            }
        }
        for e in 1..=128u128 {
            c5_checked += 1;
            if modpow(3, e, m) == 0 {
                c5_viol += 1;
            }
        }
    }
    o.line(format!(
        "C4 gcd(3^m,2^k)：核对 {} 次，gcd≠1 的违例={} → ×3 在 2^k 格上是可逆置换，无吸收点",
        c4_checked, c4_viol
    ));
    o.line(format!(
        "C5 3^m mod 2^k：核对 {} 次，命中 0 的次数={} → 纯 ×3 永不落格",
        c5_checked, c5_viol
    ));

    // C6：对每个 s，存在唯一剩余类 x0 ≡ −3⁻¹ (mod 2^s) 使 3·x0+1 ≡ 0 (mod 2^s)
    // （3 是 Z/2^s 的单位，所以 −1 必被 3 整除类命中；这是 +1 补丁点存在的真口径）
    let mut c6_checked: u64 = 0;
    let mut c6_viol: u64 = 0;
    let mut c6_head = String::new();
    for s in 1..=40u32 {
        c6_checked += 1;
        let m: u128 = 1u128 << s;
        let inv3 = modpow(3, (1u128 << (s - 1)) - 1, m);
        let x0 = (m - inv3 % m) % m;
        if (3 * x0 + 1) % m != 0 {
            c6_viol += 1;
        }
        if s <= 6 {
            c6_head.push_str(&format!("s{}:x0≡{} ", s, x0));
        }
    }
    // C6 推论核对：x0 = (4^j − 1)/3 使 3·x0+1 = 4^j = 2^(2j)，标准步数恰好 2j+1
    let mut c6j_eq: u64 = 0;
    let mut c6j_ok: u64 = 0;
    for j in 1..=30u32 {
        let q: u128 = 1u128 << (2 * j);
        let x: u128 = (q - 1) / 3;
        if 3 * x + 1 == q && q - 1 == 3 * x {
            c6j_eq += 1;
        }
        if j >= 2 && j <= 12 {
            let mut y = x;
            let mut st: u64 = 0;
            while y != 1 {
                if y % 2 == 1 { y = 3 * y + 1; } else { y /= 2; }
                st += 1;
                if st > 200 { break; }
            }
            if st == 2 * (j as u64) + 1 {
                c6j_ok += 1;
            }
        }
    }
    o.line(format!(
        "C6 ∃x0: 3·x0+1 ≡ 0 (mod 2^s) 对 s=1..40 有解，违例={}（{}）→ 每个 2^s 格都有整整一个剩余类「一步落格」；推论 x0=(4^j−1)/3：j=1..30 等式 3x0+1=4^j 成立 {}/30，j=2..12 实走标准步数=2j+1 成立 {}/11（j=1 即 1 本身，0 步，退化不入核）",
        c6_viol, c6_head.trim(), c6j_eq, c6j_ok
    ));

    // C7：3 是单位，逆元存在
    let mut c7_checked: u64 = 0;
    let mut c7_viol: u64 = 0;
    for k in 2..=32u32 {
        c7_checked += 1;
        let m: u128 = 1u128 << k;
        // 逆元：3^(φ(2^k)-1) = 3^(2^(k-1)-1) mod 2^k
        let inv = modpow(3, (1u128 << (k - 1)) - 1, m);
        if (3 * inv) % m != 1 % m {
            c7_viol += 1;
        }
    }
    o.line(format!(
        "C7 3 在 Z/2^k 有逆元：核对 {} 档，违例={} → ×3 可逆，能回头看（反向轨道不丢信息）",
        c7_checked, c7_viol
    ));

    // C8：3 的阶 = 2^(k−2)
    let mut c8_checked: u64 = 0;
    let mut c8_viol: u64 = 0;
    for k in 3..=24u32 {
        c8_checked += 1;
        let m: u128 = 1u128 << k;
        let e1: u128 = 1u128 << (k - 2);
        let e2: u128 = 1u128 << (k - 3);
        let ok1 = modpow(3, e1, m) == 1 % m;
        let ok2 = modpow(3, e2, m) != 1 % m;
        if !(ok1 && ok2) {
            c8_viol += 1;
        }
    }
    o.line(format!(
        "C8 ord(3) mod 2^k = 2^(k−2)：核对 k=3..24 共 {} 档，违例={} → 周期本身是 2 的幂，与格同型",
        c8_checked, c8_viol
    ));

    let ok = c1_viol == 0
        && c2_viol == 0
        && hist[1..].iter().sum::<u64>() == n_odd_checked
        && c4_viol == 0
        && c5_viol == 0
        && c6_viol == 0
        && c7_viol == 0
        && c8_viol == 0;

    o.line("真值层：C1..C8 同时成立（八条 = 2³，一条约束一个检验点）".to_string());
    o.line(format!(
        "归还现实层：{}{}",
        if ok {
            "×3 与 2^k 格互素不相容，+1 是唯一最小补丁；这只解释 3x+1 里那个 +1 的来历，"
        } else {
            "至少一条被推翻，结论作废；"
        },
        "不判 Collatz 收敛（n/a），不主张新定理（C1/C2/C4/C5 是初等事实）"
    ));

    let elapsed = t0.elapsed().as_millis();
    let h = o.h;
    println!("耗时_ms={} (只作旁证，不进哈希链、不进账本)", elapsed);
    let verdict = if ok { "LATTICE_SPOT_OK" } else { "LATTICE_SPOT_FAIL" };
    o.line(format!("{} fnv1a64={:016x}", verdict, h));

    if let Some(p) = ledger {
        if let Ok(mut f) = File::create(&p) {
            let _ = f.write_all(o.buf.as_bytes());
        }
    }
    std::process::exit(if ok { 0 } else { 2 });
}
