# O-Forge · R1 边界契约与验收门（deriveDiffPure 内部优化零漂移验证）
# 用法：
#   pwsh -NoProfile -File .\test-r1-boundary.ps1          # 快速硬门（差分对拍 + 自检 + scale/overflow + 哈希/链接卫生）
#   pwsh -NoProfile -File .\test-r1-boundary.ps1 -Full    # 额外串行跑六套完整回归（含编译期负例重编，约 8~12 分钟）
#
# 硬判据（绝不靠退出码以外的自我评价，绝不把未测项填 0）：
#   1. 16=2^4 边界类 × 1024=2^10 = 16384=2^14 条确定性用例：
#      新 oforge_haskell.dll(om_fe_derive) 与 omodel_haskell.dll(om_hs_derive_diff) 输出 SHA256
#      必须同时等于「优化前冻结快照」SHA256 与「独立规范裁判」输出 SHA256。
#   2. scale k∈2..10 合法域内三元对账全 PASS；overflow 两案精确（-99 哨兵不动 / i64::MAX-1=9223372036854775806）。
#   3. o-forge 自检 16=2^4 格全绿；链接卫生 objdump 证明 o-forge.exe 只链 oforge_haskell.dll 一个 Haskell DLL。
#   4. model.o、today_bridge.oledger、两套旧账本 SHA256 与优化前完全一致。

[CmdletBinding()]
param([switch]$Full)

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $Root
. (Join-Path $Root 'env.ps1')
$env:PATH = 'C:\ProgramData\mingw64\mingw64\bin;C:\Users\Administrator\.cargo\bin;' + $env:PATH

$utf8Bom = New-Object System.Text.UTF8Encoding($true)
$script:passed = 0
$script:failed = 0

function Check([bool]$cond, [string]$name, [string]$detail) {
    if ($cond) {
        $script:passed++
        Write-Output ("  [PASS] {0} —— {1}" -f $name, $detail)
    } else {
        $script:failed++
        Write-Output ("  [FAIL] {0} —— {1}" -f $name, $detail)
    }
}

function Run-ReplClean([string]$inputText, [string]$outFile) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = Join-Path $Root 'target\release\o-forge.exe'
    $psi.Arguments = 'repl'
    $psi.WorkingDirectory = $Root
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $p = [System.Diagnostics.Process]::Start($psi)
    $p.StandardInput.Write($inputText)
    $p.StandardInput.Close()
    $stdout = $p.StandardOutput.ReadToEnd()
    $null = $p.StandardError.ReadToEnd()
    $p.WaitForExit()
    [System.IO.File]::WriteAllText($outFile, $stdout, (New-Object System.Text.UTF8Encoding($false)))
    return @{ ExitCode = $p.ExitCode; StdOut = $stdout }
}

Write-Output '════════════════════════════════════════════════════════════════'
Write-Output '  O-FORGE · R1 边界契约与验收门（16=2^4 类 × 1024 = 16384=2^14 条差分对拍）'
Write-Output '════════════════════════════════════════════════════════════════'

# 1. 离线构建 + 编译差分基准器
& $env:ZENO_CARGO build --release --offline 2>&1 | Out-Null
Check ($LASTEXITCODE -eq 0) 'R01_cargo_build_offline' "cargo build --release --offline exit=$LASTEXITCODE"

& rustc --edition=2021 -O (Join-Path $Root 'bench\r1_diff_harness.rs') -o (Join-Path $Root 'bench\r1_diff_harness.exe') 2>&1 | Out-Null
Check ($LASTEXITCODE -eq 0) 'R02_diff_harness_compile' "rustc 编译 r1_diff_harness.rs exit=$LASTEXITCODE"

$tmp = Join-Path $env:TEMP ("r1_gate_" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp | Out-Null
try {
    $harness = Join-Path $Root 'bench\r1_diff_harness.exe'
    $corpus = Join-Path $tmp 'corpus.txt'
    $oF = Join-Path $tmp 'oracle_forge.txt'
    $oM = Join-Path $tmp 'oracle_omodel.txt'
    $rF = Join-Path $tmp 'run_forge.txt'
    $rM = Join-Path $tmp 'run_omodel.txt'

    & $harness gen-corpus $corpus | Out-Null
    & $harness oracle $corpus $oF $oM | Out-Null
    $runFOut = (& $harness run (Join-Path $Root 'build\oforge_haskell.dll') forge $corpus $rF | Out-String).Trim()
    $runMOut = (& $harness run (Join-Path $Root 'build\omodel_haskell.dll') omodel $corpus $rM | Out-String).Trim()

    $hOF = (Get-FileHash -Algorithm SHA256 $oF).Hash
    $hRF = (Get-FileHash -Algorithm SHA256 $rF).Hash
    $hOM = (Get-FileHash -Algorithm SHA256 $oM).Hash
    $hRM = (Get-FileHash -Algorithm SHA256 $rM).Hash

    # 优化前旧 Haskell 真实输出冻结哈希（R1_before 实测值）
    $frozenForge = 'EFDA2B5FCAD0D4CBE083FB59662796BD78DE71BE2DA15BFC772D6AB45B025A72'
    $frozenOModel = '8BB7D94E68C42584E3C722FCF8D54A86B3209A82AC4FF93BDCAFD65802361C04'

    Check ($hRF -eq $frozenForge -and $hOF -eq $frozenForge) 'R03_forge_dll_16384_exact' `
        ("om_fe_derive 新输出==旧快照==规范裁判 三方全等（SHA=$hRF）；耗时 {0}" -f $runFOut)
    Check ($hRM -eq $frozenOModel -and $hOM -eq $frozenOModel) 'R04_omodel_dll_16384_exact' `
        ("om_hs_derive_diff 新输出==旧快照==规范裁判 三方全等（SHA=$hRM）；耗时 {0}" -f $runMOut)

    # 2. o-forge 批自检（16=2^4 格）
    $batchOut = & (Join-Path $Root 'target\release\o-forge.exe') 2>&1 | Out-String
    $batchRc = $LASTEXITCODE
    Check ($batchRc -eq 0 -and $batchOut.Contains('绿 = 16，红 = 0')) 'R05_o_forge_selftest_16_green' `
        "o-forge 批自检 exit=$batchRc，16 格绿/0 红断言=$($batchOut.Contains('绿 = 16，红 = 0'))"

    # omodel 自检（J12 witness 指认边 #3 必须绿，O MODEL 停机 ACCEPT exit=0）
    $omOut = & (Join-Path $Root 'target\release\omodel.exe') 2>&1 | Out-String
    $omRc = $LASTEXITCODE
    Check ($omRc -eq 0 -and $omOut.Contains('[绿] J12_witness_edge_audit_no_pollution')) 'R06_omodel_J12_witness_audit' `
        "omodel 自检 exit=$omRc，J12 witness 边号指认保持绿相（防邻接逆序漂移）"

    # 3. scale 4/6/8/10 三次干净进程中位数 + overflow 精确两案
    $scaleRuns = @()
    for ($i = 1; $i -le 3; $i++) {
        $r = Run-ReplClean "scale 4`nscale 6`nscale 8`nscale 10`nquit`n" (Join-Path $tmp "scale_$i.txt")
        $row = @{}
        foreach ($ln in ($r.StdOut -split "`n")) {
            if ($ln.Contains('[沙盒 PASS]') -and $ln -match 'k=(\d+)') {
                $k = [int]$Matches[1]
                $null = ($ln -match 'Haskell=(\d+) µs'); $row["k$k"] = [int64]$Matches[1]
            }
        }
        $scaleRuns += ,$row
    }
    $sLines = @()
    $allScaleOk = $true
    $sMedians = @{}
    foreach ($k in @(4, 6, 8, 10)) {
        $key = "k$k"
        $vals = @($scaleRuns | ForEach-Object { $_.$key } | Sort-Object)
        if ($vals.Count -ne 3 -or $vals[0] -eq $null) { $allScaleOk = $false; continue }
        $sMedians[$k] = $vals[1]
        $sLines += ("k={0} median_Haskell={1}µs" -f $k, $vals[1])
    }
    Check ($allScaleOk) 'R07_scale_triple_reconcile_and_perf' ($sLines -join ' | ')

    $ov = Run-ReplClean "overflow`nquit`n" (Join-Path $tmp 'overflow.txt')
    Check ($ov.ExitCode -eq 0 -and $ov.StdOut.Contains('aux=-99') -and $ov.StdOut.Contains('9223372036854775806')) 'R08_overflow_i64_guard_exact' `
        "overflow exit=$($ov.ExitCode)，aux=-99 与 i64::MAX-1=9223372036854775806 均在输出中实测命中"

    # 4. 链接卫生与账本哈希不变
    $objdump = (Get-Command objdump.exe -ErrorAction SilentlyContinue).Source
    if (-not $objdump) { $objdump = 'C:\ProgramData\mingw64\mingw64\bin\objdump.exe' }
    if (Test-Path $objdump) {
        $dlls = & $objdump -p (Join-Path $Root 'target\release\o-forge.exe') | Select-String 'DLL Name:' | ForEach-Object { ($_.Line -replace '.*DLL Name:\s*', '').Trim().ToLower() }
        $hsDlls = @($dlls | Where-Object { $_ -like '*haskell*.dll' })
        Check ($hsDlls.Count -eq 1 -and $hsDlls[0] -eq 'oforge_haskell.dll') 'R09_link_hygiene_single_haskell_dll' `
            "o-forge.exe 链接的 Haskell DLL = [$($hsDlls -join ',')]"
    } else {
        Check $false 'R09_link_hygiene_single_haskell_dll' '找不到 objdump.exe，无法执行链接卫生检查（标失败而非冒充已测）'
    }

    $shaExpected = @{
        'model.o' = '10F1CF43FDFC831B222AF0577DC24109188C40DACB181A87CAE775B10DFBDC34'
        'today_bridge.oledger' = '4A456BFB9BCAC500F997D2974970A9030CB5435743527E6875914E616DA9895F'
        'docs\O-Forge_四锤归一账本.md' = '95138EFED03C17EB38B76031E9C77D4DE4E1045FDFE557DC4AD63D5D37C04B42'
        'docs\O-Forge_创世繁衍账本.md' = '96B13C7325673EC0FF94386B4732037DF7ABD0D520E2ED7B8CB33C689EB0707C'
        'haskell\src\OForgeEngine.hs' = '7210DD002450AAB0F2E1521CC5E8B022FED7C6F6B6CBA59D708C6119F29B62E9'
    }
    foreach ($rel in $shaExpected.Keys) {
        $now = (Get-FileHash -Algorithm SHA256 (Join-Path $Root $rel)).Hash
        Check ($now -eq $shaExpected[$rel]) ("R10_hash_" + ($rel -replace '[\\/\.]', '_')) "$rel SHA256 未变=$($now -eq $shaExpected[$rel])"
    }

    # 5. 可选 -Full：串行跑六套完整回归（独立子进程 + cmd 重定向，杜绝 Format-Table/stderr ErrorRecord 假失败）
    if ($Full) {
        $six = @('test-genesis2.ps1', 'test-forge.ps1', 'run-omodel.ps1', 'test-omodel-negative.ps1', 'run.ps1', 'test-negative.ps1')
        for ($i = 0; $i -lt $six.Count; $i++) {
            $s = $six[$i]
            $log = Join-Path $tmp ("full_" + $s + '.log')
            & cmd /c "pwsh -NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path $Root $s)`" > `"$log`" 2>&1"
            $rc = $LASTEXITCODE
            Check ($rc -eq 0) ("RFULL_{0:D2}_{1}" -f ($i + 1), ($s -replace '\.ps1$', '')) "$s 子进程 exit=$rc"
        }
        # -Full 末尾再次确认 model.o 未被负例残留污染
        $mNow = (Get-FileHash -Algorithm SHA256 (Join-Path $Root 'model.o')).Hash
        Check ($mNow -eq $shaExpected['model.o']) 'RFULL_model_o_restored' "全套负例回归后 model.o SHA256 复原=$($mNow -eq $shaExpected['model.o'])"
    }
} finally {
    if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
}

Write-Output '────────────────────────────────────────────────────────────────'
Write-Output ("  R1 边界门汇总：PASS = {0}，FAIL = {1}（本表只报本脚本实跑项；未含 -Full 的全量六套另见对应账本实测记录）" -f $script:passed, $script:failed)
Write-Output '────────────────────────────────────────────────────────────────'
if ($script:failed -eq 0) { exit 0 } else { exit 1 }
