# 火星任务 · 独立包自检（八门，2^3，一条判据一个检验点）
# 判据尾：MARS_TASK_STANDALONE_OK
# 本包自带 exe，不需要 rustc / cargo / python：只靠 Windows 自带 PowerShell 就能验。
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = 'Continue'

$Root = Split-Path -Parent $PSCommandPath
$Exe = Join-Path $Root '火星任务.exe'
$Led1 = Join-Path $Root '跑一遍_标准.ledger'
$Led2 = Join-Path $Root '跑两遍_复现.ledger'
$Led3 = Join-Path $Root '跑一遍_不可达.ledger'
$pass = 0; $fail = 0
function Check($name, $cond, $detail) {
    if ($cond) { Write-Output "[PASS] $name :: $detail"; $script:pass++ }
    else { Write-Output "[FAIL] $name :: $detail"; $script:fail++ }
}
function Sha($p) { (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash }
function Get-Utf8($p) { if (Test-Path -LiteralPath $p) { [System.IO.File]::ReadAllText($p, [System.Text.Encoding]::UTF8) } else { '' } }

Write-Output "PATH（自证不靠外部工具链）= $env:PATH"

# G1 二进制自洽：exe 在，且与随包 SHA256SUMS 记的哈希一致
$sums = Join-Path $Root 'SHA256SUMS.txt'
$ok1 = Test-Path -LiteralPath $Exe
$detail1 = "exe=$(Test-Path -LiteralPath $Exe)"
if ($ok1 -and (Test-Path -LiteralPath $sums)) {
    $exeSha = Sha $Exe
    $listed = ((Get-Utf8 $sums) -split "`n" | Where-Object { $_ -match '火星任务\.exe' })
    if ($listed) {
        $want = ($listed.Trim() -split '\s+')[0].ToUpper()
        $ok1 = ($want -eq $exeSha)
        $detail1 = "sha=$($exeSha.Substring(0,16))… 清单=$($want.Substring(0,16))…"
    }
}
Check 'G1 二进制与清单一致' $ok1 $detail1

if (-not (Test-Path -LiteralPath $Exe)) {
    Write-Output "=== standalone summary: PASS=$pass FAIL=$fail ==="
    Write-Output 'MARS_TASK_STANDALONE_FAILED'
    exit 1
}

# G2 标准档：无人兜底跑到底，自己收口
$o1 = & $Exe --seed 20261229 --profile mars --ledger $Led1 2>&1
$c1 = $LASTEXITCODE
Check 'G2 标准档自主完成' (($c1 -eq 0) -and (($o1 -join "`n") -match 'MARS_TASK_OK')) "exit=$c1 判据=MARS_TASK_OK"

$L1 = Get-Utf8 $Led1
# G3 两级回头结构：每块 3 次小回头 + 第 4 步大回头
$blocks = [regex]::Matches($L1, '块\d+ 起点').Count
$small = [regex]::Matches($L1, '  小回头 step\d/4').Count
$big = [regex]::Matches($L1, '  大回头 step4/4').Count
Check 'G3 3小回头+第4步大回头' (($blocks -gt 0) -and ($small -eq 3 * $blocks) -and ($big -eq $blocks)) "块=$blocks 小=$small 大=$big"

# G4 大回头基准 = 该块起点 S0
$c0s = [regex]::Matches($L1, '块\d+ 起点 C0_mean=(-?\d+)')
$c0b = [regex]::Matches($L1, '  大回头 step4/4 .*? C0=(-?\d+)')
$ok4 = ($c0s.Count -eq $c0b.Count) -and ($c0s.Count -gt 0)
if ($ok4) { for ($i = 0; $i -lt $c0s.Count; $i++) { if ($c0s[$i].Groups[1].Value -ne $c0b[$i].Groups[1].Value) { $ok4 = $false } } }
Check 'G4 大回头基准=块起点S0' $ok4 "起点=$($c0s.Count) 大回头=$($c0b.Count)"

# G5 四项组合判据逐项在场（3 小回头 + 1 大回头 = 4），不许只看均值
$ok5 = ($L1 -match '均值=过|均值=不过') -and ($L1 -match 'P95=过|P95=不过') -and ($L1 -match '超限面积=过|超限面积=不过') -and ($L1 -match '对账=过|对账=不过') -and ($L1 -match '见证=[0-9a-f]{16}')
$ok5 = $ok5 -and (($L1 -match '四项=4/4') -or ($L1 -notmatch '判定=OK'))
Check 'G5 四项组合判据在场' $ok5 '均值 / P95 / 超限面积 / 大回对账(见证哈希)'

# G6 同 seed 两次，fnv1a64 必须一样（整数确定性）
'' | & $Exe --seed 20261229 --profile mars --ledger $Led2 > $null
$c2 = $LASTEXITCODE
$f1 = ([regex]::Match($L1, 'fnv1a64=([0-9a-f]{16})')).Groups[1].Value
$f2 = ([regex]::Match((Get-Utf8 $Led2), 'fnv1a64=([0-9a-f]{16})')).Groups[1].Value
Check 'G6 同seed可复现' (($c2 -eq 0) -and ($f1 -eq $f2) -and ($f1 -ne '')) "fnv1=$f1 fnv2=$f2"

# G7 目标不可达：自主退出并写原因，不许挂死等人
& $Exe --seed 20261229 --profile mars_hard --ledger $Led3 > $null
$c3 = $LASTEXITCODE
$L3 = Get-Utf8 $Led3
$ok7 = ($c3 -eq 2) -and ($L3 -match 'MARS_TASK_GAVEUP') -and ($L3 -match '退出原因=(unreachable|budget_\w+)')
Check 'G7 不可达档自主退出' $ok7 "exit=$c3 原因=$(([regex]::Match($L3,'退出原因=(\w+)')).Groups[1].Value)"

# G8 口径：源码非注释行无浮点、无 stdin 读取
$src = Join-Path $Root 'src\mars_task.rs'
$bad = @(); $n = 0
foreach ($ln in (Get-Content -LiteralPath $src)) {
    $n++; $t = $ln.Trim()
    if ($t.StartsWith('//')) { continue }
    if ($t -match 'f64|f32|as f64|powf|sqrt\(|\.ln\(') { $bad += "L${n}:浮点" }
    if ($t -match 'stdin|read_line') { $bad += "L${n}:stdin" }
}
Check 'G8 整型/无stdin' ($bad.Count -eq 0) ("违规=" + $(if ($bad.Count -eq 0) { '0' } else { $bad -join ',' }))

Write-Output "=== standalone summary: PASS=$pass FAIL=$fail ==="
if ($fail -eq 0) { Write-Output 'MARS_TASK_STANDALONE_OK'; exit 0 } else { Write-Output 'MARS_TASK_STANDALONE_FAILED'; exit 1 }
