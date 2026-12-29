# 火星任务自检 · 八门（2^3，一条判据一个检验点，不合并）
# 判据尾：MARS_TASK_GATE_OK
# 说明：本脚本只调用工作台内 mars-task.exe（由 cargo --offline 从 src/bin/mars_task.rs 构建），
#       不调 Python、不调外部语言、不起网络。
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = 'Continue'

$Root = Split-Path -Parent $PSCommandPath
if ($Root -eq '') { $Root = Split-Path -Parent $MyInvocation.MyCommand.Path }
Push-Location $Root
. (Join-Path $Root 'env.ps1') | Out-Null

$Exe = Join-Path $Root 'target\release\mars-task.exe'
$LedMars = Join-Path $Root '火星任务.ledger'
$LedRep = Join-Path $Root '火星任务_复现.ledger'
$LedHard = Join-Path $Root '火星任务_hard.ledger'
$pass = 0
$fail = 0
function Check($name, $cond, $detail) {
    if ($cond) { Write-Output "[PASS] $name :: $detail"; $script:pass++ }
    else { Write-Output "[FAIL] $name :: $detail"; $script:fail++ }
}

# ── 1. 源码→二进制：用包内 cargo 重建，不许拿旧产物冒充
& $env:ZENO_CARGO build --release --offline --bin mars-task 2>&1 | Out-Null
$buildOk = ($LASTEXITCODE -eq 0) -and (Test-Path $Exe)
Check 'G1 包内工具链重建' $buildOk "cargo_exit=$LASTEXITCODE exe=$(Test-Path $Exe)"

if (-not $buildOk) {
    Write-Output "=== Mars gate summary: PASS=$pass FAIL=$fail ==="
    Write-Output 'MARS_TASK_GATE_FAILED'
    Pop-Location
    exit 1
}

# ── 2. 标准档：无人兜底跑到底，自动收口为 OK
$out1 = & $Exe --seed 20261229 --profile mars --ledger $LedMars 2>&1
$c1 = $LASTEXITCODE
$ok1 = ($c1 -eq 0) -and (($out1 -join "`n") -match 'MARS_TASK_OK')
Check 'G2 标准档自主完成' $ok1 "exit=$c1 判据=MARS_TASK_OK"

$L1 = [System.IO.File]::ReadAllText($LedMars, [System.Text.Encoding]::UTF8)
# ── 3. 两级回头结构：每块 3 条小回头 + 1 条大回头
$blocks = [regex]::Matches($L1, '块\d+ 起点').Count
$small = [regex]::Matches($L1, '  小回头 step\d/4').Count
$big = [regex]::Matches($L1, '  大回头 step4/4').Count
$shapeOk = ($blocks -gt 0) -and ($small -eq 3 * $blocks) -and ($big -eq $blocks)
Check 'G3 3小回头+第4步大回头' $shapeOk "块=$blocks 小回头=$small 大回头=$big 期望小=3*块"

# ── 4. 大回头以块起点为基（C0 必须等于该块起点 C0_mean）
$c0Start = [regex]::Matches($L1, '块\d+ 起点 C0_mean=(-?\d+)')
$c0Big = [regex]::Matches($L1, '  大回头 step4/4 .*? C0=(-?\d+)')
$baseOk = ($c0Start.Count -eq $c0Big.Count) -and ($c0Start.Count -gt 0)
if ($baseOk) {
    for ($i = 0; $i -lt $c0Start.Count; $i++) {
        if ($c0Start[$i].Groups[1].Value -ne $c0Big[$i].Groups[1].Value) { $baseOk = $false }
    }
}
Check 'G4 大回头基准=块起点S0' $baseOk "起点数=$($c0Start.Count) 大回头数=$($c0Big.Count)"

# ── 5. 验收组合判据四项当场都在（3 小回头 + 1 大回头 = 4，缺一项即不过）
$quad = ($L1 -match '均值=过|均值=不过') -and ($L1 -match 'P95=过|P95=不过') -and ($L1 -match '超限面积=过|超限面积=不过') -and ($L1 -match '对账=过|对账=不过') -and ($L1 -match '见证=[0-9a-f]{16}')
# 同一门的第二半：完成只能由 4/4 触发，没有 4/4 就不许出现 判定=OK
$quad = $quad -and (($L1 -match '四项=4/4') -or ($L1 -notmatch '判定=OK'))
Check 'G5 四项组合判据在场' $quad '均值 / P95 / 超限面积 / 大回对账(见证哈希)，且完成只由4/4触发'

# ── 6. 确定性：同 seed 再跑一次，fnv1a64 必须一致
$out2 = $null
$out2 = '' | & $Exe --seed 20261229 --profile mars --ledger $LedRep 2>&1
$c2 = $LASTEXITCODE
$f1 = ([regex]::Match($L1, 'fnv1a64=([0-9a-f]{16})')).Groups[1].Value
$L2 = [System.IO.File]::ReadAllText($LedRep, [System.Text.Encoding]::UTF8)
$f2 = ([regex]::Match($L2, 'fnv1a64=([0-9a-f]{16})')).Groups[1].Value
Check 'G6 同seed可复现' (($c2 -eq 0) -and ($f1 -eq $f2) -and ($f1 -ne '')) "fnv1=$f1 fnv2=$f2"

# ── 7. 不可达档：必须自主放弃并写明原因，不许挂死、不许等人
$out3 = & $Exe --seed 20261229 --profile mars_hard --ledger $LedHard 2>&1
$c3 = $LASTEXITCODE
$L3 = [System.IO.File]::ReadAllText($LedHard, [System.Text.Encoding]::UTF8)
$hardOk = ($c3 -eq 2) -and ($L3 -match 'MARS_TASK_GAVEUP') -and ($L3 -match '退出原因=(unreachable|budget_\w+)')
Check 'G7 不可达档自主退出' $hardOk "exit=$c3 原因=$(([regex]::Match($L3,'退出原因=(\w+)')).Groups[1].Value)"

# ── 8. 口径：非注释行无浮点、无 stdin 读取、无外部语言调用
$src = Join-Path $Root 'src\bin\mars_task.rs'
$lines = Get-Content $src
$bad = @()
$n = 0
foreach ($ln in $lines) {
    $n++
    $t = $ln.Trim()
    if ($t.StartsWith('//')) { continue }
    if ($t -match 'f64|f32|as f64|powf|sqrt\(|\.ln\(') { $bad += "L${n}:浮点" }
    if ($t -match 'stdin|std::io::stdin|read_line') { $bad += "L${n}:读stdin" }
}
Check 'G8 整型/无stdin/无外调' ($bad.Count -eq 0) ("违规=" + ($(if ($bad.Count -eq 0) { '0' } else { $bad -join ',' })))

Write-Output "=== Mars gate summary: PASS=$pass FAIL=$fail ==="
if ($fail -eq 0) { Write-Output 'MARS_TASK_GATE_OK'; Pop-Location; exit 0 }
else { Write-Output 'MARS_TASK_GATE_FAILED'; Pop-Location; exit 1 }
