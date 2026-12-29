# O-Forge 繁衍层（Genesis-II）专项外部检验套件（16 = 2^4 项）：
#   T01 正向基线；T02 四个编译期新负例（selfish 底线超池 / 浮点租金 / 重复声明 / 零池）4=2²；
#   T03–T05 基底自私性正常付租、自保底线 Deferred 不击穿、越界/自环完整性 ⊥ 保护（无工具链 PATH 隔离运行）；
#   T06–T10 跨进程 .oledger 账本交换、FNV 篡改拒收、真实异坐标系编译产物账本拒收、部分模拟后冲突的原子整批回滚、文件名防穿越；
#   T11–T15 2^k 正方形双轴格四档沙盒（16/64/256/1024）三元对账与零副作用 + scale 域门拒浮点与越界；
#   T16 Int64 溢出精确保护（超 i64 判 ⊥ 不截断 + 中间超界终点回落）。
# 纪律：所有运行期 REPL 检验都在剥离工具链的 PATH（仅 C:\Windows\System32）与独立临时目录中执行；
#       model.o 全程字节级备份，每个负例独立从原始字节改起，finally 兜底恢复、重编正向 exe 并复跑核验 SHA256。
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

$workRoot = Join-Path $env:TEMP ("oforge_g2_suite_" + $PID)
if (Test-Path -LiteralPath $workRoot) { Remove-Item -LiteralPath $workRoot -Recurse -Force }
New-Item -ItemType Directory -Path $workRoot | Out-Null

$passCount = 0
$failCount = 0

function Record($name, $ok, $detail) {
    if ($ok) {
        $script:passCount++
        Write-Host "  [PASS] $name —— $detail" -ForegroundColor Green
    } else {
        $script:failCount++
        Write-Host "  [FAIL] $name —— $detail" -ForegroundColor Red
    }
}

function Write-ModelText([string]$txt) {
    [System.IO.File]::WriteAllText($script:modelPath, $txt, $script:utf8NoBom)
}

function Invoke-ForgeBuild {
    $outFile = Join-Path $env:TEMP ("oforge_g2_build_" + $PID + ".log")
    if (Test-Path $outFile) { Remove-Item $outFile -Force }
    & $env:ZENO_CARGO build --release --offline --bin o-forge *> $outFile
    $code = $LASTEXITCODE
    $text = Get-Content $outFile -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
    if (-not $text) { $text = '' }
    Remove-Item $outFile -Force -ErrorAction SilentlyContinue
    return @{ Code = $code; Text = $text }
}

function Publish-IsolatedCopy([string]$dirName) {
    $d = Join-Path $workRoot $dirName
    if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
    Copy-Item -LiteralPath "$PSScriptRoot\target\release\o-forge.exe" -Destination (Join-Path $d 'o-forge.exe') -Force
    Copy-Item -LiteralPath "$PSScriptRoot\target\release\oforge_haskell.dll" -Destination (Join-Path $d 'oforge_haskell.dll') -Force
    return $d
}

function Invoke-IsolatedRepl([string]$dir, [string[]]$cmds) {
    $savedPath = $env:PATH
    $env:PATH = 'C:\Windows\System32'
    Push-Location $dir
    try {
        $inputText = ($cmds -join "`n") + "`n"
        $out = $inputText | & ".\o-forge.exe" repl 2>&1
        $code = $LASTEXITCODE
        return @{ Code = $code; Text = (($out | ForEach-Object { $_.ToString() }) -join "`n") }
    } finally {
        Pop-Location
        $env:PATH = $savedPath
    }
}

function Replace-Line([string]$text, [string]$pattern, [string]$replacement) {
    $lines = $text -split "`n"
    $hit = $false
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match $pattern) {
            $lines[$i] = $lines[$i] -replace $pattern, $replacement
            $hit = $true
        }
    }
    if (-not $hit) { throw "model.o 未匹配到行模式：$pattern" }
    return ($lines -join "`n")
}

try {
    Write-Host "═══ O-FORGE GENESIS-II（繁衍层）16 = 2^4 专项检验启动 ═══" -ForegroundColor Cyan
    Write-Host "  model.o 初始 SHA256 = $origHash"

    # T01 正向基线
    $b = Invoke-ForgeBuild
    $iso0 = Publish-IsolatedCopy 'base'
    $savedPath = $env:PATH; $env:PATH = 'C:\Windows\System32'
    Push-Location $iso0
    try { $bo = & ".\o-forge.exe" 2>&1; $bc = $LASTEXITCODE; $bt = ($bo | ForEach-Object { $_.ToString() }) -join "`n" } finally { Pop-Location; $env:PATH = $savedPath }
    Record 'T01_base_positive_16_green' ($b.Code -eq 0 -and $bc -eq 0 -and $bt.Contains('绿 = 16') -and $origText.Contains('selfish 256 64 2 1')) "build exit=$($b.Code)，无工具链 PATH 下 o-forge batch exit=$bc，selfish 声明在位"

    # T02 四个编译期新负例（4 = 2²）
    $negCases = @(
        @{ Name = 'selfish_reserve_gt_pool'; Text = (Replace-Line $origText '^selfish .*$' 'selfish 100 120 2 1'); Needle = 'selfish 参数违约' },
        @{ Name = 'selfish_float_cost';      Text = (Replace-Line $origText '^selfish .*$' 'selfish 256 64 2.5 1'); Needle = '禁止浮点' },
        @{ Name = 'selfish_duplicate';       Text = ($origText + "`nselfish 256 64 2 1`n"); Needle = 'selfish 重复声明' },
        @{ Name = 'selfish_zero_pool';       Text = (Replace-Line $origText '^selfish .*$' 'selfish 0 0 2 1'); Needle = 'selfish 参数违约' }
    )
    $negHit = 0
    foreach ($nc in $negCases) {
        Write-ModelText $nc.Text
        $nb = Invoke-ForgeBuild
        $ok = ($nb.Code -eq 101 -and $nb.Text.Contains($nc.Needle))
        if ($ok) { $negHit++ }
        Write-Host ("    [{0}] {1}: build exit={2}，针词 `{3}` 命中={4}" -f $(if ($ok) { '拒锻命中' } else { '未中' }), $nc.Name, $nb.Code, $nc.Needle, $nb.Text.Contains($nc.Needle))
        [System.IO.File]::WriteAllBytes($modelPath, $origBytes)
    }
    $rb = Invoke-ForgeBuild
    Record 'T02_compile_time_selfish_negatives_4of4' ($negHit -eq 4 -and $rb.Code -eq 0) "编译期拒锻命中 $negHit/4（底线超池、浮点租金、重复声明、零池），恢复后重编 exit=$($rb.Code)"

    # T03 正常付租与成本守恒
    $d3 = Publish-IsolatedCopy 'selfish_normal'
    $r3 = Invoke-IsolatedRepl $d3 @('request 0 1 10', 'selfish', 'quit')
    $ok3 = ($r3.Code -eq 0 -and $r3.Text.Contains('核定租金 cost=12') -and $r3.Text.Contains('结果 = 3（状态 Real）') -and $r3.Text.Contains('pool_left=244') -and $r3.Text.Contains('已服务 1 笔'))
    Record 'T03_selfish_normal_rent_conservation' $ok3 "request 0 1 10 付租 12 得 Real(3)，pool_left=244，成本守恒成立，exit=$($r3.Code)"

    # T04 自保底线 Deferred 挂起不击穿
    $d4 = Publish-IsolatedCopy 'selfish_defer'
    $r4 = Invoke-IsolatedRepl $d4 @('request 0 1 150', 'request 0 1 50', 'request 0 1 50', 'selfish', 'show', 'quit')
    $ok4 = ($r4.Code -eq 0 -and $r4.Text.Contains('结果 = Deferred') -and $r4.Text.Contains('pool_left=104') -and $r4.Text.Contains('扣后 52 将跌破自保底线 reserve_min=64') -and $r4.Text.Contains('已服务 1 笔 / 底线 Deferred 2 笔') -and $r4.Text.Contains('成立 ✓'))
    Record 'T04_selfish_reserve_floor_deferred' $ok4 "首笔 cost=152 使池降至 104（>=64），后续两笔各需 52 均挂起 Deferred 不扣费，pool_left 守 104 不破底线 64，exit=$($r4.Code)"

    # T05 越界/自环完整性 ⊥ 拒绝，基底法则不被外部改写
    $d5 = Publish-IsolatedCopy 'selfish_integrity'
    $r5 = Invoke-IsolatedRepl $d5 @('request 0 999 1', 'request 2 2 5', 'selfish', 'quit')
    $savedPath = $env:PATH; $env:PATH = 'C:\Windows\System32'
    Push-Location $d5
    try { $o5b = & ".\o-forge.exe" 2>&1; $c5b = $LASTEXITCODE; $t5b = ($o5b | ForEach-Object { $_.ToString() }) -join "`n" } finally { Pop-Location; $env:PATH = $savedPath }
    $ok5 = ($r5.Code -eq 0 -and $r5.Text.Contains('结果 = ⊥(冲突)') -and $r5.Text.Contains('完整性 ⊥ 拒绝 2 笔') -and $r5.Text.Contains('pool_left=256') -and $c5b -eq 0 -and $t5b.Contains('B05_maptag_and_meet_lattice') -and $t5b.Contains('绿 = 16'))
    Record 'T05_selfish_integrity_no_self_rewrite' $ok5 "越界 (0,999) 与自环 (2,2) 均判 ⊥，pool_left 仍为 256；随后同实例自检仍 16 绿、B05 maptag 契约格通过（exit=$c5b）"

    # T06 跨进程账本交换：A 落桥加边导出 → 全新进程 B 导入（旁证链自动佐证落桥、孤证入 inbox）→ B 补旁证落 inbox
    $d6 = Publish-IsolatedCopy 'xproc'
    $ra = Invoke-IsolatedRepl $d6 @('bridge 1 2 4', 'add 3 5 6', 'export alpha', 'quit')
    $fileA = Join-Path $d6 'alpha.oledger'
    $rb6 = Invoke-IsolatedRepl $d6 @('import alpha', 'inbox', 'ask 0 2', 'ask 3 5', 'chain 3 4 5 2 4', 'bridge 3 5 6', 'ask 3 5', 'quit')
    $ok6 = (
        $ra.Code -eq 0 -and (Test-Path -LiteralPath $fileA) -and $rb6.Code -eq 0 -and
        $rb6.Text.Contains('新落主账 1 条（1→2=4）') -and $rb6.Text.Contains('既有边双证确认 2 条') -and
        $rb6.Text.Contains('孤证进待核簿未入主账 1 条') -and $rb6.Text.Contains('[(3, 5, 6)]') -and
        $rb6.Text.Contains('ask 0→2 = 7') -and $rb6.Text.Contains('ask 3→5 = ∅') -and
        $rb6.Text.Contains('桥已正式落入主账') -and $rb6.Text.Contains('ask 3→5 = 6')
    )
    # 同一逻辑另起干净进程验证：inbox 孤证不随 export 偷运出境 + 规范账本字节级幂等（SHA256 全等）
    $d6b = Publish-IsolatedCopy 'xproc_canonical'
    Copy-Item -LiteralPath $fileA -Destination (Join-Path $d6b 'alpha.oledger') -Force
    $rc6 = Invoke-IsolatedRepl $d6b @('import alpha', 'export only_main', 'add 3 5 6', 'export reexport', 'quit')
    $onlyMainTxt = [System.IO.File]::ReadAllText((Join-Path $d6b 'only_main.oledger'), $utf8NoBom)
    $hSrc = (Get-FileHash -Algorithm SHA256 -LiteralPath $fileA).Hash
    $hRe = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $d6b 'reexport.oledger')).Hash
    $okCanon = ($rc6.Code -eq 0 -and $onlyMainTxt.Contains('edge_count 3') -and (-not $onlyMainTxt.Contains('edge 3 5')) -and ($hSrc -eq $hRe))
    $ok6 = $ok6 -and $okCanon
    Record 'T06_cross_process_ledger_exchange_dual_audit' $ok6 "A→B 跨进程交换：(1,2,4) 经 B 自带旁证链双证直接落主账 (ask 0→2=7)，(3,5,6) 孤证进 inbox 不污染主账 (ask 3→5=∅)，B 补旁证后 bridge 落账得 6；inbox 孤证不出口核验=$($onlyMainTxt.Contains('edge_count 3'))，规范导出字节幂等 SHA256 全等=$($hSrc -eq $hRe)"

    # T07 文件篡改 FNV 拒收（改数值不重算校验码）
    $d7 = Publish-IsolatedCopy 'tamper'
    $null = Invoke-IsolatedRepl $d7 @('bridge 1 2 4', 'export clean', 'quit')
    $cleanPath = Join-Path $d7 'clean.oledger'
    $tamText = (Get-Content -LiteralPath $cleanPath -Raw -Encoding UTF8).Replace('edge 0 1 3', 'edge 0 1 33')
    [System.IO.File]::WriteAllText((Join-Path $d7 'tampered.oledger'), $tamText, $utf8NoBom)
    $r7 = Invoke-IsolatedRepl $d7 @('import tampered', 'ask 0 1', 'ask 0 2', 'quit')
    $ok7 = ($r7.Code -eq 0 -and $r7.Text.Contains('[导入拒绝]') -and $r7.Text.Contains('FNV-1a 校验码不符') -and $r7.Text.Contains('ask 0→1 = 3') -and $r7.Text.Contains('ask 0→2 = ∅'))
    Record 'T07_tampered_ledger_fnv_rejected' $ok7 "篡改 edge 0 1 3→33 后被 FNV-1a 门拦下，主账 0→1 仍=3、0→2 仍=∅（未被污染），exit=$($r7.Code)"

    # T08 真实异坐标系实例导出合法账本 → 默认实例坐标门拒收（与防篡改门分开独立验证）
    $d8iso = Publish-IsolatedCopy 'other_coord_bin'
    try {
        $modOther = Replace-Line $origText '^matrix_base .*$' 'matrix_base 5'
        Write-ModelText $modOther
        $bo8 = Invoke-ForgeBuild
        if ($bo8.Code -ne 0) { throw "异坐标系 model.o 编译失败 exit=$($bo8.Code)" }
        Copy-Item -LiteralPath "$PSScriptRoot\target\release\o-forge.exe" -Destination (Join-Path $d8iso 'o-forge.exe') -Force
        $ro = Invoke-IsolatedRepl $d8iso @('export other_coord', 'quit')
        if ($ro.Code -ne 0) { throw "异坐标系实例导出失败" }
    } finally {
        [System.IO.File]::WriteAllBytes($modelPath, $origBytes)
        $null = Invoke-ForgeBuild
    }
    # 拷一份异坐标系生成的账本到默认实例隔离目录
    $d8def = Publish-IsolatedCopy 'default_coord_bin'
    Copy-Item -LiteralPath (Join-Path $d8iso 'other_coord.oledger') -Destination (Join-Path $d8def 'other_coord.oledger') -Force
    $r8 = Invoke-IsolatedRepl $d8def @('import other_coord', 'ask 0 1', 'quit')
    $ok8 = ($r8.Code -eq 0 -and $r8.Text.Contains('[导入拒绝]') -and $r8.Text.Contains('绝对坐标系冲突，拒绝跨系硬合并') -and $r8.Text.Contains('base=5') -and -not $r8.Text.Contains('FNV-1a 校验码不符') -and $r8.Text.Contains('ask 0→1 = 3'))
    Record 'T08_cross_coordinate_ledger_rejected' $ok8 "由 matrix_base=5 真实编译实例导出的合法校验码账本，在默认实例被绝对坐标系门（非校验码门）独立拒收，主账 0→1 仍=3"

    # T09 部分模拟落账后遇冲突 → 整批原子回滚（连前面模拟可落的新边也不落入真主账）
    $d9 = Publish-IsolatedCopy 'atomic_rollback'
    $ra9 = Invoke-IsolatedRepl $d9 @('add 3 4 7', 'add 4 5 99', 'export mix', 'quit')
    $r9 = Invoke-IsolatedRepl $d9 @('add 4 5 2', 'import mix', 'ask 3 4', 'ask 4 5', 'show', 'quit')
    $ok9 = ($r9.Code -eq 0 -and $r9.Text.Contains('整批原子回滚') -and $r9.Text.Contains('ask 3→4 = ∅') -and $r9.Text.Contains('ask 4→5 = 2') -and $r9.Text.Contains('当前主账差值边（3 条'))
    Record 'T09_atomic_import_full_rollback' $ok9 "mix 中前一条 (3,4,7) 本可在模拟副本落账、后一条 (4,5,99) 与 B 的 (4,5,2) 冲突：导入整批回滚，B 的 ask 3→4 仍为 ∅、ask 4→5 仍为 2、主账仍 3 条边"

    # T10 文件名目录穿越守门
    $d10 = Publish-IsolatedCopy 'path_guard'
    $r10 = Invoke-IsolatedRepl $d10 @('export ../evil', 'import ..\x', 'quit')
    $outsideFile = Join-Path $workRoot 'evil.oledger'
    $ok10 = ($r10.Code -eq 0 -and $r10.Text.Contains('[导出拒绝]') -and $r10.Text.Contains('[导入拒绝]') -and $r10.Text.Contains('禁止路径分隔符') -and -not (Test-Path -LiteralPath $outsideFile))
    Record 'T10_ledger_filename_traversal_guard' $ok10 "export ../evil 与 import ..\\x 均被拒且目录外零文件产生"

    # T11–T14 四档正方形 2^k 双轴格沙盒（16 / 64 / 256 / 1024），每档核验 PASS 与精确压缩倍数且无会话副作用
    $scaleSpecs = @(
        @{ Idx = 11; K = 4;  N = 16;   Ratio = 8 },
        @{ Idx = 12; K = 6;  N = 64;   Ratio = 32 },
        @{ Idx = 13; K = 8;  N = 256;  Ratio = 128 },
        @{ Idx = 14; K = 10; N = 1024; Ratio = 512 }
    )
    foreach ($sp in $scaleSpecs) {
        $ds = Publish-IsolatedCopy ("scale_" + $sp.K)
        $cmdsS = @("scale $($sp.K)", 'show', 'budget', 'quit')
        $rs = Invoke-IsolatedRepl $ds $cmdsS
        $expectPair = [int64]($sp.N * ($sp.N - 1) / 2)
        $okS = ($rs.Code -eq 0 -and $rs.Text.Contains('[沙盒 PASS]') -and $rs.Text.Contains("N=2^$($sp.K)=$($sp.N)") -and $rs.Text.Contains("全配对 N(N-1)/2 = $expectPair") -and $rs.Text.Contains("精确压缩倍数 = $($sp.Ratio)，余数 0") -and $rs.Text.Contains('当前主账差值边（2 条') -and $rs.Text.Contains('预算轴：t=0，max_steps=64'))
        Record ("T{0:D2}_scale_k{1}_square_grid" -f $sp.Idx, $sp.K) $okS "$($sp.N) 节点双轴沙盒三元对账全一致、压缩倍数 $($sp.Ratio) 余 0、双射通过，且沙盒后会话主账仍 2 条边、预算 tick 仍 t=0（零副作用），exit=$($rs.Code)"
    }

    # T15 scale 参数域门拒浮点与越界 k
    $d15 = Publish-IsolatedCopy 'scale_guard'
    $r15 = Invoke-IsolatedRepl $d15 @('scale 1', 'scale 11', 'scale 3.5', 'quit')
    $ok15 = ($r15.Code -eq 0 -and $r15.Text.Contains('scale 的 k 须在 2..=10') -and $r15.Text.Contains('[用法] scale'))
    Record 'T15_scale_domain_guard' $ok15 "scale 1、scale 11 超 k∈2..10 域被拒，scale 3.5 浮点被整数解析门拒，进程干净 exit 0 不 panic"

    # T16 Int64 溢出精确保护
    $d16 = Publish-IsolatedCopy 'overflow'
    $r16 = Invoke-IsolatedRepl $d16 @('overflow', 'quit')
    $ok16 = ($r16.Code -eq 0 -and $r16.Text.Contains('[溢出 PASS]') -and $r16.Text.Contains('aux=-99') -and $r16.Text.Contains('9223372036854775806'))
    Record 'T16_int64_overflow_exact_guard' $ok16 "超 i64 终点返回 Fail(aux=-99) 哨兵不动，中间超 i64 但终点回落精确给出 i64::MAX-1=9223372036854775806（Haskell 与 Rust 裁判一致），exit=$($r16.Code)"
} finally {
    Write-Host "── 兜底恢复 model.o 原始字节并重编正向基线 ──" -ForegroundColor Yellow
    [System.IO.File]::WriteAllBytes($modelPath, $origBytes)
    $finalBuild = Invoke-ForgeBuild
    $finalHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $modelPath).Hash
    Push-Location $PSScriptRoot
    try { $fo = & "$PSScriptRoot\target\release\o-forge.exe" 2>&1; $fc = $LASTEXITCODE; $ft = ($fo | ForEach-Object { $_.ToString() }) -join "`n" } finally { Pop-Location }
    $restoreOk = ($finalHash -eq $origHash -and $finalBuild.Code -eq 0 -and $fc -eq 0 -and $ft.Contains('绿 = 16'))
    Write-Host ("  [恢复核验] model.o SHA256 一致={0}，重编 exit={1}，正向 o-forge exit={2}" -f ($finalHash -eq $origHash), $finalBuild.Code, $fc) -ForegroundColor $(if ($restoreOk) { 'Green' } else { 'Red' })
    if (-not $restoreOk) { $script:failCount++ }
    if (Test-Path -LiteralPath $workRoot) { Remove-Item -LiteralPath $workRoot -Recurse -Force -ErrorAction SilentlyContinue }
    Pop-Location
}

Write-Host ""
Write-Host ("O-FORGE GENESIS-II 套件结果：通过 {0} 项，失败 {1} 项（目标 16 = 2^4 项）" -f $passCount, $failCount) -ForegroundColor $(if ($failCount -eq 0) { 'Green' } else { 'Red' })
if ($failCount -eq 0) {
    Write-Host "O-FORGE GENESIS-II TEST ACCEPT · exit code = 0" -ForegroundColor Green
    exit 0
} else {
    Write-Host "O-FORGE GENESIS-II TEST REJECT · exit code = 1" -ForegroundColor Red
    exit 1
}
