# O-Forge 专项检验脚本（模型驱动四锤归一的总外部裁判）：
#   1. 编译期拒锻 4 = 2² 正交负例（Idris LTE 分母域 / Idris mapTag Refl / budget=0 契约墙 / 离散整数域禁浮点）
#   2. 结构补充拒例 2 项（slots 非 2^k 编译拒；vocab_k=3 得 8 槽通过 Zig 2^k 编译却在运行期 exit=2 被拒）
#   3. 模型驱动正例：只改 model.o 三个参数（不改任何 .idr/.zig/.hs/.rs 源文件），重跑 cargo build 自动四语联动并 exit 0
#   4. 隔离运行实测：把 o-forge.exe + oforge_haskell.dll 拷进空目录、PATH 只留 System32（剥光四语言编译器），
#      batch 与一整段 REPL（含孤证/冲突⊥/旁证落桥/闭包 Deferred/守恒账/N1 域）全部跑通且 exit 0
#   5. 全程字节级备份 model.o：每个用例独立从原始字节改起，finally 兜底恢复 + 重编正向 exe 并复跑 exit 0，SHA256 核验。
[CmdletBinding()]
param()

$ErrorActionPreference = 'Continue'
. "$PSScriptRoot\env.ps1"
Push-Location $PSScriptRoot

$modelPath = Join-Path $PSScriptRoot 'model.o'
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$origBytes = [System.IO.File]::ReadAllBytes($modelPath)
$origHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $modelPath).Hash
$origText = $utf8NoBom.GetString($origBytes)

$passCount = 0
$failCount = 0
$results = New-Object System.Collections.Generic.List[string]
$dirtyModel = $false

function Record($name, $ok, $detail) {
    if ($ok) {
        $script:passCount++
        $script:results.Add("PASS $name")
        Write-Host "  [PASS] $name —— $detail" -ForegroundColor Green
    } else {
        $script:failCount++
        $script:results.Add("FAIL $name")
        Write-Host "  [FAIL] $name —— $detail" -ForegroundColor Red
    }
}

function Write-ModelText([string]$txt) {
    [System.IO.File]::WriteAllText($script:modelPath, $txt, $script:utf8NoBom)
    $script:dirtyModel = $true
}

function Reset-ModelFromOriginal() {
    [System.IO.File]::WriteAllBytes($script:modelPath, $script:origBytes)
}

function Invoke-ForgeBuild {
    # 合并 stdout/stderr 捕获全文，同时返回 exit code；不依赖管道末端退出码猜测
    $outFile = Join-Path $env:TEMP "oforge_test_build_$PID.log"
    if (Test-Path $outFile) { Remove-Item $outFile -Force }
    & $env:ZENO_CARGO build --release --offline --bin o-forge *> $outFile
    $code = $LASTEXITCODE
    $text = Get-Content $outFile -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
    if (-not $text) { $text = '' }
    Remove-Item $outFile -Force -ErrorAction SilentlyContinue
    return @{ Code = $code; Text = $text }
}

function Set-SingleLine([string]$text, [string]$pattern, [string]$replacement, [string]$caseName) {
    $lines = $text -split "`n"
    $hit = $false
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match $pattern) {
            $lines[$i] = $lines[$i] -replace $pattern, $replacement
            $hit = $true
        }
    }
    if (-not $hit) { throw "用例 $caseName 未在 model.o 找到匹配行模式：$pattern" }
    return ($lines -join "`n")
}

try {
    Write-Host "═══ O-FORGE 专项检验启动（model.o SHA256 = $origHash）═══" -ForegroundColor Cyan

    # ── 0. 先恢复干净基线并确认正向可编译可运行 ──
    Reset-ModelFromOriginal
    $script:dirtyModel = $true
    $base = Invoke-ForgeBuild
    if ($base.Code -ne 0) {
        Record 'BASE_build' $false "基线构建失败 exit=$($base.Code)"
        throw "基线构建失败，终止后续负例"
    }
    $script:dirtyModel = $false
    $baseRun = & "$PSScriptRoot\target\release\o-forge.exe" 2>&1 | Out-String
    $baseRunCode = $LASTEXITCODE
    Record 'BASE_positive_16_green' ($baseRunCode -eq 0 -and $baseRun.Contains('绿 = 16，红 = 0') -and $baseRun.Contains('exit code = 0')) "正向 o-forge.exe exit=$baseRunCode"

    # ── 1. 编译期拒锻 4 = 2² 正交负例（每个从原始字节改起） ──
    $compileCases = @(
        @{
            Id = 'FN1_idris_cut_LTE_domain'
            Edit = { param($t) Set-SingleLine $t '^cut 1 9\b' 'cut 1 11' 'FN1' }
            Needle = 'LTE'
            Why = 'cut 1 11 超出 nmax=9：Idris MkCut 的 LTE 11 9 证明无解，编译期拒绝'
        },
        @{
            Id = 'FN2_idris_maptag_Refl_mismatch'
            Edit = { param($t) Set-SingleLine $t '^maptag stance=patrol TVoid' 'maptag stance=patrol TZero' 'FN2' }
            Needle = 'Mismatch between: TZero and TVoid'
            Why = 'stance=patrol 实际映射 TVoid，硬写期望 TZero：Idris Refl 类型不匹配拒建'
        },
        @{
            Id = 'FN3_budget_zero_contract_wall'
            Edit = { param($t) Set-SingleLine $t '^budget 64\b' 'budget 0' 'FN3' }
            Needle = 'budget_min1'
            Why = 'budget 0：Idris isLTE 1 0 判 budget_min1=FAIL，构建期凭据核验硬门拒建（Zig max_steps comptime 亦备第二墙）'
        },
        @{
            Id = 'FN4_no_float_in_potential'
            Edit = { param($t) Set-SingleLine $t '^edge 0 1 3\b' 'edge 0 1 3.5' 'FN4' }
            Needle = '禁止浮点'
            Why = '差值势能写浮点 3.5：离散整数解析门拒收浮点（非概率离散整数域）'
        }
    )
    foreach ($c in $compileCases) {
        Reset-ModelFromOriginal
        $script:dirtyModel = $true
        $mutated = (& $c.Edit $origText)
        Write-ModelText $mutated
        $r = Invoke-ForgeBuild
        $matched = ($r.Code -ne 0) -and ($r.Text -match [regex]::Escape($c.Needle))
        $snippet = ''
        $mline = ($r.Text -split "`n" | Where-Object { $_ -match [regex]::Escape($c.Needle) } | Select-Object -First 1)
        if ($mline) { $snippet = $mline.Trim(); if ($snippet.Length -gt 120) { $snippet = $snippet.Substring(0, 120) } }
        Record $c.Id $matched ("exit={0}（预期非 0），命中[{1}]：`"{2}`" —— {3}" -f $r.Code, $c.Needle, $snippet, $c.Why)
    }

    # ── 2. 结构补充拒例 2 项 ──
    Reset-ModelFromOriginal
    $script:dirtyModel = $true
    Write-ModelText (Set-SingleLine $origText '^slots 8\b' 'slots 6' 'S1')
    $s1 = Invoke-ForgeBuild
    Record 'S1_slots_non_2k_rejected' (($s1.Code -ne 0) -and ($s1.Text -match [regex]::Escape('2^k'))) "slots 6（非 2^k 格数）被铁砧拒锻，exit=$($s1.Code)"

    Reset-ModelFromOriginal
    $script:dirtyModel = $true
    Write-ModelText (Set-SingleLine $origText '^vocab_k 4\b' 'vocab_k 3' 'S2')
    $s2 = Invoke-ForgeBuild
    if ($s2.Code -eq 0) {
        $s2out = & "$PSScriptRoot\target\release\o-forge.exe" 2>&1 | Out-String
        $s2code = $LASTEXITCODE
        Record 'S2_runtime_vocab_lt12_exit2' ($s2code -eq 2 -and $s2out.Contains('运行期词表槽域外')) "vocab_k=3 → vocab_slots=8 通过 Zig 2^k>=4 编译（build exit=0），但运行期 <12 槽门干净 exit=$s2code（非 panic）"
    } else {
        Record 'S2_runtime_vocab_lt12_exit2' $false "vocab_k=3 本应在编译期放行（Zig 只查 2^k>=4），却构建失败 exit=$($s2.Code)"
    }

    # ── 3. 模型驱动正例：只改 model.o，不改任何四语言源码，重跑 cargo build 自动四语联动 ──
    Reset-ModelFromOriginal
    $script:dirtyModel = $true
    $m3 = $origText
    $m3 = Set-SingleLine $m3 '^matrix_base 3\b' 'matrix_base 7' 'P1'
    $m3 = Set-SingleLine $m3 '^budget 64\b' 'budget 96' 'P1'
    $m3 = Set-SingleLine $m3 '^cut 1 9\b' 'cut 2 8' 'P1'
    Write-ModelText $m3
    $p1 = Invoke-ForgeBuild
    $p1code = -1
    $p1out = ''
    if ($p1.Code -eq 0) {
        $p1out = & "$PSScriptRoot\target\release\o-forge.exe" 2>&1 | Out-String
        $p1code = $LASTEXITCODE
    }
    $p1ok = ($p1.Code -eq 0) -and ($p1code -eq 0) -and $p1out.Contains('[7, 14, 14, 21]') -and $p1out.Contains('2/8 ≤ N=9') -and $p1out.Contains('budget=96')
    Record 'P1_model_o_single_edit_drives_all_4_langs' $p1ok "只改 model.o（matrix_base→7、budget→96、cut→2 8）零改四语言源码：build exit=$($p1.Code)、run exit=$p1code、Zig 矩阵变 [7,14,14,21]、Idris 重证 2/8≤N=9、预算变 96 全部联动生效"

    # ── 4. 恢复正向字节并重编，随后做隔离运行实测 ──
    Reset-ModelFromOriginal
    $script:dirtyModel = $true
    $recBuild = Invoke-ForgeBuild
    $script:dirtyModel = $false
    $recRun = & "$PSScriptRoot\target\release\o-forge.exe" 2>&1 | Out-String
    $recRunCode = $LASTEXITCODE
    $recHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $modelPath).Hash
    Record 'RESTORE_byte_exact_and_positive_exit0' (($recHash -eq $origHash) -and ($recBuild.Code -eq 0) -and ($recRunCode -eq 0)) "model.o 恢复后 SHA256 与原始一致，重编后正向运行 exit=$recRunCode（台账 16 绿）"

    # 隔离环境：只拷 exe + oforge_haskell.dll，PATH 只留 C:\Windows\System32
    $iso = Join-Path $env:TEMP "oforge_iso_test_$PID"
    if (Test-Path -LiteralPath $iso) { Remove-Item -LiteralPath $iso -Recurse -Force }
    New-Item -ItemType Directory -Path $iso | Out-Null
    try {
        Copy-Item -LiteralPath "$PSScriptRoot\target\release\o-forge.exe" -Destination $iso
        Copy-Item -LiteralPath "$PSScriptRoot\target\release\oforge_haskell.dll" -Destination $iso
        $savedPath = $env:PATH
        $env:PATH = 'C:\Windows\System32'
        Push-Location $iso
        try {
            $isoBatch = & "$iso\o-forge.exe" 2>&1 | Out-String
            $isoBatchCode = $LASTEXITCODE
            $replIn = @(
                'chain clear',
                'bridge 1 2 4',
                'reset',
                'bridge 1 2 99',
                'bridge 1 2 4',
                'ask 0 2',
                'ask 0 3',
                'close 1',
                'matrix',
                'prime 2',
                'xfer 4 0 10 10',
                'quit'
            ) -join "`n"
            $isoRepl = $replIn | & "$iso\o-forge.exe" repl 2>&1 | Out-String
            $isoReplCode = $LASTEXITCODE
        } finally {
            Pop-Location
            $env:PATH = $savedPath
        }
        $batchOk = ($isoBatchCode -eq 0) -and $isoBatch.Contains('绿 = 16，红 = 0')
        $replOk = ($isoReplCode -eq 0) `
            -and $isoRepl.Contains('桥已正式落入主账') `
            -and ($isoRepl -match 'ask 0→2 = 7') `
            -and ($isoRepl -match 'ask 0→3 = 12') `
            -and $isoRepl.Contains('绝不取均值、拒落账') `
            -and $isoRepl.Contains('孤证不给真') `
            -and $isoRepl.Contains('Deferred') `
            -and $isoRepl.Contains('N1 减法质数域') `
            -and $isoRepl.Contains('拒收第 5 种转移')
        Record 'ISO_no_toolchain_batch_and_repl_exit0' ($batchOk -and $replOk) "PATH 只剩 System32 的空目录中：batch 16 绿 exit=$isoBatchCode；REPL 12 条指令（孤证∅/错值⊥/旁证双证落桥/0→2=7/0→3=12/Deferred/Zig 矩阵/N1 域外/拒第5转移）全中且 exit=$isoReplCode"
    } finally {
        Remove-Item -LiteralPath $iso -Recurse -Force -ErrorAction SilentlyContinue
    }

    # ── 5. 链接隔离核验：o-forge.exe 与 omodel.exe 互不串 DLL（单 RTS） ──
    $objdump = $env:ZENO_OBJDUMP
    if (-not $objdump -or -not (Test-Path -LiteralPath $objdump)) {
        $objdump = Join-Path $PSScriptRoot 'tools\mingw\bin\objdump.exe'
    }
    & $env:ZENO_CARGO build --release --offline --bin omodel *> $null
    $omBuildCode = $LASTEXITCODE
    if ((Test-Path $objdump) -and $omBuildCode -eq 0) {
        $forgeDlls = ((& $objdump -p "$PSScriptRoot\target\release\o-forge.exe" | Select-String -SimpleMatch 'DLL Name').Line -join ' ')
        $omDlls = ((& $objdump -p "$PSScriptRoot\target\release\omodel.exe" | Select-String -SimpleMatch 'DLL Name').Line -join ' ')
        $cleanDeps = ($forgeDlls -match 'oforge_haskell\.dll') -and ($forgeDlls -notmatch 'omodel_haskell\.dll') -and ($forgeDlls -notmatch 'haskell_core\.dll') `
            -and ($omDlls -match 'omodel_haskell\.dll') -and ($omDlls -notmatch 'oforge_haskell\.dll') -and ($omDlls -notmatch 'haskell_core\.dll')
        Record 'LINK_ISOLATION_single_rts_per_exe' $cleanDeps "o-forge.exe 仅链 oforge_haskell.dll；omodel.exe 仅链 omodel_haskell.dll；二者互不串库、无双 RTS"
    } else {
        Record 'LINK_ISOLATION_single_rts_per_exe' $false "objdump 不可用或 omodel 构建失败 exit=$omBuildCode"
    }
} finally {
    # 终极兜底：无论中途发生什么，先把 model.o 恢复为原始字节；若仍非正向二进制则强制重编一次
    if ($dirtyModel -or ((Get-FileHash -Algorithm SHA256 -LiteralPath $modelPath).Hash -ne $origHash)) {
        Reset-ModelFromOriginal
        $finalBuild = Invoke-ForgeBuild
        $finalCode = -1
        if ($finalBuild.Code -eq 0) {
            & "$PSScriptRoot\target\release\o-forge.exe" *> $null
            $finalCode = $LASTEXITCODE
        }
        $finalHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $modelPath).Hash
        Record 'FINALLY_model_restored_safe' (($finalHash -eq $origHash) -and ($finalCode -eq 0)) "兜底恢复：SHA256 匹配=$($finalHash -eq $origHash)，正向重跑 exit=$finalCode"
    }
    Pop-Location
}

Write-Host ""
Write-Host "═══ O-FORGE 专项检验汇总：PASS = $passCount，FAIL = $failCount ═══" -ForegroundColor $(if ($failCount -eq 0) { 'Green' } else { 'Red' })
foreach ($line in $results) { Write-Host "  $line" }
if ($failCount -eq 0) {
    Write-Host "O-FORGE TEST ACCEPT · exit code = 0" -ForegroundColor Green
    exit 0
} else {
    Write-Host "O-FORGE TEST REJECT · exit code = 1" -ForegroundColor Red
    exit 1
}
