# 二幂判据自检（4 门 = 2²，一条约束一个检验点）
# 判据尾单词：DYADIC_SPLIT_GATE_OK
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$env:PATH = 'C:\Windows\System32;C:\Windows'
$pass = 0; $fail = 0
function Check($name, $ok, $detail) {
    if ($ok) { $script:pass++; Write-Output "[PASS] $name :: $detail" }
    else { $script:fail++; Write-Output "[FAIL] $name :: $detail" }
}
function Get-Utf8($p) { [System.IO.File]::ReadAllText($p, [System.Text.Encoding]::UTF8) }

# G1 只用包内工具链重建
Push-Location $root
& "$root\tools\rust\bin\cargo.exe" build --release --offline --bin dyadic-split 2>&1 | Out-Null
$c1 = $LASTEXITCODE
Pop-Location
$exe = "$root\target\release\dyadic-split.exe"
Check 'G1 包内工具链重建' (($c1 -eq 0) -and (Test-Path $exe)) "cargo_exit=$c1 exe=$(Test-Path $exe)"

# G2 自主跑完并给判据尾
$led = Join-Path $env:TEMP 'dyadic_gate.ledger'
$out = '' | & $exe --seed 20261229 --ledger $led 2>&1
$c2 = $LASTEXITCODE
$ok2 = ($c2 -eq 0) -and ($out -match 'DYADIC_SPLIT_OK')
Check 'G2 自主完成' $ok2 "exit=$c2 判据尾在场=$($out -match 'DYADIC_SPLIT_OK')"

$L = Get-Utf8 $led
# G3 四条结构性判据数值必须在场且为定值（K1违例0 / K2 3^k=4解0 / K4 等势0 / K6 三分档0）
$m1 = [regex]::Match($L, 'K1 .*违例=(\d+)')
$m2 = [regex]::Match($L, 'K2 .*3\^k=4 整数解个数=(\d+)')
$m4 = [regex]::Match($L, 'K4 .*等势划法=(\d+)')
$m6 = [regex]::Match($L, 'K6 .*三分第 1 层就整除的档数=(\d+)')
$ok3 = $m1.Success -and $m2.Success -and $m4.Success -and $m6.Success -and
       ($m1.Groups[1].Value -eq '0') -and ($m2.Groups[1].Value -eq '0') -and
       ($m4.Groups[1].Value -eq '0') -and ($m6.Groups[1].Value -eq '0')
Check 'G3 四条结构判据定值在场' $ok3 "K1违例=$($m1.Groups[1].Value) K2解3=$($m2.Groups[1].Value) K4等势=$($m4.Groups[1].Value) K6三分=$($m6.Groups[1].Value)"

# G4 同 seed 两遍逐字节一致（哈希链确定性，计时不入链）
$led2 = Join-Path $env:TEMP 'dyadic_gate2.ledger'
'' | & $exe --seed 20261229 --ledger $led2 2>&1 | Out-Null
$h1 = (Get-FileHash $led -Algorithm SHA256).Hash.ToLower()
$h2 = (Get-FileHash $led2 -Algorithm SHA256).Hash.ToLower()
$t1 = (Get-Utf8 $led) -replace '耗时_ms=\d+', 'X'
$t2 = (Get-Utf8 $led2) -replace '耗时_ms=\d+', 'X'
Check 'G4 同 seed 可复现' (($h1 -eq $h2) -and ($t1 -eq $t2)) "sha1=$($h1.Substring(0,12)) sha2=$($h2.Substring(0,12))"

Write-Output "=== dyadic gate summary: PASS=$pass FAIL=$fail ==="
if ($fail -eq 0) { Write-Output 'DYADIC_SPLIT_GATE_OK'; exit 0 } else { Write-Output 'DYADIC_SPLIT_GATE_FAIL'; exit 2 }
