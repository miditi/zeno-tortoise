# O 模型 · 一键构建并运行（四语言硬门禁）：
#   .\run-omodel.ps1            # 增量构建 + 运行
#   .\run-omodel.ps1 -Clean     # 清 target/build 从零构建 + 运行
param([switch]$Clean)
$ErrorActionPreference = 'Continue'
. "$PSScriptRoot\env.ps1"
Push-Location $PSScriptRoot
try {
    if ($Clean) {
        & "$PSScriptRoot\clean.ps1"
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    }
    & $env:ZENO_CARGO build --release --offline --bin omodel
    $buildCode = $LASTEXITCODE
    if ($buildCode -ne 0) {
        Write-Host "[run-omodel] 构建被拒绝（证明壳或 comptime 契约违约）exit = $buildCode" -ForegroundColor Red
        exit $buildCode
    }

    # 链接卫生核验：omodel.exe 只挂 omodel_haskell.dll，不得串入旧 haskell_core.dll（避免双 Haskell RTS 同进程）
    $objdump = $env:ZENO_OBJDUMP
    if (-not $objdump -or -not (Test-Path -LiteralPath $objdump)) {
        $objdump = Join-Path $PSScriptRoot 'tools\mingw\bin\objdump.exe'
    }
    if (Test-Path $objdump) {
        $deps = & $objdump -p "$PSScriptRoot\target\release\omodel.exe" | Select-String -SimpleMatch 'DLL Name'
        if ($deps | Select-String -SimpleMatch 'haskell_core.dll') {
            Write-Host "[拒绝] omodel.exe 串链了旧 haskell_core.dll（违反单 RTS 隔离）" -ForegroundColor Red
            exit 1
        }
        if (-not ($deps | Select-String -SimpleMatch 'omodel_haskell.dll')) {
            Write-Host "[拒绝] omodel.exe 未链接 omodel_haskell.dll（FFI 库未生效）" -ForegroundColor Red
            exit 1
        }
    }

    & "$PSScriptRoot\target\release\omodel.exe"
    $code = $LASTEXITCODE
    Write-Host ""
    Write-Host "[run-omodel] omodel.exe 最终 exit code = $code" -ForegroundColor $(if ($code -eq 0) { 'Green' } else { 'Red' })
    exit $code
} finally {
    Pop-Location
}
