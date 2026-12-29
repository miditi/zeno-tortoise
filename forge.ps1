# O-Forge · 人的唯一一键入口（不用知道 Idris / Zig / GHC 怎么调）：
#   .\forge.ps1             # 增量锻造（只改 model.o 时自动重生成四语代码）+ 运行 16 格铁砧自检
#   .\forge.ps1 -Clean      # 清空 build/target 从零锻造 + 运行
#   .\forge.ps1 -Repl       # 锻造完成后直接进交互铁砧提示符 O>（或 -Clean -Repl）
# 也可以直接：cargo run --release --offline          （Cargo default-run 已指向 o-forge）
#            cargo run --release --offline -- repl   （cargo 一键进交互铁砧）
[CmdletBinding()]
param(
    [switch]$Clean,
    [switch]$Repl
)

$ErrorActionPreference = 'Continue'
. "$PSScriptRoot\env.ps1"
Push-Location $PSScriptRoot
try {
    if ($Clean) {
        & "$PSScriptRoot\clean.ps1"
    }

    Write-Host "═══ O-Forge 铁砧开炉（model.o → Idris + Zig + Haskell + Rust 四锤自动归一）═══" -ForegroundColor Cyan
    & $env:ZENO_CARGO build --release --offline --bin o-forge
    $buildCode = $LASTEXITCODE
    if ($buildCode -ne 0) {
        Write-Host "[O-Forge] 构建被拒：模型声明或契约证明未通过（改 model.o 后重跑本命令即可）exit = $buildCode" -ForegroundColor Red
        exit $buildCode
    }

    # 链接卫生硬门：o-forge.exe 只准挂 oforge_haskell.dll，绝不能串入 omodel_haskell.dll 或 haskell_core.dll（单 RTS）
    $exe = "$PSScriptRoot\target\release\o-forge.exe"
    $objdump = $env:ZENO_OBJDUMP
    if (-not $objdump -or -not (Test-Path -LiteralPath $objdump)) {
        $objdump = Join-Path $PSScriptRoot 'tools\mingw\bin\objdump.exe'
    }
    if (Test-Path $objdump) {
        $deps = & $objdump -p $exe | Select-String -SimpleMatch 'DLL Name'
        foreach ($bad in 'omodel_haskell.dll', 'haskell_core.dll') {
            if ($deps | Select-String -SimpleMatch $bad) {
                Write-Host "[O-Forge 拒绝] o-forge.exe 串链了 $bad（破坏单 Haskell RTS 隔离）" -ForegroundColor Red
                exit 1
            }
        }
        if (-not ($deps | Select-String -SimpleMatch 'oforge_haskell.dll')) {
            Write-Host "[O-Forge 拒绝] o-forge.exe 未链接 oforge_haskell.dll" -ForegroundColor Red
            exit 1
        }
        $depNames = ($deps | ForEach-Object { $_.Line.Trim() }) -join ', '
        Write-Host "[O-Forge 链接核验] 外部 Haskell 动态库依赖：仅 oforge_haskell.dll（无串链、单进程单 RTS）" -ForegroundColor DarkGray
    }

    if ($Repl) {
        & $exe repl
        $code = $LASTEXITCODE
        Write-Host "[forge] 交互铁砧退出，exit code = $code" -ForegroundColor $(if ($code -eq 0) { 'Green' } else { 'Red' })
        exit $code
    }

    & $exe
    $code = $LASTEXITCODE
    Write-Host "[forge] o-forge.exe 最终 exit code = $code" -ForegroundColor $(if ($code -eq 0) { 'Green' } else { 'Red' })
    exit $code
} finally {
    Pop-Location
}
