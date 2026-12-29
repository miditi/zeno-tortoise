# 芝诺的龟 · 清理构建物（保留 tools\ 工具链与源码）：  .\clean.ps1
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
foreach ($d in 'target', 'build') {
    $p = Join-Path $Root $d
    if (Test-Path $p) { Remove-Item $p -Recurse -Force; Write-Host "removed $d\" }
}
foreach ($f in 'haskell\src\Lib.o', 'haskell\src\Lib.hi', 'haskell\src\Lib_stub.o', 'haskell\src\Lib_stub.h',
              'haskell\src\OModel.o', 'haskell\src\OModel.hi', 'haskell\src\OModel_stub.o', 'haskell\src\OModel_stub.h',
              'idris\OForgeContract.idr', 'zig\oforge_config.zig') {
    $p = Join-Path $Root $f
    if (Test-Path $p) { Remove-Item $p -Force }
}
Write-Host "clean done (tools\ 与源码未动)"