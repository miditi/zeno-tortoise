# O-Forge · R3 边界契约与验收门（全域势快照、共享 CSR 批收敛与显式 1-极小冲突核引擎）
# 用法：
#   pwsh -NoProfile -File .\test-r3-boundary.ps1          # 固定主硬门：32 = 2^5 项 L01..L32（约 3 分钟）
#   pwsh -NoProfile -File .\test-r3-boundary.ps1 -Full    # 主 32 门 + 附加 F01..F07（原样复跑 R2 32 门、R1 14 门与重型回归，日志落盘 bench\R3_after\）
#
# 判据纪律：只认子进程退出码、SHA256、机械抽取源码哈希、独立 i128 势求解器与逐边删除 1-极小性证明；
#           R1（OModel.hs）与 R2（OConverge.hs 及其全部已交付脚本/账本）字节零改动；未测项不进脚本冒充已测。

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
$invCulture = [System.Globalization.CultureInfo]::InvariantCulture
$script:passed = 0
$script:failed = 0
$script:lSeq = New-Object System.Collections.ArrayList

function Check([bool]$cond, [string]$name, [string]$detail) {
    if ($name -match '^L(\d{2})_') {
        [void]$script:lSeq.Add([int]$Matches[1])
    }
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

function Parse-KVLine([string]$line) {
    $h = @{}
    foreach ($tok in ($line.Trim() -split '\s+')) {
        $kv = $tok -split '=', 2
        if ($kv.Count -eq 2) { $h[$kv[0]] = $kv[1] }
    }
    return $h
}

function Median-Of3([double[]]$vals) {
    $s = @($vals | Sort-Object)
    if ($s.Count -eq 3) { return [double]$s[1] } else { return -1.0 }
}

Write-Output '════════════════════════════════════════════════════════════════'
Write-Output '  O-FORGE · R3 全域快照 / 共享 CSR 批收敛 / 显式 1-极小冲突核边界门（32 = 2^5 主门）'
Write-Output '════════════════════════════════════════════════════════════════'

$evidenceDir = Join-Path $Root 'bench\R3_after'
New-Item -ItemType Directory -Force -Path $evidenceDir | Out-Null
$tmp = Join-Path $env:TEMP ('r3_gate_' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp | Out-Null
$swTotal = [System.Diagnostics.Stopwatch]::StartNew()

try {
    $dll = Join-Path $Root 'build\omodel_haskell.dll'
    $harness = Join-Path $Root 'bench\r3_diff_harness.exe'

    # ── A. 构建、裁判机械抽取、链接卫生与冻结锚点（L01..L08） ──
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
    $verbatimPath = Join-Path $Root 'bench\r3_judge_verbatim.rs'
    [System.IO.File]::WriteAllText($verbatimPath, $judgeBody, $utf8NoBom)
    $verbatimSha = Sha256-File $verbatimPath
    Check ($oforgeSha -eq '72CCA5012194E06F0FA36CA8279F5F9BCE8C4849B812EC1EEEE07C96439C25E7' -and $verbatimSha -eq '39C55872BEED3CA208D17F8B01DD0515E69C80C86060E5E0153078FFEF6E892F' -and $sIdx -eq 366 -and $eIdx -eq 432) `
        'L02_external_judge_verbatim_extract' "从 o-forge.rs 第 $($sIdx+1)..$($eIdx+1) 行机械重抽取覆盖 r3_judge_verbatim.rs，SHA=$($verbatimSha.Substring(0,12))…（与 R2 抽取件哈希逐位一致）"

    $rcOut = & rustc --edition=2021 -O (Join-Path $Root 'bench\r3_diff_harness.rs') -o $harness 2>&1
    $rcRustc = $LASTEXITCODE
    $warnCnt = @($rcOut | Where-Object { $_ -match 'warning' }).Count
    Check ($rcRustc -eq 0 -and (Test-Path $harness) -and $warnCnt -eq 0) `
        'L03_harness_compile_zero_warnings' "rustc --edition=2021 -O 编译 r3_diff_harness.rs exit=$rcRustc，编译警告数=$warnCnt"

    $objdump = 'C:\ProgramData\mingw64\mingw64\bin\objdump.exe'
    if (-not (Test-Path $objdump)) { $objdump = (Get-Command objdump.exe -ErrorAction SilentlyContinue).Source }
    $expLines = & $objdump -p $dll | Select-String '\s(om_hs_derive_diff|om_hs_converge_diff|om_hs_converge_stats|om_hs_converge_batch|om_hs_snapshot_diff|om_hs_conflict_core)\b' | ForEach-Object { ($_.Line -replace '.*\s', '').Trim() }
    $needExp = @('om_hs_derive_diff', 'om_hs_converge_diff', 'om_hs_converge_stats', 'om_hs_converge_batch', 'om_hs_snapshot_diff', 'om_hs_conflict_core')
    $hasAllExp = $true
    foreach ($e in $needExp) { if (-not ($expLines -contains $e)) { $hasAllExp = $false } }
    Check $hasAllExp 'L04_omodel_dll_exports_all_generations' "同一 omodel_haskell.dll 同时导出 R1(1) + R2(2) + R3(3) 共 6 个接口符号（单 DLL 单 RTS）：[$((@($expLines | Sort-Object -Unique)) -join ', ')]"

    $forgeDlls = & $objdump -p (Join-Path $Root 'target\release\o-forge.exe') | Select-String 'DLL Name:' | ForEach-Object { ($_.Line -replace '.*DLL Name:\s*', '').Trim().ToLower() }
    $forgeHs = @($forgeDlls | Where-Object { $_ -like '*haskell*.dll' })
    $omDllDepDlls = & $objdump -p $dll | Select-String 'DLL Name:' | ForEach-Object { ($_.Line -replace '.*DLL Name:\s*', '').Trim().ToLower() }
    $omHsDeps = @($omDllDepDlls | Where-Object { $_ -like '*haskell*.dll' -or $_ -like 'libhs*' })
    $harDlls = & $objdump -p $harness | Select-String 'DLL Name:' | ForEach-Object { ($_.Line -replace '.*DLL Name:\s*', '').Trim().ToLower() }
    $harHs = @($harDlls | Where-Object { $_ -like '*haskell*.dll' -or $_ -like 'libhs*' })
    Check ($forgeHs.Count -eq 1 -and $forgeHs[0] -eq 'oforge_haskell.dll' -and $omHsDeps.Count -eq 0 -and $harHs.Count -eq 0) `
        'L05_link_hygiene_static_rts' "o-forge.exe 仍仅链 [$($forgeHs -join ',')]；omodel_haskell.dll（含 R3）与 R3 对拍器外部 Haskell DLL 依赖均为 0（静态链入单 RTS）"

    $omHsSha = Sha256-File (Join-Path $Root 'haskell\src\OModel.hs')
    $omHsLen = (Get-Item (Join-Path $Root 'haskell\src\OModel.hs')).Length
    $infText = [System.IO.File]::ReadAllText((Join-Path $Root 'haskell\src\OInfer.hs'))
    $noRederive = (-not ([regex]::IsMatch($infText, '(?m)^(deriveDiffPure|convergeDiffPure|convergeDiffPureWith)\s*::')))
    Check ($omHsSha -eq '002B59E11DC1F650063A22C27F6F363D886F16D4C31BE95D61F790291D9C062B' -and $omHsLen -eq 14122 -and $noRederive) `
        'L06_OModel_hs_R1_byte_identical' "OModel.hs 14,122 B SHA256=$($omHsSha.Substring(0,16))…（R1 原字节未动）；OInfer.hs 不重定义 R1/R2 算子=$noRederive"

    $engSha = Sha256-File (Join-Path $Root 'haskell\src\OForgeEngine.hs')
    $omRsSha = Sha256-File (Join-Path $Root 'src\bin\omodel.rs')
    Check ($engSha -eq '7210DD002450AAB0F2E1521CC5E8B022FED7C6F6B6CBA59D708C6119F29B62E9' -and $omRsSha -eq 'E2EC053D05A69AEAC25765FA7C40FB393061CF5803A490B18551AF0CCE7EF00D' -and $oforgeSha -eq '72CCA5012194E06F0FA36CA8279F5F9BCE8C4849B812EC1EEEE07C96439C25E7') `
        'L07_engine_and_rust_sources_untouched' 'OForgeEngine.hs / omodel.rs / o-forge.rs 三个源文件哈希全部未变（O12 宿主与 REPL 契约零改动）'

    $pin8 = @(
        @('model.o', '10F1CF43FDFC831B222AF0577DC24109188C40DACB181A87CAE775B10DFBDC34'),
        @('Cargo.toml', '875F7AD8F2217F6B10EAFCBD4CBFDB1959CCAD9CE7F12728FF64B84049B0B5E0'),
        @('today_bridge.oledger', '4A456BFB9BCAC500F997D2974970A9030CB5435743527E6875914E616DA9895F'),
        @('docs\O-Forge_四锤归一账本.md', '95138EFED03C17EB38B76031E9C77D4DE4E1045FDFE557DC4AD63D5D37C04B42'),
        @('docs\O-Forge_创世繁衍账本.md', '96B13C7325673EC0FF94386B4732037DF7ABD0D520E2ED7B8CB33C689EB0707C'),
        @('haskell\src\OConverge.hs', 'B69449E0C62D21F65CD600EE471447F6CBA73FDC2A0DF5CB260068D0A87B194C'),
        @('test-r2-boundary.ps1', 'D30830F3E5363D37BC7957F73263E199710E4CECF6AF5358EDBF1161E620D11F'),
        @('bench\r2_diff_harness.rs', 'E8B73AF8558960A525422D82A8E27A43F05ACF86B6D4E1B4CAD356B1253D90FB'),
        @('docs\O-Forge_R2边界契约账本.md', '88FA57EE1B8D5575637ECC80562D7854431BE1E2FB677765DD1EEB99D36F68E4'),
        @('docs\O-Forge_R1边界契约账本.md', 'A5829D25FC7E6CB81570ABED956954B9C963B5F5E9AA7E540C05A3A768C94E43'),
        @('test-r1-boundary.ps1', 'B888323F3ECE8A556FAF59034F6FA4970B19B7B656A35CC60CEA2DFA71FFD717'),
        @('bench\r1_diff_harness.rs', 'E783550E5BC642217B93E304D307288618FA47133A4CBDE45EE4AB44D0C14FCD')
    )
    $badPins = @()
    foreach ($p in $pin8) {
        $fullP = Join-Path $Root $p[0]
        if (-not (Test-Path $fullP)) { $badPins += ($p[0] + '(missing)') }
        elseif ((Sha256-File $fullP) -ne $p[1]) { $badPins += ($p[0] + '(hash-mismatch)') }
    }
    Check ($badPins.Count -eq 0) 'L08_model_and_all_r1_r2_deliverables_untouched' `
        "model.o / Cargo.toml / 旧账本与 R1、R2 全部 4 件已交付物源码脚本账本共 $($pin8.Count) 项 SHA256 逐一钉死（异常 $($badPins.Count) 项：$($badPins -join ',')）"

    # ── B. 命名真值、域门、不提前攥拳、0/∅ 纪律、预算单调、越界不变性（L09..L14） ──
    $rNamed = Invoke-ChildExe $harness "named-checks `"$dll`"" 60000 $Root $null
    Check ($rNamed.Exited -and $rNamed.ExitCode -eq 0 -and $rNamed.StdOut.Contains('NAMED_OK checks=24')) `
        'L09_named_truth_24_assertions' "手工真值断言 24 项 exit=$($rNamed.ExitCode)：含反向批查询、行级域外隔离、qCount=0 空批零写、星形 budget=1 Deferred、不可达冲突隔离、i64 溢出 -99 对照、原边偏移下标 [1,2,3] 精确还原"

    $rDom = Invoke-ChildExe $harness "domain-gates `"$dll`"" 60000 $Root $null
    Check ($rDom.Exited -and $rDom.ExitCode -eq 0 -and $rDom.StdOut.Contains('DOMAIN_GATES_OK cases=96')) `
        'L10_domain_gates_96_cases' "域门 96 例 exit=$($rDom.ExitCode)：批级域外 rc=0 零写入、批内行级域外仅动本行（status=3,aux=-2,rounds=0,val 不动）、快照/冲突核域外 rc=0 只写 aux=-2、正 2^k（含 2^0=1）全放行"

    $rTrap = Invoke-ChildExe $harness "trap-probe `"$dll`"" 60000 $Root $null
    Check ($rTrap.Exited -and $rTrap.ExitCode -eq 0 -and $rTrap.StdOut.Contains('SNAP_TRAP_OK checks=10')) `
        'L11_nonpremature_snapshot_and_batch_traps' "不提前攥拳精确轮次陷阱 exit=$($rTrap.ExitCode)：二层星预算 2（2^1）全顶点已标定但仍 sDeferred（rounds=2），预算 4（2^2）第 3 轮确认 np=0 才 Real（rounds=3）；远端慢冲突与不可达分量隔离 10 断言全过"

    $rZero = Invoke-ChildExe $harness "zero-discipline `"$dll`"" 60000 $Root $null
    Check ($rZero.Exited -and $rZero.ExitCode -eq 0 -and $rZero.StdOut.Contains('ZERO_OK checks=13')) `
        'L12_zero_empty_and_sentinel_discipline' "真值 0 与空集 ∅ 分离纪律 exit=$($rZero.ExitCode)：孤点 pot[qs]=真 0（sReal, val=0）、不可达为 sEmpty 且 val 槽保持 0xDEADBEEF 不写 0、权重 0 自环可满足、域外 -2 与溢出 -99 四者不混"

    $rCB = Invoke-ChildExe $harness "core-budget-probe `"$dll`"" 60000 $Root $null
    Check ($rCB.Exited -and $rCB.ExitCode -eq 0 -and $rCB.StdOut.Contains('CORE_BUDGET_OK checks=42')) `
        'L13_conflict_core_budget_and_overlap_semantics' "冲突核预算与重叠极小核门 exit=$($rCB.ExitCode)：42 断言覆盖 maxChecks=1..128 预算单调不回退、Deferred 不吐半成品核、完成后核与检查次数与预算无关；平行重复边精确挑出 3 个不同原边下标"

    $rGI = Invoke-ChildExe $harness "grid-index-check `"$dll`"" 60000 $Root $null
    Check ($rGI.Exited -and $rGI.ExitCode -eq 0 -and $rGI.StdOut.Contains('GRID_INDEX_OK cases=2048 mutated_out_of_grid_slots=12514')) `
        'L14_grid_index_invariance_2048_cases' "格内过滤与原下标不变性 exit=$($rGI.ExitCode)：2,048 = 2^11 例中置换 12,514 个越界槽位载荷（原位置不动），批查询、快照映射、冲突核原边下标清单与检查次数全部零漂移，返回核全过 1-极小证明"

    # ── C. 65,536 全量差分、跨进程字节全等、裁判对拍与超时、发散域不洗白（L15..L20） ──
    $outP1 = Join-Path $evidenceDir 'r3_corpus_p1.txt'
    $rC1 = Invoke-ChildExe $harness "run-corpus `"$dll`" 1 `"$outP1`"" 240000 $Root $null
    [System.IO.File]::WriteAllText((Join-Path $evidenceDir 'r3_corpus_p1.log'), ($rC1.StdOut + $rC1.StdErr), $utf8NoBom)
    $expectBody1 = 'cases=65536 batch_q_total=786432 batch_valid=636899 batch_invalid=149533 nonfail_aux_rounds_exact=430751 slot0_four=(20214,5913,17667,21742) r1_full_compared=65536 snap_real=36389 snap_def=0 snap_fail=29147 core_empty=37916 core_fail=27620 core_1min_edges_verified=130055'
    Check ($rC1.Exited -and $rC1.ExitCode -eq 0 -and $rC1.StdOut.Contains("CORPUS_OK prune=1 $expectBody1")) `
        'L15_corpus_p1_65536_full_differential' "prune=1 全量 65,536 例（32 类×2048）：78.64 万批内查询逐行对拍 R2 单查零差异、65,536 例充分预算对拍 R1 格内算子全等、快照全表逐点验算、27,620 个冲突核逐边删除证明（共 130,055 边）"

    $outP0 = Join-Path $evidenceDir 'r3_corpus_p0.txt'
    $rC0 = Invoke-ChildExe $harness "run-corpus `"$dll`" 0 `"$outP0`"" 240000 $Root $null
    [System.IO.File]::WriteAllText((Join-Path $evidenceDir 'r3_corpus_p0.log'), ($rC0.StdOut + $rC0.StdErr), $utf8NoBom)
    Check ($rC0.Exited -and $rC0.ExitCode -eq 0 -and $rC0.StdOut.Contains("CORPUS_OK prune=0 $expectBody1")) `
        'L16_corpus_p0_65536_full_differential' "prune=0 全量扫描模式 65,536 例独立进程复跑 exit=$($rC0.ExitCode)：全部计数、R1 跨代对拍、快照、冲突核与 1-极小验证数与 prune=1 完全一致"

    $repP1 = Join-Path $tmp 'corpus_p1_repeat.txt'
    $rC1b = Invoke-ChildExe $harness "run-corpus `"$dll`" 1 `"$repP1`"" 240000 $Root $null
    $shaP1 = Sha256-File $outP1
    $shaP0 = Sha256-File $outP0
    $shaP1b = Sha256-File $repP1
    $cntP1 = [System.IO.File]::ReadAllLines($outP1).Count
    $cntP0 = [System.IO.File]::ReadAllLines($outP0).Count
    Check ($rC1b.Exited -and $rC1b.ExitCode -eq 0 -and $shaP1 -eq $shaP0 -and $shaP1 -eq $shaP1b -and $cntP1 -eq 65536 -and $cntP0 -eq 65536) `
        'L17_cross_process_corpus_bytewise_hash_equal' "三个独立进程（prune=1、prune=0、prune=1 复跑）落盘 65,536 行规范摘要 SHA256 三方全等 = $shaP1（跨进程、跨扫描模式逐字节全等）"

    $rJC = Invoke-ChildExe $harness "judge-check `"$dll`"" 120000 $Root $null
    [System.IO.File]::WriteAllText((Join-Path $evidenceDir 'r3_judge_check.log'), ($rJC.StdOut + $rJC.StdErr), $utf8NoBom)
    Check ($rJC.Exited -and $rJC.ExitCode -eq 0 -and $rJC.StdOut.Contains('JUDGE_CHECK_OK cases=65536 direct_judge_compared=37916 direct_real=30673 direct_empty=6954 direct_fail_i64ovf=289 divergent_domain_sfail_verified=27620')) `
        'L18_judge_direct_comparison_37916_and_divergent_27620' "裁判对拍：37,916 例可达一致域（数学保证裁判终止）直接对 external_judge 100% 一致（Real=30,673、Empty=6,954、i64 溢出 Fail=289）；27,620 例可达发散域不喂给主进程防卡死、R3 充分预算全判 sFail 不洗白"

    $jTimeOuts = 0; $jEarly = 0
    for ($i = 0; $i -lt 10; $i++) {
        $rj = Invoke-ChildExe $harness "judge-child `"$dll`" $i" 300 $Root $null
        if (-not $rj.Exited) { $jTimeOuts++ } else { $jEarly++ }
    }
    Check ($jTimeOuts -eq 10 -and $jEarly -eq 0) `
        'L19_judge_divergent_subprocess_timeout_10of10' "10 个硬漂移案例在独立子进程 300 ms 超时实证：被强杀未退出 $jTimeOuts/10、提前退出 $jEarly（排除环境假超时，证实裁判确实在发散域死循环）"

    $rDrift = Invoke-ChildExe $harness "drift-verify `"$dll`" 1024" 60000 $Root $null
    Check ($rDrift.Exited -and $rDrift.ExitCode -eq 0 -and $rDrift.StdOut.Contains('DRIFT_R3_OK calls=10240 cases_per_round=10 all_sfail=1')) `
        'L20_divergent_domain_r3_never_launders_fail' "同样 10 个裁判发散案例上，R3 批接口与冲突核接口重复推演 1,024 轮共 10,240 次全部确定性返回 sFail，outVal 哨兵不动（exit=$($rDrift.ExitCode)）"

    # ── D. 性能基准：三次独立子进程取中位（L21..L25） ──
    $perfKeys = @('scale_k4', 'scale_k6', 'scale_k8', 'scale_k10', 'cyclic_k4', 'cyclic_k6', 'cyclic_k8', 'cyclic_k10')
    $pBatch = @{}; $pSolo = @{}; $pRBj = @{}; $pSnapGainR2 = @{}; $pSnapGainJ = @{}
    foreach ($pk in $perfKeys) { $pBatch[$pk] = @(); $pSolo[$pk] = @(); $pRBj[$pk] = @(); $pSnapGainR2[$pk] = @(); $pSnapGainJ[$pk] = @() }
    $perfExitAll = $true
    for ($r = 1; $r -le 3; $r++) {
        $rp = Invoke-ChildExe $harness "perf `"$dll`"" 120000 $Root $null
        if (-not ($rp.Exited -and $rp.ExitCode -eq 0 -and $rp.StdOut.Contains('PERF_OK'))) { $perfExitAll = $false }
        $linesP = @($rp.StdOut -split "`r?`n" | Where-Object { $_.StartsWith('PERF_SAMPLE ') })
        [System.IO.File]::WriteAllLines((Join-Path $evidenceDir ("perf_run" + $r + ".txt")), [string[]]$linesP, $utf8NoBom)
        if ($linesP.Count -ne 8) { $perfExitAll = $false }
        foreach ($ln in $linesP) {
            $h = Parse-KVLine $ln
            $fk = "$($h['family'])_k$($h['k'])"
            $pBatch[$fk] += [double]([int64]$h['batch_ns'])
            $pSolo[$fk] += [double]([int64]$h['solo_ns'])
            $pRBj[$fk] += [double]::Parse($h['ratio_batch_judge'], $invCulture)
            $pSnapGainR2[$fk] += [double]::Parse($h['r2map_over_snap'], $invCulture)
            $pSnapGainJ[$fk] += [double]::Parse($h['jmap_over_snap'], $invCulture)
        }
    }

    $medB = @{}; $medS = @{}; $allBatchBeatSolo = $perfExitAll
    $bsummary = @()
    foreach ($pk in $perfKeys) {
        $mb = Median-Of3 $pBatch[$pk]
        $ms = Median-Of3 $pSolo[$pk]
        $medB[$pk] = $mb; $medS[$pk] = $ms
        if (-not ($ms -gt 0 -and $mb -lt $ms)) { $allBatchBeatSolo = $false }
        $bsummary += ("{0}:{1:F3}" -f $pk, $(if ($ms -gt 0) { $mb / $ms } else { 999.0 }))
    }
    Check ($perfExitAll) 'L21_perf_batch_three_processes_all_valid' `
        "3 个相互独立的子进程各自完成 scale/cyclic × k=4/6/8/10 共 8 档采样，全部 exit=0 且通过进程内硬断言（每档批查询值、快照全表与隐藏势 100% 精确全等）；原始样本落盘 perf_run1..3.txt（全部 exit 正常=$perfExitAll）"

    Check ($perfExitAll -and $allBatchBeatSolo) 'L22_perf_batch_all8_faster_than_r2_solo_median' `
        "共享 CSR 批查询 256 组（Q=256，三次独立进程中位）在 scale/cyclic × k=4/6/8/10 全 8 档均快于 R2 逐次单查（中位耗时比 batch/solo）：$($bsummary -join ' | ')"

    $medRbj = @{}; $allUnderHalfJ = $perfExitAll; $rjsummary = @()
    foreach ($pk in $perfKeys) {
        $mr = Median-Of3 $pRBj[$pk]
        $medRbj[$pk] = $mr
        if (-not ($mr -gt 0 -and $mr -lt 0.5)) { $allUnderHalfJ = $false }
        $rjsummary += ("{0}:{1:F3}" -f $pk, $mr)
    }
    Check ($perfExitAll -and $allUnderHalfJ) 'L23_perf_batch_all8_under_half_judge_median' `
        "批接口耗时中位 / 外部裁判耗时中位 全 8 档均 < 0.5（硬门阈值）：$($rjsummary -join ' | ')"

    $allSnapR2 = $perfExitAll; $srs = @()
    foreach ($pk in $perfKeys) {
        $g = Median-Of3 $pSnapGainR2[$pk]
        if (-not ($g -ge 2.0)) { $allSnapR2 = $false }
        $srs += ("{0}:{1:F1}x" -f $pk, $g)
    }
    Check ($perfExitAll -and $allSnapR2) 'L24_perf_snapshot_beats_pervertex_r2_all8' `
        "一次导出全表势快照 vs R2 逐顶点单查 n 次再组装同一映射的耗时倍数（三次中位，硬门 >= 2.0x）：$($srs -join ' | ')"

    $allSnapJ = $perfExitAll; $sjs = @()
    foreach ($pk in $perfKeys) {
        $g = Median-Of3 $pSnapGainJ[$pk]
        if (-not ($g -ge 2.0)) { $allSnapJ = $false }
        $sjs += ("{0}:{1:F1}x" -f $pk, $g)
    }
    Check ($perfExitAll -and $allSnapJ) 'L25_perf_snapshot_beats_pervertex_judge_all8' `
        "一次导出全表势快照 vs 裁判 external_judge 逐顶点 n 次查询再组装同表（只统计未发散可达一致图）的耗时倍数（三次中位，硬门 >= 2.0x）：$($sjs -join ' | ')"

    # ── E. 运行时隔离、纯函数纪律、哈希锚与 1:1 闭合自检（L26..L32） ──
    $iso = Join-Path $tmp 'iso'
    New-Item -ItemType Directory -Path $iso | Out-Null
    Copy-Item $harness (Join-Path $iso 'r3_diff_harness.exe') -Force
    Copy-Item $dll (Join-Path $iso 'omodel_haskell.dll') -Force
    $isoHar = Join-Path $iso 'r3_diff_harness.exe'
    $isoDll = Join-Path $iso 'omodel_haskell.dll'
    $rIso1 = Invoke-ChildExe $isoHar "domain-gates `"$isoDll`"" 60000 $iso 'C:\Windows\System32'
    $rIso2 = Invoke-ChildExe $isoHar "trap-probe `"$isoDll`"" 60000 $iso 'C:\Windows\System32'
    Check ($rIso1.Exited -and $rIso1.ExitCode -eq 0 -and $rIso1.StdOut.Contains('DOMAIN_GATES_OK cases=96') -and $rIso2.Exited -and $rIso2.ExitCode -eq 0 -and $rIso2.StdOut.Contains('SNAP_TRAP_OK checks=10')) `
        'L26_runtime_isolated_system32_only' "隔离目录（仅 exe + omodel_haskell.dll）+ PATH=C:\Windows\System32（无 GHC、无 cargo）：96 项域门与 10 项快照陷阱实测通过（exit=$($rIso1.ExitCode),$($rIso2.ExitCode)）"

    $noUnsafe = (-not ([regex]::IsMatch($infText, '\bunsafePerformIO\b')))
    $noFloatD = (-not ([regex]::IsMatch($infText, '\b(Float|Double)\b')))
    $exactImport = $infText.Contains('import OModel (DEdge(..), DiffResult(..), sEmpty, sReal, sDeferred, sFail)')
    $pureSigs = $infText.Contains('batchConvergePure ::') -and $infText.Contains('snapshotDiffPure ::') -and $infText.Contains('conflictCorePure ::')
    $foreignCount = @([regex]::Matches($infText, '(?m)^foreign export ccall ')).Count
    Check ($noUnsafe -and $noFloatD -and $exactImport -and $pureSigs -and $foreignCount -eq 3) `
        'L27_OInfer_static_discipline' "OInfer.hs 静态审计：无 unsafePerformIO($noUnsafe)、无浮点($noFloatD)、精确白名单导入四态与 DEdge/DiffResult($exactImport)、三纯函数签名齐($pureSigs)、恰 3 个 foreign export ccall($foreignCount)"

    $postOfSha = Sha256-File (Join-Path $Root 'src\bin\o-forge.rs')
    $postVerSha = Sha256-File $verbatimPath
    $postModelSha = Sha256-File (Join-Path $Root 'model.o')
    Check ($postOfSha -eq '72CCA5012194E06F0FA36CA8279F5F9BCE8C4849B812EC1EEEE07C96439C25E7' -and $postVerSha -eq '39C55872BEED3CA208D17F8B01DD0515E69C80C86060E5E0153078FFEF6E892F' -and $postModelSha -eq '10F1CF43FDFC831B222AF0577DC24109188C40DACB181A87CAE775B10DFBDC34') `
        'L28_post_run_sources_and_judge_still_frozen' '全部 65,536 语料与性能压测跑完后，o-forge.rs、机械抽取裁判体 r3_judge_verbatim.rs、model.o 哈希零变化'

    $bkBuild = Join-Path $Root 'bench\R3_before\build.rs.r2'
    $bkOC = Join-Path $Root 'bench\R3_before\OConverge.hs.r2'
    $bkReadme = Join-Path $Root 'bench\R3_before\README.md.r2'
    $bkOk = (Test-Path $bkBuild) -and (Test-Path $bkOC) -and (Test-Path $bkReadme)
    if ($bkOk) {
        $bkOk = ((Sha256-File $bkBuild) -eq 'C0145DD958615CD13F8509121378A41ECAB30D01B6E08DA9B16383779ACC9A39') -and `
                ((Get-Item $bkBuild).Length -eq 55163) -and `
                ((Sha256-File $bkOC) -eq 'B69449E0C62D21F65CD600EE471447F6CBA73FDC2A0DF5CB260068D0A87B194C') -and `
                ((Get-Item $bkReadme).Length -eq 48734)
    }
    Check $bkOk 'L29_rollback_backups_pre_r3_verified' "事前回滚备份完整性实测：bench\R3_before\build.rs.r2（SHA 与 R2 原记录 C0145DD9… 逐位一致，55,163 B）、OConverge.hs.r2（SHA B69449E0…）、README.md.r2（48,734 B）齐全（注：仅验备份件哈希与规格，覆盖回滚重跑未测）"

    $infPath = Join-Path $Root 'haskell\src\OInfer.hs'
    $infSha = Sha256-File $infPath
    $bldSha = Sha256-File (Join-Path $Root 'build.rs')
    Check ($infSha -eq '78BACDED005884E16384A44B071A8509C1DC49D170C39F7619C12E06285640B6' -and (Get-Item $infPath).Length -eq 23236 -and $bldSha -eq '4E032372A167D43A70DD7029ADA06920F5567415BB1E9BCF40D180E1BD0ED1F9' -and (Get-Item (Join-Path $Root 'build.rs')).Length -eq 56718) `
        'L30_OInfer_and_build_hash_anchor' "R3 新增源与增量构建链锚点：OInfer.hs SHA=$($infSha.Substring(0,16))…（23,236 B）与增量 build.rs SHA=$($bldSha.Substring(0,16))…（56,718 B）锁定在已实测版本"

    $seqOk31 = ($script:lSeq.Count -eq 30) -and (@(Compare-Object -ReferenceObject (1..30) -DifferenceObject $script:lSeq).Count -eq 0) -and (($script:lSeq | Sort-Object -Unique).Count -eq 30)
    Check $seqOk31 'L31_gate_sequence_1to1_prefix_audit' "主门号序列自检：进入 L31 前恰好执行过 L01..L30 共 30 项且无重复无缺号（实测序列长度 $($script:lSeq.Count)）"

    $seqOk32 = ($script:lSeq.Count -eq 31) -and (@(Compare-Object -ReferenceObject (1..31) -DifferenceObject $script:lSeq).Count -eq 0)
    $finalModelSha = Sha256-File (Join-Path $Root 'model.o')
    Check ($seqOk32 -and $finalModelSha -eq '10F1CF43FDFC831B222AF0577DC24109188C40DACB181A87CAE775B10DFBDC34' -and (Sha256-File (Join-Path $Root 'haskell\src\OModel.hs')) -eq '002B59E11DC1F650063A22C27F6F363D886F16D4C31BE95D61F790291D9C062B') `
        'L32_final_baseline_and_gate_closure_32' '闭合校验：进入 L32 前恰好执行 L01..L31 共 31 项（本门为第 32 = 2^5 主格），model.o 与 OModel.hs 全程保持 R1 原始哈希'

    # ── F. -Full 附加回归（不挤占 32 主格，串行子进程防并发污染 model.o） ──
    if ($Full) {
        $pwshExe = (Get-Command pwsh.exe -ErrorAction SilentlyContinue).Source
        if (-not $pwshExe) { $pwshExe = 'powershell.exe' }

        $f1Log = Join-Path $evidenceDir 'r2_recheck_main32.log'
        $f1 = Invoke-ChildExe $pwshExe "-NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path $Root 'test-r2-boundary.ps1')`"" 900000 $Root $null
        [System.IO.File]::WriteAllText($f1Log, ($f1.StdOut + "`n=== STDERR ===`n" + $f1.StdErr), $utf8Bom)
        $passLines1 = [regex]::Matches($f1.StdOut, '(?m)^\s*\[PASS\]\s+\S+').Count
        $failLines1 = [regex]::Matches($f1.StdOut, '(?m)^\s*\[FAIL\]\s+\S+').Count
        $f1Clean = ($passLines1 -eq 32 -and $failLines1 -eq 0 -and ($f1.StdOut -match 'PASS\s*=\s*32'))
        Check ($f1.Exited -and $f1.ExitCode -eq 0 -and $f1Clean) 'F01_r2_boundary_32_main_gates_recheck_on_new_dll' `
            "R3 链进同一 omodel_haskell.dll 后，原样复跑已交付且字节未改的 test-r2-boundary.ps1 32 主硬门：exit=$($f1.ExitCode)、行首 [PASS] 门行数=$passLines1、行首 [FAIL] 失败门行数=$failLines1（日志 r2_recheck_main32.log）"

        $f2Log = Join-Path $evidenceDir 'r1_recheck_14.log'
        $f2 = Invoke-ChildExe $pwshExe "-NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path $Root 'test-r1-boundary.ps1')`"" 900000 $Root $null
        [System.IO.File]::WriteAllText($f2Log, ($f2.StdOut + "`n=== STDERR ===`n" + $f2.StdErr), $utf8Bom)
        $passLines2 = [regex]::Matches($f2.StdOut, '(?m)^\s*\[PASS\]\s+\S+').Count
        $failLines2 = [regex]::Matches($f2.StdOut, '(?m)^\s*\[FAIL\]\s+\S+').Count
        $f2Clean = ($passLines2 -eq 14 -and $failLines2 -eq 0 -and ($f2.StdOut -match 'PASS\s*=\s*14'))
        Check ($f2.Exited -and $f2.ExitCode -eq 0 -and $f2Clean) 'F02_r1_boundary_14_gates_recheck' `
            "原样复跑 test-r1-boundary.ps1 14 门：exit=$($f2.ExitCode)（日志 r1_recheck_14.log）"

        $f3 = Invoke-ChildExe $pwshExe "-NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path $Root 'test-forge.ps1')`"" 900000 $Root $null
        [System.IO.File]::WriteAllText((Join-Path $evidenceDir 'full_test_forge.log'), ($f3.StdOut + "`n=== STDERR ===`n" + $f3.StdErr), $utf8Bom)
        Check ($f3.Exited -and $f3.ExitCode -eq 0) 'F03_test_forge_suite' "test-forge.ps1 全套锻造回归 exit=$($f3.ExitCode)（日志 full_test_forge.log）"

        $f4 = Invoke-ChildExe $pwshExe "-NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path $Root 'run-omodel.ps1')`"" 900000 $Root $null
        [System.IO.File]::WriteAllText((Join-Path $evidenceDir 'full_run_omodel.log'), ($f4.StdOut + "`n=== STDERR ===`n" + $f4.StdErr), $utf8Bom)
        Check ($f4.Exited -and $f4.ExitCode -eq 0) 'F04_run_omodel_smoke' "run-omodel.ps1 REPL 冒烟（check/cycle/quads/full/flat/ids 全部输出）exit=$($f4.ExitCode)"

        $f5 = Invoke-ChildExe $pwshExe "-NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path $Root 'test-omodel-negative.ps1')`"" 900000 $Root $null
        [System.IO.File]::WriteAllText((Join-Path $evidenceDir 'full_test_omodel_negative.log'), ($f5.StdOut + "`n=== STDERR ===`n" + $f5.StdErr), $utf8Bom)
        Check ($f5.Exited -and $f5.ExitCode -eq 0) 'F05_test_omodel_negative' "test-omodel-negative.ps1 篡改 model.o 负例门禁退出（脚本内自动恢复）exit=$($f5.ExitCode)"

        $f6 = Invoke-ChildExe $pwshExe "-NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path $Root 'test-negative.ps1')`"" 900000 $Root $null
        [System.IO.File]::WriteAllText((Join-Path $evidenceDir 'full_test_negative_forge.log'), ($f6.StdOut + "`n=== STDERR ===`n" + $f6.StdErr), $utf8Bom)
        Check ($f6.Exited -and $f6.ExitCode -eq 0) 'F06_test_negative_forge' "test-negative.ps1 锻造链 6 负例编译期拒绝门 exit=$($f6.ExitCode)"

        $postRestored = (Sha256-File (Join-Path $Root 'model.o')) -eq '10F1CF43FDFC831B222AF0577DC24109188C40DACB181A87CAE775B10DFBDC34' -and `
                        (Sha256-File (Join-Path $Root 'haskell\src\OModel.hs')) -eq '002B59E11DC1F650063A22C27F6F363D886F16D4C31BE95D61F790291D9C062B' -and `
                        (Sha256-File (Join-Path $Root 'haskell\src\OConverge.hs')) -eq 'B69449E0C62D21F65CD600EE471447F6CBA73FDC2A0DF5CB260068D0A87B194C' -and `
                        (Sha256-File (Join-Path $Root 'src\bin\o-forge.rs')) -eq '72CCA5012194E06F0FA36CA8279F5F9BCE8C4849B812EC1EEEE07C96439C25E7' -and `
                        (Sha256-File (Join-Path $Root 'Cargo.toml')) -eq '875F7AD8F2217F6B10EAFCBD4CBFDB1959CCAD9CE7F12728FF64B84049B0B5E0'
        Check $postRestored 'F07_post_full_hash_restoration' '跑完全部负例/锻造/跨代复跑回归后，model.o、OModel.hs、OConverge.hs、o-forge.rs、Cargo.toml 五项哈希全部复原为基线真值'
    }
}
finally {
    if (Test-Path $tmp) { Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue }
    $swTotal.Stop()
}

Write-Output '────────────────────────────────────────────────────────────────'
$modeStr = '主硬门模式（固定 32 = 2^5 门）'
$expectedTotal = 32
if ($Full) {
    $modeStr = 'Full（32 主硬门 + 7 附加回归 F01..F07 = 39 门）'
    $expectedTotal = 39
}
Write-Output ("R3 边界门汇总（{0}）：PASS = {1}，FAIL = {2}，耗时 {3:F2} s" -f $modeStr, $script:passed, $script:failed, $swTotal.Elapsed.TotalSeconds)
Write-Output '────────────────────────────────────────────────────────────────'
[Console]::OutputEncoding = $prevOutEnc
if ($script:failed -eq 0 -and $script:passed -eq $expectedTotal) {
    exit 0
} else {
    Write-Output ("退出码非零原因：实测通过数 {0} / 期望总门数 {1}，失败 {2} 项" -f $script:passed, $expectedTotal, $script:failed)
    exit 1
}
