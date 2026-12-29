# O-Forge · R2 边界契约与验收门（内置推理引擎：多轮不动点收敛器全量验证）
# 用法：
#   pwsh -NoProfile -File .\test-r2-boundary.ps1          # 快速硬门：32 = 2^5 项 L01..L32（约 2~4 分钟）
#   pwsh -NoProfile -File .\test-r2-boundary.ps1 -Full    # 额外串行跑六套完整回归（日志落盘 bench\R2_after\）
#
# 判据纪律：只认子进程退出码、SHA256、机械抽取源码哈希、逐行字符串全等比较与统计中位数硬门；
#           未测/未实现项不进脚本冒充已测；冲突 witness 在不同展开序下只要求指向真实冲突原边（账本已画清边界）。

[CmdletBinding()]
param([switch]$Full)

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $Root
. (Join-Path $Root 'env.ps1')
$env:PATH = 'C:\ProgramData\mingw64\mingw64\bin;C:\Users\Administrator\.cargo\bin;' + $env:PATH
$prevOutEnc = [Console]::OutputEncoding
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$utf8Bom = New-Object System.Text.UTF8Encoding($true)
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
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

function Sha256-File([string]$p) {
    return (Get-FileHash -Algorithm SHA256 -LiteralPath $p).Hash
}

function Sha256-String([string]$s) {
    $b = [System.Text.Encoding]::UTF8.GetBytes($s)
    return ([System.BitConverter]::ToString([System.Security.Cryptography.SHA256]::Create().ComputeHash($b))).Replace('-', '')
}

function Invoke-ChildExe([string]$file, [string]$argLine, [int]$timeoutMs, [string]$workDir, [string]$pathOverride) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $file
    $psi.Arguments = $argLine
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    if ($workDir) { $psi.WorkingDirectory = $workDir }
    if ($pathOverride) { $psi.EnvironmentVariables['PATH'] = $pathOverride }
    $p = [System.Diagnostics.Process]::Start($psi)
    $outTask = $p.StandardOutput.ReadToEndAsync()
    $errTask = $p.StandardError.ReadToEndAsync()
    $exited = $p.WaitForExit($timeoutMs)
    if ($exited) {
        $p.WaitForExit()
        $out = $outTask.Result
        $err = $errTask.Result
        $rc = $p.ExitCode
        $p.Dispose()
        return @{ Exited = $true; ExitCode = $rc; StdOut = $out; StdErr = $err }
    } else {
        $p.Kill()
        $p.WaitForExit()
        $p.Dispose()
        return @{ Exited = $false; ExitCode = -9999; StdOut = ''; StdErr = '' }
    }
}

Write-Output '════════════════════════════════════════════════════════════════'
Write-Output '  O-FORGE · R2 内置推理引擎边界门（32 = 2^5 项 L01..L32，65,536×2 全量差分）'
Write-Output '════════════════════════════════════════════════════════════════'

$evidenceDir = Join-Path $Root 'bench\R2_after'
New-Item -ItemType Directory -Force -Path $evidenceDir | Out-Null
$tmp = Join-Path $env:TEMP ('r2_gate_' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp | Out-Null

try {
    $dll = Join-Path $Root 'build\omodel_haskell.dll'
    $harness = Join-Path $Root 'bench\r2_diff_harness.exe'

    # ── A. 构建、裁判机械抽取、链接卫生与受保护文件锚定（L01..L08） ──
    & $env:ZENO_CARGO build --release --offline 2>&1 | Out-Null
    $rcBuild = $LASTEXITCODE
    Check ($rcBuild -eq 0) 'L01_cargo_build_offline' "cargo build --release --offline exit=$rcBuild"

    $oforgeSha = Sha256-File (Join-Path $Root 'src\bin\o-forge.rs')
    $raw = [System.IO.File]::ReadAllText((Join-Path $Root 'src\bin\o-forge.rs'))
    $srcLines = $raw -split "`r?`n"
    $sIdx = -1; $eIdx = -1
    for ($i = 0; $i -lt $srcLines.Count; $i++) {
        if ($sIdx -lt 0 -and $srcLines[$i].StartsWith('fn external_judge(')) { $sIdx = $i }
        elseif ($sIdx -ge 0 -and $srcLines[$i] -eq '}') { $eIdx = $i; break }
    }
    $judgeBody = ($srcLines[$sIdx..$eIdx] -join "`n")
    $verbatimPath = Join-Path $Root 'bench\r2_judge_verbatim.rs'
    [System.IO.File]::WriteAllText($verbatimPath, $judgeBody, $utf8NoBom)
    $verbatimSha = Sha256-File $verbatimPath
    Check ($oforgeSha -eq '72CCA5012194E06F0FA36CA8279F5F9BCE8C4849B812EC1EEEE07C96439C25E7' -and $verbatimSha -eq '39C55872BEED3CA208D17F8B01DD0515E69C80C86060E5E0153078FFEF6E892F' -and $sIdx -eq 366 -and $eIdx -eq 432) `
        'L02_external_judge_verbatim_extract' "从 o-forge.rs 第 $($sIdx+1)..$($eIdx+1) 行机械重抽取覆盖，SHA=$($verbatimSha.Substring(0,12))…（裁判原函数逐字未改）"

    & rustc --edition=2021 -O (Join-Path $Root 'bench\r2_diff_harness.rs') -o $harness 2>&1 | Out-Null
    $rcRustc = $LASTEXITCODE
    Check ($rcRustc -eq 0 -and (Test-Path $harness)) 'L03_diff_harness_compile' "rustc --edition=2021 -O 编译对拍器 exit=$rcRustc"

    $objdump = 'C:\ProgramData\mingw64\mingw64\bin\objdump.exe'
    if (-not (Test-Path $objdump)) { $objdump = (Get-Command objdump.exe -ErrorAction SilentlyContinue).Source }
    $expLines = & $objdump -p $dll | Select-String '\s(om_hs_converge_diff|om_hs_converge_stats|om_hs_derive_diff)\b' | ForEach-Object { ($_.Line -replace '.*\s', '').Trim() }
    $hasAllExp = ($expLines -contains 'om_hs_converge_diff') -and ($expLines -contains 'om_hs_converge_stats') -and ($expLines -contains 'om_hs_derive_diff')
    Check $hasAllExp 'L04_omodel_dll_exports_r1_and_r2' "omodel_haskell.dll 导出符号实测：[$($expLines -join ', ')]"

    $forgeDlls = & $objdump -p (Join-Path $Root 'target\release\o-forge.exe') | Select-String 'DLL Name:' | ForEach-Object { ($_.Line -replace '.*DLL Name:\s*', '').Trim().ToLower() }
    $forgeHs = @($forgeDlls | Where-Object { $_ -like '*haskell*.dll' })
    $omDllDepDlls = & $objdump -p $dll | Select-String 'DLL Name:' | ForEach-Object { ($_.Line -replace '.*DLL Name:\s*', '').Trim().ToLower() }
    $omHsDeps = @($omDllDepDlls | Where-Object { $_ -like '*haskell*.dll' -or $_ -like 'libhs*' })
    $harDlls = & $objdump -p $harness | Select-String 'DLL Name:' | ForEach-Object { ($_.Line -replace '.*DLL Name:\s*', '').Trim().ToLower() }
    $harHs = @($harDlls | Where-Object { $_ -like '*haskell*.dll' -or $_ -like 'libhs*' })
    Check ($forgeHs.Count -eq 1 -and $forgeHs[0] -eq 'oforge_haskell.dll' -and $omHsDeps.Count -eq 0 -and $harHs.Count -eq 0) `
        'L05_link_hygiene_static_rts' "o-forge.exe 仅链 [$($forgeHs -join ',')]；omodel_haskell.dll 与对拍器外部 Haskell DLL 依赖均为 0（静态链入单 RTS）"

    $omHsSha = Sha256-File (Join-Path $Root 'haskell\src\OModel.hs')
    Check ($omHsSha -eq '002B59E11DC1F650063A22C27F6F363D886F16D4C31BE95D61F790291D9C062B') `
        'L06_OModel_hs_R1_byte_identical' "OModel.hs SHA256 = $omHsSha（与 R1 终版 14,122 B 逐字节相同，deriveDiffPure 零改动）"

    $engSha = Sha256-File (Join-Path $Root 'haskell\src\OForgeEngine.hs')
    $omRsSha = Sha256-File (Join-Path $Root 'src\bin\omodel.rs')
    Check ($engSha -eq '7210DD002450AAB0F2E1521CC5E8B022FED7C6F6B6CBA59D708C6119F29B62E9' -and $omRsSha -eq 'E2EC053D05A69AEAC25765FA7C40FB393061CF5803A490B18551AF0CCE7EF00D' -and $oforgeSha -eq '72CCA5012194E06F0FA36CA8279F5F9BCE8C4849B812EC1EEEE07C96439C25E7') `
        'L07_engine_and_rust_sources_untouched' "OForgeEngine.hs / omodel.rs / o-forge.rs 三个源文件哈希全部未变"

    $mSha = Sha256-File (Join-Path $Root 'model.o')
    $cTomlSha = Sha256-File (Join-Path $Root 'Cargo.toml')
    $led1Sha = Sha256-File (Join-Path $Root 'today_bridge.oledger')
    $led2Sha = Sha256-File (Join-Path $Root 'docs\O-Forge_四锤归一账本.md')
    $led3Sha = Sha256-File (Join-Path $Root 'docs\O-Forge_创世繁衍账本.md')
    Check ($mSha -eq '10F1CF43FDFC831B222AF0577DC24109188C40DACB181A87CAE775B10DFBDC34' -and $cTomlSha -eq '875F7AD8F2217F6B10EAFCBD4CBFDB1959CCAD9CE7F12728FF64B84049B0B5E0' -and $led1Sha -eq '4A456BFB9BCAC500F997D2974970A9030CB5435743527E6875914E616DA9895F' -and $led2Sha -eq '95138EFED03C17EB38B76031E9C77D4DE4E1045FDFE557DC4AD63D5D37C04B42' -and $led3Sha -eq '96B13C7325673EC0FF94386B4732037DF7ABD0D520E2ED7B8CB33C689EB0707C') `
        'L08_model_cargo_and_old_ledgers_untouched' 'model.o / Cargo.toml / today_bridge.oledger / 两套旧账本 SHA256 全部未变'

    # ── B. R1 边界门回归与自检、域门（L09..L12） ──
    $r1Log = Join-Path $tmp 'r1_boundary_rerun.log'
    & cmd /c "pwsh -NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path $Root 'test-r1-boundary.ps1')`" > `"$r1Log`" 2>&1"
    $rcR1 = $LASTEXITCODE
    $r1Txt = [System.IO.File]::ReadAllText($r1Log)
    $r1PassCnt = ([regex]::Matches($r1Txt, '\[PASS\]')).Count
    $r1FailCnt = ([regex]::Matches($r1Txt, '\[FAIL\]')).Count
    Copy-Item $r1Log (Join-Path $evidenceDir 'r1_boundary_during_r2.log') -Force
    Check ($rcR1 -eq 0 -and $r1PassCnt -eq 14 -and $r1FailCnt -eq 0) 'L09_R1_boundary_gate_regression' `
        "test-r1-boundary.ps1 原样复跑：exit=$rcR1，[PASS]=$r1PassCnt/14，[FAIL]=$r1FailCnt（含 16,384 例 forge/omodel 冻结哈希）"

    $foBatch = Invoke-ChildExe (Join-Path $Root 'target\release\o-forge.exe') '' 20000 $Root $null
    Check ($foBatch.Exited -and $foBatch.ExitCode -eq 0 -and $foBatch.StdOut.Contains('绿 = 16，红 = 0')) 'L10_o_forge_selftest_16_green' `
        "o-forge 批自检 exit=$($foBatch.ExitCode)，16 格绿断言=$($foBatch.StdOut.Contains('绿 = 16，红 = 0'))"

    $omRun = Invoke-ChildExe (Join-Path $Root 'target\release\omodel.exe') '' 20000 $Root $null
    Check ($omRun.Exited -and $omRun.ExitCode -eq 0 -and $omRun.StdOut.Contains('J12_witness_edge_audit_no_pollution') -and $omRun.StdOut.Contains('ACCEPT')) 'L11_omodel_J12_witness_accept' `
        "omodel.exe 在新 omodel_haskell.dll 下 exit=$($omRun.ExitCode)，J12 witness 绿与 ACCEPT 同时命中"

    $dg = Invoke-ChildExe $harness "domain-gates `"$dll`"" 30000 $Root $null
    Check ($dg.Exited -and $dg.ExitCode -eq 0 -and $dg.StdOut.Contains('DOMAIN_GATES_OK total_checks=34')) 'L12_domain_gates_34_hard' `
        "domain-gates exit=$($dg.ExitCode)：24 组非法输入（非 2^k、<1 预算、pruneFlag 非 0/1、坐标越界）只写 aux=-2 + 10 组 2^k 正对照全过"

    # ── C. 65,536×2 全量差分与超时对照（L13..L20） ──
    $p1Txt = Join-Path $evidenceDir 'r2_corpus_p1.txt'
    $p0Txt = Join-Path $evidenceDir 'r2_corpus_p0.txt'
    $p1Log = Join-Path $evidenceDir 'r2_corpus_p1.log'
    $p0Log = Join-Path $evidenceDir 'r2_corpus_p0.log'

    & cmd /c "`"$harness`" run-corpus `"$dll`" 1 `"$p1Txt`" > `"$p1Log`" 2>&1"
    $rcC1 = $LASTEXITCODE
    $c1Out = [System.IO.File]::ReadAllText($p1Log)
    $m1 = [regex]::Match($c1Out, 'CORPUS_OK prune=1 cases=65536 real=(\d+) empty=(\d+) deferred=(\d+) fail=(\d+) judge_compared=(\d+) judge_divergent_skipped=(\d+) edges_checked_total=(\d+) conv_ffi_total_us=(\d+)')
    Check ($rcC1 -eq 0 -and $m1.Success) 'L13_corpus_prune1_65536_all_internal' `
        "prune=1 65,536 例内检（含 named_truth_checks 精确轮数、R1 格内一致、43k+ 非发散裁判全等）exit=$rcC1：$($m1.Value)"

    & cmd /c "`"$harness`" run-corpus `"$dll`" 0 `"$p0Txt`" > `"$p0Log`" 2>&1"
    $rcC0 = $LASTEXITCODE
    $c0Out = [System.IO.File]::ReadAllText($p0Log)
    $m0 = [regex]::Match($c0Out, 'CORPUS_OK prune=0 cases=65536 real=(\d+) empty=(\d+) deferred=(\d+) fail=(\d+) judge_compared=(\d+) judge_divergent_skipped=(\d+) edges_checked_total=(\d+) conv_ffi_total_us=(\d+)')
    Check ($rcC0 -eq 0 -and $m0.Success) 'L14_corpus_prune0_65536_all_internal' `
        "prune=0（不剪枝全扫描基准）65,536 例同样内检 exit=$rcC0：$($m0.Value)"

    $l1 = [System.IO.File]::ReadAllLines($p1Txt)
    $l0 = [System.IO.File]::ReadAllLines($p0Txt)
    $rcStValDiff = 0
    $nonFailDiff = 0
    $nonFailCount = 0
    $nonFailLines1 = New-Object System.Collections.Generic.List[string]
    $nonFailLines0 = New-Object System.Collections.Generic.List[string]
    $minLines = [Math]::Min($l1.Length, $l0.Length)
    for ($i = 0; $i -lt $minLines; $i++) {
        $a = $l1[$i].Split(' ')
        $b = $l0[$i].Split(' ')
        if ($a[1] -ne $b[1] -or $a[2] -ne $b[2] -or $a[3] -ne $b[3]) { $rcStValDiff++ }
        if ($a[2] -ne '3') {
            $nonFailCount++
            if ($a[4] -ne $b[4]) { $nonFailDiff++ }
            $nonFailLines1.Add($l1[$i])
            $nonFailLines0.Add($l0[$i])
        }
    }
    if ($l1.Length -ne $l0.Length) { $rcStValDiff += [Math]::Abs($l1.Length - $l0.Length) }
    Check ($l1.Length -eq 65536 -and $l0.Length -eq 65536 -and $rcStValDiff -eq 0) 'L15_corpus_rc_status_val_100pct_equal' `
        "65,536 行跨进程逐行比对：(rc, status, val) 不一致行数 = $rcStValDiff（四态与数值/哨兵 100% 全等）"

    $shaNF1 = Sha256-String ([string]::Join("`n", $nonFailLines1))
    $shaNF0 = Sha256-String ([string]::Join("`n", $nonFailLines0))
    Check ($nonFailCount -gt 32768 -and $nonFailDiff -eq 0 -and $shaNF1 -eq $shaNF0) 'L16_corpus_nonconflict_aux_byte_equal' `
        "非冲突行数=$nonFailCount（>2^15），aux 逐行不一致=$nonFailDiff，非冲突输出拼接 SHA256 两进程全等=$($shaNF1 -eq $shaNF0)（$($shaNF1.Substring(0,16))…）"

    $statEq = $false
    $allFourNonZero = $false
    $judgeGtPow15 = $false
    if ($m1.Success -and $m0.Success) {
        $statEq = ($m1.Groups[1].Value -eq $m0.Groups[1].Value) -and ($m1.Groups[2].Value -eq $m0.Groups[2].Value) -and ($m1.Groups[3].Value -eq $m0.Groups[3].Value) -and ($m1.Groups[4].Value -eq $m0.Groups[4].Value)
        $rN = [int64]$m1.Groups[1].Value; $eN = [int64]$m1.Groups[2].Value; $dN = [int64]$m1.Groups[3].Value; $fN = [int64]$m1.Groups[4].Value
        $allFourNonZero = ($rN -gt 0 -and $eN -gt 0 -and $dN -gt 0 -and $fN -gt 0 -and ($rN + $eN + $dN + $fN) -eq 65536)
        $judgeGtPow15 = ([int64]$m1.Groups[5].Value -gt 32768 -and $m1.Groups[5].Value -eq $m0.Groups[5].Value)
    }
    Check ($statEq -and $allFourNonZero -and $judgeGtPow15) 'L17_four_state_coverage_and_judge_match' `
        "四态两模式分布完全一致且四态计数均 >0、总和=65,536；与机械原样 external_judge 逐案对拍数 > 2^15 且 100% 全等"

    $ovRun = Invoke-ChildExe (Join-Path $Root 'target\release\o-forge.exe') 'repl' 20000 $Root $null
    # 通过标准输入发送 overflow 指令走 REPL 端到端
    $ovOut = ''
    $ovRc = -1
    $psiOv = New-Object System.Diagnostics.ProcessStartInfo
    $psiOv.FileName = Join-Path $Root 'target\release\o-forge.exe'
    $psiOv.Arguments = 'repl'
    $psiOv.WorkingDirectory = $Root
    $psiOv.UseShellExecute = $false
    $psiOv.RedirectStandardInput = $true
    $psiOv.RedirectStandardOutput = $true
    $psiOv.RedirectStandardError = $true
    $psiOv.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $pOv = [System.Diagnostics.Process]::Start($psiOv)
    $pOv.StandardInput.Write("overflow`nquit`n")
    $pOv.StandardInput.Close()
    $ovOut = $pOv.StandardOutput.ReadToEnd()
    $null = $pOv.StandardError.ReadToEnd()
    $pOv.WaitForExit()
    $ovRc = $pOv.ExitCode
    $pOv.Dispose()
    Check ($ovRc -eq 0 -and $ovOut.Contains('aux=-99') -and $ovOut.Contains('9223372036854775806') -and $c1Out.Contains('OUT_OF_GRID_TRAP_EVIDENCE R2=(st=1,val=3') -and $c1Out.Contains('R1_unfiltered=(st=3,')) `
        'L18_overflow_and_outofgrid_boundary_evidence' `
        "REPL overflow exit=$ovRc（-99 与 9223372036854775806 命中）；越界边陷阱实证：R2 与裁判忽略越界边判 Real(3)，R1 不过滤遍历越界标签判 Fail(3)（域边界差异显式留证）"

    $killCount = 0
    $earlyExit = 0
    for ($i = 0; $i -lt 16; $i++) {
        $r = Invoke-ChildExe $harness ("judge-child `"{0}`" {1}" -f $dll, $i) 300 $Root $null
        if ($r.Exited) { $earlyExit++ } else { $killCount++ }
    }
    Check ($killCount -eq 16 -and $earlyExit -eq 0) 'L19_judge_divergent_timeout_kill_16' `
        "16 个硬漂移冲突原样 external_judge 子进程 300ms 超时强杀=$killCount/16，提前退出=$earlyExit（实证裁判在矛盾环上不收敛）"

    $expected = @(
        'st=1 val=Some(12)',
        'st=0 val=None',
        'st=1 val=Some(7)',
        'st=1 val=Some(0)',
        'st=1 val=Some(3)',
        'st=1 val=Some(0)',
        'st=1 val=Some(9)',
        'st=1 val=Some(9223372036854775806)'
    )
    $matchCount = 0
    for ($i = 0; $i -lt 8; $i++) {
        $idx = 16 + $i
        $r = Invoke-ChildExe $harness ("judge-child `"{0}`" {1}" -f $dll, $idx) 5000 $Root $null
        if ($r.Exited -and $r.ExitCode -eq 0 -and $r.StdOut.Contains($expected[$i])) { $matchCount++ }
    }
    Check ($matchCount -eq 8) 'L20_judge_consistent_return_8' `
        "8 个一致对照组裁判子进程 5s 内 exit=0 且 st/val 精确匹配=$matchCount/8（证明裁判在终止域内完全正常，排除环境假超时）"

    # ── D. 冲突停机、性能硬门与剪枝效率（L21..L28） ──
    $cfb = Invoke-ChildExe $harness "conflict-r2-bench `"$dll`"" 60000 $Root $null
    $mAvg = [regex]::Match($cfb.StdOut, 'avg_ns_per_call=(\d+)')
    $avgOk = ($mAvg.Success -and [int64]$mAvg.Groups[1].Value -gt 0 -and [int64]$mAvg.Groups[1].Value -lt 100000)
    Check ($cfb.Exited -and $cfb.ExitCode -eq 0 -and $cfb.StdOut.Contains('CONFLICT_R2_OK cases=16 reps_each=1024 total_calls=16384') -and $avgOk) `
        'L21_conflict_r2_failfast_16384_calls' `
        "16 个裁判死循环案例在 R2 下 16,384 次重复全确定性停机 sFail 哨兵不动（冲突非溢出），平均单次 $(if($mAvg.Success){$mAvg.Groups[1].Value}else{'n/a'}) ns"

    function Parse-PerfRows([string]$prefix, [string]$text) {
        $rows = @{}
        foreach ($ln in ($text -split "`r?`n")) {
            if ($ln.StartsWith($prefix)) {
                $kv = @{}
                foreach ($tok in ($ln.Split(' ') | Select-Object -Skip 1)) {
                    if ($tok.Contains('=')) {
                        $p = $tok.Split('=', 2)
                        $kv[$p[0]] = $p[1]
                    }
                }
                $k = [int]$kv['k']
                $rows[$k] = $kv
            }
        }
        return $rows
    }

    $scaleMed = @{}; $scaleRatioAll = @{}
    foreach ($k in @(4, 6, 8, 10)) { $scaleMed[$k] = @(); $scaleRatioAll[$k] = @() }
    $scaleExitAll = $true
    $scaleLastLines = @()
    for ($r = 0; $r -lt 3; $r++) {
        $sr = Invoke-ChildExe $harness "perf-scale `"$dll`"" 60000 $Root $null
        if (-not ($sr.Exited -and $sr.ExitCode -eq 0)) { $scaleExitAll = $false }
        $prow = Parse-PerfRows 'SCALE_K' $sr.StdOut
        foreach ($k in @(4, 6, 8, 10)) {
            if ($prow.ContainsKey($k)) {
                $scaleMed[$k] += [int64]$prow[$k]['t_p1_median_us']
                $scaleRatioAll[$k] += [int64]$prow[$k]['ratio_p1_over_judge_ppm']
            }
        }
        if ($r -eq 0) { $scaleLastLines = $sr.StdOut -split "`r?`n" | Where-Object { $_.StartsWith('SCALE_K') } }
    }
    $sMediansT = @{}; $sMediansR = @{}; $scaleAllUnderJudge = $true
    foreach ($k in @(4, 6, 8, 10)) {
        $ts = @($scaleMed[$k] | Sort-Object)
        $rs = @($scaleRatioAll[$k] | Sort-Object)
        $sMediansT[$k] = $(if ($ts.Count -eq 3) { $ts[1] } else { 999999999 })
        $sMediansR[$k] = $(if ($rs.Count -eq 3) { $rs[1] } else { 999999999 })
        if ($sMediansR[$k] -ge 1000000) { $scaleAllUnderJudge = $false }
    }
    [System.IO.File]::WriteAllLines((Join-Path $evidenceDir 'perf_scale_run1.txt'), [string[]]$scaleLastLines, $utf8NoBom)
    Check ($scaleExitAll -and $sMediansR[10] -lt 500000) 'L22_scale_k10_ratio_under_half' `
        "scale k=10 三次独立进程中位比值 p1/judge = $($sMediansR[10])/1e6（<0.5 硬门，实测中位 R2=$($sMediansT[10])µs）"

    $scaleSummary = @()
    foreach ($k in @(4, 6, 8, 10)) { $scaleSummary += "k=$k ratio=$($sMediansR[$k])/1e6 t1=$($sMediansT[$k])µs" }
    Check ($scaleExitAll -and $scaleAllUnderJudge) 'L23_scale_all_k_ratio_under_one' `
        "scale 四档三次中位 p1/judge 全部 < 1.0：$($scaleSummary -join ' | ')"

    $pr1MedE1 = @(); $pr1MedE0 = @(); $pr1MedT0 = @()
    # 重读一次干净子进程取 k=10 边数与中位 t0 的三次中位
    $k10e1 = @(); $k10e0 = @(); $k10t0 = @()
    for ($r = 0; $r -lt 3; $r++) {
        $sr = Invoke-ChildExe $harness "perf-scale `"$dll`"" 60000 $Root $null
        $prow = Parse-PerfRows 'SCALE_K' $sr.StdOut
        if ($prow.ContainsKey(10)) {
            $k10e1 += [int64]$prow[10]['edges_p1_total64']
            $k10e0 += [int64]$prow[10]['edges_p0_total64']
            $k10t0 += [int64]$prow[10]['t_p0_median_us']
        }
    }
    $ke1 = @($k10e1 | Sort-Object); $ke0 = @($k10e0 | Sort-Object); $kt0 = @($k10t0 | Sort-Object)
    $e1m = $(if ($ke1.Count -eq 3) { $ke1[1] } else { [int64]0 })
    $e0m = $(if ($ke0.Count -eq 3) { $ke0[1] } else { [int64]1 })
    $t0m = $(if ($kt0.Count -eq 3) { $kt0[1] } else { [int64]0 })
    Check ($e1m -gt 0 -and ($e1m * 4) -lt $e0m -and $sMediansT[10] -lt $t0m) 'L24_scale_k10_pruning_edges_and_time' `
        "scale k=10 三次中位：剪枝边检查=$e1m vs 不剪枝=$e0m（压至 $([math]::Round(100.0*$e1m/$e0m,2))%），耗时 p1=$($sMediansT[10])µs < p0=$t0mµs"

    $cycMedR = @{}; $cycMedT1 = @{}; $cycT0Med = @{}; $cycT0List = @{}
    foreach ($k in @(4, 6, 8, 10)) { $cycMedR[$k] = @(); $cycMedT1[$k] = @(); $cycT0List[$k] = @() }
    $cycExitAll = $true
    $cycLastLines = @()
    for ($r = 0; $r -lt 3; $r++) {
        $cr = Invoke-ChildExe $harness "perf-cyclic `"$dll`"" 60000 $Root $null
        if (-not ($cr.Exited -and $cr.ExitCode -eq 0)) { $cycExitAll = $false }
        $cprow = Parse-PerfRows 'CYCLIC_K' $cr.StdOut
        foreach ($k in @(4, 6, 8, 10)) {
            if ($cprow.ContainsKey($k)) {
                $cycMedR[$k] += [int64]$cprow[$k]['ratio_p1_over_judge_ppm']
                $cycMedT1[$k] += [int64]$cprow[$k]['t_p1_median_us']
                $cycT0List[$k] += [int64]$cprow[$k]['t_p0_median_us']
            }
        }
        if ($r -eq 0) { $cycLastLines = $cr.StdOut -split "`r?`n" | Where-Object { $_.StartsWith('CYCLIC_K') } }
    }
    $cMediansR = @{}; $cMediansT1 = @{}; $cMediansT0 = @{}; $cycAllUnderJudge = $true
    foreach ($k in @(4, 6, 8, 10)) {
        $rs = @($cycMedR[$k] | Sort-Object)
        $ts = @($cycMedT1[$k] | Sort-Object)
        $z0 = @($cycT0List[$k] | Sort-Object)
        $cMediansR[$k] = $(if ($rs.Count -eq 3) { $rs[1] } else { 999999999 })
        $cMediansT1[$k] = $(if ($ts.Count -eq 3) { $ts[1] } else { 0 })
        $cMediansT0[$k] = $(if ($z0.Count -eq 3) { $z0[1] } else { 0 })
        if ($cMediansR[$k] -ge 1000000) { $cycAllUnderJudge = $false }
    }
    [System.IO.File]::WriteAllLines((Join-Path $evidenceDir 'perf_cyclic_run1.txt'), [string[]]$cycLastLines, $utf8NoBom)
    Check $cycExitAll 'L25_cyclic_perf_3runs_values_equal_judge' `
        "有环自洽图（m=2n）perf-cyclic 三次独立子进程全部 exit=$($cycExitAll)（内部逐查询值与 external_judge 对拍 100% 一致）"

    $cycSummary = @()
    foreach ($k in @(4, 6, 8, 10)) { $cycSummary += "k=$k ratio=$($cMediansR[$k])/1e6 t1=$($cMediansT1[$k])µs" }
    Check ($cycExitAll -and $cycAllUnderJudge) 'L26_cyclic_all_k_ratio_under_one' `
        "有环图四档三次中位 p1/judge 全部 < 1.0：$($cycSummary -join ' | ')"

    Check ($cMediansT1[10] -gt 0 -and $cMediansT1[10] -lt $cMediansT0[10]) 'L27_cyclic_k10_prune_beats_full' `
        "有环图 k=10 剪枝总耗时三次中位=$($cMediansT1[10])µs < 不剪枝=$($cMediansT0[10])µs（稠密有环下主动剪枝仍省时间）"

    $oforgeShaEnd = Sha256-File (Join-Path $Root 'src\bin\o-forge.rs')
    $verbShaEnd = Sha256-File $verbatimPath
    Check ($oforgeShaEnd -eq '72CCA5012194E06F0FA36CA8279F5F9BCE8C4849B812EC1EEEE07C96439C25E7' -and $verbShaEnd -eq '39C55872BEED3CA208D17F8B01DD0515E69C80C86060E5E0153078FFEF6E892F') `
        'L28_post_run_judge_sources_still_frozen' '性能与超时测试全部结束后，o-forge.rs 与机械抽取裁判体 SHA256 仍未变'

    # ── E. 无工具链隔离运行、源码静态纪律与终态无污染（L29..L32） ──
    $isoDir = Join-Path $tmp 'iso'
    New-Item -ItemType Directory -Path $isoDir | Out-Null
    Copy-Item $harness (Join-Path $isoDir 'r2_diff_harness.exe')
    Copy-Item $dll (Join-Path $isoDir 'omodel_haskell.dll')
    $isoDll = Join-Path $isoDir 'omodel_haskell.dll'
    $isoHar = Join-Path $isoDir 'r2_diff_harness.exe'
    $iso1 = Invoke-ChildExe $isoHar "domain-gates `"$isoDll`"" 30000 $isoDir 'C:\Windows\System32'
    $iso2 = Invoke-ChildExe $isoHar "conflict-r2-bench `"$isoDll`"" 60000 $isoDir 'C:\Windows\System32'
    Check ($iso1.Exited -and $iso1.ExitCode -eq 0 -and $iso1.StdOut.Contains('DOMAIN_GATES_OK total_checks=34') -and $iso2.Exited -and $iso2.ExitCode -eq 0 -and $iso2.StdOut.Contains('CONFLICT_R2_OK')) `
        'L29_runtime_isolated_system32_only' `
        "空目录仅放 r2_diff_harness.exe + omodel_haskell.dll，子进程 PATH 仅 C:\Windows\System32：domain-gates 与冲突停机基准均 exit 0（运行期零 GHC/cargo 依赖）"

    $convText = [System.IO.File]::ReadAllText((Join-Path $Root 'haskell\src\OConverge.hs'))
    $noUnsafeIO = -not $convText.Contains('unsafePerformIO')
    $noFloat = (-not ([regex]::IsMatch($convText, '\bFloat\b|\bDouble\b')))
    $noDeriveRedef = -not ([regex]::IsMatch($convText, '(?m)^deriveDiffPure\s*::'))
    $importClean = $convText.Contains('import OModel (DEdge(..), DiffResult(..), sEmpty, sReal, sDeferred, sFail)')
    Check ($noUnsafeIO -and $noFloat -and $noDeriveRedef -and $importClean) 'L30_OConverge_static_discipline' `
        "OConverge.hs 静态审计：无 unsafePerformIO=$noUnsafeIO、无 Float/Double 浮点=$noFloat、不重定义 deriveDiffPure=$noDeriveRedef、只从 OModel 导入类型与四态码=$importClean"

    $convSha = Sha256-File (Join-Path $Root 'haskell\src\OConverge.hs')
    $refSha = Sha256-File (Join-Path $Root 'docs\参考\参考06_外部R2收敛器草稿.md')
    Check ($convSha -eq 'B69449E0C62D21F65CD600EE471447F6CBA73FDC2A0DF5CB260068D0A87B194C' -and $refSha -eq 'C5FE633C91304340279DE6C1A43459A7A56166B201F0EA5902D1A0849E2E185D') `
        'L31_OConverge_and_ref06_hash_anchor' "OConverge.hs SHA256=$($convSha.Substring(0,12))… 与外部 R2 草稿归档 SHA256=$($refSha.Substring(0,12))… 锚定一致"

    $mShaEnd = Sha256-File (Join-Path $Root 'model.o')
    $omHsShaEnd = Sha256-File (Join-Path $Root 'haskell\src\OModel.hs')
    Check ($mShaEnd -eq '10F1CF43FDFC831B222AF0577DC24109188C40DACB181A87CAE775B10DFBDC34' -and $omHsShaEnd -eq '002B59E11DC1F650063A22C27F6F363D886F16D4C31BE95D61F790291D9C062B') `
        'L32_final_baseline_unpolluted' '全套验收跑完后 model.o 与 OModel.hs（R1）SHA256 仍逐字节复原未污染'

    # 可选 -Full：串行六套全量回归（日志持久落盘到 bench\R2_after\）
    if ($Full) {
        $six = @('test-genesis2.ps1', 'test-forge.ps1', 'run-omodel.ps1', 'test-omodel-negative.ps1', 'run.ps1', 'test-negative.ps1')
        for ($i = 0; $i -lt $six.Count; $i++) {
            $s = $six[$i]
            $log = Join-Path $evidenceDir ('full_' + $s + '.log')
            $t0 = [System.Diagnostics.Stopwatch]::StartNew()
            & cmd /c "pwsh -NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path $Root $s)`" > `"$log`" 2>&1"
            $rc = $LASTEXITCODE
            $t0.Stop()
            Check ($rc -eq 0) ("F{0:D2}_full_regression_{1}" -f ($i + 1), ($s -replace '\.ps1$', '')) `
                "$s 子进程 exit=$rc，耗时 $([math]::Round($t0.Elapsed.TotalSeconds, 2)) s，日志 bench\R2_after\full_$s.log"
        }
        $mRest = Sha256-File (Join-Path $Root 'model.o')
        Check ($mRest -eq '10F1CF43FDFC831B222AF0577DC24109188C40DACB181A87CAE775B10DFBDC34') 'F07_model_o_restored_after_full' `
            "六套回归后 model.o SHA256 复原=$($mRest -eq '10F1CF43FDFC831B222AF0577DC24109188C40DACB181A87CAE775B10DFBDC34')"
    }
} finally {
    [Console]::OutputEncoding = $prevOutEnc
    if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
}

Write-Output '────────────────────────────────────────────────────────────────'
if ($Full) {
    Write-Output ("  R2 边界门汇总（含 -Full）：PASS = {0}，FAIL = {1}（主硬门固定 32 项 L01..L32，F01..F07 为附加全量回归）" -f $script:passed, $script:failed)
} else {
    Write-Output ("  R2 边界门汇总：PASS = {0}，FAIL = {1}（主硬门 32 = 2^5 项 L01..L32；未含 -Full 六套见账本与 bench\R2_after 实录）" -f $script:passed, $script:failed)
}
Write-Output '────────────────────────────────────────────────────────────────'
if ($script:failed -eq 0) { exit 0 } else { exit 1 }
