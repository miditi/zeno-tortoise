//! O-Forge · 统一外部接口声明（src/ffi.rs）
//!
//! 只有 o-forge 二进制引入本模块（`#[path = "../ffi.rs"] mod ffi;`）。
//! 链接纪律：
//!   - Zig 裁判锤：静态库 `oforge_zig.lib`（comptime 算死矩阵/预算，零运行时外部进程）。
//!   - Haskell 炼金锤：动态库 `oforge_haskell.dll`（内含 OModel + OForgeEngine，单 DLL 单 RTS，
//!     绝不同时链接 `haskell_core.dll` 或 `omodel_haskell.dll`）。
//!   - Idris 守门锤：无 C ABI FFI（Idris2 0.8.0 Chez 后端不支持），不走运行时进程调用；
//!     契约在构建期证明并固化为 Rust 常量断言与凭据串。

use std::os::raw::{c_int, c_longlong, c_uint};

#[link(name = "oforge_zig", kind = "static")]
extern "C" {
    pub fn of_z_contract_ok() -> c_int;
    pub fn of_z_max_steps() -> c_uint;
    pub fn of_z_vocab_slots() -> c_uint;
    pub fn of_z_node_slots() -> c_uint;
    pub fn of_z_matrix_at(idx: c_int) -> c_longlong;
    pub fn of_z_budget_left(t: c_longlong) -> c_longlong;
    pub fn of_z_is_prime(n: c_longlong) -> c_int;
}

#[link(name = "oforge_haskell", kind = "dylib")]
extern "C" {
    pub fn hs_init(argc: *mut c_int, argv: *mut *mut std::os::raw::c_char);
    pub fn hs_exit();

    pub fn om_fe_derive(
        n: c_int,
        m: c_int,
        packed: *const c_longlong,
        qs: c_int,
        qt: c_int,
        out: *mut c_longlong,
    ) -> c_int;

    pub fn om_fe_reconcile(
        sa: c_int,
        va: c_longlong,
        sb: c_int,
        vb: c_longlong,
        out: *mut c_longlong,
    ) -> c_int;

    pub fn om_fe_loss(
        n: c_int,
        packed: *const c_longlong,
        out: *mut c_longlong,
    ) -> c_int;

    pub fn om_fe_z4(
        m: c_int,
        es: *const c_int,
        p: c_int,
        rules: *const c_int,
        cap: c_int,
        out_s: *mut c_int,
        out_r: *mut c_int,
        out_d: *mut c_int,
        out_w1: *mut c_int,
        out_w2: *mut c_int,
        out: *mut c_longlong,
    ) -> c_int;

    pub fn om_fe_meet(a: c_int, b: c_int, out: *mut c_longlong) -> c_int;
}
