//! 芝诺的龟 · 构建脚本（Rust 侧的「接骨」）
//!
//! 顺序：Zig 编译期契约 -> Haskell 变换层 DLL -> Idris 证明层
//! 任一层失败，cargo build 直接失败。

use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

fn manifest() -> PathBuf {
    PathBuf::from(env::var("CARGO_MANIFEST_DIR").unwrap())
}

/// 找工具：优先环境变量，其次合集内 tools/ 的固定位置，最后退回 PATH 里的命令名
fn find_tool(env_key: &str, rel_candidates: &[&str], bare: &str) -> String {
    if let Ok(v) = env::var(env_key) {
        if !v.trim().is_empty() {
            return v;
        }
    }
    let root = manifest();
    for rel in rel_candidates {
        let p = root.join(rel);
        if p.exists() {
            return p.to_string_lossy().into_owned();
        }
    }
    bare.to_string()
}

fn run_checked(cmd: &mut Command, what: &str) {
    match cmd.output() {
        Ok(out) => {
            if !out.status.success() {
                let stdout = String::from_utf8_lossy(&out.stdout);
                let stderr = String::from_utf8_lossy(&out.stderr);
                if !stdout.trim().is_empty() {
                    eprintln!("{stdout}");
                }
                if !stderr.trim().is_empty() {
                    eprintln!("{stderr}");
                }
                panic!("{what} 失败（exit code {:?}）", out.status.code());
            }
        }
        Err(e) => panic!("{what} 无法启动：{e}"),
    }
}

fn is_newer(src: &Path, target: &Path) -> bool {
    let sm = match fs::metadata(src).and_then(|m| m.modified()) {
        Ok(t) => t,
        Err(_) => return true,
    };
    let tm = match fs::metadata(target).and_then(|m| m.modified()) {
        Ok(t) => t,
        Err(_) => return true,
    };
    sm > tm
}

fn env_flag(key: &str) -> bool {
    env::var(key)
        .map(|v| {
            let v = v.trim().to_ascii_lowercase();
            !(v.is_empty() || v == "0" || v == "false" || v == "no")
        })
        .unwrap_or(false)
}

/// Idris 证明层：门禁 + 见证
///   1) 调 idris2 编 idris/Core.idr（Chez 后端）→ build/idris_core.exe；类型检查不过 = 证明不成立 = 构建失败
///   2) 运行 idris_core.exe void，取回判决字符串作为 ZENO_IDRIS_WITNESS 编译进 Rust
/// 函数签名返回 Result<String, String>：Err 会让 main 里 panic，即硬门禁。
fn gen_idris(root: &Path, build: &Path) -> Result<String, String> {
    let idris2 = find_tool(
        "ZENO_IDRIS2",
        &["tools/idris2/bin/idris2.cmd", "tools/idris2/bin/idris2.exe"],
        "idris2",
    );
    let src = root.join("idris/Core.idr");
    // idris2 0.8.0 + Chez 后端在 Windows 上产出的是 build/idris/exec/idris_core.cmd
    // （批处理包装方案：scheme.exe --program idris_core_app/idris_core.so），不是 .exe
    let exe = build.join("idris/exec/idris_core.cmd");
    if env_flag("ZENO_FORCE_IDRIS") || is_newer(&src, &exe) {
        let work = build.join("idris");
        let mut cmd = Command::new(&idris2);
        cmd.current_dir(root).args([
            "--cg",
            "chez",
            "--source-dir",
            "idris",
            "--build-dir",
            work.to_str().unwrap(),
            "-o",
            "idris_core",
            "idris/Core.idr",
        ]);
        match cmd.output() {
            Ok(out) => {
                if !out.status.success() {
                    let stdout = String::from_utf8_lossy(&out.stdout);
                    let stderr = String::from_utf8_lossy(&out.stderr);
                    return Err(format!(
                        "Idris 2 证明层编译失败（类型检查不过 = 证明不成立，exit {:?}）\n{}\n{}",
                        out.status.code(),
                        stdout,
                        stderr
                    ));
                }
            }
            Err(e) => return Err(format!("无法启动 idris2（{idris2}）：{e}")),
        }
        if !exe.exists() {
            return Err(format!("idris2 没有产出预期产物：{}", exe.display()));
        }
    }
    let out = Command::new(&exe)
        .current_dir(root)
        .output()
        .map_err(|e| format!("无法运行 {}：{e}", exe.display()))?;
    if !out.status.success() {
        return Err(format!(
            "idris_core 退出码 {:?}：{}",
            out.status.code(),
            String::from_utf8_lossy(&out.stderr)
        ));
    }
    let raw = String::from_utf8_lossy(&out.stdout);
    let lines: Vec<&str> = raw.lines().map(|l| l.trim()).filter(|l| !l.is_empty()).collect();
    const EXPECTED: [&str; 17] = [
        "void_not_zero=PROVED",
        "ledger_amount_sum=30",
        "ledger_void_count_separate=2",
        "quadrant_codes=0123",
        "quadrant_4_exists=no",
        "kind_codes=0123",
        "kind_4_exists=no",
        "flip_3_to=numeric",
        "flip_involutive=PROVED",
        "cut_9_1_9=in_domain",
        "cut_9_1_11=out_of_domain_na",
        "cut_9_1_0=out_of_domain_na",
        "cut_11_1_11=in_domain",
        "seam_denominator=na_none",
        "pin_after_flip=inner_fixed_9",
        "pin_flip_twice=PROVED",
        "state_cycle=S1->S2->S3->S4->S1",
    ];
    if lines.as_slice() != EXPECTED.as_slice() {
        return Err(format!(
            "idris_core 自检输出与预期 17 项不一致（证明见证对账失败）：\n实际：{:?}\n预期：{:?}",
            lines, EXPECTED
        ));
    }
    // cargo:rustc-env 按行解析，值内不能含换行；用 ';' 连接为单行见证
    Ok(lines.join(";"))
}

/// 在目录里找内容包含 needle 的 .o 文件（GHC 的 foreign export 存根对象）
fn find_obj_with(needle: &[u8], dir: &Path) -> Option<PathBuf> {
    let mut stack = vec![dir.to_path_buf()];
    while let Some(d) = stack.pop() {
        let rd = fs::read_dir(&d).ok()?;
        for entry in rd.flatten() {
            let p = entry.path();
            if p.is_dir() {
                stack.push(p);
            } else if p.extension().and_then(|s| s.to_str()) == Some("o") {
                if let Ok(bytes) = fs::read(&p) {
                    if bytes.windows(needle.len()).any(|w| w == needle) {
                        return Some(p);
                    }
                }
            }
        }
    }
    None
}

/// O 模型 Idris 证明层（独立模块 OModel.idr，独立构建目录 build/om_idris，不干扰 Core.idr）
fn gen_om_idris(root: &Path, build: &Path) -> Result<String, String> {
    let idris2 = find_tool(
        "ZENO_IDRIS2",
        &["tools/idris2/bin/idris2.cmd", "tools/idris2/bin/idris2.exe"],
        "idris2",
    );
    let src = root.join("idris/OModel.idr");
    let work = build.join("om_idris");
    let exe = work.join("exec/omodel_proof.cmd");
    if env_flag("ZENO_FORCE_OM_IDRIS") || is_newer(&src, &exe) {
        let mut cmd = Command::new(&idris2);
        cmd.current_dir(root).args([
            "--cg",
            "chez",
            "--source-dir",
            "idris",
            "--build-dir",
            work.to_str().unwrap(),
            "-o",
            "omodel_proof",
            "idris/OModel.idr",
        ]);
        match cmd.output() {
            Ok(out) => {
                if !out.status.success() {
                    return Err(format!(
                        "O模型 Idris 证明层编译失败（类型检查不过 = 证明不成立，exit {:?}）\n{}\n{}",
                        out.status.code(),
                        String::from_utf8_lossy(&out.stdout),
                        String::from_utf8_lossy(&out.stderr)
                    ));
                }
            }
            Err(e) => return Err(format!("无法启动 idris2（{idris2}）：{e}")),
        }
        if !exe.exists() {
            return Err(format!("idris2 没有产出预期产物：{}", exe.display()));
        }
    }
    let out = Command::new(&exe)
        .current_dir(root)
        .output()
        .map_err(|e| format!("无法运行 {}：{e}", exe.display()))?;
    if !out.status.success() {
        return Err(format!(
            "omodel_proof 退出码 {:?}：{}",
            out.status.code(),
            String::from_utf8_lossy(&out.stderr)
        ));
    }
    let raw = String::from_utf8_lossy(&out.stdout);
    let lines: Vec<&str> = raw.lines().map(|l| l.trim()).filter(|l| !l.is_empty()).collect();
    const OM_EXPECTED: [&str; 16] = [
        "domain_and_s0=base0_s0_void_at_coord0",
        "tri_codes=0123_no4",
        "void_vs_zero=TVoid_Nothing_TZero_Just0",
        "stance_tag_void=PROVED_not_zero",
        "status_codes=0123_no4",
        "meet_fail_absorbs=PROVED",
        "meet_empty_real=PROVED",
        "meet_deferred_real=PROVED",
        "prefix_sub_len_sample=2_plus_1_eq_3",
        "n1_prime_domain=0_1_2_out_3_in",
        "transfer_codes=0123_no4",
        "flip_level_numeric=to_numeric",
        "phase_codes=0123_black_unreached",
        "engine_slots=4_engines_0_to_3_no4",
        "cut_9_1_9=in_domain",
        "cut_9_1_11=out_of_domain_na",
    ];
    if lines.as_slice() != OM_EXPECTED.as_slice() {
        return Err(format!(
            "OModel.idr 自检输出与预期 16 项（2^4）不一致：\n实际：{:?}\n预期：{:?}",
            lines, OM_EXPECTED
        ));
    }
    Ok(lines.join(";"))
}

fn main() {
    let root = manifest();
    let build = root.join("build");
    fs::create_dir_all(&build).expect("无法创建 build 目录");

    println!("cargo:rerun-if-changed=build.rs");
    println!("cargo:rerun-if-changed=zig/contracts.zig");
    println!("cargo:rerun-if-changed=haskell/src/Lib.hs");
    println!("cargo:rerun-if-changed=idris/Core.idr");
    println!("cargo:rerun-if-changed=zig/omodel.zig");
    println!("cargo:rerun-if-changed=haskell/src/OModel.hs");
    println!("cargo:rerun-if-changed=haskell/src/OConverge.hs");
    println!("cargo:rerun-if-changed=haskell/src/OInfer.hs");
    println!("cargo:rerun-if-changed=idris/OModel.idr");
    println!("cargo:rerun-if-changed=model.o");
    println!("cargo:rerun-if-changed=zig/oforge.zig");
    println!("cargo:rerun-if-changed=haskell/src/OForgeEngine.hs");
    for v in [
        "ZENO_N",
        "ZENO_C",
        "ZENO_T",
        "ZENO_S",
        "ZENO_GHC",
        "ZENO_ZIG",
        "ZENO_IDRIS2",
        "ZENO_FORCE_HASKELL",
        "ZENO_FORCE_IDRIS",
        "OM_MAX_STEPS",
        "OM_VOCAB_K",
        "ZENO_FORCE_OM_HASKELL",
        "ZENO_FORCE_OM_IDRIS",
        "ZENO_FORCE_OFORGE_HASKELL",
    ] {
        println!("cargo:rerun-if-env-changed={v}");
    }

    // ───────────────────────── 1. Zig 契约层（龟的眼睛） ─────────────────────────
    let n: usize = env::var("ZENO_N").unwrap_or_else(|_| "10".into()).parse().expect("ZENO_N 必须是整数");
    let c: usize = env::var("ZENO_C").unwrap_or_else(|_| "2".into()).parse().expect("ZENO_C 必须是整数");
    let t: usize = env::var("ZENO_T").unwrap_or_else(|_| "10".into()).parse().expect("ZENO_T 必须是整数");
    let s: usize = env::var("ZENO_S").unwrap_or_else(|_| "8".into()).parse().expect("ZENO_S 必须是整数");
    fs::write(
        root.join("zig/config.zig"),
        format!(
            "// 由 build.rs 自动生成（每次 cargo build 覆盖），手改无效\n\
             pub const n: usize = {n};\n\
             pub const c: usize = {c};\n\
             pub const t: usize = {t};\n\
             pub const s: usize = {s};\n"
        ),
    )
    .expect("写 zig/config.zig 失败");

    let zig = find_tool(
        "ZENO_ZIG",
        &["tools/zig/zig-x86_64-windows-0.17.1/zig.exe", "tools/zig/zig.exe"],
        "zig",
    );
    let contracts_lib = build.join("contracts.lib");
    let mut zcmd = Command::new(&zig);
    zcmd.current_dir(&root).args([
        "build-lib",
        "zig/contracts.zig",
        "-O",
        "ReleaseSafe",
        &format!("-femit-bin={}", contracts_lib.to_string_lossy()),
    ]);
    run_checked(&mut zcmd, "Zig 契约层编译（停机契约 / 空间预算被违反）");

    // ───────────────────────── 2. Haskell 变换层（龟的神经） ─────────────────────────
    let ghc = find_tool(
        "ZENO_GHC",
        &["tools/ghc/ghc-9.8.4-x86_64-unknown-mingw32/bin/ghc.exe"],
        "ghc",
    );
    // 清旧对象，保证 foreign export 存根重新生成
    let dll = build.join("haskell_core.dll");
    let implib = build.join("libhaskell_core.dll.a");
    let hs_src = root.join("haskell/src/Lib.hs");
    let hs_fresh = dll.exists() && implib.exists() && !is_newer(&hs_src, &dll);
    if !env_flag("ZENO_FORCE_HASKELL") && hs_fresh {
        println!("cargo:warning=Haskell 层：haskell_core.dll 比 Lib.hs 新，跳过 GHC 重编译（ZENO_FORCE_HASKELL=1 可强刷）");
    } else {
        for f in ["haskell/src/Lib.o", "haskell/src/Lib.hi", "haskell/src/Lib_stub.o", "haskell/src/Lib_stub.h"] {
            let _ = fs::remove_file(root.join(f));
        }
        let ghctmp = build.join("ghctmp");
        let _ = fs::remove_dir_all(&ghctmp);
        fs::create_dir_all(&ghctmp).expect("无法创建 build/ghctmp");

        // 第 1 步：-c 编译（-keep-tmp-files 让 GHC 的 foreign export 存根对象落到 ghctmp）
        let mut h1 = Command::new(&ghc);
        h1.current_dir(&root).args([
            "-O2",
            "-c",
            "-keep-tmp-files",
            "-tmpdir",
            ghctmp.to_str().unwrap(),
            "haskell/src/Lib.hs",
            "-outputdir",
            "haskell/src",
        ]);
        run_checked(&mut h1, "GHC 编译 haskell/src/Lib.hs");

        // GHC 9.8.4 (Windows) 一次性 `ghc -shared Lib.hs` 会把 foreign export 存根丢掉，
        // 这里从临时目录把含 conserveEnergyC 的存根对象找出来，显式参与链接。
        let stub = find_obj_with(b"conserveEnergyC", &ghctmp)
            .expect("未找到 GHC 生成的 foreign export 存根对象");
        fs::copy(&stub, root.join("haskell/src/Lib_stub.o")).expect("复制 Lib_stub.o 失败");

        // 第 2 步：链接成 haskell_core.dll + 导入库 libhaskell_core.dll.a
        let mut h2 = Command::new(&ghc);
        h2.current_dir(&root).args([
            "-shared",
            "-o",
            dll.to_str().unwrap(),
            "haskell/src/Lib.o",
            "haskell/src/Lib_stub.o",
            &format!("-optl-Wl,--out-implib,{}", implib.to_string_lossy()),
        ]);
        run_checked(&mut h2, "GHC 链接 haskell_core.dll");
    }

    // DLL 放到可执行文件旁边（Windows 按 exe 所在目录找 DLL）
    let profile = env::var("PROFILE").unwrap_or_else(|_| "debug".into());
    let target_root = match env::var("CARGO_TARGET_DIR") {
        Ok(d) => PathBuf::from(d),
        Err(_) => root.join("target"),
    };
    let exe_dir = target_root.join(&profile);
    fs::create_dir_all(&exe_dir).ok();
    let dll_dst = exe_dir.join("haskell_core.dll");
    fs::copy(&dll, &dll_dst)
        .unwrap_or_else(|e| panic!("复制 haskell_core.dll 到 {} 失败：{e}", dll_dst.display()));

    // ───────────────────────── 3. Idris 证明层（龟的壳） ─────────────────────────
    // 由 build.rs 调用 idris2 做类型检查并生成证明见证；若证明不过，cargo build 失败。
    match gen_idris(&root, &build) {
        Ok(verdict) => println!("cargo:rustc-env=ZENO_IDRIS_WITNESS={verdict}"),
        Err(e) => panic!("Idris 证明层未通过（壳不成立，整只龟不成立）：\n{e}"),
    }

    // ───────────────────────── 4. O 模型层（四语言新主核） ─────────────────────────
    // 4a. Zig 契约（comptime 校验 2^k 槽数、硬预算上限）→ build/omodel_zig.lib
    let om_max_steps: usize = env::var("OM_MAX_STEPS")
        .unwrap_or_else(|_| "64".into())
        .parse()
        .expect("OM_MAX_STEPS 必须是整数");
    let om_vocab_k: u32 = env::var("OM_VOCAB_K")
        .unwrap_or_else(|_| "4".into())
        .parse()
        .expect("OM_VOCAB_K 必须是整数");
    let om_vocab_slots: usize = 2usize
        .checked_pow(om_vocab_k)
        .expect("OM_VOCAB_K 过大（上限 20）");
    assert!(om_vocab_k <= 20, "OM_VOCAB_K 上限 20");
    fs::write(
        root.join("zig/om_config.zig"),
        format!(
            "// 由 build.rs 自动生成（每次 cargo build 覆盖），手改无效\n\
             pub const max_steps: usize = {om_max_steps};\n\
             pub const vocab_k: u6 = {om_vocab_k};\n\
             pub const vocab_slots: usize = {om_vocab_slots};\n\
             pub const state_slots: usize = 4;\n\
             pub const transfer_slots: usize = 4;\n"
        ),
    )
    .expect("写 zig/om_config.zig 失败");
    let om_zig_lib = build.join("omodel_zig.lib");
    let mut ozcmd = Command::new(&zig);
    ozcmd.current_dir(&root).args([
        "build-lib",
        "zig\\omodel.zig",
        "-O",
        "ReleaseSafe",
        &format!("-femit-bin={}", om_zig_lib.to_string_lossy()),
    ]);
    run_checked(&mut ozcmd, "Zig O 模型契约层编译（2^k 槽数或硬预算违约）");

    // 4b. Haskell O 模型纯函数核（独立 DLL omodel_haskell.dll，避免与 haskell_core.dll 两个 RTS 同进程）
    let om_dll = build.join("omodel_haskell.dll");
    let om_implib = build.join("libomodel_haskell.dll.a");
    let om_hs_src = root.join("haskell/src/OModel.hs");
    let om_conv_src = root.join("haskell/src/OConverge.hs");
    let om_inf_src = root.join("haskell/src/OInfer.hs");
    let om_hs_fresh = om_dll.exists() && om_implib.exists()
        && !is_newer(&om_hs_src, &om_dll)
        && !is_newer(&om_conv_src, &om_dll)
        && !is_newer(&om_inf_src, &om_dll);
    if !env_flag("ZENO_FORCE_OM_HASKELL") && om_hs_fresh {
        println!("cargo:warning=O模型 Haskell 层：omodel_haskell.dll 比 OModel.hs/OConverge.hs/OInfer.hs 新，跳过重编译（ZENO_FORCE_OM_HASKELL=1 强刷）");
    } else {
        for f in [
            "haskell/src/OModel.o",
            "haskell/src/OModel.hi",
            "haskell/src/OModel_stub.o",
            "haskell/src/OModel_stub.h",
        ] {
            let _ = fs::remove_file(root.join(f));
        }
        let om_ghctmp = build.join("om_ghctmp");
        let om_conv_obj = build.join("om_conv_obj");
        let om_inf_obj = build.join("o_inf_obj");
        let _ = fs::remove_dir_all(&om_ghctmp);
        let _ = fs::remove_dir_all(&om_conv_obj);
        let _ = fs::remove_dir_all(&om_inf_obj);
        fs::create_dir_all(&om_ghctmp).expect("无法创建 build/om_ghctmp");
        fs::create_dir_all(&om_conv_obj).expect("无法创建 build/om_conv_obj");
        fs::create_dir_all(&om_inf_obj).expect("无法创建 build/o_inf_obj");
        let mut oh1 = Command::new(&ghc);
        oh1.current_dir(&root).args([
            "-O2",
            "-package", "containers",
            "-c",
            "-keep-tmp-files",
            "-tmpdir",
            om_ghctmp.to_str().unwrap(),
            "haskell/src/OModel.hs",
            "-outputdir",
            "haskell/src",
        ]);
        run_checked(&mut oh1, "GHC 编译 haskell/src/OModel.hs");
        let om_stub = find_obj_with(b"om_hs_derive_diff", &om_ghctmp)
            .expect("未找到 OModel.hs 的 foreign export 存根对象");
        fs::copy(&om_stub, root.join("haskell/src/OModel_stub.o")).expect("复制 OModel_stub.o 失败");

        // R2 独立模块 OConverge.hs（不改动 OModel.hs；静态链接 array/containers 进 omodel_haskell.dll）
        fs::copy(root.join("haskell/src/OModel.hi"), om_conv_obj.join("OModel.hi"))
            .expect("复制 OModel.hi 到 om_conv_obj 失败");
        let mut ohc = Command::new(&ghc);
        ohc.current_dir(&root).args([
            "-O2",
            "-package", "containers",
            "-package", "array",
            "-c",
            "-keep-tmp-files",
            "-tmpdir",
            om_ghctmp.to_str().unwrap(),
            "-outputdir",
            om_conv_obj.to_str().unwrap(),
            "haskell/src/OConverge.hs",
        ]);
        run_checked(&mut ohc, "GHC 编译 haskell/src/OConverge.hs（R2 收敛器）");
        let om_conv_stub = find_obj_with(b"om_hs_converge_diff", &om_ghctmp)
            .expect("未找到 OConverge.hs 的 foreign export 存根对象");
        let om_conv_o = om_conv_obj.join("OConverge.o");
        let om_conv_o_str = om_conv_o.to_string_lossy().to_string();
        let om_conv_stub_str = om_conv_stub.to_string_lossy().to_string();

        // R3 独立模块 OInfer.hs（不改动 OModel.hs / OConverge.hs；只依赖 OModel.hi 与 array/containers）
        fs::copy(root.join("haskell/src/OModel.hi"), om_inf_obj.join("OModel.hi"))
            .expect("复制 OModel.hi 到 o_inf_obj 失败");
        let mut ohi = Command::new(&ghc);
        ohi.current_dir(&root).args([
            "-O2",
            "-package", "containers",
            "-package", "array",
            "-c",
            "-keep-tmp-files",
            "-tmpdir",
            om_ghctmp.to_str().unwrap(),
            "-outputdir",
            om_inf_obj.to_str().unwrap(),
            "haskell/src/OInfer.hs",
        ]);
        run_checked(&mut ohi, "GHC 编译 haskell/src/OInfer.hs（R3 批收敛/全域快照/冲突核）");
        let om_inf_stub = find_obj_with(b"om_hs_converge_batch", &om_ghctmp)
            .expect("未找到 OInfer.hs 的 foreign export 存根对象");
        let om_inf_o = om_inf_obj.join("OInfer.o");
        let om_inf_o_str = om_inf_o.to_string_lossy().to_string();
        let om_inf_stub_str = om_inf_stub.to_string_lossy().to_string();

        let mut oh2 = Command::new(&ghc);
        oh2.current_dir(&root).args([
            "-shared",
            "-package", "containers",
            "-package", "array",
            "-o",
            om_dll.to_str().unwrap(),
            "haskell/src/OModel.o",
            "haskell/src/OModel_stub.o",
            om_conv_o_str.as_str(),
            om_conv_stub_str.as_str(),
            om_inf_o_str.as_str(),
            om_inf_stub_str.as_str(),
            &format!("-optl-Wl,--out-implib,{}", om_implib.to_string_lossy()),
        ]);
        run_checked(&mut oh2, "GHC 链接 omodel_haskell.dll（含 R2 OConverge + R3 OInfer 单 DLL 单 RTS）");
    }
    let om_dll_dst = exe_dir.join("omodel_haskell.dll");
    fs::copy(&om_dll, &om_dll_dst)
        .unwrap_or_else(|e| panic!("复制 omodel_haskell.dll 到 {} 失败：{e}", om_dll_dst.display()));

    // 4c. Idris O 模型证明门禁与 16 项见证
    match gen_om_idris(&root, &build) {
        Ok(w) => println!("cargo:rustc-env=OMODEL_IDRIS_WITNESS={w}"),
        Err(e) => panic!("O模型 Idris 证明层未通过（壳不成立，模型不构建）：\n{e}"),
    }

    // ───────────────────────── 4d. O-Forge 四锤归一模型驱动层（唯一人类声明 model.o） ─────────────────────────
    build_forge(&root, &build, &exe_dir, &zig, &ghc);

    // ───────────────────────── 5. 链接搜索路径（各二进制用 #[link] 自声明链接库，互不串链） ─────────────────────────
    println!("cargo:rustc-link-search=native={}", build.display());
}

// ═══════════════════════════════════════════════════════════════════════════════
// O-Forge · 模型驱动代码生成与四锤锻造（人只写 model.o，绝不手碰四语言编译器）
// ═══════════════════════════════════════════════════════════════════════════════

struct ModelSpec {
    budget: i64,
    vocab_k: u32,
    vocab_slots: usize,
    nmax: i64,
    cut_k: i64,
    cut_d: i64,
    slots: usize,
    matrix_base: i64,
    tag: String,
    tag_tri: String,
    ledger_seed: [i64; 4],
    edges: Vec<(i64, i64, i64)>,
    bridge: (i64, i64, i64),
    goals: Vec<(usize, usize)>,
    xfers: Vec<(i32, usize, i64, i64)>,
    rels: Vec<(i32, i32, i32)>,
    rules: Vec<(i32, i32, i32)>,
    side_chain: Vec<(i64, i64, i64)>,
    selfish_pool: i64,
    selfish_reserve: i64,
    selfish_base_cost: i64,
    selfish_step_cost: i64,
}

fn write_if_changed(path: &Path, content: &str) -> std::io::Result<()> {
    if let Ok(old) = fs::read_to_string(path) {
        if old == content {
            return Ok(());
        }
    }
    fs::write(path, content)
}

fn parse_model_o(path: &Path) -> Result<ModelSpec, String> {
    let raw = fs::read_to_string(path).map_err(|e| format!("读取 {} 失败：{e}", path.display()))?;
    let mut budget: Option<i64> = None;
    let mut vocab_k: Option<u32> = None;
    let mut nmax: Option<i64> = None;
    let mut cut: Option<(i64, i64)> = None;
    let mut slots: Option<usize> = None;
    let mut matrix_base: Option<i64> = None;
    let mut maptag: Option<(String, String)> = None;
    let mut ledger_seed: Option<[i64; 4]> = None;
    let mut bridge: Option<(i64, i64, i64)> = None;
    let mut edges: Vec<(i64, i64, i64)> = Vec::new();
    let mut goals: Vec<(usize, usize)> = Vec::new();
    let mut xfers: Vec<(i32, usize, i64, i64)> = Vec::new();
    let mut rels: Vec<(i32, i32, i32)> = Vec::new();
    let mut rules: Vec<(i32, i32, i32)> = Vec::new();
    let mut side_chain: Vec<(i64, i64, i64)> = Vec::new();
    let mut via_raw: Option<(i64, i64, i64, i64, i64)> = None;
    let mut selfish: Option<(i64, i64, i64, i64)> = None;

    let parse_i = |s: &str, ln: usize, what: &str| -> Result<i64, String> {
        s.parse::<i64>().map_err(|_| format!("第 {ln} 行：{what} 必须是离散整数（禁止浮点/非整数），收到 '{s}'"))
    };
    let want_n = |kw: &str, args: &[&str], n: usize, ln: usize| -> Result<(), String> {
        if args.len() != n {
            Err(format!("第 {ln} 行：指令 `{kw}` 需要 {n} 个参数，实收 {} 个", args.len()))
        } else {
            Ok(())
        }
    };

    for (idx, orig_line) in raw.lines().enumerate() {
        let ln = idx + 1;
        let body = orig_line.split('#').next().unwrap_or("").trim();
        if body.is_empty() {
            continue;
        }
        let parts: Vec<&str> = body.split_whitespace().collect();
        let kw = parts[0];
        let args = &parts[1..];
        match kw {
            "budget" => {
                want_n(kw, args, 1, ln)?;
                if budget.is_some() {
                    return Err(format!("第 {ln} 行：budget 重复声明（只能写一次）"));
                }
                let v = parse_i(args[0], ln, "budget")?;
                if !(0..=65_536).contains(&v) {
                    return Err(format!("第 {ln} 行：budget 须在 0..=65536（其中 0 由 Idris 与 Zig 契约双重拒收），收到 {v}"));
                }
                budget = Some(v);
            }
            "vocab_k" => {
                want_n(kw, args, 1, ln)?;
                if vocab_k.is_some() {
                    return Err(format!("第 {ln} 行：vocab_k 重复声明"));
                }
                let v = parse_i(args[0], ln, "vocab_k")?;
                if !(2..=20).contains(&v) {
                    return Err(format!("第 {ln} 行：vocab_k 须在 2..=20（对应槽数 2^k 在 4..=1048576），收到 {v}"));
                }
                vocab_k = Some(v as u32);
            }
            "nmax" => {
                want_n(kw, args, 1, ln)?;
                if nmax.is_some() {
                    return Err(format!("第 {ln} 行：nmax 重复声明"));
                }
                let v = parse_i(args[0], ln, "nmax")?;
                if !(1..=1_000_000).contains(&v) {
                    return Err(format!("第 {ln} 行：nmax 须在 1..=1000000，收到 {v}"));
                }
                nmax = Some(v);
            }
            "cut" => {
                want_n(kw, args, 2, ln)?;
                if cut.is_some() {
                    return Err(format!("第 {ln} 行：cut 重复声明"));
                }
                let k = parse_i(args[0], ln, "cut.k")?;
                let d = parse_i(args[1], ln, "cut.d")?;
                if k < 0 || d < 0 {
                    return Err(format!("第 {ln} 行：cut 的 k、d 不能为负整数（域合法性 1<=d<=nmax 由 Idris LTE 证明）"));
                }
                cut = Some((k, d));
            }
            "slots" => {
                want_n(kw, args, 1, ln)?;
                if slots.is_some() {
                    return Err(format!("第 {ln} 行：slots 重复声明"));
                }
                let v = parse_i(args[0], ln, "slots")?;
                if !(4..=1024).contains(&v) || !(v as usize).is_power_of_two() {
                    return Err(format!("第 {ln} 行：slots 节点格必须取 4=2^2 到 1024=2^10 之间的 2^k（排斥非 2 幂格数），收到 {v}"));
                }
                slots = Some(v as usize);
            }
            "matrix_base" => {
                want_n(kw, args, 1, ln)?;
                if matrix_base.is_some() {
                    return Err(format!("第 {ln} 行：matrix_base 重复声明"));
                }
                let v = parse_i(args[0], ln, "matrix_base")?;
                if !(1..=1_000_000).contains(&v) {
                    return Err(format!("第 {ln} 行：matrix_base 须为正整数 1..=1000000（整数域，禁浮点），收到 {v}"));
                }
                matrix_base = Some(v);
            }
            "maptag" => {
                want_n(kw, args, 2, ln)?;
                if maptag.is_some() {
                    return Err(format!("第 {ln} 行：maptag 重复声明"));
                }
                let tag = args[0];
                let ok_chars = tag.chars().all(|c| c.is_ascii_alphanumeric() || matches!(c, '_' | '-' | '=' | ':' | '@' | '+' | '/'));
                if tag.is_empty() || !ok_chars {
                    return Err(format!("第 {ln} 行：maptag 标签只允许字母数字与 _-=: @+/ 符号（禁引号空格），收到 '{tag}'"));
                }
                let tri = args[1];
                if !matches!(tri, "TVoid" | "TZero" | "TPos" | "TNeg") {
                    return Err(format!("第 {ln} 行：maptag 期望类型必须是 TVoid / TZero / TPos / TNeg 之一，收到 '{tri}'"));
                }
                maptag = Some((tag.to_string(), tri.to_string()));
            }
            "ledger" => {
                want_n(kw, args, 4, ln)?;
                if ledger_seed.is_some() {
                    return Err(format!("第 {ln} 行：ledger 重复声明"));
                }
                let mut s = [0i64; 4];
                for i in 0..4 {
                    let v = parse_i(args[i], ln, "ledger 余额")?;
                    if !(0..=100_000_000).contains(&v) {
                        return Err(format!("第 {ln} 行：ledger 第 {} 项余额须在 0..=100000000，收到 {v}", i + 1));
                    }
                    s[i] = v;
                }
                ledger_seed = Some(s);
            }
            "edge" => {
                want_n(kw, args, 3, ln)?;
                let u = parse_i(args[0], ln, "edge.u")?;
                let v = parse_i(args[1], ln, "edge.v")?;
                let w = parse_i(args[2], ln, "edge.w")?;
                edges.push((u, v, w));
            }
            "bridge" => {
                want_n(kw, args, 3, ln)?;
                if bridge.is_some() {
                    return Err(format!("第 {ln} 行：bridge 重复声明（本工作台主桥为 1 条）"));
                }
                let u = parse_i(args[0], ln, "bridge.u")?;
                let v = parse_i(args[1], ln, "bridge.v")?;
                let w = parse_i(args[2], ln, "bridge.w")?;
                bridge = Some((u, v, w));
            }
            "goal" => {
                want_n(kw, args, 2, ln)?;
                let u = parse_i(args[0], ln, "goal.u")?;
                let v = parse_i(args[1], ln, "goal.v")?;
                if u < 0 || v < 0 {
                    return Err(format!("第 {ln} 行：goal 坐标必须非负，收到 ({u},{v})"));
                }
                goals.push((u as usize, v as usize));
            }
            "xfer" => {
                want_n(kw, args, 4, ln)?;
                let kind = parse_i(args[0], ln, "xfer.kind")?;
                let dst = parse_i(args[1], ln, "xfer.dst")?;
                let amt = parse_i(args[2], ln, "xfer.amt")?;
                let fill = parse_i(args[3], ln, "xfer.fill")?;
                if !(0..=3).contains(&kind) {
                    return Err(format!("第 {ln} 行：拒收第 5 种转移或域外 kind={kind}（四转移为 4=2²，kind 必须 0..3）"));
                }
                if !(0..4).contains(&dst) {
                    return Err(format!("第 {ln} 行：xfer.dst 必须在 0..4，收到 {dst}"));
                }
                if amt < 1 || fill < 0 || fill > amt {
                    return Err(format!("第 {ln} 行：xfer 需满足 amt>=1 且 0<=fill<=amt，收到 amt={amt}, fill={fill}"));
                }
                xfers.push((kind as i32, dst as usize, amt, fill));
            }
            "rel" => {
                want_n(kw, args, 3, ln)?;
                let u = parse_i(args[0], ln, "rel.src")?;
                let r = parse_i(args[1], ln, "rel.r")?;
                let v = parse_i(args[2], ln, "rel.dst")?;
                if !(0..4).contains(&r) || u < 0 || v < 0 {
                    return Err(format!("第 {ln} 行：rel 需满足 src,dst>=0 且阶码 r 在 0..3，收到 ({u},{r},{v})"));
                }
                rels.push((u as i32, r as i32, v as i32));
            }
            "rule" => {
                want_n(kw, args, 3, ln)?;
                let r1 = parse_i(args[0], ln, "rule.r1")?;
                let r2 = parse_i(args[1], ln, "rule.r2")?;
                let rout = parse_i(args[2], ln, "rule.rOut")?;
                if !(0..4).contains(&r1) || !(0..4).contains(&r2) || !(0..4).contains(&rout) {
                    return Err(format!("第 {ln} 行：rule 的阶码必须在 0..3（Z4 四阶），收到 ({r1},{r2},{rout})"));
                }
                rules.push((r1 as i32, r2 as i32, rout as i32));
            }
            "via" => {
                want_n(kw, args, 5, ln)?;
                if via_raw.is_some() {
                    return Err(format!("第 {ln} 行：via 旁证链最多声明一次（不要重复写）"));
                }
                let u = parse_i(args[0], ln, "via.u")?;
                let mid = parse_i(args[1], ln, "via.mid")?;
                let v = parse_i(args[2], ln, "via.v")?;
                let w1 = parse_i(args[3], ln, "via.w1")?;
                let w2 = parse_i(args[4], ln, "via.w2")?;
                via_raw = Some((u, mid, v, w1, w2));
            }
            "selfish" => {
                want_n(kw, args, 4, ln)?;
                if selfish.is_some() {
                    return Err(format!("第 {ln} 行：selfish 重复声明（最多写一次，不写则默认 256 64 2 1）"));
                }
                let p = parse_i(args[0], ln, "selfish.pool")?;
                let r = parse_i(args[1], ln, "selfish.reserve_min")?;
                let b = parse_i(args[2], ln, "selfish.base_cost")?;
                let s = parse_i(args[3], ln, "selfish.step_cost")?;
                if !(1..=1_000_000_000).contains(&p)
                    || r < 0
                    || r > p
                    || !(0..=10_000_000).contains(&b)
                    || !(0..=1_000_000).contains(&s)
                {
                    return Err(format!(
                        "第 {ln} 行：selfish 参数违约：须满足 pool∈1..=1000000000、0<=reserve_min<=pool、base_cost∈0..=10000000、step_cost∈0..=1000000；收到 pool={p}, reserve_min={r}, base_cost={b}, step_cost={s}（自保底线超过资源池拒锻）"
                    ));
                }
                selfish = Some((p, r, b, s));
            }
            other => {
                return Err(format!("第 {ln} 行：未知模型指令 `{other}`（支持 budget/vocab_k/nmax/cut/slots/matrix_base/maptag/ledger/selfish/edge/bridge/via/goal/xfer/rel/rule）"));
            }
        }
    }

    let budget = budget.ok_or("model.o 缺少必需指令 `budget <max_steps>`")?;
    let vocab_k = vocab_k.ok_or("model.o 缺少必需指令 `vocab_k <k>`")?;
    let nmax = nmax.ok_or("model.o 缺少必需指令 `nmax <N>`")?;
    let (cut_k, cut_d) = cut.ok_or("model.o 缺少必需指令 `cut <k> <d>`")?;
    let slots = slots.ok_or("model.o 缺少必需指令 `slots <2^k>`")?;
    let matrix_base = matrix_base.ok_or("model.o 缺少必需指令 `matrix_base <int>`")?;
    let (tag, tag_tri) = maptag.ok_or("model.o 缺少必需指令 `maptag <tag> <Tri>`")?;
    let ledger_seed = ledger_seed.ok_or("model.o 缺少必需指令 `ledger <s0> <s1> <s2> <s3>`")?;
    let bridge = bridge.ok_or("model.o 缺少必需指令 `bridge <u> <v> <w>`")?;

    // 边表域与唯一性检查
    if edges.is_empty() {
        return Err("model.o 至少需要一条 `edge <u> <v> <w>` 初始差值关系".to_string());
    }
    let mut seen_pair: Vec<(i64, i64)> = Vec::new();
    for &(u, v, w) in &edges {
        if u < 0 || v < 0 || u >= slots as i64 || v >= slots as i64 {
            return Err(format!("edge ({u},{v},{w}) 节点编号越界：必须在 0..{}（slots 槽）", slots - 1));
        }
        if u == v {
            return Err(format!("edge ({u},{v},{w}) 禁止自环：差值边必须 u != v"));
        }
        if !(-1_000_000..=1_000_000).contains(&w) {
            return Err(format!("edge ({u},{v},{w}) 势能差 w 超出整数安全刻度 ±1000000"));
        }
        let key = if u < v { (u, v) } else { (v, u) };
        if seen_pair.contains(&key) {
            return Err(format!("edge 节点对 ({},{}) 重复声明（同对边不允许平行重复写，避免绕过双证审计）", key.0, key.1));
        }
        seen_pair.push(key);
    }

    let (bu, bv, bw) = bridge;
    if bu < 0 || bv < 0 || bu >= slots as i64 || bv >= slots as i64 || bu == bv || !(-1_000_000..=1_000_000).contains(&bw) {
        return Err(format!("bridge ({bu},{bv},{bw}) 违约：须满足 0<=u,v<{slots}、u!=v、|w|<=1000000"));
    }

    if goals.is_empty() {
        return Err("model.o 至少需要一条 `goal <u> <v>` 目标坐标对".to_string());
    }
    let mut seen_goal: Vec<(usize, usize)> = Vec::new();
    for &(u, v) in &goals {
        if u >= slots || v >= slots || u == v {
            return Err(format!("goal ({u},{v}) 违约：须满足 0<=u,v<{slots} 且 u != v"));
        }
        if seen_goal.contains(&(u, v)) {
            return Err(format!("goal ({u},{v}) 重复声明"));
        }
        seen_goal.push((u, v));
    }

    if xfers.len() != 4 {
        return Err(format!("model.o 的 xfer 守恒转移必须恰好 4=2² 笔（覆盖 kind=0,1,2,3），实收 {} 笔", xfers.len()));
    }
    for k in 0..4i32 {
        if !xfers.iter().any(|&(kind, _, _, _)| kind == k) {
            return Err(format!("model.o 的 xfer 缺少 kind={k} 类型的转移（4 个 2² 正交类必须各出现一次）"));
        }
    }

    for &(u, _, v) in &rels {
        if u as usize >= slots || v as usize >= slots {
            return Err(format!("rel ({u}, _, {v}) 节点编号超出 slots={slots} 范围"));
        }
    }
    if rules.is_empty() {
        // 未显式写 rule 时默认 Z4 模 4 群乘法：rOut = (r1 + r2) mod 4，共 4×4 = 16 条正交规则
        for r1 in 0..4i32 {
            for r2 in 0..4i32 {
                rules.push((r1, r2, (r1 + r2) % 4));
            }
        }
    }

    // 若写了 via 旁证链，在拿到最终 slots 与 bridge 后统一校验域与一致性
    if let Some((u, mid, v, w1, w2)) = via_raw {
        if u < 0 || mid < 0 || v < 0 || u >= slots as i64 || mid >= slots as i64 || v >= slots as i64 {
            return Err(format!("via 三个节点编号必须在 0..{} 范围内（收到 {u}, {mid}, {v}）", slots - 1));
        }
        if u == mid || mid == v || u == v {
            return Err(format!("via 旁证链的 u、mid、v 必须互不相同（收到 {u}, {mid}, {v}）"));
        }
        if !(-1_000_000..=1_000_000).contains(&w1) || !(-1_000_000..=1_000_000).contains(&w2) {
            return Err(format!("via 的 w1、w2 超出整数安全刻度 ±1000000"));
        }
        if u != bridge.0 || v != bridge.1 {
            return Err(format!("via 旁证链两端 ({u} → {v}) 必须与 bridge ({}, {}) 两端一致", bridge.0, bridge.1));
        }
        side_chain.push((u, mid, w1));
        side_chain.push((mid, v, w2));
    }

    Ok(ModelSpec {
        budget,
        vocab_k,
        vocab_slots: 1usize << vocab_k,
        nmax,
        cut_k,
        cut_d,
        slots,
        matrix_base,
        tag,
        tag_tri,
        ledger_seed,
        edges,
        bridge,
        goals,
        xfers,
        rels,
        rules,
        side_chain,
        selfish_pool: selfish.map_or(256, |x| x.0),
        selfish_reserve: selfish.map_or(64, |x| x.1),
        selfish_base_cost: selfish.map_or(2, |x| x.2),
        selfish_step_cost: selfish.map_or(1, |x| x.3),
    })
}

fn gen_forge_idris(root: &Path, build: &Path, m: &ModelSpec) -> Result<String, String> {
    let idris2 = find_tool(
        "ZENO_IDRIS2",
        &["tools/idris2/bin/idris2.cmd", "tools/idris2/bin/idris2.exe"],
        "idris2",
    );
    let src = root.join("idris/OForgeContract.idr");
    let body = format!(
        "-- 本文件由 build.rs 根据 model.o 自动生成，人不要手改它；改 model.o 后重新 cargo build 即可\n\
         module OForgeContract\n\
         \n\
         import public OModel\n\
         \n\
         %default total\n\
         \n\
         pubBudget : Nat\n\
         pubBudget = {budget}\n\
         \n\
         pubVocabSlots : Nat\n\
         pubVocabSlots = {vocab}\n\
         \n\
         specCut : Cut {nmax}\n\
         specCut = MkCut {ck} {cd}\n\
         \n\
         specMapTagProof : mapTag \"{tag}\" = {tri}\n\
         specMapTagProof = Refl\n\
         \n\
         specMapTagValEq : triVal (mapTag \"{tag}\") = triVal {tri}\n\
         specMapTagValEq = Refl\n\
         \n\
         main : IO ()\n\
         main = do\n\
         \x20 putStrLn (case specCut of\n\
         \x20   MkCut k d => \"contract_cut=proved_\" ++ show k ++ \"_\" ++ show d ++ \"_nmax_{nmax}\")\n\
         \x20 putStrLn (case specMapTagProof of\n\
         \x20   Refl => \"maptag_proof=PROVED\")\n\
         \x20 putStrLn (case isLTE 1 pubBudget of\n\
         \x20   Yes _ => \"budget_min1=PROVED\"\n\
         \x20   No _  => \"budget_min1=FAIL\")\n\
         \x20 putStrLn (case isLTE 4 pubVocabSlots of\n\
         \x20   Yes _ => \"vocab_min4=PROVED\"\n\
         \x20   No _  => \"vocab_min4=FAIL\")\n",
        budget = m.budget,
        vocab = m.vocab_slots,
        nmax = m.nmax,
        ck = m.cut_k,
        cd = m.cut_d,
        tag = m.tag,
        tri = m.tag_tri,
    );
    write_if_changed(&src, &body).map_err(|e| format!("写 {} 失败：{e}", src.display()))?;

    let work = build.join("om_idris");
    fs::create_dir_all(&work).map_err(|e| format!("建目录 {} 失败：{e}", work.display()))?;
    let exe = work.join("exec/oforge_contract.cmd");
    if env_flag("ZENO_FORCE_OM_IDRIS") || is_newer(&src, &exe) || !exe.exists() {
        let mut cmd = Command::new(&idris2);
        cmd.current_dir(root).args([
            "--cg",
            "chez",
            "--source-dir",
            "idris",
            "--build-dir",
            work.to_str().unwrap(),
            "-o",
            "oforge_contract",
            "idris/OForgeContract.idr",
        ]);
        match cmd.output() {
            Ok(out) => {
                if !out.status.success() {
                    return Err(format!(
                        "model.o 触发的 Idris 契约证明失败（类型/不变量守门拒绝，exit {:?}）：\n{}\n{}",
                        out.status.code(),
                        String::from_utf8_lossy(&out.stdout),
                        String::from_utf8_lossy(&out.stderr)
                    ));
                }
            }
            Err(e) => return Err(format!("无法启动 idris2（{idris2}）：{e}")),
        }
        if !exe.exists() {
            return Err(format!("idris2 没有产出预期契约见证：{}", exe.display()));
        }
    }
    let out = Command::new(&exe)
        .current_dir(root)
        .output()
        .map_err(|e| format!("无法运行构建期契约见证 {}：{e}", exe.display()))?;
    if !out.status.success() {
        return Err(format!(
            "oforge_contract 构建期见证执行非零退出 {:?}：{}",
            out.status.code(),
            String::from_utf8_lossy(&out.stderr)
        ));
    }
    let raw = String::from_utf8_lossy(&out.stdout);
    let lines: Vec<String> = raw.lines().map(|l| l.trim().to_string()).filter(|l| !l.is_empty()).collect();
    let expected: Vec<String> = vec![
        format!("contract_cut=proved_{}_{}_nmax_{}", m.cut_k, m.cut_d, m.nmax),
        "maptag_proof=PROVED".to_string(),
        "budget_min1=PROVED".to_string(),
        "vocab_min4=PROVED".to_string(),
    ];
    if lines != expected {
        return Err(format!(
            "OForgeContract 证明凭据与预期 4=2² 项不符：\n实际：{:?}\n预期：{:?}",
            lines, expected
        ));
    }
    Ok(lines.join(";"))
}

fn collect_o_files(dir: &Path) -> Vec<PathBuf> {
    let mut out = Vec::new();
    let mut stack = vec![dir.to_path_buf()];
    while let Some(d) = stack.pop() {
        if let Ok(rd) = fs::read_dir(&d) {
            for entry in rd.flatten() {
                let p = entry.path();
                if p.is_dir() {
                    stack.push(p);
                } else if p.extension().and_then(|s| s.to_str()) == Some("o") {
                    out.push(p);
                }
            }
        }
    }
    out.sort();
    out
}

fn find_forge_stub(dir: &Path) -> Option<PathBuf> {
    let all = collect_o_files(dir);
    // 优先文件名含 stub 且同时含 om_fe_derive 与 om_fe_z4 符号的存根对象
    for p in &all {
        let name = p.file_name().and_then(|s| s.to_str()).unwrap_or("").to_ascii_lowercase();
        if name.contains("stub") {
            if let Ok(bytes) = fs::read(p) {
                if bytes.windows(b"om_fe_derive".len()).any(|w| w == b"om_fe_derive")
                    && bytes.windows(b"om_fe_z4".len()).any(|w| w == b"om_fe_z4")
                {
                    return Some(p.clone());
                }
            }
        }
    }
    // 回退：文件名非 OModel.o 且非 OForgeEngine.o 中含导出符号的 .o
    for p in &all {
        let name = p.file_name().and_then(|s| s.to_str()).unwrap_or("");
        if name == "OModel.o" || name == "OForgeEngine.o" {
            continue;
        }
        if let Ok(bytes) = fs::read(p) {
            if bytes.windows(b"om_fe_derive".len()).any(|w| w == b"om_fe_derive")
                && bytes.windows(b"om_fe_z4".len()).any(|w| w == b"om_fe_z4")
            {
                return Some(p.clone());
            }
        }
    }
    None
}

fn build_forge(root: &Path, build: &Path, exe_dir: &Path, zig: &str, ghc: &str) {
    let model_path = root.join("model.o");
    let m = parse_model_o(&model_path)
        .unwrap_or_else(|e| panic!("model.o 模型声明违约（铁砧在解析层拒锻，请按行号修正 model.o）：\n{e}"));

    // 1) Idris 守门锤：生成类型级证明（Cut / mapTag Refl / 预算正性），构建期跑见证，固化 4=2² 行凭据进 Rust 编译期环境
    let receipt = gen_forge_idris(root, build, &m)
        .unwrap_or_else(|e| panic!("O-Forge Idris 守门层拒锻（模型契约不成立）：\n{e}"));
    println!("cargo:rustc-env=OFORGE_IDRIS_RECEIPT={receipt}");

    // 2) Zig 裁判锤：只生成常量配置文件，编译固定模板 zig/oforge.zig → build/oforge_zig.lib
    let zig_cfg = format!(
        "// 由 build.rs 根据 model.o 自动生成，人不要手改本文件（改 model.o 即可）\n\
         pub const max_steps: usize = {budget};\n\
         pub const vocab_k: u6 = {vk};\n\
         pub const vocab_slots: usize = {vs};\n\
         pub const state_slots: usize = 4;\n\
         pub const transfer_slots: usize = 4;\n\
         pub const node_slots: usize = {ns};\n\
         pub const cut_k: usize = {ck};\n\
         pub const cut_d: usize = {cd};\n\
         pub const nmax: usize = {nmax};\n\
         pub const matrix_base: i64 = {mb};\n",
        budget = m.budget,
        vk = m.vocab_k,
        vs = m.vocab_slots,
        ns = m.slots,
        ck = m.cut_k,
        cd = m.cut_d,
        nmax = m.nmax,
        mb = m.matrix_base,
    );
    write_if_changed(&root.join("zig/oforge_config.zig"), &zig_cfg).expect("写 zig/oforge_config.zig 失败");
    let forge_zig_lib = build.join("oforge_zig.lib");
    let mut fzcmd = Command::new(zig);
    fzcmd.current_dir(root).args([
        "build-lib",
        "zig\\oforge.zig",
        "-O",
        "ReleaseSafe",
        &format!("-femit-bin={}", forge_zig_lib.to_string_lossy()),
    ]);
    run_checked(&mut fzcmd, "O-Forge Zig 裁判层编译（comptime 格数/预算/分母契约违约）");

    // 3) Haskell 炼金锤：独立目录编译 OForgeEngine.hs（import OModel 纯函数），链接成单独一个 oforge_haskell.dll（单 RTS）
    let f_dll = build.join("oforge_haskell.dll");
    let f_implib = build.join("liboforge_haskell.dll.a");
    let f_eng_src = root.join("haskell/src/OForgeEngine.hs");
    let f_om_src = root.join("haskell/src/OModel.hs");
    let f_fresh = f_dll.exists()
        && f_implib.exists()
        && !is_newer(&f_eng_src, &f_dll)
        && !is_newer(&f_om_src, &f_dll);
    if !env_flag("ZENO_FORCE_OFORGE_HASKELL") && f_fresh {
        println!("cargo:warning=O-Forge Haskell 炼金层：oforge_haskell.dll 已是最新，跳过 GHC（ZENO_FORCE_OFORGE_HASKELL=1 可强刷）");
    } else {
        let objdir = build.join("oforge_hs_obj");
        let ghctmp = build.join("oforge_ghctmp");
        let _ = fs::remove_dir_all(&objdir);
        let _ = fs::remove_dir_all(&ghctmp);
        fs::create_dir_all(&objdir).expect("无法创建 build/oforge_hs_obj");
        fs::create_dir_all(&ghctmp).expect("无法创建 build/oforge_ghctmp");

        let mut h1 = Command::new(ghc);
        h1.current_dir(root).args([
            "-O2",
            "-package", "containers",
            "--make",
            "-c",
            "-keep-tmp-files",
            "-tmpdir",
            ghctmp.to_str().unwrap(),
            "-ihaskell/src",
            "-outputdir",
            objdir.to_str().unwrap(),
            "haskell/src/OForgeEngine.hs",
        ]);
        run_checked(&mut h1, "GHC 编译 haskell/src/OForgeEngine.hs（及依赖 OModel.hs 到隔离目录）");

        let stub = find_forge_stub(&ghctmp).expect("未在 oforge_ghctmp 找到 OForgeEngine 的 foreign export 存根对象");
        let mut objs = collect_o_files(&objdir);
        // 防御：确保 stub 不在 objdir 重复出现
        objs.retain(|p| p != &stub);

        let mut h2 = Command::new(ghc);
        h2.current_dir(root).arg("-shared").arg("-package").arg("containers").arg("-o").arg(f_dll.to_str().unwrap());
        for o in &objs {
            h2.arg(o.to_string_lossy().to_string());
        }
        h2.arg(stub.to_string_lossy().to_string())
            .arg(format!("-optl-Wl,--out-implib,{}", f_implib.to_string_lossy()));
        run_checked(&mut h2, "GHC 链接 oforge_haskell.dll（单 DLL 单 RTS）");
    }
    let f_dll_dst = exe_dir.join("oforge_haskell.dll");
    fs::copy(&f_dll, &f_dll_dst).unwrap_or_else(|e| panic!("复制 oforge_haskell.dll 到 {} 失败：{e}", f_dll_dst.display()));

    // 4) Rust 铁砧：生成编译期常量与 const assert 到 OUT_DIR/oforge_model.rs
    let edges_str = m.edges.iter().map(|&(u, v, w)| format!("({u}, {v}, {w})")).collect::<Vec<_>>().join(", ");
    let goals_str = m.goals.iter().map(|&(u, v)| format!("({u}, {v})")).collect::<Vec<_>>().join(", ");
    let xfers_str = m.xfers.iter().map(|&(k, d, a, f)| format!("({k}, {d}, {a}, {f})")).collect::<Vec<_>>().join(", ");
    let rels_str = m.rels.iter().map(|&(u, r, v)| format!("({u}, {r}, {v})")).collect::<Vec<_>>().join(", ");
    let rules_str = m.rules.iter().map(|&(a, b, c)| format!("({a}, {b}, {c})")).collect::<Vec<_>>().join(", ");
    let side_str = m.side_chain.iter().map(|&(u, v, w)| format!("({u}, {v}, {w})")).collect::<Vec<_>>().join(", ");

    let rs_code = format!(
        "// 本文件由 build.rs 根据 model.o 自动生成到 OUT_DIR（人改 model.o，不改这里）\n\
         pub const MODEL_BUDGET: i64 = {budget};\n\
         pub const MODEL_VOCAB_K: u32 = {vk};\n\
         pub const MODEL_VOCAB_SLOTS: usize = {vs};\n\
         pub const MODEL_NMAX: i64 = {nmax};\n\
         pub const MODEL_CUT_K: i64 = {ck};\n\
         pub const MODEL_CUT_D: i64 = {cd};\n\
         pub const MODEL_SLOTS: usize = {ns};\n\
         pub const MODEL_MATRIX_BASE: i64 = {mb};\n\
         pub const MODEL_TAG: &str = \"{tag}\";\n\
         pub const MODEL_TAG_TRI: &str = \"{tri}\";\n\
         pub const MODEL_LEDGER_SEED: [i64; 4] = [{l0}, {l1}, {l2}, {l3}];\n\
         pub const MODEL_EDGES: &[(i64, i64, i64)] = &[{edges}];\n\
         pub const MODEL_BRIDGE: (i64, i64, i64) = ({bu}, {bv}, {bw});\n\
         pub const MODEL_GOALS: &[(usize, usize)] = &[{goals}];\n\
         pub const MODEL_XFERS: &[(i32, usize, i64, i64)] = &[{xfers}];\n\
         pub const MODEL_REL: &[(i32, i32, i32)] = &[{rels}];\n\
         pub const MODEL_RULES: &[(i32, i32, i32)] = &[{rules}];\n\
         pub const MODEL_SIDE_CHAIN: &[(i64, i64, i64)] = &[{side}];\n\
         pub const MODEL_SELFISH_POOL: i64 = {sp};\n\
         pub const MODEL_SELFISH_RESERVE: i64 = {sr};\n\
         pub const MODEL_SELFISH_BASE_COST: i64 = {sb};\n\
         pub const MODEL_SELFISH_STEP_COST: i64 = {ss};\n\
         pub const MODEL_IDRIS_EXPECTED: &str = \"{receipt}\";\n\
         \n\
         // 编译期断言固化（任何一层违约都会令 rustc 编译失败，进不了运行期）\n\
         const _: () = assert!(MODEL_BUDGET >= 1 && MODEL_BUDGET <= 65536);\n\
         const _: () = assert!(MODEL_VOCAB_SLOTS >= 4 && MODEL_VOCAB_SLOTS.is_power_of_two());\n\
         const _: () = assert!(MODEL_SLOTS >= 4 && MODEL_SLOTS.is_power_of_two());\n\
         const _: () = assert!(MODEL_CUT_D >= 1 && MODEL_CUT_D <= MODEL_NMAX);\n\
         const _: () = assert!(MODEL_XFERS.len() == 4);\n\
         const _: () = assert!(MODEL_SELFISH_POOL >= 1 && MODEL_SELFISH_RESERVE >= 0 && MODEL_SELFISH_RESERVE <= MODEL_SELFISH_POOL);\n",
        sp = m.selfish_pool,
        sr = m.selfish_reserve,
        sb = m.selfish_base_cost,
        ss = m.selfish_step_cost,
        budget = m.budget,
        vk = m.vocab_k,
        vs = m.vocab_slots,
        nmax = m.nmax,
        ck = m.cut_k,
        cd = m.cut_d,
        ns = m.slots,
        mb = m.matrix_base,
        tag = m.tag,
        tri = m.tag_tri,
        l0 = m.ledger_seed[0],
        l1 = m.ledger_seed[1],
        l2 = m.ledger_seed[2],
        l3 = m.ledger_seed[3],
        edges = edges_str,
        bu = m.bridge.0,
        bv = m.bridge.1,
        bw = m.bridge.2,
        goals = goals_str,
        xfers = xfers_str,
        rels = rels_str,
        rules = rules_str,
        side = side_str,
        receipt = receipt,
    );
    let out_dir = PathBuf::from(env::var("OUT_DIR").expect("Cargo 未提供 OUT_DIR"));
    write_if_changed(&out_dir.join("oforge_model.rs"), &rs_code).expect("写 OUT_DIR/oforge_model.rs 失败");
}