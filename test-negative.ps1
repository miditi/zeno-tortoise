# 芝诺的龟 · 负例（违约）一键检验套件
# 跑完 6 个「本就该编译失败」的用例，全部确实失败才判 PASS（exit 0），并自动恢复默认环境重编。
# 用法：  .\test-negative.ps1
$ErrorActionPreference = 'Continue'
. "$PSScriptRoot\env.ps1"
Push-Location $PSScriptRoot

$idris2 = $env:ZENO_IDRIS2
$cargo  = $env:ZENO_CARGO
$results = @()
$allPass = $true

function Add-Result($id, $desc, $code, $expectOk, $outText) {
    # expectOk = $false 表示「预期编译失败（code -ne 0）」
    $ok = if ($expectOk) { $code -eq 0 } else { $code -ne 0 }
    $script:allPass = $script:allPass -and $ok
    $script:results += [pscustomobject]@{
        编号 = $id
        检验项 = $desc
        实际退出码 = $code
        预期 = $(if ($expectOk) { 'exit 0' } else { 'exit <> 0（拒绝编译）' })
        判定 = $(if ($ok) { 'PASS' } else { 'FAIL' })
    }
    Write-Host "[$id] $(if ($ok) { 'PASS' } else { 'FAIL' }) ($desc)：实际退出码 $code" -ForegroundColor $(if ($ok) { 'Green' } else { 'Red' })
    $firstErr = ($outText -split "`r?`n") | Where-Object { $_ -match 'Error|Mismatch|LTE|covering|契约违反|预算违反' } | Select-Object -First 2
    foreach ($l in $firstErr) { Write-Host "     $l" -ForegroundColor DarkGray }
}

try {
    $cases = @(
        @{ id='NC1'; file='idris\TmpNeg1.idr'; body="module TmpNeg1`nimport Core`nbad : IsZero VoidState`nbad = ZeroScalar`n"; desc='给 VoidState 造 ZeroScalar 证人（企图把 ∅ 赋 0）' },
        @{ id='NC2'; file='idris\TmpNeg2.idr'; body="module TmpNeg2`nimport Core`nbad : Cut 9`nbad = MkCut 1 11`n"; desc='分母上限 N=9 时强写刻度 1/11（域外刻度进 Cut 类型）' },
        @{ id='NC3'; file='idris\TmpNeg3.idr'; body="module TmpNeg3`nimport Core`nbad : Int`nbad = sumLedger [MkLedgerScalar 10, VoidState]`n"; desc='把 VoidState(∅) 直接塞进 sumLedger 金额求和列表' },
        @{ id='NC4'; file='idris\TmpNeg4.idr'; body="module TmpNeg4`nimport Core`n%default total`nbad : TransferKind -> Int`nbad QuadrantShift = 0`nbad SpacetimeShift = 1`n"; desc='total 约束下只匹配 2/4 种转移（漏 LevelShift、NumericShift）' }
    )
    foreach ($c in $cases) {
        Set-Content -LiteralPath $c.file -Value $c.body -Encoding utf8
        $rel = 'idris/' + (Split-Path $c.file -Leaf)
        $out = & $idris2 --check --source-dir idris --build-dir build\neg_check $rel 2>&1 | Out-String
        $code = $LASTEXITCODE
        Add-Result $c.id $c.desc $code $false $out
        Remove-Item -LiteralPath $c.file -Force -ErrorAction SilentlyContinue
    }

    $env:ZENO_T = '101'
    $outZ1 = & $cargo build --release --offline 2>&1 | Out-String
    $codeZ1 = $LASTEXITCODE
    Add-Result 'Z1' 'Zig comptime 停机契约违约（ZENO_T=101 > n^c=100）' $codeZ1 $false $outZ1
    Remove-Item Env:ZENO_T -ErrorAction SilentlyContinue

    $env:ZENO_S = '11'
    $outZ2 = & $cargo build --release --offline 2>&1 | Out-String
    $codeZ2 = $LASTEXITCODE
    Add-Result 'Z2' 'Zig comptime 空间预算违约（ZENO_S=11 > T=10）' $codeZ2 $false $outZ2
    Remove-Item Env:ZENO_S -ErrorAction SilentlyContinue
} finally {
    Remove-Item Env:ZENO_T -ErrorAction SilentlyContinue
    Remove-Item Env:ZENO_S -ErrorAction SilentlyContinue
    Remove-Item "$PSScriptRoot\build\neg_check" -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host "`n[恢复] 按默认参数 ZENO_N=10 ZENO_C=2 ZENO_T=10 ZENO_S=8 重新构建..." -ForegroundColor Yellow
    & $cargo build --release --offline 2>&1 | Out-Null
    $restoreCode = $LASTEXITCODE
    Pop-Location
}

$results | Format-Table -AutoSize
if ($allPass -and $restoreCode -eq 0) {
    Write-Host "NEGATIVE SUITE PASS（6/6 违约均被拒绝，默认构建已恢复 exit 0）" -ForegroundColor Green
    exit 0
} else {
    Write-Host "NEGATIVE SUITE FAIL" -ForegroundColor Red
    exit 1
}
