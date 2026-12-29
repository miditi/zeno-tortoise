//! 芝诺的龟 · 契约层（龟的眼睛）
//! 依据《矩阵空缺与势能差》第一节（2.1–2.4）与附一：Zig 只看预算内有没有停机。
//!
//! comptime 契约（违反则本文件根本无法编译通过）：
//!   1. 停机契约  T <= n^c        （cfg.t 由构建期 ZENO_T 钉死，运行时步数另经 zeno_halt_status 判定）
//!   2. 空间预算  S(n) <= T(n)    （2.4：空间是时间的从属变量，S(n) <= O(T(n))）
//!
//! 时间步是唯一预算轴：T(n) = n^c；B(t) = T(n) - t，每步减 1，只减不增。
//! 域外（t > T(n)）不是 0：zeno_countdown 在域外返回 0（拒绝）且不写 out_b；
//! 只有 t == T(n) 时才返回 1 并写出真 0（预算恰好耗尽）。域外与数值 0 绝不混同。
//!
//! 注：原设计写的是 "n > n^c" 则违约。对 n>=1, c>=1 该不等式恒假（空真契约），
//! 永远触发不了 @compileError。这里把步数 T 显式作为参数传入。
//! cfg 由 build.rs 从环境变量 ZENO_N / ZENO_C / ZENO_T / ZENO_S 生成。

const std = @import("std");
const cfg = @import("config.zig");

fn ipow(comptime base: usize, comptime exp: usize) usize {
    var r: usize = 1;
    var i: usize = 0;
    while (i < exp) : (i += 1) r *= base;
    return r;
}

/// 停机契约：预算内步数不超过 T(n) = n^c
pub fn haltContract(comptime n: usize, comptime c: usize, comptime t: usize) bool {
    const limit = ipow(n, c);
    if (t > limit) {
        @compileError(std.fmt.comptimePrint(
            "停机契约违反：T(n) = {d} > n^c = {d} (n = {d}, c = {d})",
            .{ t, limit, n, c },
        ));
    }
    return true;
}

/// 空间预算：S(n) <= T(n)（空间从属于时间预算）
pub fn spaceBudget(comptime s: usize, comptime t: usize) bool {
    if (s > t) {
        @compileError(std.fmt.comptimePrint(
            "空间预算违反：S(n) = {d} > T(n) = {d}",
            .{ s, t },
        ));
    }
    return true;
}

comptime {
    _ = haltContract(cfg.n, cfg.c, cfg.t);
    _ = spaceBudget(cfg.s, cfg.t);
}

// —— 编译通过 = 契约已判定合格。以下 C ABI 导出供 Rust（真 FFI，静态库 contracts.lib）调用 ——

export fn zeno_contract_ok() callconv(.c) c_int {
    return 1;
}
export fn zeno_contract_n() callconv(.c) usize {
    return cfg.n;
}
export fn zeno_contract_c() callconv(.c) usize {
    return cfg.c;
}
export fn zeno_contract_t() callconv(.c) usize {
    return cfg.t;
}
export fn zeno_contract_s() callconv(.c) usize {
    return cfg.s;
}
export fn zeno_contract_limit() callconv(.c) usize {
    return ipow(cfg.n, cfg.c);
}

/// 唯一预算轴 T(n) = n^c
export fn zeno_budget() callconv(.c) usize {
    return ipow(cfg.n, cfg.c);
}

/// 2.3 时间内部感知 B(t) = T(n) - t，只减不增。
/// 返回 1：t_step 在预算轴定义域 [0, T(n)] 内，out_b 写入 B(t_step)（t_step == T(n) 时为真 0）。
/// 返回 0：t_step > T(n) 为域外，out_b 一个字节都不写（拒绝用 0 冒充域外读数）。
export fn zeno_countdown(t_step: usize, out_b: *usize) callconv(.c) c_int {
    const limit = ipow(cfg.n, cfg.c);
    if (t_step > limit) return 0;
    out_b.* = limit - t_step;
    return 1;
}

/// 2.1 停机交付契约：
///   返回  1：预算内已停机进 q_accept 或 q_reject（预算内交付完成）
///   返回  0：预算耗尽仍未停机，或超预算才停机（交付失败）
///   返回  2：仍在预算内运行（t < T(n)），尚未停机（未交付，继续流动 Φ）
///   返回 -1：参数域外（标志非 0/1，或同时声称 q_accept 与 q_reject）
export fn zeno_halt_status(t_step: usize, in_qaccept: c_int, in_qreject: c_int) callconv(.c) c_int {
    if (in_qaccept < 0 or in_qaccept > 1 or in_qreject < 0 or in_qreject > 1) return -1;
    if (in_qaccept == 1 and in_qreject == 1) return -1;
    const limit = ipow(cfg.n, cfg.c);
    const halted = (in_qaccept == 1 or in_qreject == 1);
    if (halted) {
        return if (t_step <= limit) 1 else 0;
    }
    return if (t_step < limit) 2 else 0;
}
