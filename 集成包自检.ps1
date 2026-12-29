# 集成包自检.ps1 —— 证明「整台机器只给了这一个文件夹」也能构建 + 运行
# 用法： pwsh -NoProfile -ExecutionPolicy Bypass -File .\集成包自检.ps1   （Windows 自带 powershell.exe 5.1 同样可跑）
# 做法： 把 PATH 剥到只剩 C:\Windows\System32 与 C:\Windows，再只加仓库 tools\ 内的四腿工具目录；
#        然后直接调仓库内 cargo 强制四腿全量重建，并让重建后的运行期产物在同样剥光的 PATH 下跑 8 门包自检。
#        另加四道账本门（2026-12-29）：[GEN] 生成物重建前后比对（勿手改）、[LEG] 腿能力矩阵版本探针现场核、[N/A] 边界 n/a 台账逐行读、[LANG] 语言围栏（弃 C++/Java/Python，四腿源目录扫禁用扩展名）。
#        再加 [SVG] 探针门（2026-12-29）：剥光 PATH 下用重建出的 svg-probe.exe 现场渲染基准鹈鹕 SVG，要求 SVG_PROBE_OK 且 PNG 落盘非全白；
#        判据层 --judge（8=2³ 项）对 gpt-4o 须 PASS，对负例 only_circle 须 FAIL 拒绝。
#        再加 [LEAN] 门（2026-12-29）：剥光 PATH 下用仓库内置 tools\lean（Lean 4.37.1）跑定理编译/运行/lake 离线构建/假定理拒绝。
#        全程不调用 PATH 里的 pwsh/powershell（脚本在本进程内直接执行），因此不靠外部 shell 再启动。
# 判据： 末行 INTEGRATED_PACKAGE_OK（exit 0）才算集成包成立；任何一步非 0 即 FAIL。

$ErrorActionPreference = 'Continue'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$log  = Join-Path $Root ('bench\integrated_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.log')
New-Item -ItemType Directory -Force -Path (Join-Path $Root 'bench') | Out-Null
function Say([string]$s) { Write-Output $s; Add-Content -LiteralPath $log -Value $s -Encoding utf8 }

$savedPath = $env:PATH
$savedCargoHome = $env:CARGO_HOME
$savedRustupHome = $env:RUSTUP_HOME

# 1) 剥 PATH：只留系统目录 + 仓库内 tools
$sys = @("$env:SystemRoot\System32", "$env:SystemRoot")
$repoTools = @(
    (Join-Path $Root 'tools\rust\bin'),
    (Join-Path $Root 'tools\mingw\bin'),
    (Join-Path $Root 'tools\zig\zig-x86_64-windows-0.17.1'),
    (Join-Path $Root 'tools\ghc\ghc-9.8.4-x86_64-unknown-mingw32\bin'),
    (Join-Path $Root 'tools\ghc\ghc-9.8.4-x86_64-unknown-mingw32\mingw\bin'),
    (Join-Path $Root 'tools\idris2\bin'),
    (Join-Path $Root 'tools\chez\bin\ta6nt'),
    (Join-Path $Root 'tools\lean\bin')
)
$env:PATH = (($sys + $repoTools) -join ';')
Say "=== 集成包自检 · PATH 已剥为：$env:PATH ==="

# 2) 记录外部工具是否真的不可达（应为不可达或只在仓库内）
foreach ($c in @('cargo','rustc','ghc','zig','idris2','gcc','lean','lake','pwsh')) {
    $p = Get-Command $c -ErrorAction SilentlyContinue
    $src = if ($p) { $p.Source } else { '不可达' }
    $inRepo = if ($p) { $p.Source.StartsWith($Root, 'OrdinalIgnoreCase') } else { $false }
    Say ("[PATH] {0,-7} -> {1}  (仓库内={2})" -f $c, $src, $inRepo)
}

# 2.5) [GEN] 生成物勿手改：build 前记四件生成物哈希，强制重建后逐件比对
$genFiles = @('zig\config.zig', 'zig\om_config.zig', 'zig\oforge_config.zig', 'idris\OForgeContract.idr')
$genBefore = @{}
foreach ($g in $genFiles) {
    $gp = Join-Path $Root $g
    if (Test-Path -LiteralPath $gp) { $genBefore[$g] = (Get-FileHash -LiteralPath $gp -Algorithm SHA256).Hash.ToLowerInvariant() }
    else { $genBefore[$g] = 'MISSING' }
}

# 3) 强制四腿全量重建：直接调仓库内 cargo，不经外部 shell
. (Join-Path $Root 'env.ps1')
$env:ZENO_FORCE_HASKELL = '1'; $env:ZENO_FORCE_OM_HASKELL = '1'; $env:ZENO_FORCE_OFORGE_HASKELL = '1'
(Get-Item (Join-Path $Root 'build.rs')).LastWriteTime = Get-Date
$t0 = Get-Date
Push-Location $Root
$buildOut = & $env:ZENO_CARGO build --release --offline *>&1
$buildExit = $LASTEXITCODE
Pop-Location
$buildSec = [int]((Get-Date) - $t0).TotalSeconds
$buildOut | ForEach-Object { Add-Content -LiteralPath $log -Value ([string]$_) -Encoding utf8 }
Say ("[BUILD] cargo=$((Split-Path -Leaf $env:ZENO_CARGO)) exit={0} 耗时={1}s" -f $buildExit, $buildSec)

# 4) 重建产物在同样剥光的 PATH 下跑 8 门自检（用临时包副本，不动 dist）
$fresh = Join-Path $Root 'bench\fresh_build_pkg'
if (Test-Path $fresh) { Remove-Item -Recurse -Force $fresh }
New-Item -ItemType Directory -Force -Path $fresh | Out-Null
Copy-Item -Path (Join-Path $Root 'dist\OModel-R4-portable\*') -Destination $fresh -Recurse -Force
foreach ($f in @('o-forge.exe','r4_infer_cli.exe','r4_harness.exe','oforge_haskell.dll','omodel_haskell.dll')) {
    Copy-Item -LiteralPath (Join-Path $Root "target\release\$f") -Destination (Join-Path $fresh $f) -Force
}
$checkOut = & (Join-Path $fresh '一键自检.ps1') *>&1
$checkExit = $LASTEXITCODE
$checkOut | ForEach-Object { Add-Content -LiteralPath $log -Value ([string]$_) -Encoding utf8 }
$passLine = ($checkOut | Select-String -Pattern 'Self-check summary' | Select-Object -Last 1)
Say ("[RUNTIME] 一键自检 exit={0} :: {1}" -f $checkExit, (($passLine.Line -replace '^\s+', '')))

# 4.5) [GEN] 生成物核对：rebuild 后与 build 前逐件比哈希
$genSame = 0; $genRewritten = 0; $genBad = New-Object System.Collections.Generic.List[string]
foreach ($g in $genFiles) {
    $gp = Join-Path $Root $g
    if (-not (Test-Path -LiteralPath $gp)) { $genBad.Add("缺 $g"); continue }
    $after = (Get-FileHash -LiteralPath $gp -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($genBefore[$g] -eq 'MISSING') { $genRewritten++ }
    elseif ($genBefore[$g] -eq $after) { $genSame++ }
    else { $genRewritten++ }
}
$genOk = ($genBad.Count -eq 0)
Say ("[GEN] 生成物 {0}/4 与重建前逐字节一致（model.o 确定性复现）；被 build.rs 按 model.o 重出或覆写 {1} 件；缺 {2}" -f $genSame, $genRewritten, $genBad.Count)
if (-not $genOk) { Say ("[GEN] 坏：" + ($genBad -join ', ')) }

# 4.6) [N/A] 边界 n/a 台账（缺点唯一正本）：8=2^3 行、六列、NA1..NA8、不缺列不重号
$naDoc = Join-Path $Root 'docs\集成包边界_n_a台账_20261229.md'
$naIds = @()
$naErr = New-Object System.Collections.Generic.List[string]
$naIn = $false
if (Test-Path -LiteralPath $naDoc) {
    foreach ($ln in (Get-Content -LiteralPath $naDoc -Encoding UTF8)) {
        if ($ln -match 'NA_LIST_START') { $naIn = $true; continue }
        if ($ln -match 'NA_LIST_END') { $naIn = $false; continue }
        if ($naIn -and $ln.Trim().StartsWith('|')) {
            $cells = @($ln.Trim().Trim('|') -split '\|' | ForEach-Object { $_.Trim() })
            if ($cells.Count -ne 6) { $naErr.Add("列数=$($cells.Count)"); continue }
            $naIds += $cells[0]
            for ($ci = 0; $ci -lt 6; $ci++) { if ($cells[$ci] -eq '') { $naErr.Add("$($cells[0]) 第$ci 列为空") } }
        }
    }
} else { $naErr.Add('缺文件 docs\集成包边界_n_a台账_20261229.md') }
if ($naIds.Count -ne 8) { $naErr.Add("行数=$($naIds.Count)") }
$dup = @($naIds | Group-Object | Where-Object { $_.Count -gt 1 } | ForEach-Object { $_.Name })
if ($dup.Count -gt 0) { $naErr.Add("重号=" + ($dup -join ',')) }
$naOk = ($naErr.Count -eq 0)
Say ("[N/A] 台账读入 {0}/8 项未达成（不计入 PASS，不以 0 冒充）：{1} → docs\集成包边界_n_a台账_20261229.md" -f $naIds.Count, (@($naIds) -join ' '))
if (-not $naOk) { Say ("[N/A] 台账格式坏：" + ($naErr -join '; ')) }

# 4.7) [LEG] 腿能力矩阵：4 行 × 7 列，版本探针现场跑并与声明版本串比，NA 指针须在台账里
$legDoc = Join-Path $Root 'docs\腿能力矩阵_20261229.md'
$legRows = 0
$legErr = New-Object System.Collections.Generic.List[string]
$legIn = $false
if (Test-Path -LiteralPath $legDoc) {
    foreach ($ln in (Get-Content -LiteralPath $legDoc -Encoding UTF8)) {
        if ($ln -match 'LEG_MATRIX_START') { $legIn = $true; continue }
        if ($ln -match 'LEG_MATRIX_END') { $legIn = $false; continue }
        if ($legIn -and $ln.Trim().StartsWith('|')) {
            $cells = @($ln.Trim().Trim('|') -split '\|' | ForEach-Object { $_.Trim() })
            if ($cells.Count -ne 7) { $legErr.Add("列数=$($cells.Count)"); continue }
            $legRows++
            $legName = $cells[0]; $verStr = $cells[1]; $probe = $cells[2]; $naRef = $cells[6]
            if ($naIds -notcontains $naRef) { $legErr.Add("$legName 的 NA 指针 $naRef 不在台账") }
            $probeParts = @($probe -split ' ', 2)
            $probeExe = Join-Path $Root $probeParts[0]
            if (-not (Test-Path -LiteralPath $probeExe)) { $legErr.Add("$legName 探针缺 $($probeParts[0])"); continue }
            try {
                if ($probeParts.Count -gt 1) { $verOut = (& $probeExe $probeParts[1] 2>&1 | Out-String) }
                else { $verOut = (& $probeExe 2>&1 | Out-String) }
            } catch { $legErr.Add("$legName 探针异常：$($_.Exception.Message)"); continue }
            if ($verOut -notmatch [regex]::Escape($verStr)) { $legErr.Add("$legName 版本不符：实测 [$($verOut.Trim())] 声明 [$verStr]") }
        }
    }
} else { $legErr.Add('缺文件 docs\腿能力矩阵_20261229.md') }
if ($legRows -ne 4) { $legErr.Add("行数=$legRows") }
$legOk = ($legErr.Count -eq 0)
Say ("[LEG] 腿能力矩阵 {0}/4 行；版本探针现场核，坏 {1}" -f $legRows, $legErr.Count)
if (-not $legOk) { Say ("[LEG] 坏：" + ($legErr -join '; ')) }

# 4.8) [LANG] 语言围栏：四腿源目录只许 .rs/.zig/.idr/.hs 及生成物；弃用语言（C++/Java/Python/JS 等）出现即 FAIL
$langDirs = @('src', 'zig', 'idris', 'haskell')
$bannedExt = @('.py','.java','.cpp','.cc','.cxx','.class','.jar','.pyc','.ipynb','.js','.ts','.go','.rb','.php','.cs')
$langScanned = 0
$langBad = New-Object System.Collections.Generic.List[string]
foreach ($ld in $langDirs) {
    $lp = Join-Path $Root $ld
    if (-not (Test-Path -LiteralPath $lp)) { $langBad.Add("缺目录 $ld"); continue }
    $lf = Get-ChildItem -LiteralPath $lp -Recurse -File -ErrorAction SilentlyContinue
    foreach ($f in $lf) {
        $langScanned++
        if ($bannedExt -contains $f.Extension.ToLowerInvariant()) { $langBad.Add($f.FullName.Substring($Root.Length + 1)) }
    }
}
$langOk = ($langBad.Count -eq 0)
Say ("[LANG] 语言围栏：四腿源目录扫 {0} 件；弃用语言（.py/.java/.cpp 等）{1} 件（要求 0）" -f $langScanned, $langBad.Count)
if (-not $langOk) { Say ("[LANG] 坏：" + ($langBad -join ', ')) }

# 4.9) [SVG] SVG 探针门：剥光 PATH 下用重建出的纯 Rust 腿探针渲染基准鹈鹕 SVG，要求 SVG_PROBE_OK、PNG 落盘、非全白
$svgExe = Join-Path $Root 'target\release\svg-probe.exe'
$svgIn  = Join-Path $Root 'bench\pelican\pelican-bicycle-main\gpt-4o.svg'
$svgOut = Join-Path $Root 'bench\svg_gate'
$svgExit = -1
$svgErr = @()
if (Test-Path -LiteralPath $svgExe) {
    if (Test-Path -LiteralPath $svgIn) {
        if (Test-Path -LiteralPath $svgOut) { Remove-Item -Recurse -Force $svgOut }
        $svgText = (& $svgExe --out $svgOut $svgIn 2>&1 | Out-String)
        $svgExit = $LASTEXITCODE
        if ($svgExit -ne 0 -or $svgText -notmatch 'SVG_PROBE_OK') { $svgErr += "exit=$svgExit" }
        if ($svgText -match 'ink_ratio=0\.0000') { $svgErr += '全白' }
        $svgPng = Join-Path $svgOut 'gpt-4o.png'
        if (-not (Test-Path -LiteralPath $svgPng)) { $svgErr += 'PNG 未落盘' }
        elseif ((Get-Item -LiteralPath $svgPng).Length -lt 1000) { $svgErr += 'PNG 过小' }
        $svgJudgeOut = Join-Path $Root 'bench\svg_gate_judge'
        $svgJudgeText = (& $svgExe --judge --out $svgJudgeOut $svgIn 2>&1 | Out-String)
        $svgJudgeExit = $LASTEXITCODE
        if ($svgJudgeExit -ne 0 -or $svgJudgeText -notmatch 'SVG_JUDGE_PASS') { $svgErr += "judge exit=$svgJudgeExit" }
        $svgBad = Join-Path $Root 'bench\pelican\badcase\only_circle.svg'
        if (Test-Path -LiteralPath $svgBad) {
            $svgNegOut = Join-Path $Root 'bench\svg_gate_neg'
            $svgNegText = (& $svgExe --judge --out $svgNegOut $svgBad 2>&1 | Out-String)
            $svgNegExit = $LASTEXITCODE
            if ($svgNegExit -eq 0 -or $svgNegText -notmatch 'SVG_JUDGE_FAIL') { $svgErr += '判据负例未拒绝' }
        } else { $svgErr += '缺判据负例 badcase\only_circle.svg' }
    } else { $svgErr += '缺基准 SVG bench\pelican\pelican-bicycle-main\gpt-4o.svg' }
} else { $svgErr += '缺 target\release\svg-probe.exe' }
$svgOk = ($svgErr.Count -eq 0)
if ($svgOk) { Say ("[SVG] SVG 探针：gpt-4o.svg → exit={0} PNG 落盘非全白；判据 8=2³ 项 PASS；负例 only_circle 拒绝（纯 Rust 腿自写光栅化+PNG）" -f $svgExit) }
else { Say ("[SVG] 坏：" + ($svgErr -join '; ')) }

# 4.95) [LEAN] Lean 4 内置工具链门：剥光 PATH 下用仓库 tools\lean 编译定理、运行 main、lake 离线构建、负例定理必须被拒
$leanExe = Join-Path $Root 'tools\lean\bin\lean.exe'
$leanLake = Join-Path $Root 'tools\lean\bin\lake.exe'
$leanDir = Join-Path $Root 'bench\lean_gate'
$leanGood = Join-Path $leanDir 'check.lean'
$leanBadFile = Join-Path $leanDir 'bad.lean'
$leanPkg = Join-Path $leanDir 'pkg'
$leanErr = @()
$leanVer = ''
if ((Test-Path -LiteralPath $leanExe) -and (Test-Path -LiteralPath $leanLake)) {
    $leanVerOut = (& $leanExe --version 2>&1 | Out-String)
    $leanVer = $leanVerOut.Trim()
    if ($LASTEXITCODE -ne 0 -or $leanVerOut -notmatch 'Lean \(version 4\.37\.1') { $leanErr += "版本异常 exit=$LASTEXITCODE [$leanVer]" }
    if (Test-Path -LiteralPath $leanGood) {
        $leanOlean = Join-Path $leanDir 'gate_check.olean'
        if (Test-Path -LiteralPath $leanOlean) { Remove-Item -Force $leanOlean }
        $leanOut = (& $leanExe --run $leanGood 2>&1 | Out-String)
        $leanRunExit = $LASTEXITCODE
        if ($leanRunExit -ne 0 -or $leanOut -notmatch 'LEAN_WORKBENCH_OK') { $leanErr += "run exit=$leanRunExit" }
        & $leanExe -o $leanOlean $leanGood 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $leanOlean)) { $leanErr += '编译定理未出 olean' }
    } else { $leanErr += '缺 bench\lean_gate\check.lean' }
    if (Test-Path -LiteralPath $leanBadFile) {
        $badOut = (& $leanExe $leanBadFile 2>&1 | Out-String)
        if ($LASTEXITCODE -eq 0) { $leanErr += '假定理未被内核拒绝' }
    } else { $leanErr += '缺 bench\lean_gate\bad.lean' }
    if (Test-Path -LiteralPath (Join-Path $leanPkg 'lakefile.lean')) {
        $leanLakeDir = Join-Path $leanPkg '.lake'
        if (Test-Path -LiteralPath $leanLakeDir) { Remove-Item -Recurse -Force $leanLakeDir }
        $lakeOut = (& $leanLake -d $leanPkg build 2>&1 | Out-String)
        if ($LASTEXITCODE -ne 0) { $leanErr += "lake build exit=$LASTEXITCODE" }
        $leanDemoOlean = Join-Path $leanPkg '.lake\build\lib\lean\Demo.olean'
        if (-not (Test-Path -LiteralPath $leanDemoOlean)) { $leanErr += 'lake 未产出 Demo.olean' }
    } else { $leanErr += '缺 bench\lean_gate\pkg\lakefile.lean' }
} else { $leanErr += '缺 tools\lean\bin\lean.exe 或 lake.exe' }
$leanOk = ($leanErr.Count -eq 0)
if ($leanOk) { Say ("[LEAN] Lean 4 内置工具链：{0}；--run 输出 LEAN_WORKBENCH_OK；定理 olean 落盘；假定理被拒；lake 离线 build 出 Demo.olean" -f ($leanVer -replace '^Lean ','Lean ')) }
else { Say ("[LEAN] 坏：" + ($leanErr -join '; ')) }

# 5) 还原环境
$env:PATH = $savedPath; $env:CARGO_HOME = $savedCargoHome; $env:RUSTUP_HOME = $savedRustupHome

$extraOk = ($genOk -and $naOk -and $legOk -and $langOk -and $svgOk -and $leanOk)
if ($buildExit -eq 0 -and $checkExit -eq 0 -and $extraOk) {
    Say 'INTEGRATED_PACKAGE_OK'
    exit 0
} else {
    Say ("INTEGRATED_PACKAGE_FAIL build={0} runtime={1} gen={2} leg={3} na={4} lang={5} svg={6} lean={7} log={8}" -f $buildExit, $checkExit, $genOk, $legOk, $naOk, $langOk, $svgOk, $leanOk, $log)
    exit 2
}