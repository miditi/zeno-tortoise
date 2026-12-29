# 芝诺的龟 · 环境激活脚本（只影响当前 PowerShell 会话，不写系统注册表、不改全局 PATH）
# 用法：在本目录下  . .\env.ps1
#
# 集成包原则：四腿编译器与链接器全部在仓库 tools\ 内，机器上不需要另装 rustc / zig / ghc / idris2 / mingw。
# 若 tools\rust 或 tools\mingw 缺失，自动退回外部已装工具链（不静默失败，会打印退回原因）。

$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$env:ZENO_ROOT   = $Root
$env:ZENO_ZIG    = Join-Path $Root 'tools\zig\zig-x86_64-windows-0.17.1\zig.exe'
$env:ZENO_GHC    = Join-Path $Root 'tools\ghc\ghc-9.8.4-x86_64-unknown-mingw32\bin\ghc.exe'
$env:ZENO_IDRIS2 = Join-Path $Root 'tools\idris2\bin\idris2.cmd'

# —— 仓库内置 Rust 腿（优先）；缺失时退回用户级 rustup ——
$rustBin  = Join-Path $Root 'tools\rust\bin'
$mingwBin = Join-Path $Root 'tools\mingw\bin'
if (Test-Path (Join-Path $rustBin 'cargo.exe')) {
    $env:ZENO_CARGO = Join-Path $rustBin 'cargo.exe'
    $env:ZENO_RUSTC = Join-Path $rustBin 'rustc.exe'
} else {
    $env:ZENO_CARGO = Join-Path $env:USERPROFILE '.cargo\bin\cargo.exe'
    $env:ZENO_RUSTC = Join-Path $env:USERPROFILE '.cargo\bin\rustc.exe'
    Write-Host '[env] tools\rust 缺失，退回用户级 rustup（集成包不完整）' -ForegroundColor Yellow
}
$env:ZENO_MINGW = $mingwBin

$extra = @()
if (Test-Path $rustBin)  { $extra += $rustBin }
if (Test-Path $mingwBin) { $extra += $mingwBin }

# —— Lean 4 可选功能模块：本体不进核心包；挂载时（tools\lean、OMODEL_LEAN_ROOT 或同级 O-Platform-Modules\lean4）才接入 ——
$leanModuleRoot = ''
if (Test-Path (Join-Path $Root 'tools\lean\bin\lean.exe')) {
    $leanModuleRoot = Join-Path $Root 'tools\lean'
} elseif ($env:OMODEL_LEAN_ROOT -and (Test-Path (Join-Path $env:OMODEL_LEAN_ROOT 'bin\lean.exe'))) {
    $leanModuleRoot = $env:OMODEL_LEAN_ROOT
} else {
    $siblingLean = Join-Path (Split-Path -Parent $Root) 'O-Platform-Modules\lean4'
    if (Test-Path (Join-Path $siblingLean 'bin\lean.exe')) { $leanModuleRoot = $siblingLean }
}
if ($leanModuleRoot -ne '') {
    $env:ZENO_LEAN_MODULE = $leanModuleRoot
    $env:ZENO_LEAN = Join-Path $leanModuleRoot 'bin\lean.exe'
    $env:ZENO_LAKE = Join-Path $leanModuleRoot 'bin\lake.exe'
    $extra += (Join-Path $leanModuleRoot 'bin')
}
# —— 仓库便携 PowerShell 7 / 7-Zip / objdump（随平台走，不依赖系统另装）——
$pwshDir = Join-Path $Root 'tools\pwsh'
if (Test-Path (Join-Path $pwshDir 'pwsh.exe')) {
    $env:ZENO_PWSH = Join-Path $pwshDir 'pwsh.exe'
    $extra += $pwshDir
}
$zipDir = Join-Path $Root 'tools\7zip'
if (Test-Path (Join-Path $zipDir '7z.exe')) {
    $env:ZENO_7Z = Join-Path $zipDir '7z.exe'
    $extra += $zipDir
}
$objdumpRepo = Join-Path $Root 'tools\mingw\bin\objdump.exe'
if (Test-Path -LiteralPath $objdumpRepo) { $env:ZENO_OBJDUMP = $objdumpRepo }
$extra += @(
  (Join-Path $Root 'tools\zig\zig-x86_64-windows-0.17.1')
  (Join-Path $Root 'tools\ghc\ghc-9.8.4-x86_64-unknown-mingw32\bin')
  (Join-Path $Root 'tools\ghc\ghc-9.8.4-x86_64-unknown-mingw32\mingw\bin')
  (Join-Path $Root 'tools\idris2\bin')
  (Join-Path $Root 'tools\chez\bin\ta6nt')
)
# —— 仓库内置 Git CLI（随平台走；只供 AI/开发工作流，不进入 O-Model 推理核）——
$gitRoot = Join-Path $Root 'tools\git'
if (Test-Path (Join-Path $gitRoot 'cmd\git.exe')) {
    $env:ZENO_GIT = Join-Path $gitRoot 'cmd\git.exe'
    $extra += (Join-Path $gitRoot 'cmd')
    $extra += (Join-Path $gitRoot 'mingw64\bin')
    if (Test-Path (Join-Path $gitRoot 'usr\bin\bash.exe')) {
        $env:ZENO_GIT_BASH = Join-Path $gitRoot 'usr\bin\bash.exe'
        $extra += (Join-Path $gitRoot 'usr\bin')
    }
}
$env:PATH = ($extra -join ';') + ';' + $env:PATH

# 让 cargo / rustc 只认仓库内的家目录，避免摸用户级 rustup 与 registry
$env:CARGO_HOME  = Join-Path $Root 'tools\cargo-home'
$env:RUSTUP_HOME = Join-Path $Root 'tools\rustup-home'
if (-not (Test-Path $env:CARGO_HOME))  { New-Item -ItemType Directory -Force -Path $env:CARGO_HOME  | Out-Null }
if (-not (Test-Path $env:RUSTUP_HOME)) { New-Item -ItemType Directory -Force -Path $env:RUSTUP_HOME | Out-Null }

# Idris2 编译期需要的运行时路径（Chez 后端）
$env:IDRIS2_PREFIX = Join-Path $Root 'tools\idris2'
$env:IDRIS2_CG     = 'chez'
if (-not $env:SCHEME) { $env:SCHEME = (Join-Path $Root 'tools\chez\bin\ta6nt\scheme.exe') }
