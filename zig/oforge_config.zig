// 由 build.rs 根据 model.o 自动生成，人不要手改本文件（改 model.o 即可）
pub const max_steps: usize = 64;
pub const vocab_k: u6 = 4;
pub const vocab_slots: usize = 16;
pub const state_slots: usize = 4;
pub const transfer_slots: usize = 4;
pub const node_slots: usize = 8;
pub const cut_k: usize = 1;
pub const cut_d: usize = 9;
pub const nmax: usize = 9;
pub const matrix_base: i64 = 3;
