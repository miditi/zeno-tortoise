//! O 模型 · Zig 契约与底层确定性判定层（眼睛 / 预算闸 / 纯减法数论闸）
//!
//! 域声明：
//!   1. 编号 0 基；0 号坐标固定为 S0（∅ 起点位 / 空集接口位），不删、不填 0。
//!   2. N1 质数定义域：n < 3 为域外（0、1、2 均拒，返回 -1），与标准数论不同。
//!      n >= 3 时返回 1（质数）或 0（合数——域内真值 0，与域外 -1 分离）。
//!      整除判定只用循环减法，不用乘除与取模。
//!   3. 质数只作候选排序偏好（om_z_prime_pref 返回桶号 0/1），绝不当准入硬过滤。
//!   4. OStatus 格律表与 Idris OModel.meet、Haskell om_hs_meet 同源交叉核验。

const std = @import("std");
const cfg = @import("om_config.zig");

fn checkContract(comptime max_steps: usize, comptime vocab_slots: usize) bool {
    if (max_steps == 0) {
        @compileError("O模型预算违约：max_steps 不能为 0（禁止 0 预算冒充已标定）");
    }
    if (max_steps > 65536) {
        @compileError(std.fmt.comptimePrint(
            "O模型预算违约：max_steps = {d} 超出编译期硬上限 65536",
            .{max_steps},
        ));
    }
    if (vocab_slots < 4 or !std.math.isPowerOfTwo(vocab_slots)) {
        @compileError(std.fmt.comptimePrint(
            "词表结构律违反：槽数 {d} 不是 >=4 的 2^k（须按 2^k 取格，S0 空集位保留）",
            .{vocab_slots},
        ));
    }
    return true;
}

comptime {
    _ = checkContract(cfg.max_steps, cfg.vocab_slots);
    if (cfg.state_slots != 4 or !std.math.isPowerOfTwo(cfg.state_slots)) {
        @compileError("状态格违约：OStatus 必须为 2^2 = 4 格");
    }
    if (cfg.transfer_slots != 4 or !std.math.isPowerOfTwo(cfg.transfer_slots)) {
        @compileError("转移格违约：转移清单必须为 2^2 = 4 种，不新增第五种");
    }
}

/// OStatus meet 格律的 4×4 表（行/列均为 0 基坐标：0=Empty(∅), 1=RealS, 2=Deferred, 3=FailS）
const MEET_TABLE: [16]i8 = .{
    0, 0, 0, 3, // Empty  行
    0, 1, 2, 3, // RealS  行
    0, 2, 2, 3, // Deferred 行
    3, 3, 3, 3, // FailS  行
};

export fn om_z_meet(a: c_int, b: c_int) callconv(.c) c_int {
    if (a < 0 or a > 3 or b < 0 or b > 3) return -1; // 域外码 -1，不冒充合法状态
    const idx: usize = @intCast(a * 4 + b);
    return @intCast(MEET_TABLE[idx]);
}

/// 纯减法整除判定：n 能否被 d 整除（只用减法，不用 % 和 /）
fn subDivides(n: u64, d: u64) bool {
    if (d == 0) return false;
    var r: u64 = n;
    while (r >= d) {
        r -= d;
    }
    return r == 0;
}

/// N1 域纯减法质数判定：n<3 域外返回 -1；n>=3 质数返回 1、合数返回 0
export fn om_z_is_prime(n: c_longlong) callconv(.c) c_int {
    if (n < 3) return -1; // N1 域外：0、1、2 拒（-1 ≠ 合数 0）
    const un: u64 = @intCast(n);
    if (subDivides(un, 2)) return 0; // n>=3 偶数必为合数
    var d: u64 = 3;
    while (d < un) : (d += 2) {
        if (subDivides(un, d)) return 0;
    }
    return 1;
}

/// 质数长度排序偏好桶：质数长度进优先桶 0；非质数或 N1 域外（len<3）进普通桶 1（不拒准入）
export fn om_z_prime_pref(len: usize) callconv(.c) c_int {
    if (len > @as(usize, @intCast(std.math.maxInt(c_longlong)))) return 1;
    const p = om_z_is_prime(@intCast(len));
    if (p == 1) return 0;
    return 1;
}

/// 预算门控：返回 1=可继续落刀（out_rem 写剩余格数）；2=预算恰好耗尽（out_rem 写真 0，须停机收口）；
/// 返回 0=域外越界（不写 out_rem，保留哨兵）；返回 -1=超出编译期硬预算 max_steps（不写 out_rem）
export fn om_z_countdown_gate(t: usize, limit: usize, out_rem: *usize) callconv(.c) c_int {
    if (limit > cfg.max_steps) return -1;
    if (t < limit) {
        out_rem.* = limit - t - 1;
        return 1;
    }
    if (t == limit) {
        out_rem.* = 0; // 只有预算恰好耗尽才写数值 0
        return 2;
    }
    return 0; // t > limit 域外，out_rem 保持调用方原值（不填 0）
}

export fn om_z_max_steps() callconv(.c) usize {
    return cfg.max_steps;
}

export fn om_z_vocab_slots() callconv(.c) usize {
    return cfg.vocab_slots;
}

export fn om_z_contract_ok() callconv(.c) c_int {
    return 1;
}
