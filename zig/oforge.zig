//! O-Forge · Zig 裁判锤（The Referee）· 独立静态库 oforge_zig.lib
//!
//! 定位：编译期把预算、2^k 格数、分母域、2×2 势能矩阵全部算死；运行时只读常量、零外部进程。
//! 域声明：
//!   1. N1 减法质数域 n < 3 为域外（返回 -1，0/1/2 均非质数），与标准数论不同。
//!   2. 预算读数：0 <= t <= max_steps 时返回 max_steps - t（t = max_steps 返回真 0）；
//!      t < 0 或 t > max_steps 属域外返回 -1（n/a），真 0 与域外严格分离。

const std = @import("std");
const cfg = @import("oforge_config.zig");

comptime {
    if (cfg.max_steps == 0 or cfg.max_steps > 65536) {
        @compileError("O-Forge 预算契约违约：max_steps 必须在 1..=65536");
    }
    if (cfg.vocab_slots < 4 or !std.math.isPowerOfTwo(cfg.vocab_slots)) {
        @compileError("O-Forge 词表格违约：vocab_slots 必须为 >=4 的 2^k");
    }
    if (cfg.node_slots < 4 or !std.math.isPowerOfTwo(cfg.node_slots)) {
        @compileError("O-Forge 节点格违约：node_slots 必须为 >=4 的 2^k");
    }
    if (cfg.state_slots != 4 or cfg.transfer_slots != 4) {
        @compileError("O-Forge 四格违约：状态与转移槽必须为 4=2^2");
    }
    if (cfg.cut_d < 1 or cfg.cut_d > cfg.nmax) {
        @compileError("O-Forge 分母域违约：必须 1 <= cut_d <= nmax");
    }
    if (cfg.matrix_base < 1 or cfg.matrix_base > 1_000_000) {
        @compileError("O-Forge 矩阵基数违约：matrix_base 必须在 1..=1000000（整数域）");
    }
}

/// comptime 算死的 2×2（2^2）整数势能矩阵，运行时零计算。
const MATRIX: [4]i64 = blk: {
    var m: [4]i64 = undefined;
    for (0..2) |i| {
        for (0..2) |j| {
            m[i * 2 + j] = cfg.matrix_base * @as(i64, @intCast(i + j + 1));
        }
    }
    break :blk m;
};

export fn of_z_contract_ok() callconv(.c) c_int {
    return 1;
}

export fn of_z_max_steps() callconv(.c) u32 {
    return @intCast(cfg.max_steps);
}

export fn of_z_vocab_slots() callconv(.c) u32 {
    return @intCast(cfg.vocab_slots);
}

export fn of_z_node_slots() callconv(.c) u32 {
    return @intCast(cfg.node_slots);
}

/// 读取 comptime 矩阵元素（0..3 合法；越界返回域外码 -1）
export fn of_z_matrix_at(idx: c_int) callconv(.c) i64 {
    if (idx < 0 or idx >= 4) return -1;
    return MATRIX[@intCast(idx)];
}

/// 预算剩余 B(t)：真 0 与域外 -1 分离
export fn of_z_budget_left(t: i64) callconv(.c) i64 {
    if (t < 0 or t > @as(i64, @intCast(cfg.max_steps))) return -1;
    return @as(i64, @intCast(cfg.max_steps)) - t;
}

/// 纯减法整除判定（只用循环减法，不用乘除取模）
fn subDivides(n: u64, d: u64) bool {
    if (d == 0) return false;
    var r: u64 = n;
    while (r >= d) {
        r -= d;
    }
    return r == 0;
}

/// N1 域纯减法质数判定：n < 3 返回 -1（域外）；质数返回 1，合数返回 0。
export fn of_z_is_prime(n: i64) callconv(.c) c_int {
    if (n < 3) return -1;
    const u: u64 = @intCast(n);
    var d: u64 = 2;
    while (d < u) : (d += 1) {
        if (subDivides(u, d)) return 0;
    }
    return 1;
}
