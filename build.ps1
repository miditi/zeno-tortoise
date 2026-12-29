# 芝诺的龟 · 一键构建：  .\build.ps1        （默认 Release）
# 违反契约的演示：       $env:ZENO_T=101; .\build.ps1    → 预期在 Zig 层编译失败
$ErrorActionPreference = 'Continue'
. "$PSScriptRoot\env.ps1"
Push-Location $PSScriptRoot
try {
    & $env:ZENO_CARGO build --release --offline
    $code = $LASTEXITCODE
    if ($code -eq 0) {
        Write-Host ''
        Write-Host "[build] OK -> o-forge.exe / omodel.exe / zeno-tortoise.exe 均在 target\release\" -ForegroundColor Green
    } else {
        Write-Host "[build] FAILED (exit $code)" -ForegroundColor Red
    }
    exit $code
} finally {
    Pop-Location
}