# 芝诺的龟 · 一键构建并运行：  .\run.ps1
. "$PSScriptRoot\env.ps1"
& "$PSScriptRoot\build.ps1"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& "$PSScriptRoot\target\release\zeno-tortoise.exe"
exit $LASTEXITCODE