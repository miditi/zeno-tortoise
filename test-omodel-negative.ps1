# O 模型 · 负例（违约）一键对撞套件
# 主表：8 个编译期负例（2^3）——3 个 Idris 类型证明 + 3 个 Zig comptime 契约 + 2 个 Rust 类型/封装律。
# 另设独立 RUNTIME_GATE 段：1 个运行期词表槽容量域外拒绝（非 panic，exit 2，不进入推演）。
# 安全纪律：任何临时修改都在 finally 中字节级恢复，随后重建默认 release 并实跑 omodel.exe 验证 exit 0。
# 用法：  .\test-omodel-negative.ps1
$ErrorActionPreference = 'Continue'
. "$PSScriptRoot\env.ps1"
Push-Location $PSScriptRoot

$idris2 = $env:ZENO_IDRIS2
$cargo  = $env:ZENO_CARGO
$zig    = $env:ZENO_ZIG
$rustc  = $env:ZENO_RUSTC
if (-not $rustc -or -not (Test-Path -LiteralPath $rustc)) { $rustc = Join-Path $PSScriptRoot 'tools\rust\bin\rustc.exe' }

$results = @()
$allPass = $true
$runtimeGateOk = $false
$restoreBuildOk = $false

function Add-Result($id, $desc, $code, $outText, $pattern) {
    # 编译期负例判据：编译器退出码非 0，且报错文本命中预期诊断关键词（防「改错文件导致的假失败」）
    $codeBad = ($code -ne 0)
    $hitDiag = ($pattern -eq '' -or ($outText -match $pattern))
    $ok = $codeBad -and $hitDiag
    $script:allPass = $script:allPass -and $ok
    $script:results += [pscustomobject]@{
        编号 = $id
        检验项 = $desc
        实际退出码 = $code
        诊断命中 = $(if ($hitDiag) { '是' } else { '否' })
        判定 = $(if ($ok) { 'PASS' } else { 'FAIL' })
    }
    Write-Host "[$id] $(if ($ok) { 'PASS' } else { 'FAIL' }) $desc → exit=$code" -ForegroundColor $(if ($ok) { 'Green' } else { 'Red' })
    $lines = ($outText -split "`r?`n") | Where-Object { $_ -match 'Error|error\[|Mismatch|LTE|covering|违约|违反' } | Select-Object -First 2
    foreach ($l in $lines) { Write-Host "     $l" -ForegroundColor DarkGray }
}

$cfgPath = Join-Path $PSScriptRoot 'zig\om_config.zig'
$cfgBytes = [System.IO.File]::ReadAllBytes($cfgPath)
$negZigDir = Join-Path $PSScriptRoot 'build\om_neg_zig'
$negRsDir  = Join-Path $PSScriptRoot 'build\om_neg_rs'
$tmpIdrFiles = @()

try {
    # ── 3 个 Idris 类型/证明负例（--check，不进生产 build 目录） ──
    $idrisCases = @(
        @{
            id='ONC1'; file='idris\TmpOmNeg1.idr'
            desc='谎证人话标签为数值 0：mapTag "stance=patrol" = TZero'
            pat='Mismatch|Type mismatch|Refl'
            body="module TmpOmNeg1`nimport OModel`n%default total`nbad : mapTag `"stance=patrol`" = TZero`nbad = Refl`n"
        },
        @{
            id='ONC2'; file='idris\TmpOmNeg2.idr'
            desc='N=9 词表域强造 1/11 分母类型项：Cut 9 = MkCut 1 11'
            pat='LTE|implementation|Mismatch'
            body="module TmpOmNeg2`nimport OModel`n%default total`nbad : Cut 9`nbad = MkCut 1 11`n"
        },
        @{
            id='ONC3'; file='idris\TmpOmNeg3.idr'
            desc='OStatus total 匹配漏掉 Deferred 保留接口态（只写 3/4 态）'
            pat='covering|missing|not'
            body="module TmpOmNeg3`nimport OModel`n%default total`nbad : OStatus -> Int`nbad Empty = 0`nbad RealS = 1`nbad FailS = 3`n"
        }
    )
    foreach ($c in $idrisCases) {
        [System.IO.File]::WriteAllText((Join-Path $PSScriptRoot $c.file), $c.body, (New-Object System.Text.UTF8Encoding($false)))
        $tmpIdrFiles += $c.file
        $rel = 'idris/' + (Split-Path $c.file -Leaf)
        $out = & $idris2 --check --source-dir idris --build-dir build\om_neg_check $rel 2>&1 | Out-String
        $code = $LASTEXITCODE
        Add-Result $c.id $c.desc $code $out $c.pat
        Remove-Item -LiteralPath $c.file -Force -ErrorAction SilentlyContinue
    }

    # ── 3 个 Zig comptime 契约负例（字节级备份/恢复 om_config.zig） ──
    $zigCases = @(
        @{
            id='ONZ1'; desc='Zig 契约：max_steps=0（0 预算冒充已标定）'
            cfg="const std = @import(`"std`");`npub const max_steps: usize = 0;`npub const vocab_k: u6 = 4;`npub const vocab_slots: usize = 16;`npub const state_slots: usize = 4;`npub const transfer_slots: usize = 4;`n"
            pat='max_steps 不能为 0|预算违约'
        },
        @{
            id='ONZ2'; desc='Zig 契约：vocab_slots=6（非 2^k 词表格）'
            cfg="const std = @import(`"std`");`npub const max_steps: usize = 64;`npub const vocab_k: u6 = 4;`npub const vocab_slots: usize = 6;`npub const state_slots: usize = 4;`npub const transfer_slots: usize = 4;`n"
            pat='词表结构律违反|不是 >=4 的 2'
        },
        @{
            id='ONZ3'; desc='Zig 契约：transfer_slots=8（破坏 4=2^2 四转移槽律）'
            cfg="const std = @import(`"std`");`npub const max_steps: usize = 64;`npub const vocab_k: u6 = 4;`npub const vocab_slots: usize = 16;`npub const state_slots: usize = 4;`npub const transfer_slots: usize = 8;`n"
            pat='转移格违约|不新增第五种'
        }
    )
    New-Item -ItemType Directory -Path $negZigDir -Force | Out-Null
    foreach ($c in $zigCases) {
        [System.IO.File]::WriteAllBytes($cfgPath, [System.Text.Encoding]::UTF8.GetBytes($c.cfg))
        $emit = Join-Path $negZigDir "$($c.id).lib"
        $out = & $zig build-lib 'zig\omodel.zig' '-O' 'ReleaseSafe' "-femit-bin=$emit" 2>&1 | Out-String
        $code = $LASTEXITCODE
        Add-Result $c.id $c.desc $code $out $c.pat
        [System.IO.File]::WriteAllBytes($cfgPath, $cfgBytes) # 每个子例后立即恢复
    }

    # ── 2 个 Rust 类型/封装律负例（直接调 rustc，不经 cargo） ──
    New-Item -ItemType Directory -Path $negRsDir -Force | Out-Null
    $rsCases = @(
        @{
            id='ONR1'; file='neg_void_sum.rs'
            desc='Rust 类型律：含 ∅(Void) 的 OValue 直接 +1 数值求和'
            pat='E0369'
            body="pub enum OValue { Real(i64), Void }`npub fn bad_sum(x: OValue) -> i64 { x + 1 }`n"
        },
        @{
            id='ONR2'; file='neg_membrane_bypass.rs'
            desc='Rust 封装律：外层/兄弟模块私有写 Membrane.inner 逆拆换芯（M(A)+A=A）'
            pat='E0616|private'
            body="pub mod membrane_layer { pub struct Core { pub edges: Vec<i32> } pub struct Membrane<T> { inner: T } }`npub mod outside { use super::membrane_layer::*; pub fn hack(m: &mut Membrane<Core>) { m.inner = Core { edges: vec![99] }; } }`n"
        }
    )
    foreach ($c in $rsCases) {
        $src = Join-Path $negRsDir $c.file
        [System.IO.File]::WriteAllText($src, $c.body, (New-Object System.Text.UTF8Encoding($false)))
        $out = & $rustc --edition 2021 --crate-type lib $src -o (Join-Path $negRsDir ($c.id + '.rlib')) 2>&1 | Out-String
        $code = $LASTEXITCODE
        Add-Result $c.id $c.desc $code $out $c.pat
    }

    # ── 恢复默认配置（先确保 om_config.zig 已恢复），再单独跑 1 项运行期域外拒绝（不进 2^3 编译期表） ──
    Write-Host "`n[RUNTIME_GATE] 独立运行期域外复核：OM_VOCAB_K=2 → vocab_slots=4=2^2（过 Zig 契约，但 < 12 必需槽），预期 omodel.exe exit 2 干净拒绝..." -ForegroundColor Yellow
    $env:OM_VOCAB_K = '2'
    $null = & $cargo build --release --offline --bin omodel 2>&1
    $bcode = $LASTEXITCODE
    Remove-Item Env:OM_VOCAB_K -ErrorAction SilentlyContinue
    if ($bcode -eq 0) {
        $rout = & "$PSScriptRoot\target\release\omodel.exe" 2>&1 | Out-String
        $rcode = $LASTEXITCODE
        $runtimeGateOk = ($rcode -eq 2 -and $rout -match '词表槽域外拒绝' -and $rout -notmatch 'ACCEPT')
        Write-Host "[RUNTIME_GATE] $(if ($runtimeGateOk) { 'PASS' } else { 'FAIL' })：运行 exit=$rcode，命中 '词表槽域外拒绝'=$(($rout -match '词表槽域外拒绝'))" -ForegroundColor $(if ($runtimeGateOk) { 'Green' } else { 'Red' })
    } else {
        Write-Host "[RUNTIME_GATE] FAIL：预期能编出的 vocab_slots=4 编译失败（exit $bcode）" -ForegroundColor Red
    }
} finally {
    # 无条件恢复所有临时改动与临时文件
    foreach ($f in $tmpIdrFiles) { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue }
    Remove-Item Env:OM_VOCAB_K -ErrorAction SilentlyContinue
    [System.IO.File]::WriteAllBytes($cfgPath, $cfgBytes)
    Remove-Item 'build\om_neg_check', 'build\om_neg_zig', 'build\om_neg_rs' -Recurse -Force -ErrorAction SilentlyContinue

    Write-Host "`n[恢复] 按默认参数重建并运行 omodel.exe 验证恢复正常..." -ForegroundColor Yellow
    $null = & $cargo build --release --offline --bin omodel 2>&1
    $rebuildCode = $LASTEXITCODE
    if ($rebuildCode -eq 0) {
        $null = & "$PSScriptRoot\target\release\omodel.exe" 2>&1
        $runCode = $LASTEXITCODE
        $restoreBuildOk = ($runCode -eq 0)
        Write-Host "[恢复] 默认重建 exit=$rebuildCode，omodel.exe 正向运行 exit=$runCode" -ForegroundColor $(if ($restoreBuildOk) { 'Green' } else { 'Red' })
    } else {
        Write-Host "[恢复] 默认重建失败 exit=$rebuildCode" -ForegroundColor Red
    }
    Pop-Location
}

Write-Host "`n──────── O 模型编译期负例（8=2^3）汇总 ────────"
$results | Format-Table -AutoSize
if ($allPass -and $runtimeGateOk -and $restoreBuildOk) {
    Write-Host "OMODEL NEGATIVE SUITE PASS（8/8 编译期违约全被拒 + 1/1 运行期域外拒绝 + 默认恢复 exit 0）" -ForegroundColor Green
    exit 0
} else {
    Write-Host "OMODEL NEGATIVE SUITE FAIL" -ForegroundColor Red
    exit 1
}
