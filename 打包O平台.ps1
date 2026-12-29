# 打包O平台.ps1 —— 把 F:\O\zeno-tortoise 整个 O 平台打成可带走的自包含压缩包
# 默认包含：源码、四腿工具链 + Lean + 便携 PowerShell 7 + 7-Zip、dist、hand、docs、bench、target 等
# 默认不包含：build（可重建中间物）、旧的 O-Platform-portable_* 包；-Slim 可再排除 bench（2.6 GB）
# 用法：
#   .\打包O平台.ps1                 # 默认输出 dist\O-Platform-portable_<时间>.zip（7z fast, level 1）
#   .\打包O平台.ps1 -Format 7z -Level 5 -Output F:\carry\O-Platform.7z
#   .\打包O平台.ps1 -Slim -DryRun    # 只看会收哪些顶层项，不真正压缩
[CmdletBinding()]
param(
    [string]$Output = '',
    [ValidateSet('zip','7z')][string]$Format = 'zip',
    [ValidateRange(0,9)][int]$Level = 1,
    [switch]$Slim,
    [switch]$IncludeBuild,
    [switch]$DryRun,
    [switch]$Force
)
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$seven = Join-Path $Root 'tools\7zip\7z.exe'
if (-not (Test-Path -LiteralPath $seven)) { throw "missing bundled 7z: $seven" }
if ($Output -eq '') {
    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $outDir = Join-Path $Root 'dist'
    if (-not (Test-Path -LiteralPath $outDir)) { New-Item -ItemType Directory -Force -Path $outDir | Out-Null }
    $Output = Join-Path $outDir ("O-Platform-portable_{0}.{1}" -f $stamp, $Format)
} elseif (-not [System.IO.Path]::IsPathRooted($Output)) {
    $Output = Join-Path $Root $Output
}
if (Test-Path -LiteralPath $Output) {
    if (-not $Force) { throw "output exists (use -Force): $Output" }
    Remove-Item -LiteralPath $Output -Force
}
$skipNames = @('.git')
if (-not $IncludeBuild) { $skipNames += 'build' }
if ($Slim) { $skipNames += 'bench' }
$items = @()
foreach ($e in (Get-ChildItem -LiteralPath $Root -Force | Sort-Object Name)) {
    $leaf = $e.Name
    if ($skipNames -contains $leaf) { continue }
    if ($leaf -like 'O-Platform-portable_*') { continue }
    $items += $leaf
}
$tmpBase = if ($env:TEMP) { $env:TEMP } else { [System.IO.Path]::GetTempPath() }
$tmpDir = Join-Path $tmpBase ('OPlatform_pack_' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force -Path $tmpDir | Out-Null
$tmpArchive = Join-Path $tmpDir ('platform.' + $Format)
Write-Output ("[O-PLATFORM-PACK] root={0}" -f $Root)
Write-Output ("[O-PLATFORM-PACK] output={0}" -f $Output)
Write-Output ("[O-PLATFORM-PACK] format={0} level={1} slim={2} include_build={3}" -f $Format, $Level, [bool]$Slim, [bool]$IncludeBuild)
Write-Output ("[O-PLATFORM-PACK] top_items={0}: {1}" -f $items.Count, ($items -join ' | '))
if ($DryRun) {
    Remove-Item -LiteralPath $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
    Write-Output '[O-PLATFORM-PACK] DRY_RUN only; no archive written'
    Write-Output 'O_PLATFORM_PACK_DRY_RUN_OK'
    exit 0
}
$argsList = @('a', ("-t{0}" -f $Format), ("-mx={0}" -f $Level), '-mmt=on', '-bso0', '-bsp0', '-xr!O-Platform-portable_*', $tmpArchive)
$argsList += $items
Push-Location -LiteralPath $Root
try {
    & $seven @argsList
    $code = $LASTEXITCODE
} finally { Pop-Location }
if ($code -ge 2 -or -not (Test-Path -LiteralPath $tmpArchive)) {
    Remove-Item -LiteralPath $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
    Write-Output ("O_PLATFORM_PACK_FAIL seven_exit={0}" -f $code)
    exit 1
}
$outParent = Split-Path -Parent $Output
if (-not (Test-Path -LiteralPath $outParent)) { New-Item -ItemType Directory -Force -Path $outParent | Out-Null }
Move-Item -LiteralPath $tmpArchive -Destination $Output -Force
Remove-Item -LiteralPath $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
$fi = Get-Item -LiteralPath $Output
$sha = (Get-FileHash -LiteralPath $Output -Algorithm SHA256).Hash.ToLowerInvariant()
$shaFile = $Output + '.sha256.txt'
[System.IO.File]::WriteAllText($shaFile, ($sha + '  ' + $fi.Name + "`n"), (New-Object System.Text.UTF8Encoding($false)))
Write-Output ("[O-PLATFORM-PACK] bytes={0} sha256={1}" -f $fi.Length, $sha)
Write-Output ("[O-PLATFORM-PACK] sha_file={0}" -f $shaFile)
Write-Output 'O_PLATFORM_PACK_OK'
exit 0
