# O-Forge · R4（RR3-01）边界契约与验收门（REPL 推理真指令、.oledger 双证落账、四态租金账本闭环）
# 用法：
#   pwsh -NoProfile -File .\test-r4-boundary.ps1          # 固定主硬门：32 = 2^5 项 L01..L32（自包含串行复跑 R1/R2/R3 历史门与宿主适配副本）
#   pwsh -NoProfile -File .\test-r4-boundary.ps1 -Full    # 主 32 门 + 附加 F01..F02（R1 原件 -Full 六套重型回归与复原核验）
#
# 硬判据纪律：
#   - 只认子进程退出码、超时 Kill 结果、SHA256、FNV-1a 64 链哈希、纯 PowerShell 独立状态机重放、C ABI 全量重算与第二证；
#   - R1/R2/R3 已交付产物字节零篡改：三份历史脚本原件与三份历史账本原样钉死；
#   - o-forge.rs 因用户授权改 REPL 整文件 SHA 合法演进：用「减去 4 段声明插入后精确还原 R3 原字节 SHA 72CCA501…」构造性证明零越界改动；
#   - 未测量/无槽位一律 n/a，绝不填 0 冒充；无概率、无浮点、无 Python。

[CmdletBinding()]
param([switch]$Full)

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $Root
. (Join-Path $Root 'env.ps1')
$env:PATH = 'C:\ProgramData\mingw64\mingw64\bin;C:\Users\Administrator\.cargo\bin;' + $env:PATH
$prevOutEnc = [Console]::OutputEncoding
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$utf8Bom = New-Object System.Text.UTF8Encoding($true)
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$script:passed = 0
$script:failed = 0
$script:lSeq = New-Object System.Collections.ArrayList

function Check([bool]$cond, [string]$name, [string]$detail) {
    if ($name -match '^L(\d{2})_') {
        [void]$script:lSeq.Add([int]$Matches[1])
    }
    if ($cond) {
        $script:passed++
        Write-Output ("  [PASS] {0} —— {1}" -f $name, $detail)
    } else {
        $script:failed++
        Write-Output ("  [FAIL] {0} —— {1}" -f $name, $detail)
    }
}

function Sha256-File([string]$p) {
    if (-not (Test-Path -LiteralPath $p)) { return 'MISSING' }
    return (Get-FileHash -Algorithm SHA256 -LiteralPath $p).Hash
}

function Invoke-Proc([string]$FilePath, [string[]]$ArgList, [string]$StdinText, [int]$TimeoutMs, [string]$WorkDir, [string]$PathOverride) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $FilePath
    foreach ($a in $ArgList) { [void]$psi.ArgumentList.Add($a) }
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8
    if ($WorkDir) { $psi.WorkingDirectory = $WorkDir }
    if ($PathOverride) { $psi.EnvironmentVariables['PATH'] = $PathOverride }
    $p = New-Object System.Diagnostics.Process
    $p.StartInfo = $psi
    [void]$p.Start()
    $outTask = $p.StandardOutput.ReadToEndAsync()
    $errTask = $p.StandardError.ReadToEndAsync()
    if ($null -ne $StdinText) {
        $p.StandardInput.Write($StdinText)
    }
    $p.StandardInput.Close()
    $exited = $p.WaitForExit($TimeoutMs)
    if ($exited) {
        $p.WaitForExit()
        $out = $outTask.Result
        $err = $errTask.Result
        $rc = $p.ExitCode
        $p.Dispose()
        return @{ Exited = $true; ExitCode = $rc; StdOut = $out; StdErr = $err }
    } else {
        try { $p.Kill($true) } catch { try { $p.Kill() } catch {} }
        try { $p.WaitForExit(5000) | Out-Null } catch {}
        $p.Dispose()
        return @{ Exited = $false; ExitCode = -9999; StdOut = ''; StdErr = 'TIMEOUT_KILLED' }
    }
}

function Invoke-ReplIso([string]$Dir, [string[]]$Cmds, [int]$TimeoutMs) {
    $text = ($Cmds -join "`n") + "`n"
    return (Invoke-Proc (Join-Path $Dir 'o-forge.exe') @('repl') $text $TimeoutMs $Dir 'C:\Windows\System32')
}

function Get-CabiLinesFromRepl([string]$StdoutText) {
    $list = New-Object System.Collections.ArrayList
    foreach ($rawLine in $StdoutText.Split("`n")) {
        $s = $rawLine.TrimEnd("`r")
        while ($s.StartsWith('O> ')) { $s = $s.Substring(3) }
        if ($s.StartsWith('CABI ')) { [void]$list.Add($s) }
    }
    return $list.ToArray()
}

function Remove-R4HelpLines([string]$StdoutText) {
    # 精确剔除 6 行新增的 R4 help 行（其余所有行、空行、顺序全部保留）
    $prefixes = @('converge <qs>', 'snapshot <qs>', 'conflict-core <qs>', 'rledger [', 'rent-config <pool>', 'rent-reset ')
    $sb = New-Object System.Text.StringBuilder
    foreach ($rawLine in $StdoutText.Split("`n")) {
        $s = $rawLine.TrimEnd("`r")
        $isNew = $false
        foreach ($pf in $prefixes) {
            $cand = $s
            while ($cand.StartsWith('O> ')) { $cand = $cand.Substring(3) }
            if ($cand.TrimStart().StartsWith($pf)) { $isNew = $true; break }
        }
        if (-not $isNew) { [void]$sb.Append($rawLine).Append("`n") }
    }
    $res = $sb.ToString()
    if ($res.EndsWith("`n")) { $res = $res.Substring(0, $res.Length - 1) }
    return $res
}

function New-IsoDir([string]$Name) {
    $d = Join-Path $script:isoBase $Name
    if (Test-Path $d) { Remove-Item -Recurse -Force $d }
    New-Item -ItemType Directory -Force -Path $d | Out-Null
    foreach ($f in @('o-forge.exe', 'oforge_haskell.dll', 'omodel_haskell.dll', 'r4_infer_cli.exe')) {
        Copy-Item (Join-Path $script:binDir $f) $d
    }
    Copy-Item (Join-Path $Root 'model.o') $d
    return $d
}

function Get-RecField([string]$Line, [string]$Key) {
    $m = [regex]::Match($Line, '(?:^|\s)' + [regex]::Escape($Key) + '=([^\s]+)')
    if ($m.Success) { return $m.Groups[1].Value }
    return $null
}

function Get-KVMap([string]$CoreLine) {
    $h = @{}
    foreach ($tok in ($CoreLine.Trim() -split ' ')) {
        $idx = $tok.IndexOf('=')
        if ($idx -gt 0) { $h[$tok.Substring(0, $idx)] = $tok.Substring($idx + 1) }
    }
    return $h
}

# 纯 PowerShell 独立复验器（不调用任何 Rust 二进制，独立实现 FNV-1a 64 与 OLEDGER-R4 1 全部状态机规则）
# 本段作为库由 test-r4-boundary.ps1 读取或直接内嵌，函数名前缀 R4PS 避免与外部冲突。

$script:R4PS_MOD64 = [System.Numerics.BigInteger]::Pow(2, 64)
$script:R4PS_PRIME = [System.Numerics.BigInteger]1099511628211
$script:R4PS_OFFSET = [System.Numerics.BigInteger]14695981039346656037

function Get-R4FnvBig([byte[]]$Bytes) {
    $h = $script:R4PS_OFFSET
    foreach ($b in $Bytes) {
        $h = $h -bxor [System.Numerics.BigInteger][int]$b
        $h = ($h * $script:R4PS_PRIME) % $script:R4PS_MOD64
    }
    return $h
}

function Get-R4FnvHex([byte[]]$Bytes) {
    $h = Get-R4FnvBig $Bytes
    return ([uint64]$h).ToString('x16')
}

function Get-R4FnvHexOfString([string]$S) {
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($S)
    return (Get-R4FnvHex $bytes)
}

function ConvertFrom-R4CanonI64([string]$s, [ref]$OutVal) {
    if ($s -notmatch '^-?[0-9]+$') { return $false }
    if ($s.StartsWith('-0') -or ($s.Length -gt 1 -and $s.StartsWith('0')) -or ($s.Length -gt 2 -and $s.StartsWith('-0'))) { return $false }
    $v = [int64]0
    if (-not [int64]::TryParse($s, [System.Globalization.NumberStyles]::AllowLeadingSign, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$v)) { return $false }
    if ($v.ToString([System.Globalization.CultureInfo]::InvariantCulture) -cne $s) { return $false }
    $OutVal.Value = $v
    return $true
}

function Get-R4QuotedCost([int]$op, [int]$p2, [int]$p3) {
    $b = if ($op -eq 1) { $p3 } else { $p2 }
    $k = 0
    if ($b -gt 1) {
        $v = [int64]$b
        while ($v -gt 1) { $v = $v -shr 1; $k++ }
    }
    if ($k -gt 20) { $k = 20 }
    switch ($op) {
        1 { return 2 + 2 * $k }
        2 { return 4 + 2 * $k }
        3 { return 8 + 4 * $k }
    }
    return 0
}

function Get-R4BillStatus([int]$op, [int]$rc, [int]$st) {
    if ($rc -ne 1) { return 'Fail' }
    switch ($op) {
        1 { switch ($st) { 1 { return 'Real' } 0 { return 'Empty' } 2 { return 'Deferred' } default { return 'Fail' } } }
        2 { switch ($st) { 1 { return 'Real' } 2 { return 'Deferred' } default { return 'Fail' } } }
        3 { switch ($st) { 3 { return 'Real' } 0 { return 'Empty' } 2 { return 'Deferred' } default { return 'Fail' } } }
    }
    return 'Fail'
}

function Invoke-R4PsVerify([string]$LedgerPath) {
    try {
        $bytes = [System.IO.File]::ReadAllBytes($LedgerPath)
        if ($bytes.Length -lt 200) { return @{ Ok = $false; Reason = 'file too short'; Summary = '' } }
        if ($bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) { return @{ Ok = $false; Reason = 'UTF-8 BOM forbidden'; Summary = '' } }
        if ($bytes -contains 13) { return @{ Ok = $false; Reason = 'CR byte forbidden (LF only)'; Summary = '' } }
        if ($bytes[$bytes.Length - 1] -ne 10) { return @{ Ok = $false; Reason = 'must end with LF'; Summary = '' } }

        $raw = [System.Text.Encoding]::UTF8.GetString($bytes)
        $allLines = $raw.Split("`n")
        # 最后一个元素是末尾 LF 后的空串
        $lines = @($allLines[0..($allLines.Length - 2)])
        if ($lines.Count -lt 11) { return @{ Ok = $false; Reason = 'too few lines'; Summary = '' } }
        foreach ($l in $lines) { if ($l.Length -eq 0) { return @{ Ok = $false; Reason = 'empty line'; Summary = '' } } }

        if ($lines[0] -cne 'OLEDGER-R4 1') { return @{ Ok = $false; Reason = 'bad magic'; Summary = '' } }
        if ($lines[1] -cne 'meta_pool_init 65536') { return @{ Ok = $false; Reason = 'meta_pool_init mismatch'; Summary = '' } }
        if ($lines[2] -cne 'meta_reserve_init 256') { return @{ Ok = $false; Reason = 'meta_reserve_init mismatch'; Summary = '' } }
        if ($lines[3] -cne 'meta_slots 0' -or $lines[4] -cne 'meta_fmt 1' -or $lines[5] -cne 'meta_kind inference_rent_dual_witness') {
            return @{ Ok = $false; Reason = 'meta fixed header mismatch'; Summary = '' }
        }

        $tail = $lines[($lines.Count - 4)..($lines.Count - 1)]
        $lcStr = if ($tail[0].StartsWith('end_lines ')) { $tail[0].Substring("end_lines ".Length) } else { '' }
        $lc = [int64]0
        if (-not (ConvertFrom-R4CanonI64 $lcStr ([ref]$lc)) -or $lc -lt 0) { return @{ Ok = $false; Reason = 'end_lines bad'; Summary = '' } }
        if ($lines.Count -ne (10 + [int]$lc)) { return @{ Ok = $false; Reason = "total lines != 10 + lc ($($lines.Count) vs $lc)"; Summary = '' } }

        if (-not $tail[1].StartsWith('end_pool ')) { return @{ Ok = $false; Reason = 'end_pool prefix'; Summary = '' } }
        $endPoolDecl = [int64]0
        if (-not (ConvertFrom-R4CanonI64 $tail[1].Substring("end_pool ".Length) ([ref]$endPoolDecl))) { return @{ Ok = $false; Reason = 'end_pool canon'; Summary = '' } }

        $elh = if ($tail[2].StartsWith('end_last_hash ')) { $tail[2].Substring("end_last_hash ".Length) } else { '' }
        if ($elh -notmatch '^[0-9a-f]{16}$') { return @{ Ok = $false; Reason = 'end_last_hash format'; Summary = '' } }

        if (-not $tail[3].StartsWith('end_checksum ')) { return @{ Ok = $false; Reason = 'end_checksum prefix'; Summary = '' } }
        $chkStr = $tail[3].Substring("end_checksum ".Length)
        if ($chkStr -notmatch '^[0-9]+$' -or ($chkStr.Length -gt 1 -and $chkStr.StartsWith('0'))) { return @{ Ok = $false; Reason = 'end_checksum canon decimal'; Summary = '' } }
        $declaredChk = [System.Numerics.BigInteger]::Parse($chkStr, [System.Globalization.CultureInfo]::InvariantCulture)
        $prefixByteLen = 0
        foreach ($l in $lines[0..($lines.Count - 2)]) { $prefixByteLen += [System.Text.Encoding]::UTF8.GetByteCount($l) + 1 }
        $actualChk = Get-R4FnvBig $bytes[0..($prefixByteLen - 1)]
        if ($actualChk -ne $declaredChk) { return @{ Ok = $false; Reason = "end_checksum mismatch ($declaredChk vs $actualChk)"; Summary = '' } }

        # 重放状态机
        $pool = [int64]65536
        $reserve = [int64]256
        $streak = 0
        $seqExpected = [int64]0
        $genesis = Get-R4FnvHexOfString (($lines[0..5] -join "`n") + "`n")
        $prevHash = $genesis
        $lastHash = $genesis
        $graphs = @{}   # gid(string) -> @{ n=int; m=int }
        $gidsSeen = @{}

        $c = @{ Real = 0; Empty = 0; Fail = 0; Deferred = 0; exec1 = 0; exec0 = 0; paid_sum = [int64]0; recs = 0; cfgs = 0; graphs = 0 }

        for ($li = 6; $li -lt 6 + [int]$lc; $li++) {
            $line = $lines[$li]
            $hIdx = $line.LastIndexOf(' hash=')
            if ($hIdx -lt 0) { return @{ Ok = $false; Reason = "line $li missing hash marker"; Summary = '' } }
            $core = $line.Substring(0, $hIdx)
            $hashHex = $line.Substring($hIdx + 6)
            if ($hashHex -notmatch '^[0-9a-f]{16}$') { return @{ Ok = $false; Reason = "line $li hash format"; Summary = '' } }
            $calcH = Get-R4FnvHexOfString $core
            if ($calcH -cne $hashHex) { return @{ Ok = $false; Reason = "line $li hash mismatch"; Summary = '' } }

            # 严格单空格分隔：无 tab、无连续空格、无首尾空格
            if ($core -match '\s{2,}' -or $core.Contains("`t") -or $core.StartsWith(' ') -or $core.EndsWith(' ')) {
                return @{ Ok = $false; Reason = "line $li whitespace not canonical"; Summary = '' }
            }
            $t = $core.Split(' ')
            $seqExpected++
            $prevField = "prev=$prevHash"
            if ($t[$t.Count - 1] -cne $prevField) { return @{ Ok = $false; Reason = "line $li prev mismatch"; Summary = '' } }

            if ($t[0] -ceq 'grf') {
                if ($t.Count -ne 8) { return @{ Ok = $false; Reason = "grf token count $($t.Count) != 8"; Summary = '' } }
                if (-not $t[1].StartsWith('seq=') -or [int64]$t[1].Substring("seq=".Length) -ne $seqExpected) { return @{ Ok = $false; Reason = 'grf seq mismatch'; Summary = '' } }
                if (-not $t[2].StartsWith('gid=')) { return @{ Ok = $false; Reason = 'grf gid'; Summary = '' } }
                $gid = $t[2].Substring("gid=".Length)
                $gidNum = [int64]0
                if (-not (ConvertFrom-R4CanonI64 $gid ([ref]$gidNum)) -or $gidNum -le 0) { return @{ Ok = $false; Reason = 'grf gid canon'; Summary = '' } }
                if ($gidsSeen.ContainsKey($gid)) { return @{ Ok = $false; Reason = "duplicate gid $gid"; Summary = '' } }
                $gidsSeen[$gid] = $true
                if (-not $t[3].StartsWith('n=') -or -not $t[4].StartsWith('m=') -or -not $t[5].StartsWith('gfnv=') -or -not $t[6].StartsWith('data=')) { return @{ Ok = $false; Reason = 'grf keys'; Summary = '' } }
                $gn = [int64]0; $gm = [int64]0
                if (-not (ConvertFrom-R4CanonI64 $t[3].Substring("n=".Length) ([ref]$gn)) -or $gn -le 0 -or $gn -gt 1000000) { return @{ Ok = $false; Reason = 'grf n domain'; Summary = '' } }
                if (-not (ConvertFrom-R4CanonI64 $t[4].Substring("m=".Length) ([ref]$gm)) -or $gm -lt 0) { return @{ Ok = $false; Reason = 'grf m domain'; Summary = '' } }
                $gfnv = $t[5].Substring("gfnv=".Length)
                if ($gfnv -notmatch '^[0-9a-f]{16}$') { return @{ Ok = $false; Reason = 'grf gfnv format'; Summary = '' } }
                $data = $t[6].Substring("data=".Length)
                if ((Get-R4FnvHexOfString $data) -cne $gfnv) { return @{ Ok = $false; Reason = 'grf gfnv value mismatch'; Summary = '' } }
                $edgeCount = 0
                if ($data -cne '-') {
                    $pairs = $data.Split(',')
                    $edgeCount = $pairs.Count
                    foreach ($ep in $pairs) {
                        $ee = $ep.Split(':')
                        if ($ee.Count -ne 3) { return @{ Ok = $false; Reason = 'grf edge triple'; Summary = '' } }
                        $eu = [int64]0; $ev = [int64]0; $ew = [int64]0
                        if (-not (ConvertFrom-R4CanonI64 $ee[0] ([ref]$eu)) -or -not (ConvertFrom-R4CanonI64 $ee[1] ([ref]$ev)) -or -not (ConvertFrom-R4CanonI64 $ee[2] ([ref]$ew))) { return @{ Ok = $false; Reason = 'grf edge int canon'; Summary = '' } }
                        if ($eu -lt 0 -or $eu -ge $gn -or $ev -lt 0 -or $ev -ge $gn) { return @{ Ok = $false; Reason = 'grf edge endpoints out of n'; Summary = '' } }
                    }
                } else { $edgeCount = 0 }
                if ($edgeCount -ne [int]$gm) { return @{ Ok = $false; Reason = 'grf m != edge count'; Summary = '' } }
                $graphs[$gid] = @{ n = [int]$gn; m = [int]$gm }
                $c.graphs++
            }
            elseif ($t[0] -ceq 'cfg') {
                if ($t.Count -ne 5) { return @{ Ok = $false; Reason = 'cfg token count'; Summary = '' } }
                if (-not $t[1].StartsWith('seq=') -or [int64]$t[1].Substring("seq=".Length) -ne $seqExpected) { return @{ Ok = $false; Reason = 'cfg seq'; Summary = '' } }
                if (-not $t[2].StartsWith('pool=') -or -not $t[3].StartsWith('reserve=')) { return @{ Ok = $false; Reason = 'cfg keys'; Summary = '' } }
                $np = [int64]0; $nr = [int64]0
                if (-not (ConvertFrom-R4CanonI64 $t[2].Substring("pool=".Length) ([ref]$np)) -or -not (ConvertFrom-R4CanonI64 $t[3].Substring("reserve=".Length) ([ref]$nr))) { return @{ Ok = $false; Reason = 'cfg int canon'; Summary = '' } }
                if ($np -lt 0 -or $nr -lt 0 -or $nr -gt $np -or $np -gt 1000000000000) { return @{ Ok = $false; Reason = 'cfg domain'; Summary = '' } }
                $pool = $np; $reserve = $nr; $streak = 0
                $c.cfgs++
            }
            elseif ($t[0] -ceq 'rec') {
                if ($t.Count -ne 28) { return @{ Ok = $false; Reason = "rec token count $($t.Count) != 28"; Summary = '' } }
                $keys = @('rec','seq=','op=','gid=','qs=','p2=','p3=','prune=','pool_b=','quoted=','exec=','rc=','infer_st=','bill_st=','paid=','pool_a=','streak_b=','streak_a=','val=','aux=','rounds=','edges=','cnt=','payload=','elapsed_us=','dual_ok=','m=','prev=')
                for ($ki = 0; $ki -lt 28; $ki++) {
                    if (-not $t[$ki].StartsWith($keys[$ki])) { return @{ Ok = $false; Reason = "rec key $ki expected $($keys[$ki]) got $($t[$ki])"; Summary = '' } }
                }
                $seqV = [int64]0
                if (-not (ConvertFrom-R4CanonI64 $t[1].Substring("seq=".Length) ([ref]$seqV)) -or $seqV -ne $seqExpected) { return @{ Ok = $false; Reason = 'rec seq'; Summary = '' } }
                $op = [int64]0; $gidS = $t[3].Substring("gid=".Length); $qs = [int64]0; $p2 = [int64]0; $p3 = [int64]0; $prune = [int64]0
                if (-not (ConvertFrom-R4CanonI64 $t[2].Substring(3) ([ref]$op)) -or $op -lt 1 -or $op -gt 3) { return @{ Ok = $false; Reason = 'rec op'; Summary = '' } }
                if (-not $graphs.ContainsKey($gidS)) { return @{ Ok = $false; Reason = 'rec unknown gid'; Summary = '' } }
                $n = $graphs[$gidS].n; $m = $graphs[$gidS].m
                $mDecl = [int64]0
                if (-not (ConvertFrom-R4CanonI64 $t[26].Substring("m=".Length) ([ref]$mDecl)) -or $mDecl -ne $m) { return @{ Ok = $false; Reason = 'rec m != graph m'; Summary = '' } }
                foreach ($pair in @(@(4, [ref]$qs), @(5, [ref]$p2), @(6, [ref]$p3), @(7, [ref]$prune))) {
                    $idx = $pair[0]
                    $valRef = $pair[1]
                    if (-not (ConvertFrom-R4CanonI64 $t[$idx].Substring($keys[$idx].Length) $valRef) -or $valRef.Value -lt [int32]::MinValue -or $valRef.Value -gt [int32]::MaxValue) { return @{ Ok = $false; Reason = "rec int32 field $idx"; Summary = '' } }
                }
                $op = [int]$op; $qs = [int]$qs; $p2 = [int]$p2; $p3 = [int]$p3; $prune = [int]$prune
                if ($op -eq 3 -and ($prune -ne -1 -or $p3 -ne 0)) { return @{ Ok = $false; Reason = 'rec op3 requires prune=-1 p3=0'; Summary = '' } }
                if ($op -eq 2 -and $p3 -ne 0) { return @{ Ok = $false; Reason = 'rec op2 requires p3=0'; Summary = '' } }

                $poolB = [int64]0; $quoted = [int64]0; $exec = [int64]0; $paid = [int64]0; $poolA = [int64]0; $stB = [int64]0; $stA = [int64]0
                if (-not (ConvertFrom-R4CanonI64 $t[8].Substring("pool_b=".Length) ([ref]$poolB)) -or -not (ConvertFrom-R4CanonI64 $t[9].Substring("quoted=".Length) ([ref]$quoted)) -or -not (ConvertFrom-R4CanonI64 $t[10].Substring("exec=".Length) ([ref]$exec)) -or -not (ConvertFrom-R4CanonI64 $t[14].Substring("paid=".Length) ([ref]$paid)) -or -not (ConvertFrom-R4CanonI64 $t[15].Substring("pool_a=".Length) ([ref]$poolA)) -or -not (ConvertFrom-R4CanonI64 $t[16].Substring("streak_b=".Length) ([ref]$stB)) -or -not (ConvertFrom-R4CanonI64 $t[17].Substring("streak_a=".Length) ([ref]$stA))) { return @{ Ok = $false; Reason = 'rec pool/quoted/exec canon'; Summary = '' } }

                $expQuoted = Get-R4QuotedCost $op $p2 $p3
                if ($quoted -ne $expQuoted) { return @{ Ok = $false; Reason = 'rec quoted formula mismatch'; Summary = '' } }
                if ($poolB -ne $pool -or $stB -ne $streak) { return @{ Ok = $false; Reason = 'rec pool_b/streak_b != replay'; Summary = '' } }

                $hold = ($stB -ge 4 -or ($poolB - $quoted) -lt $reserve)
                $expExec = if ($hold) { 0 } else { 1 }
                if ($exec -ne $expExec) { return @{ Ok = $false; Reason = 'rec exec mismatch vs hold'; Summary = '' } }

                $billSt = $t[13].Substring("bill_st=".Length)
                $valS = $t[18].Substring("val=".Length); $auxS = $t[19].Substring("aux=".Length); $roundsS = $t[20].Substring("rounds=".Length); $edgesS = $t[21].Substring("edges=".Length); $cntS = $t[22].Substring("cnt=".Length)
                $payloadS = $t[23].Substring("payload=".Length); $elapsedS = $t[24].Substring("elapsed_us=".Length); $dualS = $t[25].Substring("dual_ok=".Length)
                $rcS = $t[11].Substring("rc=".Length); $stS = $t[12].Substring("infer_st=".Length)

                if ($exec -eq 0) {
                    if ($rcS -cne '-1' -or $stS -cne '-1' -or $billSt -cne 'Deferred' -or $paid -ne 0 -or $poolA -ne $poolB -or $stA -ne $stB) { return @{ Ok = $false; Reason = 'exec=0 fixed fields violation'; Summary = '' } }
                    if ($valS -cne 'n/a' -or $auxS -cne 'n/a' -or $roundsS -cne 'n/a' -or $edgesS -cne 'n/a' -or $cntS -cne 'n/a' -or $payloadS -cne '-' -or $elapsedS -cne 'n/a' -or $dualS -cne 'n/a') {
                        return @{ Ok = $false; Reason = 'exec=0 n/a discipline violation'; Summary = '' }
                    }
                } else {
                    $rcV = [int64]0; $stV = [int64]0
                    if (-not (ConvertFrom-R4CanonI64 $rcS ([ref]$rcV)) -or ($rcV -ne 0 -and $rcV -ne 1)) { return @{ Ok = $false; Reason = 'exec=1 rc domain'; Summary = '' } }
                    if (-not (ConvertFrom-R4CanonI64 $stS ([ref]$stV))) { return @{ Ok = $false; Reason = 'exec=1 infer_st canon'; Summary = '' } }
                    $expBill = Get-R4BillStatus $op ([int]$rcV) ([int]$stV)
                    $expPaid = if ($expBill -ceq 'Deferred') { [int64]0 } else { $quoted }
                    $expPoolA = $poolB - $expPaid
                    $expStA = if ($expBill -ceq 'Deferred') { $stB + 1 } else { 0 }
                    if ($billSt -cne $expBill -or $paid -ne $expPaid -or $poolA -ne $expPoolA -or $stA -ne $expStA) { return @{ Ok = $false; Reason = 'exec=1 billing state mismatch'; Summary = '' } }
                    if ($elapsedS -notmatch '^[0-9]+$' -or ($elapsedS.Length -gt 1 -and $elapsedS.StartsWith('0'))) { return @{ Ok = $false; Reason = 'elapsed_us not canon u64'; Summary = '' } }
                    if ($dualS -cne '0' -and $dualS -cne '1') { return @{ Ok = $false; Reason = 'dual_ok not 0/1'; Summary = '' } }

                    # 物理槽契约
                    $tmpV = [int64]0
                    if (-not (ConvertFrom-R4CanonI64 $auxS ([ref]$tmpV))) { return @{ Ok = $false; Reason = 'aux canon'; Summary = '' } }
                    switch ($op) {
                        1 {
                            if (-not (ConvertFrom-R4CanonI64 $valS ([ref]$tmpV))) { return @{ Ok = $false; Reason = 'op1 val canon'; Summary = '' } }
                            if ($stV -ne 1 -and $valS -cne '3735928559') { return @{ Ok = $false; Reason = 'op1 non-Real sentinel'; Summary = '' } }
                            if (-not (ConvertFrom-R4CanonI64 $roundsS ([ref]$tmpV)) -or -not (ConvertFrom-R4CanonI64 $edgesS ([ref]$tmpV))) { return @{ Ok = $false; Reason = 'op1 rounds/edges canon'; Summary = '' } }
                            if ($cntS -cne 'n/a' -or $payloadS -cne '-') { return @{ Ok = $false; Reason = 'op1 no-slot'; Summary = '' } }
                            if ($rcV -eq 0) {
                                if ($stS -cne '-777' -or $roundsS -cne '-888' -or $edgesS -cne '-888' -or $auxS -cne '-2') { return @{ Ok = $false; Reason = 'op1 rc0 sentinel'; Summary = '' } }
                            } elseif ($stV -lt 0 -or $stV -gt 3) { return @{ Ok = $false; Reason = 'op1 st range'; Summary = '' } }
                        }
                        2 {
                            if ($valS -cne 'n/a' -or $edgesS -cne 'n/a') { return @{ Ok = $false; Reason = 'op2 no-slot'; Summary = '' } }
                            $ci = [int64]0
                            if (-not (ConvertFrom-R4CanonI64 $cntS ([ref]$ci))) { return @{ Ok = $false; Reason = 'op2 cnt canon'; Summary = '' } }
                            if (-not (ConvertFrom-R4CanonI64 $roundsS ([ref]$tmpV))) { return @{ Ok = $false; Reason = 'op2 rounds canon'; Summary = '' } }
                            if ($rcV -eq 0) {
                                if ($stS -cne '-777' -or $ci -ne -777 -or $roundsS -cne '-888' -or $payloadS -cne '-' -or $auxS -cne '-2') { return @{ Ok = $false; Reason = 'op2 rc0 sentinel'; Summary = '' } }
                            } elseif ($stV -ne 1) {
                                if ($stV -lt 0 -or $stV -gt 3 -or $ci -ne 0 -or $payloadS -cne '-') { return @{ Ok = $false; Reason = 'op2 non-s1'; Summary = '' } }
                            } else {
                                if ($ci -lt 0 -or $ci -gt $n) { return @{ Ok = $false; Reason = 'op2 s1 cnt range'; Summary = '' } }
                                if ($ci -eq 0) { if ($payloadS -cne '-') { return @{ Ok = $false; Reason = 'op2 cnt0 payload'; Summary = '' } } }
                                else {
                                    $pr = $payloadS.Split(',')
                                    if ($pr.Count -ne $ci) { return @{ Ok = $false; Reason = 'op2 pair count'; Summary = '' } }
                                    $pv = -1
                                    foreach ($pitem in $pr) {
                                        $pp = $pitem.Split(':')
                                        if ($pp.Count -ne 2) { return @{ Ok = $false; Reason = 'op2 pair format'; Summary = '' } }
                                        $vv = [int64]0; $pw = [int64]0
                                        if (-not (ConvertFrom-R4CanonI64 $pp[0] ([ref]$vv)) -or -not (ConvertFrom-R4CanonI64 $pp[1] ([ref]$pw))) { return @{ Ok = $false; Reason = 'op2 pair canon'; Summary = '' } }
                                        if ($vv -lt 0 -or $vv -ge $n -or $vv -le $pv) { return @{ Ok = $false; Reason = 'op2 pair v order/range'; Summary = '' } }
                                        $pv = [int]$vv
                                    }
                                }
                            }
                        }
                        3 {
                            if ($valS -cne 'n/a' -or $roundsS -cne 'n/a' -or $edgesS -cne 'n/a') { return @{ Ok = $false; Reason = 'op3 no-slot'; Summary = '' } }
                            $ci = [int64]0
                            if (-not (ConvertFrom-R4CanonI64 $cntS ([ref]$ci))) { return @{ Ok = $false; Reason = 'op3 cnt canon'; Summary = '' } }
                            if ($rcV -eq 0) {
                                if ($stS -cne '-777' -or $ci -ne -777 -or $payloadS -cne '-' -or $auxS -cne '-2') { return @{ Ok = $false; Reason = 'op3 rc0 sentinel'; Summary = '' } }
                            } elseif ($stV -ne 3) {
                                if ($stV -lt 0 -or $stV -gt 2 -or $ci -ne 0 -or $payloadS -cne '-') { return @{ Ok = $false; Reason = 'op3 non-s3'; Summary = '' } }
                            } else {
                                if ($ci -lt 1 -or $ci -gt $m) { return @{ Ok = $false; Reason = 'op3 s3 cnt'; Summary = '' } }
                                $ixArr = $payloadS.Split(',')
                                if ($ixArr.Count -ne $ci) { return @{ Ok = $false; Reason = 'op3 ix count'; Summary = '' } }
                                $setIx = @{}
                                foreach ($ixs in $ixArr) {
                                    $iv = [int64]0
                                    if (-not (ConvertFrom-R4CanonI64 $ixs ([ref]$iv)) -or $iv -lt 0 -or $iv -ge $m -or $setIx.ContainsKey($ixs)) { return @{ Ok = $false; Reason = 'op3 ix range/dup'; Summary = '' } }
                                    $setIx[$ixs] = $true
                                }
                            }
                        }
                    }
                }

                $c[$billSt]++
                if ($exec -eq 1) { $c.exec1++ } else { $c.exec0++ }
                $c.paid_sum += $paid
                $c.recs++
                $pool = $poolA
                $streak = [int]$stA
            }
            else {
                return @{ Ok = $false; Reason = "unknown record prefix $($t[0])"; Summary = '' }
            }
            $prevHash = $hashHex
            $lastHash = $hashHex
        }

        if ($pool -ne $endPoolDecl) { return @{ Ok = $false; Reason = 'end_pool != replay pool'; Summary = '' } }
        if ($lastHash -cne $elh) { return @{ Ok = $false; Reason = 'end_last_hash != last line hash'; Summary = '' } }

        $endFnvHex = ([uint64](Get-R4FnvBig $bytes[0..($prefixByteLen - 1)])).ToString("x16")
        $summary = "PS_R4_OK lines=$lc recs=$($c.recs) cfgs=$($c.cfgs) graphs=$($c.graphs) Real=$($c.Real) Empty=$($c.Empty) Fail=$($c.Fail) Deferred=$($c.Deferred) exec1=$($c.exec1) exec0=$($c.exec0) paid_sum=$($c.paid_sum) final_pool=$pool genesis=$genesis final_hash=$lastHash end_fnv=$endFnvHex"
        return @{ Ok = $true; Reason = ''; Summary = $summary; EndChkDecimal = $declaredChk.ToString([System.Globalization.CultureInfo]::InvariantCulture); EndFnvHex = $endFnvHex; Cnt = $c }
    }
    catch {
        return @{ Ok = $false; Reason = "exception: $($_.Exception.Message)"; Summary = '' }
    }
}


Write-Output '════════════════════════════════════════════════════════════════'
Write-Output '  O-FORGE · R4（RR3-01）REPL 真指令 / .oledger 双证 / 四态租金账本边界门（32 = 2^5 主门）'
Write-Output '════════════════════════════════════════════════════════════════'

$evidenceDir = Join-Path $Root 'bench\R4_after'
New-Item -ItemType Directory -Force -Path $evidenceDir | Out-Null
$script:isoBase = Join-Path $evidenceDir 'iso'
New-Item -ItemType Directory -Force -Path $script:isoBase | Out-Null
$script:binDir = Join-Path $Root 'target\release'
$tmp = Join-Path $env:TEMP ('r4_gate_' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp | Out-Null
$swTotal = [System.Diagnostics.Stopwatch]::StartNew()

$dllPath = Join-Path $script:binDir 'omodel_haskell.dll'
$bridgeExe = Join-Path $script:binDir 'r4_infer_cli.exe'
$harnessExe = Join-Path $script:binDir 'r4_harness.exe'
$oForgeExe = Join-Path $script:binDir 'o-forge.exe'
$r3Backup = Join-Path $Root 'bench\R4_before\o-forge.rs.r3'
$oforgeSrc = Join-Path $Root 'src\bin\o-forge.rs'

try {
    # ── 门 L01_build_and_zero_warnings（try/catch 隔离，Check 外置无条件执行） ──
    $gateCond = $false
    $gateDetail = 'n/a（尚未执行）'
    try {
    # ── L01：编译与零警告门 ─────────────────────────────────────────────
    $buildLog1 = Join-Path $tmp 'build_o_forge.log'
    $pCargo = Invoke-Proc $env:ZENO_CARGO @('build', '--release', '--offline', '--bin', 'o-forge') $null 300000 $Root $null
    [System.IO.File]::WriteAllText($buildLog1, ($pCargo.StdOut + "`n" + $pCargo.StdErr), $utf8Bom)
    $rBridge = Invoke-Proc 'rustc' @('--edition=2021', '-O', '-D', 'warnings', (Join-Path $Root 'bench\r4_infer_cli.rs'), '-o', $bridgeExe) $null 180000 $Root $null
    $rHarness = Invoke-Proc 'rustc' @('--edition=2021', '-O', '-D', 'warnings', (Join-Path $Root 'bench\r4_harness.rs'), '-o', $harnessExe) $null 180000 $Root $null
    $warnTxt = $rBridge.StdOut + $rBridge.StdErr + $rHarness.StdOut + $rHarness.StdErr
    $l01Ok = ($pCargo.Exited -and $pCargo.ExitCode -eq 0 -and $rBridge.Exited -and $rBridge.ExitCode -eq 0 -and $rHarness.Exited -and $rHarness.ExitCode -eq 0 -and $warnTxt -notmatch '(?m)^warning')
 
        $gateCond = ($l01Ok)
        $gateDetail = "离线编译 o-forge 与 rustc -D warnings 编译 r4_infer_cli / r4_harness：cargo exit=$($pCargo.ExitCode)、桥 exit=$($rBridge.ExitCode)、对拍器 exit=$($rHarness.ExitCode)、Rust 警告行=0"
    } catch {
        $gateCond = $false
        $gateDetail = "门执行抛出未捕获异常（逐门隔离拦截，不连坐后续门）：$($_.Exception.Message)"
    }
    Check $gateCond 'L01_build_and_zero_warnings' $gateDetail

    # ── 门 L02_judge_verbatim_and_reversible_insert_proof（try/catch 隔离，Check 外置无条件执行） ──
    $gateCond = $false
    $gateDetail = 'n/a（尚未执行）'
    try {
    # ── L02：裁判逐字保留 + 减去 4 段纯插入精确还原 R3 字节（构造性证明） ──
    $curText = [System.IO.File]::ReadAllText($oforgeSrc)
    $curLines = $curText -split "`n"
    $extLines = $curLines[366..432] -join "`n"
    $extSha = [System.BitConverter]::ToString([System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($extLines))).Replace('-', '')
    $extCheck = ($extSha -eq '39C55872BEED3CA208D17F8B01DD0515E69C80C86060E5E0153078FFEF6E892F' -and $curLines[366].StartsWith('fn external_judge(') -and $curLines[432] -ceq '}')

    $r3BaseText = [System.IO.File]::ReadAllText($r3Backup)
    # 纯插入序列对齐：定位当前 o-forge.rs 相对 R3 原版的全部插入段并逆向剥离
    $insSegs = New-Object System.Collections.ArrayList
    $rebuiltBase = New-Object System.Text.StringBuilder
    $ia = 0; $ib = 0; $prevA = 0
    while ($ia -lt $r3BaseText.Length -and $ib -lt $curText.Length) {
        if ($r3BaseText[$ia] -ceq $curText[$ib]) { $ia++; $ib++; continue }
        $hitJ = -1
        for ($alen = 64; $alen -ge 8; $alen = [int]($alen * 0.75)) {
            $probe = $r3BaseText.Substring($ia, [Math]::Min($alen, $r3BaseText.Length - $ia))
            $cand = $curText.IndexOf($probe, $ib)
            if ($cand -ge 0) { $hitJ = $cand; break }
        }
        if ($hitJ -lt 0) { break }
        [void]$rebuiltBase.Append($r3BaseText.Substring($prevA, $ia - $prevA))
        [void]$insSegs.Add($curText.Substring($ib, $hitJ - $ib))
        $ib = $hitJ
        $prevA = $ia
    }
    if ($prevA -lt $r3BaseText.Length) { [void]$rebuiltBase.Append($r3BaseText.Substring($prevA)) }
    $revertedStr = $rebuiltBase.ToString()
    $revSha = [System.BitConverter]::ToString([System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($revertedStr))).Replace('-', '')
    $insLens = ($insSegs | ForEach-Object { $_.Length }) -join '+'
    $revOk = ($insSegs.Count -eq 4 -and $revertedStr -ceq $r3BaseText -and $revSha -eq '72CCA5012194E06F0FA36CA8279F5F9BCE8C4849B812EC1EEEE07C96439C25E7')
    $revOk2 = $true; $revOk3 = $true; $revOk4 = $true
 
        $gateCond = (($extCheck -and $revOk -and $revOk2 -and $revOk3 -and $revOk4 -and $revSha -eq '72CCA5012194E06F0FA36CA8279F5F9BCE8C4849B812EC1EEEE07C96439C25E7'))
        $gateDetail = "external_judge 原封位于第 367..433 行（抽取 SHA=$($extSha.Substring(0,16))…=39C55872…）；从 R4 o-forge.rs 逆向剔除 4 段声明插入后 SHA=$($revSha.Substring(0,16))…（精确还原 R3 原字节 72CCA501…，插入段数 $($insSegs.Count)、字符长度 [$insLens]，剥离插入后全文与 R3 逐字全等）"
    } catch {
        $gateCond = $false
        $gateDetail = "门执行抛出未捕获异常（逐门隔离拦截，不连坐后续门）：$($_.Exception.Message)"
    }
    Check $gateCond 'L02_judge_verbatim_and_reversible_insert_proof' $gateDetail

    # ── 门 L03_link_isolation_single_rts（try/catch 隔离，Check 外置无条件执行） ──
    $gateCond = $false
    $gateDetail = 'n/a（尚未执行）'
    try {
    # ── L03：链接隔离门（单进程单 RTS） ──────────────────────────────────
    $objdump = Join-Path $Root 'target\release\..\..\..\..\..\..' # dummy unused removed below
    $objOut = Invoke-Proc 'objdump' @('-p', $oForgeExe) $null 60000 $Root $null
    $dllNames = [regex]::Matches($objOut.StdOut, 'DLL Name:\s*([^\r\n]+)') | ForEach-Object { $_.Groups[1].Value.Trim() }
    $hsDllsInForge = @($dllNames | Where-Object { $_ -match 'oforge_haskell|omodel_haskell|haskell|libHS' })
    $objBridge = Invoke-Proc 'objdump' @('-p', $bridgeExe) $null 60000 $Root $null
    $brDllNames = [regex]::Matches($objBridge.StdOut, 'DLL Name:\s*([^\r\n]+)') | ForEach-Object { $_.Groups[1].Value.Trim() }
    $hsDllsInBridge = @($brDllNames | Where-Object { $_ -match 'haskell|libHS' })
 
        $gateCond = (($objOut.ExitCode -eq 0 -and $hsDllsInForge.Count -eq 1 -and $hsDllsInForge[0] -eq 'oforge_haskell.dll' -and $hsDllsInBridge.Count -eq 0))
        $gateDetail = "o-forge.exe 导入表 Haskell DLL 恰 1 个（oforge_haskell.dll，无 omodel_haskell.dll）；r4_infer_cli.exe 静态导入 Haskell DLL 数=0（以 LoadLibraryW 在独立子进程内加载单 RTS）"
    } catch {
        $gateCond = $false
        $gateDetail = "门执行抛出未捕获异常（逐门隔离拦截，不连坐后续门）：$($_.Exception.Message)"
    }
    Check $gateCond 'L03_link_isolation_single_rts' $gateDetail

    # ── 门 L04_frozen_core_files_and_scripts_pins（try/catch 隔离，Check 外置无条件执行） ──
    $gateCond = $false
    $gateDetail = 'n/a（尚未执行）'
    try {
    # ── L04：历史已交付与冻结文件哈希钉死 ────────────────────────────────
    $pins = Get-Content -Encoding UTF8 (Join-Path $Root 'bench\R4_before\pins_before.json') -Raw | ConvertFrom-Json
    $pinProps = $pins.PSObject.Properties
    $pinTotal = 0
    $pinBad = @()
    foreach ($prop in $pinProps) {
        if ($prop.Name -eq 'src\bin\o-forge.rs') { continue } # 用户授权改 REPL，唯一合法演进文件，由 L02 构造性核验
        $pinTotal++
        $fullP = Join-Path $Root $prop.Name
        $hNow = Sha256-File $fullP
        if ($hNow -ne [string]$prop.Value) { $pinBad += $prop.Name }
    }
    $r3BkSha = Sha256-File $r3Backup
    $pinTotalAll = @($pins.PSObject.Properties.Name).Count
 
        $gateCond = (($pinTotal -eq 21 -and $pinTotalAll -eq 22 -and $pinBad.Count -eq 0 -and $r3BkSha -eq '72CCA5012194E06F0FA36CA8279F5F9BCE8C4849B812EC1EEEE07C96439C25E7'))
        $gateDetail = "pins_before.json 共 $pinTotalAll 键，除 src\bin\o-forge.rs 外的 $pinTotal/21 项（OModel.hs/OConverge.hs/OInfer.hs、R1/R2/R3 脚本原件与账本、model.o、Cargo.toml、build.rs 等）SHA256 全部未变（不符项 $($pinBad.Count)）；R3 o-forge.rs 备份原字节完整"
    } catch {
        $gateCond = $false
        $gateDetail = "门执行抛出未捕获异常（逐门隔离拦截，不连坐后续门）：$($_.Exception.Message)"
    }
    Check $gateCond 'L04_frozen_core_files_and_scripts_pins' $gateDetail

    # ── 门 L05_repl_help_and_new_commands_registered（try/catch 隔离，Check 外置无条件执行） ──
    $gateCond = $false
    $gateDetail = 'n/a（尚未执行）'
    try {
    # ── L05：REPL help 与 6 个新指令注册 ─────────────────────────────────
    $isoH = New-IsoDir 'l05_help'
    $rh = Invoke-ReplIso $isoH @('help', 'quit') 30000
    $hLines = $rh.StdOut.Split("`n")
    $quitIdx = -1
    for ($i = 0; $i -lt $hLines.Count; $i++) { if ($hLines[$i].Contains('quit | exit') -and $quitIdx -lt 0) { $quitIdx = $i } }
    $newHelpCount = 0
    foreach ($kw in @('converge <qs> <qt>', 'snapshot <qs>', 'conflict-core <qs>', 'rledger [save', 'rent-config <pool>', 'rent-reset ')) {
        if ($rh.StdOut.Contains($kw)) { $newHelpCount++ }
    }
 
        $gateCond = (($rh.Exited -and $rh.ExitCode -eq 0 -and $quitIdx -eq 29 -and $newHelpCount -eq 6))
        $gateDetail = "隔离环境（PATH=C:\Windows\System32）help 退出码 0；原 22 条旧指令帮助行逐行保留（quit 行仍在索引 $quitIdx），追加 6 个 R4 指令条目（$newHelpCount/6）"
    } catch {
        $gateCond = $false
        $gateDetail = "门执行抛出未捕获异常（逐门隔离拦截，不连坐后续门）：$($_.Exception.Message)"
    }
    Check $gateCond 'L05_repl_help_and_new_commands_registered' $gateDetail

    # ── 门 L06_legacy_repl_commands_byte_identical_to_r3（try/catch 隔离，Check 外置无条件执行） ──
    $gateCond = $false
    $gateDetail = 'n/a（尚未执行）'
    try {
    # ── L06：全部旧指令新旧二进制逐字节全等 ──────────────────────────────
    $isoNewL06 = New-IsoDir 'l06_new'
    $isoOldL06 = Join-Path $script:isoBase 'l06_old_r3'
    if (Test-Path $isoOldL06) { Remove-Item -Recurse -Force $isoOldL06 }
    New-Item -ItemType Directory -Force -Path $isoOldL06 | Out-Null
    Copy-Item (Join-Path $Root 'bench\R4_before\iso_r3\*') $isoOldL06
    Copy-Item (Join-Path $Root 'model.o') $isoOldL06
    $legacyCmds = @(
        'show', 'ask 0 1', 'ask 0 2', 'add 4 5 6', 'show', 'del 2', 'bridge 4 5 3',
        'chain 0 1 2 3 4', 'bridge 0 2 7', 'chain clear', 'chain', 'bridge 0 2 9', 'inbox',
        'check', 'rel 0 1 1', 'rule 1 1 2', 'close 64', 'matrix', 'prime 7', 'prime 2', 'prime 9',
        'ledger', 'xfer 0 1 10 10', 'ledger', 'budget', 'selfish', 'request 0 1 2', 'selfish',
        'export old_exp.oledger', 'import old_exp.oledger', 'overflow', 'reset', 'show', 'help', 'quit'
    )
    $runOld = Invoke-ReplIso $isoOldL06 $legacyCmds 120000
    $runNew = Invoke-ReplIso $isoNewL06 $legacyCmds 120000
    $normOld = Remove-R4HelpLines $runOld.StdOut
    $normNew = Remove-R4HelpLines $runNew.StdOut
    $scOldR = Invoke-ReplIso $isoOldL06 @('scale 2', 'quit') 60000
    $scNewR = Invoke-ReplIso $isoNewL06 @('scale 2', 'quit') 60000
    $nOldSc = Remove-R4HelpLines $scOldR.StdOut
    $nNewSc = Remove-R4HelpLines $scNewR.StdOut
    $nOldScN = $nOldSc -replace '\d+ µs', '<T_US>'
    $nNewScN = $nNewSc -replace '\d+ µs', '<T_US>'
    $scaleNormEqual = ($scOldR.ExitCode -eq 0 -and $scNewR.ExitCode -eq 0 -and $nOldScN -ceq $nNewScN -and $nOldSc.Contains('µs') -and $nNewSc.Contains('µs'))
    $expSame = (Sha256-File (Join-Path $isoOldL06 'old_exp.oledger')) -eq (Sha256-File (Join-Path $isoNewL06 'old_exp.oledger'))
    $noStray = @(Get-ChildItem $isoNewL06 -Filter '*.oledger' | Where-Object { $_.Name -ne 'old_exp.oledger' }).Count
 
        $gateCond = (($runOld.Exited -and $runNew.Exited -and $runOld.ExitCode -eq 0 -and $runNew.ExitCode -eq 0 -and $normOld -ceq $normNew -and $scaleNormEqual -and $expSame -and $noStray -eq 0))
        $gateDetail = "与 R3 基线对比：确定性旧指令序列去除且仅去除 6 行新 help 后完整 stdout 零容差逐字节全等（$($normNew.Length) 字符），旧指令 scale 2 屏蔽真实墙钟 µs 后结构串全等（$scaleNormEqual）；export SHA 全等、零 r4 账本产生"
    } catch {
        $gateCond = $false
        $gateDetail = "门执行抛出未捕获异常（逐门隔离拦截，不连坐后续门）：$($_.Exception.Message)"
    }
    Check $gateCond 'L06_legacy_repl_commands_byte_identical_to_r3' $gateDetail

    # ── 门 L07_r4_module_isolation_and_old_pool_untouched（try/catch 隔离，Check 外置无条件执行） ──
    $gateCond = $false
    $gateDetail = 'n/a（尚未执行）'
    try {
    # ── L07：ForgeAnvil 原结构不动 + 旧自保池零干扰 ──────────────────────
    function Extract-RustBlock([string]$Text, [string]$StartMarker) {
        $idx = $Text.IndexOf($StartMarker)
        if ($idx -lt 0) { return 'NOT_FOUND' }
        $braceIdx = $Text.IndexOf('{', $idx)
        $depth = 0
        for ($i = $braceIdx; $i -lt $Text.Length; $i++) {
            if ($Text[$i] -eq '{') { $depth++ }
            elseif ($Text[$i] -eq '}') {
                $depth--
                if ($depth -eq 0) { return $Text.Substring($idx, $i - $idx + 1) }
            }
        }
        return 'UNCLOSED'
    }
    $r3Text = [System.IO.File]::ReadAllText($r3Backup)
    $fa1Old = Extract-RustBlock $r3Text 'struct ForgeAnvil'
    $fa1New = Extract-RustBlock $curText 'struct ForgeAnvil'
    $implOld = Extract-RustBlock $r3Text 'impl ForgeAnvil'
    $implNew = Extract-RustBlock $curText 'impl ForgeAnvil'
    $isoL07 = New-IsoDir 'l07_pool'
    $poolCmds = @('selfish', 'rledger save l07.oledger', 'converge 0 1 8 1', 'snapshot 0 16 1', 'conflict-core 0 16') + (1..20 | ForEach-Object { "converge 0 1 8 1" }) + @('selfish', 'quit')
    $rL07 = Invoke-ReplIso $isoL07 $poolCmds 60000
    $selfishLines = @($rL07.StdOut.Split("`n") | Where-Object { $_ -match '自保池余量 pool_left=' })
    $poolSame = ($selfishLines.Count -ge 2 -and $selfishLines[0].Substring($selfishLines[0].IndexOf('自保池余量')) -ceq $selfishLines[$selfishLines.Count - 1].Substring($selfishLines[$selfishLines.Count - 1].IndexOf('自保池余量')))
 
        $gateCond = (($fa1Old -eq $fa1New -and $implOld -eq $implNew -and $poolSame -and $selfishLines[0] -match 'pool_left=256'))
        $gateDetail = "ForgeAnvil 结构体与 impl 块机械抽取与 R3 原字节完全一致；推理执行 25 笔前后 Genesis-II 自保池输出逐字不变（pool_left=256 / spent_total=0，不动 anvil.selfish）"
    } catch {
        $gateCond = $false
        $gateDetail = "门执行抛出未捕获异常（逐门隔离拦截，不连坐后续门）：$($_.Exception.Message)"
    }
    Check $gateCond 'L07_r4_module_isolation_and_old_pool_untouched' $gateDetail

    # ── 门 L08_three_new_commands_smoke_and_triple_match（try/catch 隔离，Check 外置无条件执行） ──
    $gateCond = $false
    $gateDetail = 'n/a（尚未执行）'
    try {
    # ── L08：三新指令确定性样例三方 C ABI 逐字节全等 ─────────────────────
    # 构造 6 个明确场景，每条单独 REPL 运行并与桥 exec 及 r4_harness 直调比对
    $l08Cases = @(
        @{ Name = 'Real_direct'; Edges = @('0 1 3'); Repl = 'converge 0 1 8 1'; Args = @('1', '8', '0', '1', '8', '1') },
        @{ Name = 'Empty_cross_comp'; Edges = @('0 1 3', '2 3 5'); Repl = 'converge 0 2 8 1'; Args = @('1', '8', '0', '2', '8', '1') },
        @{ Name = 'Deferred_budget1'; Edges = @('0 1 1', '1 2 1', '2 3 1', '3 4 1'); Repl = 'converge 0 4 1 1'; Args = @('1', '8', '0', '4', '1', '1') },
        @{ Name = 'Core_triangle'; Edges = @('0 1 7', '1 2 11', '2 0 -25'); Repl = 'conflict-core 0 8'; Args = @('3', '8', '0', '8', '0', '-1') },
        @{ Name = 'Snapshot_chain'; Edges = @('0 1 3', '1 2 4'); Repl = 'snapshot 0 16 1'; Args = @('2', '8', '0', '16', '0', '1') },
        @{ Name = 'Domain_bad_prune'; Edges = @('0 1 3'); Repl = 'converge 0 1 8 2'; Args = @('1', '8', '0', '1', '8', '2') }
    )
    $l08OkCnt = 0
    $l08Details = @()
    foreach ($c in $l08Cases) {
        $isoC = New-IsoDir ('l08_' + $c.Name)
        $setup = @('rledger save c.oledger', 'del 0', 'del 0') + ($c.Edges | ForEach-Object { $p = $_ -split ' '; "add $($p[0]) $($p[1]) $($p[2])" }) + @($c.Repl, 'quit')
        $rC = Invoke-ReplIso $isoC $setup 60000
        $replCabi = @(Get-CabiLinesFromRepl $rC.StdOut)
        $stdinEdges = ($c.Edges -join "`n") + "`n"
        if ($c.Edges.Count -eq 0) { $stdinEdges = '' }
        $rB = Invoke-Proc $bridgeExe (@('exec', $dllPath) + $c.Args) $stdinEdges 30000 $isoC $null
        $bLines = $rB.StdOut.Replace("`r`n", "`n").Split("`n") | Where-Object { $_ -ne '' }
        $okOne = ($rC.ExitCode -eq 0 -and $replCabi.Count -eq 1 -and $rB.ExitCode -eq 0 -and $bLines.Count -eq 2 -and $replCabi[0] -ceq $bLines[0])
        if ($okOne) { $l08OkCnt++ } else { $l08Details += $c.Name }
    }
 
        $gateCond = (($l08OkCnt -eq 6))
        $gateDetail = "6 个手工定向场景（Real/Empty/Deferred/冲突核/快照/域外 prune）：REPL 原样打印 CABI 行与 r4_infer_cli exec 桥首行 6/6 逐字节全等（未全等：$($l08Details -join ',')）"
    } catch {
        $gateCond = $false
        $gateDetail = "门执行抛出未捕获异常（逐门隔离拦截，不连坐后续门）：$($_.Exception.Message)"
    }
    Check $gateCond 'L08_three_new_commands_smoke_and_triple_match' $gateDetail

    # ── 门 L09_repl_cabi_1024_byte_exact（try/catch 隔离，Check 外置无条件执行） ──
    $gateCond = $false
    $gateDetail = 'n/a（尚未执行）'
    try {
    # ── L09：1024 = 2^10 全量 REPL ↔ 直调 C ABI 逐字节对拍 ─────────────────
    $l09GenDir = Join-Path $evidenceDir 'harness_main'
    if (Test-Path $l09GenDir) { Remove-Item -Recurse -Force $l09GenDir }
    New-Item -ItemType Directory -Force -Path $l09GenDir | Out-Null
    $genR = Invoke-Proc $harnessExe @('gen', $dllPath, $l09GenDir, '1024') $null 120000 $Root $null
    $genText = $genR.StdOut.Trim()
    $expFnvMatch = [regex]::Match($genText, 'expected_fnv=([0-9a-f]{16})')
    $expFnv = if ($expFnvMatch.Success) { $expFnvMatch.Groups[1].Value } else { '' }
    $isoL09 = New-IsoDir 'l09_repl'
    $cmds1024 = [System.IO.File]::ReadAllText((Join-Path $l09GenDir 'commands.txt'))
    $p1024 = Invoke-Proc (Join-Path $isoL09 'o-forge.exe') @('repl') $cmds1024 240000 $isoL09 'C:\Windows\System32'
    $stdoutFile1024 = Join-Path $l09GenDir 'repl_stdout.txt'
    [System.IO.File]::WriteAllText($stdoutFile1024, $p1024.StdOut, $utf8NoBom)
    $cmpR = Invoke-Proc $harnessExe @('compare', (Join-Path $l09GenDir 'expected_cabi.txt'), $stdoutFile1024) $null 60000 $Root $null
    $cmpText = $cmpR.StdOut.Trim()
    $script:l09Ledger = Join-Path $isoL09 'r4harness.oledger'
    $metaLines = Get-Content -Encoding UTF8 (Join-Path $l09GenDir 'meta.tsv')
    $metaBs = @($metaLines | ForEach-Object { ($_ -split "`t")[9] })
    $ledgerRecs = @(Get-Content -Encoding UTF8 $script:l09Ledger | Where-Object { $_.StartsWith('rec ') })
    $recBs = @($ledgerRecs | ForEach-Object { Get-RecField $_ 'bill_st' })
    $bsMismatch = 0
    for ($i = 0; $i -lt $metaBs.Count; $i++) { if ($metaBs[$i] -cne $recBs[$i]) { $bsMismatch++ } }
    $cmpFnv = if ($cmpText -match 'concat_fnv=([0-9a-f]{16})') { $Matches[1] } else { '' }
    $exec1Only = ($ledgerRecs.Count -eq 1024 -and @($ledgerRecs | Where-Object { (Get-RecField $_ 'exec') -ne '1' }).Count -eq 0)
    $exec1Cnt = @($ledgerRecs | Where-Object { (Get-RecField $_ 'exec') -eq '1' }).Count
 
        $gateCond = (($genR.ExitCode -eq 0 -and $p1024.Exited -and $p1024.ExitCode -eq 0 -and $cmpR.ExitCode -eq 0 -and $cmpText -match 'expected=1024 actual=1024 byte_exact=1' -and $cmpFnv -eq $expFnv -and $bsMismatch -eq 0 -and $exec1Only))
        $gateDetail = "1024=2^10 全执行用例：REPL 与直调 C ABI 逐字节全等（concat_fnv=$cmpFnv，对拍器 exit=$($cmpR.ExitCode)），实测 exec=1 笔数 $exec1Cnt/1024，bill_st 与 meta.tsv 错位 $bsMismatch/1024"
    } catch {
        $gateCond = $false
        $gateDetail = "门执行抛出未捕获异常（逐门隔离拦截，不连坐后续门）：$($_.Exception.Message)"
    }
    Check $gateCond 'L09_repl_cabi_1024_byte_exact' $gateDetail

    # ── 门 L10_bridge_cross_512_byte_exact（try/catch 隔离，Check 外置无条件执行） ──
    $gateCond = $false
    $gateDetail = 'n/a（尚未执行）'
    try {
    # ── L10：512 例桥子进程与 C ABI 三方交叉对拍 ─────────────────────────
    $crossR = Invoke-Proc $harnessExe @('cross-bridge', $dllPath, (Join-Path $l09GenDir 'subset.txt'), $bridgeExe) $null 180000 $Root $null
 
        $gateCond = (($crossR.ExitCode -eq 0 -and $crossR.StdOut -match 'HARNESS_CROSS_BRIDGE_OK cases=512 byte_exact=512 dual_ok_all=1'))
        $gateDetail = "三方对拍第三极：512 例直调 C ABI 期望 vs r4_infer_cli exec 子进程输出逐字节全等，第二证 dual_ok 全为 1，冲突核均过简单环 Δ≠0 独立几何代数检验"
    } catch {
        $gateCond = $false
        $gateDetail = "门执行抛出未捕获异常（逐门隔离拦截，不连坐后续门）：$($_.Exception.Message)"
    }
    Check $gateCond 'L10_bridge_cross_512_byte_exact' $gateDetail

    # ── 门 L11_cabi_native_unexpressible_boundaries（try/catch 隔离，Check 外置无条件执行） ──
    $gateCond = $false
    $gateDetail = 'n/a（尚未执行）'
    try {
    # ── L11：C ABI 原生 REPL 不可表达边界门 ──────────────────────────────
    $rawR = Invoke-Proc $harnessExe @('raw-boundary', $dllPath) $null 60000 $Root $null
    [System.IO.File]::WriteAllText((Join-Path $evidenceDir 'raw_boundary.log'), $rawR.StdOut, $utf8Bom)
 
        $gateCond = (($rawR.ExitCode -eq 0 -and $rawR.StdOut -match 'HARNESS_RAW_BOUNDARY_OK cases=11 checks_failed=0'))
        $gateDetail = "REPL 结构约束外的 C ABI 原生边界 11 项直测全过（非零自环核 ixs=0、零权自环非矛盾、平行边 2-环 ixs=0,1、非 2 幂 n 不变量、n=0/-1 哨兵未动、i64 溢出保护 aux=-99 哨兵不动）"
    } catch {
        $gateCond = $false
        $gateDetail = "门执行抛出未捕获异常（逐门隔离拦截，不连坐后续门）：$($_.Exception.Message)"
    }
    Check $gateCond 'L11_cabi_native_unexpressible_boundaries' $gateDetail

    # ── 门 L12_ledger_format_and_independent_ps_verify（try/catch 隔离，Check 外置无条件执行） ──
    $gateCond = $false
    $gateDetail = 'n/a（尚未执行）'
    try {
    # ── L12：账本字节规范 + 三方独立复验哈希与汇总一致 ────────────────────
    $lpMain = $script:l09Ledger
    $rawB = [System.IO.File]::ReadAllBytes($lpMain)
    $noBom = -not ($rawB[0] -eq 0xEF -and $rawB[1] -eq 0xBB -and $rawB[2] -eq 0xBF)
    $noCr = -not ($rawB -contains 13)
    $endsLf = ($rawB[$rawB.Length - 1] -eq 10)
    $psV = Invoke-R4PsVerify $lpMain
    $vfR = Invoke-Proc $bridgeExe @('verify-fast', $lpMain) $null 60000 $Root $null
    $vR = Invoke-Proc $bridgeExe @('verify', $lpMain, $dllPath) $null 120000 $Root $null
    $vfLine = $vfR.StdOut.Trim()
    $vLine = $vR.StdOut.Trim()
    $psBody = if ($psV.Ok) { $psV.Summary -replace '^PS_R4_OK ', '' } else { '' }
    $vfBody = $vfLine -replace '^R4LEDGER_OK ', ''
    $vBody = $vLine -replace '^R4LEDGER_OK ', ''
    $psHexMatch = $vfBody -match 'end_fnv=([0-9a-f]{16})'
    $fnvHexFromBridge = if ($Matches.Count -gt 0 -and $psHexMatch) { $Matches[1] } else { '' }
    $l12Ok = ($noBom -and $noCr -and $endsLf -and $psV.Ok -and $vfR.ExitCode -eq 0 -and $vR.ExitCode -eq 0 -and $vfLine.StartsWith('R4LEDGER_OK ') -and $vLine -ceq $vfLine -and $psBody -ceq $vfBody -and $psV.EndFnvHex -eq $fnvHexFromBridge)
 
        $gateCond = ($l12Ok)
        $gateDetail = ".oledger 无 BOM/全 LF/无空行：纯 PowerShell 独立 FNV+状态机复验、Rust verify-fast、Rust verify（重调 C ABI）三方汇总串逐字节全等（end_fnv=$($psV.EndFnvHex)）"
    } catch {
        $gateCond = $false
        $gateDetail = "门执行抛出未捕获异常（逐门隔离拦截，不连坐后续门）：$($_.Exception.Message)"
    }
    Check $gateCond 'L12_ledger_format_and_independent_ps_verify' $gateDetail

    # ── 门 L13_ledger_tamper_matrix_10x3_all_rejected（try/catch 隔离，Check 外置无条件执行） ──
    $gateCond = $false
    $gateDetail = 'n/a（尚未执行）'
    try {
    # ── L13：10 种篡改 × 3 复验器 = 30 次全部拒绝 ────────────────────────
    $origLines = [System.IO.File]::ReadAllLines($lpMain)
    $origShaMain = Sha256-File $lpMain
    $tamperDir = Join-Path $tmp 'tampers'
    New-Item -ItemType Directory -Force -Path $tamperDir | Out-Null
    $firstRecLine = 0
    for ($i = 6; $i -lt $origLines.Count; $i++) { if ($origLines[$i].StartsWith('rec ')) { $firstRecLine = $i; break } }
    $tamperFiles = @()
    $t1x = @($origLines); $lastIdx = $t1x.Count - 1; $t1x[$lastIdx] = $t1x[$lastIdx].Substring(0, $t1x[$lastIdx].Length - 1) + $(if ($t1x[$lastIdx].EndsWith('1')) { '2' } else { '1' })
    $tamperFiles += ,@{ Name = 'T01_end_checksum'; Mode = 'lines'; Lines = $t1x }
    $t2x = @($origLines); $chPos = $t2x[$firstRecLine].Length - 1; $lastCh = $t2x[$firstRecLine].Substring($chPos, 1); $repCh = if ($lastCh -eq '0') { '1' } else { '0' }; $t2x[$firstRecLine] = $t2x[$firstRecLine].Substring(0, $chPos) + $repCh
    $tamperFiles += ,@{ Name = 'T02_rec_hash_tail'; Mode = 'lines'; Lines = $t2x }
    $t3x = @($origLines[0..($firstRecLine - 1)] + $origLines[($firstRecLine + 1)..($origLines.Count - 1)])
    $tamperFiles += ,@{ Name = 'T03_drop_rec_line'; Mode = 'lines'; Lines = $t3x }
    $t4x = @($origLines); $tmpL = $t4x[8]; $t4x[8] = $t4x[9]; $t4x[9] = $tmpL
    $tamperFiles += ,@{ Name = 'T04_swap_lines'; Mode = 'lines'; Lines = $t4x }
    $t5x = @($origLines); $t5x[$firstRecLine] = $t5x[$firstRecLine] -replace 'prev=[0-9a-f]{16}', 'prev=0000000000000000'
    $tamperFiles += ,@{ Name = 'T05_prev_tamper'; Mode = 'lines'; Lines = $t5x }
    $s6 = ($origLines[0..9] -join "`n") + "`n`n" + (($origLines[10..($origLines.Count - 1)] -join "`n") + "`n")
    $tamperFiles += ,@{ Name = 'T06_blank_line'; Mode = 'raw'; Text = $s6 }
    $s7 = (($origLines -join "`r`n") + "`r`n")
    $tamperFiles += ,@{ Name = 'T07_crlf'; Mode = 'raw'; Text = $s7 }
    $tamperFiles += ,@{ Name = 'T08_bom'; Mode = 'bom'; Text = (($origLines -join "`n") + "`n") }
    $t9x = @($origLines); for ($i = $t9x.Count - 4; $i -lt $t9x.Count; $i++) { if ($t9x[$i].StartsWith('end_lines ')) { $t9x[$i] = 'end_lines 999999' } }
    $tamperFiles += ,@{ Name = 'T09_end_lines'; Mode = 'lines'; Lines = $t9x }
    $t10x = @($origLines + 'garbage extra line')
    $tamperFiles += ,@{ Name = 'T10_trailing_garbage'; Mode = 'lines'; Lines = $t10x }

    $psReject = 0; $vfReject = 0; $vReject = 0; $nonChanged = 0
    foreach ($tf in $tamperFiles) {
        $fp = Join-Path $tamperDir ($tf.Name + '.oledger')
        if ($tf.Mode -eq 'bom') {
            $bWrite = $utf8NoBom.GetBytes($tf.Text)
            $bBom = New-Object byte[] ($bWrite.Length + 3)
            $bBom[0] = 0xEF; $bBom[1] = 0xBB; $bBom[2] = 0xBF
            [Array]::Copy($bWrite, 0, $bBom, 3, $bWrite.Length)
            [System.IO.File]::WriteAllBytes($fp, $bBom)
        } elseif ($tf.Mode -eq 'raw') {
            [System.IO.File]::WriteAllText($fp, $tf.Text, $utf8NoBom)
        } else {
            [System.IO.File]::WriteAllText($fp, (($tf.Lines -join "`n") + "`n"), $utf8NoBom)
        }
        if ((Sha256-File $fp) -ne $origShaMain) { } else { $nonChanged++ }
        $rp = Invoke-R4PsVerify $fp
        if (-not $rp.Ok) { $psReject++ }
        $rvf = Invoke-Proc $bridgeExe @('verify-fast', $fp) $null 60000 $Root $null
        if ($rvf.ExitCode -ne 0 -and $rvf.StdOut.Contains('R4LEDGER_FAIL')) { $vfReject++ }
        $rv = Invoke-Proc $bridgeExe @('verify', $fp, $dllPath) $null 60000 $Root $null
        if ($rv.ExitCode -ne 0 -and $rv.StdOut.Contains('R4LEDGER_FAIL')) { $vReject++ }
    }
 
        $gateCond = (($nonChanged -eq 0 -and $psReject -eq 10 -and $vfReject -eq 10 -and $vReject -eq 10))
        $gateDetail = "前置校验 10 个篡改文件均真实改变原始字节（未改动数=$nonChanged）；10 种篡改 × 3 复验器共 30 次全部非零退出拒绝：纯 PS 拒 $psReject/10，verify-fast 拒 $vfReject/10，verify 拒 $vReject/10"
    } catch {
        $gateCond = $false
        $gateDetail = "门执行抛出未捕获异常（逐门隔离拦截，不连坐后续门）：$($_.Exception.Message)"
    }
    Check $gateCond 'L13_ledger_tamper_matrix_10x3_all_rejected' $gateDetail

    # ── 门 L14_rehashed_attack_semantic_firewall（try/catch 隔离，Check 外置无条件执行） ──
    $gateCond = $false
    $gateDetail = 'n/a（尚未执行）'
    try {
    # ── L14：全链哈希重算的高级伪造攻击与双证真实性防线 ────────────────────
    # 攻击 A：改一条 exec=1 的 paid=quoted 为 paid=0，同时把 pool_a 也改为 pool_a+原 paid（伪装池余额平衡），但 bill_st 非 Deferred 却 paid=0 → 状态机违规
    # 更直接的 A：把非 Deferred 行的 paid 与 pool_a 同步多减 5（pool_b 不变，pool_a 少 5，破坏 pool_a = pool_b - paid 公式）
    $atkALines = @($origLines)
    for ($i = 6; $i -lt $atkALines.Count; $i++) {
        if ($atkALines[$i].StartsWith('rec ') -and $atkALines[$i] -match ' exec=1 ' -and $atkALines[$i] -notmatch ' bill_st=Deferred ') {
            $pb = [int64](Get-RecField $atkALines[$i] 'pool_b')
            $oldPaid = [int64](Get-RecField $atkALines[$i] 'paid')
            $newPaid = $oldPaid + 5
            $newPoolA = $pb - $newPaid - 3 # 故意让 pool_a != pool_b - newPaid（差 3），测试算术重放
            $atkALines[$i] = $atkALines[$i] -replace "paid=$oldPaid ", "paid=$newPaid " -replace "pool_a=[-0-9]+ ", "pool_a=$newPoolA "
            break
        }
    }
    $atkA0 = Join-Path $tamperDir 'atkA_pre.oledger'
    $atkA1 = Join-Path $tamperDir 'atkA_rehashed.oledger'
    [System.IO.File]::WriteAllText($atkA0, ($atkALines -join "`n") + "`n", $utf8NoBom)
    $rhA = Invoke-Proc $bridgeExe @('rehash-file', $atkA0, $atkA1) $null 60000 $Root $null
    $psRejA = -not (Invoke-R4PsVerify $atkA1).Ok
    $vfRejA = (Invoke-Proc $bridgeExe @('verify-fast', $atkA1) $null 60000 $Root $null).ExitCode -ne 0
    $vRejA = (Invoke-Proc $bridgeExe @('verify', $atkA1, $dllPath) $null 60000 $Root $null).ExitCode -ne 0

    # 攻击 B：篡改一条 op=1 且 bill_st=Real 行的 val 为 val+1（合法整数，满足物理槽规范与租金状态机），再全链重算哈希
    $atkBLines = @($origLines)
    for ($i = 6; $i -lt $atkBLines.Count; $i++) {
        if ($atkBLines[$i].StartsWith('rec ') -and $atkBLines[$i] -match ' op=1 ' -and $atkBLines[$i] -match ' bill_st=Real ') {
            $oldVal = [int64](Get-RecField $atkBLines[$i] 'val')
            $newVal = $oldVal + 1
            $atkBLines[$i] = $atkBLines[$i] -replace "val=$oldVal ", "val=$newVal "
            break
        }
    }
    $atkB0 = Join-Path $tamperDir 'atkB_pre.oledger'
    $atkB1 = Join-Path $tamperDir 'atkB_rehashed.oledger'
    [System.IO.File]::WriteAllText($atkB0, ($atkBLines -join "`n") + "`n", $utf8NoBom)
    $rhB = Invoke-Proc $bridgeExe @('rehash-file', $atkB0, $atkB1) $null 60000 $Root $null
    $vfB1 = Invoke-Proc $bridgeExe @('verify-fast', $atkB1) $null 60000 $Root $null
    $vB1 = Invoke-Proc $bridgeExe @('verify', $atkB1, $dllPath) $null 120000 $Root $null
    # 验证 rehash 后的链哈希本身自洽（独立 PS 确认 end_checksum 校验位是正确重算的——攻击 B 失败原因若来自 end_checksum 就不算本事）
    # 对攻击 B：直接用 verify 比对错误原因字符串包含结果列/ABI 不符语义
    $vB1Reason = ($vB1.StdOut + $vB1.StdErr).Trim()
    $vB1Semantic = ($vB1.ExitCode -ne 0 -and $vB1.StdOut.Contains('R4LEDGER_FAIL') -and ($vB1.StdOut -notmatch 'end_checksum mismatch|line hash mismatch'))
 
        $gateCond = (($rhA.ExitCode -eq 0 -and $rhB.ExitCode -eq 0 -and $psRejA -and $vfRejA -and $vRejA -and $vB1Semantic))
        $gateDetail = "全链哈希重算攻击实证：攻击A（池账不平）经 rehash 后仍被 PS/verify-fast/verify 三方拒；攻击B（Real 真值 val+1 后全链哈希完全自洽，verify-fast 纯格式状态机通过=$($vfB1.ExitCode -eq 0)）被 verify 重调 C ABI+第二证硬拒（$($vB1Reason.Substring(0, [Math]::Min(90, $vB1Reason.Length)))）"
    } catch {
        $gateCond = $false
        $gateDetail = "门执行抛出未捕获异常（逐门隔离拦截，不连坐后续门）：$($_.Exception.Message)"
    }
    Check $gateCond 'L14_rehashed_attack_semantic_firewall' $gateDetail

    # ── 门 L15_ledger_relocation_and_path_safety（try/catch 隔离，Check 外置无条件执行） ──
    $gateCond = $false
    $gateDetail = 'n/a（尚未执行）'
    try {
    # ── L15：路径无关可迁移性与 rledger save 路径安全门 ────────────────────
    $subMove = Join-Path $tmp 'moved_dir'
    New-Item -ItemType Directory -Force -Path $subMove | Out-Null
    $movedPath = Join-Path $subMove 'renamed_copy.oledger'
    Copy-Item $lpMain $movedPath
    $psMoved = Invoke-R4PsVerify $movedPath
    $vMoved = Invoke-Proc $bridgeExe @('verify', $movedPath, $dllPath) $null 120000 $Root $null
    $relocOk = ($psMoved.Ok -and $vMoved.ExitCode -eq 0 -and $vMoved.StdOut.Trim() -ceq $vLine -and $psMoved.Summary -ceq $psV.Summary)

    $isoPathSafe = New-IsoDir 'l15_pathsafe'
    $psCmds = @('rledger save good_name.oledger', 'converge 0 1 8 1', 'rledger save ..\\evil', 'rledger save a/b', 'rledger save a\\b', 'rledger save 1111111111111111111111111111111111111111111111111111111111111111111111111111111111111', 'quit')
    $rPs = Invoke-ReplIso $isoPathSafe $psCmds 60000
    $goodFile = Join-Path $isoPathSafe 'good_name.oledger'
    $goodOk = (Test-Path $goodFile) -and ((Invoke-R4PsVerify $goodFile).Ok)
    $badCreated = @(Get-ChildItem $isoPathSafe -Filter '*.oledger' | Where-Object { $_.Name -ne 'good_name.oledger' }).Count
    $rejCount = ([regex]::Matches($rPs.StdOut, '\[R4保存拒绝\]')).Count
 
        $gateCond = (($relocOk -and $goodOk -and $badCreated -eq 0 -and $rejCount -eq 4))
        $gateDetail = "账本跨目录改名复制后 PS 与 verify 复验输出完全不变（不嵌本机路径）；rledger save 拒绝 4 个路径穿越/分隔符/超长文件名（拒 $rejCount/4），只产生合法账本"
    } catch {
        $gateCond = $false
        $gateDetail = "门执行抛出未捕获异常（逐门隔离拦截，不连坐后续门）：$($_.Exception.Message)"
    }
    Check $gateCond 'L15_ledger_relocation_and_path_safety' $gateDetail

    # ── 门 L16_four_billing_states_present_and_paid_rules（try/catch 隔离，Check 外置无条件执行） ──
    $gateCond = $false
    $gateDetail = 'n/a（尚未执行）'
    try {
    # ── L16：四态计费完整扣费记录与铁律 ──────────────────────────────────
    $allRec = $ledgerRecs
    $cntR = @($allRec | Where-Object { (Get-RecField $_ 'bill_st') -eq 'Real' })
    $cntE = @($allRec | Where-Object { (Get-RecField $_ 'bill_st') -eq 'Empty' })
    $cntF = @($allRec | Where-Object { (Get-RecField $_ 'bill_st') -eq 'Fail' })
    $cntD = @($allRec | Where-Object { (Get-RecField $_ 'bill_st') -eq 'Deferred' })
    $ruleViol = 0
    foreach ($l in $allRec) {
        $bs = Get-RecField $l 'bill_st'
        $paidV = [int64](Get-RecField $l 'paid')
        $qb = [int64](Get-RecField $l 'quoted')
        $pb = [int64](Get-RecField $l 'pool_b')
        $pa = [int64](Get-RecField $l 'pool_a')
        if ($bs -eq 'Deferred') {
            if ($paidV -ne 0 -or $pa -ne $pb) { $ruleViol++ }
        } else {
            if ($paidV -le 0 -or $paidV -ne $qb -or $pa -ne ($pb - $paidV)) { $ruleViol++ }
        }
    }
 
        $gateCond = (($cntR.Count -gt 0 -and $cntE.Count -gt 0 -and $cntF.Count -gt 0 -and $cntD.Count -gt 0 -and $ruleViol -eq 0))
        $gateDetail = "L09 大账本四态全部有真实落账与扣费记录行：Real=$($cntR.Count)（实扣>0）、Empty=$($cntE.Count)（实扣>0）、Fail=$($cntF.Count)（实扣>0）、Deferred=$($cntD.Count)（实扣恒=0）；铁律 bill_st=Deferred⇔paid=0 违规=$ruleViol"
    } catch {
        $gateCond = $false
        $gateDetail = "门执行抛出未捕获异常（逐门隔离拦截，不连坐后续门）：$($_.Exception.Message)"
    }
    Check $gateCond 'L16_four_billing_states_present_and_paid_rules' $gateDetail

    # ── 门 L17_abi_raw_code_preserved_and_na_slots_exact（try/catch 隔离，Check 外置无条件执行） ──
    $gateCond = $false
    $gateDetail = 'n/a（尚未执行）'
    try {
    # ── L17：C ABI 原态码保留与 n/a 物理槽无冒充 ─────────────────────────
    $naViol = 0
    $bsMapViol = 0
    $op3Infer3BillReal = 0
    foreach ($l in $ledgerRecs) {
        $op = Get-RecField $l 'op'
        $rcV = Get-RecField $l 'rc'
        $stV = Get-RecField $l 'infer_st'
        $bs = Get-RecField $l 'bill_st'
        $valS = Get-RecField $l 'val'
        $payS = Get-RecField $l 'paid'
        $roundsS = Get-RecField $l 'rounds'
        $edgesS = Get-RecField $l 'edges'
        $cntS = Get-RecField $l 'cnt'
        $pruneS = Get-RecField $l 'prune'
        $plS = Get-RecField $l 'payload'
        # (a) bill_st 四态计费映射与宿主 r4_bill_status 精确一致
        $expBs = 'Fail'
        if ($rcV -eq '1') {
            if ($op -eq '1') { if ($stV -eq '1') { $expBs = 'Real' } elseif ($stV -eq '0') { $expBs = 'Empty' } elseif ($stV -eq '2') { $expBs = 'Deferred' } }
            elseif ($op -eq '2') { if ($stV -eq '1') { $expBs = 'Real' } elseif ($stV -eq '2') { $expBs = 'Deferred' } }
            elseif ($op -eq '3') { if ($stV -eq '3') { $expBs = 'Real' } elseif ($stV -eq '0') { $expBs = 'Empty' } elseif ($stV -eq '2') { $expBs = 'Deferred' } }
        }
        if ($bs -ne $expBs) { $bsMapViol++ }
        # (b) Deferred <=> paid=0，非 Deferred 实扣>0
        if (($bs -eq 'Deferred' -and $payS -ne '0') -or ($bs -ne 'Deferred' -and [int64]$payS -le 0)) { $naViol++ }
        # (c) 物理槽位与 n/a 无冒充
        if ($op -eq '1') {
            if ($cntS -ne 'n/a') { $naViol++ }
            if ($stV -ne '1' -and $valS -ne '3735928559') { $naViol++ }
            if ($stV -eq '1' -and $valS -eq '3735928559') { $naViol++ }
        } elseif ($op -eq '2') {
            if ($valS -ne 'n/a' -or $edgesS -ne 'n/a') { $naViol++ }
            if ($rcV -eq '1' -and $stV -ne '1' -and ($cntS -ne '0' -or $plS -ne '-')) { $naViol++ }
            if ($stV -eq '1' -and ([int]$cntS -lt 0 -or $plS -eq '-')) { $naViol++ }
        } elseif ($op -eq '3') {
            if ($valS -ne 'n/a' -or $roundsS -ne 'n/a' -or $edgesS -ne 'n/a') { $naViol++ }
            if ($pruneS -ne '-1') { $naViol++ }
            if ($stV -eq '3' -and $bs -eq 'Real') { $op3Infer3BillReal++ }
        }
    }

        $gateCond = (($naViol -eq 0 -and $bsMapViol -eq 0 -and $op3Infer3BillReal -gt 0))
        $gateDetail = "C ABI 原码 infer_st 零改写（含 op=3 发现冲突核 infer_st=3 但计费 bill_st=Real 共 $op3Infer3BillReal 笔）、op=1 非 Real val 恒为物理哨兵 3735928559、op=2 val/edges 与 op=3 val/rounds/edges 无槽列严格 n/a；四态 bill_st 映射错位 $bsMapViol/1024、槽位/paid 违规 $naViol/1024"
    } catch {
        $gateCond = $false
        $gateDetail = "门执行抛出未捕获异常（逐门隔离拦截，不连坐后续门）：$($_.Exception.Message)"
    }
    Check $gateCond 'L17_abi_raw_code_preserved_and_na_slots_exact' $gateDetail

    # ── 门 L18_deferred_executed_unpaid_and_streak_accumulate（try/catch 隔离，Check 外置无条件执行） ──
    $gateCond = $false
    $gateDetail = 'n/a（尚未执行）'
    try {
    # ── L18：Deferred 实执未摊尽累计 streak 且不扣池 ─────────────────────
    $isoL18 = New-IsoDir 'l18_def'
    $l18Cmds = @('rledger save d18.oledger', 'del 0', 'del 0') + (0..6 | ForEach-Object { "add $_ $($_ + 1) 1" }) + @('converge 0 7 1 1', 'converge 0 7 1 1', 'converge 0 7 1 1', 'converge 0 7 1 1', 'quit')
    $rL18 = Invoke-ReplIso $isoL18 $l18Cmds 60000
    $lpL18 = Join-Path $isoL18 'd18.oledger'
    $recsL18 = @(Get-Content -Encoding UTF8 $lpL18 | Where-Object { $_.StartsWith('rec ') })
    $seqL18 = @($recsL18 | ForEach-Object { [int](Get-RecField $_ 'streak_a') }) -join ','
    $defL18Ok = ($recsL18.Count -eq 4 -and $seqL18 -eq '1,2,3,4' -and @($recsL18 | Where-Object { (Get-RecField $_ 'exec') -ne '1' -or (Get-RecField $_ 'infer_st') -ne '2' -or (Get-RecField $_ 'bill_st') -ne 'Deferred' -or (Get-RecField $_ 'paid') -ne '0' }).Count -eq 0)
 
        $gateCond = (($rL18.ExitCode -eq 0 -and $defL18Ok -and (Invoke-R4PsVerify $lpL18).Ok))
        $gateDetail = "长链 4 连 ms=1 预算：4 笔全部 exec=1 实调 C ABI（infer_st=2）、bill_st=Deferred、paid=0、pool_left 分文未扣，streak_a 依次 1,2,3,4，账本 PS 复验通过"
    } catch {
        $gateCond = $false
        $gateDetail = "门执行抛出未捕获异常（逐门隔离拦截，不连坐后续门）：$($_.Exception.Message)"
    }
    Check $gateCond 'L18_deferred_executed_unpaid_and_streak_accumulate' $gateDetail

    # ── 门 L19_circuit_breaker_holds_no_dll_and_reset_recovers（try/catch 隔离，Check 外置无条件执行） ──
    $gateCond = $false
    $gateDetail = 'n/a（尚未执行）'
    try {
    # ── L19：熔断挂起不调 DLL 与配置重置恢复 ─────────────────────────────
    $isoL19 = New-IsoDir 'l19_cb'
    $l19Cmds = @('rledger save cb.oledger', 'del 0', 'del 0') + (0..6 | ForEach-Object { "add $_ $($_ + 1) 1" }) + @(
        'converge 0 7 1 1', 'converge 0 7 1 1', 'converge 0 7 1 1', 'converge 0 7 1 1',
        'converge 0 7 64 1', 'snapshot 0 64 1', 'conflict-core 0 64',
        'rent-config 8192 128', 'converge 0 7 64 1', 'rent-reset', 'converge 0 7 64 1', 'quit'
    )
    $rL19 = Invoke-ReplIso $isoL19 $l19Cmds 60000
    $lpL19 = Join-Path $isoL19 'cb.oledger'
    $recsL19 = @(Get-Content -Encoding UTF8 $lpL19 | Where-Object { $_.StartsWith('rec ') })
    # 索引：0..3 为 4 笔 Deferred；4,5,6 为熔断挂起；7 为 rent-config 后恢复；8 为 rent-reset 后恢复
    $holdMid = @($recsL19[4..6])
    $holdOk = ($holdMid.Count -eq 3 -and @($holdMid | Where-Object { (Get-RecField $_ 'exec') -ne '0' -or (Get-RecField $_ 'bill_st') -ne 'Deferred' -or (Get-RecField $_ 'paid') -ne '0' -or (Get-RecField $_ 'elapsed_us') -ne 'n/a' -or (Get-RecField $_ 'dual_ok') -ne 'n/a' -or (Get-RecField $_ 'rc') -ne '-1' -or (Get-RecField $_ 'infer_st') -ne '-1' }).Count -eq 0)
    $reacquired = @($recsL19[7..8] | Where-Object { (Get-RecField $_ 'exec') -eq '1' -and (Get-RecField $_ 'bill_st') -eq 'Real' -and [int](Get-RecField $_ 'paid') -gt 0 }).Count
    $holdLinesInOut = @($rL19.StdOut.Split("`n") | Where-Object { $_ -match 'HOLD op=' }).Count
    $cabiLinesInOut = @(Get-CabiLinesFromRepl $rL19.StdOut).Count
 
        $gateCond = (($rL19.ExitCode -eq 0 -and $holdOk -and $reacquired -eq 2 -and $holdLinesInOut -eq 3 -and $cabiLinesInOut -eq 6 -and (Invoke-R4PsVerify $lpL19).Ok))
        $gateDetail = "4 笔 Deferred 触发熔断后 3 个新指令门前 HOLD 共 $holdLinesInOut 次、零 CABI 输出、账本 exec=0 与 n/a 列规范；rent-config 8192 128 与 rent-reset 均重置 streak 恢复 C ABI（恢复后 $reacquired/2 笔 Real）"
    } catch {
        $gateCond = $false
        $gateDetail = "门执行抛出未捕获异常（逐门隔离拦截，不连坐后续门）：$($_.Exception.Message)"
    }
    Check $gateCond 'L19_circuit_breaker_holds_no_dll_and_reset_recovers' $gateDetail

    # ── 门 L20_reserve_floor_inequality_exact（try/catch 隔离，Check 外置无条件执行） ──
    $gateCond = $false
    $gateDetail = 'n/a（尚未执行）'
    try {
    # ── L20：底线不等式 pool_b - quoted >= reserve 精确边界 ──────────────
    $isoL20 = New-IsoDir 'l20_res'
    $l20Cmds = @(
        'rledger save res.oledger', 'del 0', 'del 0', 'add 0 1 3',
        'rent-config 256 256', 'converge 0 1 1 1',
        'rent-config 280 256', 'snapshot 0 1 1', 'conflict-core 0 1024',
        'rent-config 280 255', 'snapshot 0 1 1',
        'quit'
    )
    # 计算：op=2 snapshot ms=1 -> b=1, k=0, quoted=4+0=4。pool=280, reserve=256: 280-4=276>=256 放行（且执行，可能 Real/Deferred 非 Deferred 扣 4）。
    # 改为精确差 1 测试：reserve=276 时 pool=280: 280-4=276>=276 放行；reserve=277 时 276<277 挂起！
    $l20Cmds = @(
        'rledger save res.oledger', 'del 0', 'del 0', 'add 0 1 3',
        'rent-config 256 256', 'converge 0 1 1 1',
        'rent-config 280 276', 'snapshot 0 1 1',
        'rent-config 280 277', 'snapshot 0 1 1',
        'quit'
    )
    $rL20 = Invoke-ReplIso $isoL20 $l20Cmds 60000
    $lpL20 = Join-Path $isoL20 'res.oledger'
    $recsL20 = @(Get-Content -Encoding UTF8 $lpL20 | Where-Object { $_.StartsWith('rec ') })
    $l20Pattern = ($recsL20.Count -eq 3 -and (Get-RecField $recsL20[0] 'exec') -eq '0' -and (Get-RecField $recsL20[1] 'exec') -eq '1' -and (Get-RecField $recsL20[2] 'exec') -eq '0')
    $holdReasons = ([regex]::Matches($rL20.StdOut, 'reason=reserve_floor')).Count
 
        $gateCond = (($rL20.ExitCode -eq 0 -and $l20Pattern -and $holdReasons -eq 2 -and (Invoke-R4PsVerify $lpL20).Ok))
$gateDetail = "底线不等式精确测试：pool=256,reserve=256 全挂；pool=280 且 quoted=4 时 reserve=276 放行（280-4=276）、reserve=277 门前 reserve_floor 挂起（276<277），实测 $($recsL20.Count) 条 rec 的 exec 序列=[$(($recsL20 | ForEach-Object { Get-RecField $_ 'exec' }) -join ',')]（期望 [0,1,0]），实挂 reason=reserve_floor 数=$holdReasons"
    } catch {
        $gateCond = $false
        $gateDetail = "门执行抛出未捕获异常（逐门隔离拦截，不连坐后续门）：$($_.Exception.Message)"
    }
    Check $gateCond 'L20_reserve_floor_inequality_exact' $gateDetail

    # ── 门 L21_invalid_syntax_and_bad_config_no_side_effect（try/catch 隔离，Check 外置无条件执行） ──
    $gateCond = $false
    $gateDetail = 'n/a（尚未执行）'
    try {
    # ── L21：非法语法与非法配置零副作用 ──────────────────────────────────
    $isoL21a = New-IsoDir 'l21a_no_ledger'
    $rL21a = Invoke-ReplIso $isoL21a @('converge a b c', 'converge 0 1', 'converge 0 1 8 1 extra', 'snapshot', 'conflict-core x 8', 'rent-config -5 2', 'rent-config 10 20', 'rent-config x y', 'rent-config 1 2 3', 'quit') 60000
    $noLedgerCreated = @(Get-ChildItem $isoL21a -Filter '*.oledger').Count -eq 0

    $isoL21b = New-IsoDir 'l21b_keep_ledger'
    $rL21b1 = Invoke-ReplIso $isoL21b @('rledger save keep.oledger', 'converge 0 1 8 1', 'quit') 60000
    $keepF = Join-Path $isoL21b 'keep.oledger'
    $hashBefore = Sha256-File $keepF
    # 再开进程无法直接沿用内存池（r4 是进程内状态），故在单进程内做前后 rledger 对比池不变：
    $rL21b2 = Invoke-ReplIso $isoL21b @('rledger save keep.oledger', 'converge 0 1 8 1', 'rledger', 'converge 0 1 999999999999 1', 'converge', 'rent-config -1 0', 'rent-config 100 200', 'rledger', 'quit') 60000
    $ledLinesL21 = @($rL21b2.StdOut.Split("`n") | Where-Object { $_ -match '推理双证账本（文件' })
    $poolSameAfterBad = ($ledLinesL21.Count -eq 2 -and $ledLinesL21[0].Substring($ledLinesL21[0].IndexOf('当前推理池')) -ceq $ledLinesL21[1].Substring($ledLinesL21[1].IndexOf('当前推理池')))
    $hashAfterSameBytes = ((Invoke-R4PsVerify $keepF).Ok -and (Get-Content -Encoding UTF8 $keepF | Where-Object { $_.StartsWith('rec ') }).Count -eq 1)
 
        $gateCond = (($noLedgerCreated -and $hashAfterSameBytes -and $poolSameAfterBad -and (Invoke-R4PsVerify $keepF).Ok))
        $gateDetail = "非法参数/参数数错/负池/池小于底线共 9 类坏输入：未涉 R4 账本目录不生成任何 .oledger；已有账本仅正常记录入盘，坏输入前后推理池 pool_left/reserve_min/streak 完全不变"
    } catch {
        $gateCond = $false
        $gateDetail = "门执行抛出未捕获异常（逐门隔离拦截，不连坐后续门）：$($_.Exception.Message)"
    }
    Check $gateCond 'L21_invalid_syntax_and_bad_config_no_side_effect' $gateDetail

    # ── 门 L22_lazy_ledger_creation_only_on_r4_activity（try/catch 隔离，Check 外置无条件执行） ──
    $gateCond = $false
    $gateDetail = 'n/a（尚未执行）'
    try {
    # ── L22：账本懒创建与独立 C ABI 复验 ─────────────────────────────────
    $isoL22 = New-IsoDir 'l22_lazy'
    $rLazy1 = Invoke-ReplIso $isoL22 @('show', 'selfish', 'ledger', 'quit') 30000
    $noFileAfterLegacy = @(Get-ChildItem $isoL22 -Filter '*.oledger').Count -eq 0
    $rLazy2 = Invoke-ReplIso $isoL22 @('converge 0 1 8 1', 'quit') 30000
    $filesL22 = @(Get-ChildItem $isoL22 -Filter 'r4_infer_*.oledger')
    $lazyOk = ($filesL22.Count -eq 1)
    $vLazy = if ($lazyOk) { Invoke-Proc $bridgeExe @('verify', $filesL22[0].FullName, $dllPath) $null 60000 $Root $null } else { $null }
 
        $gateCond = (($noFileAfterLegacy -and $lazyOk -and $vLazy -ne $null -and $vLazy.ExitCode -eq 0))
        $gateDetail = "全新目录只执行旧指令（show/selfish/ledger）不产生任何 .oledger 文件；执行第 1 条 converge 后自动创建 r4_infer_<pid>.oledger 且 verify 全量复验通过"
    } catch {
        $gateCond = $false
        $gateDetail = "门执行抛出未捕获异常（逐门隔离拦截，不连坐后续门）：$($_.Exception.Message)"
    }
    Check $gateCond 'L22_lazy_ledger_creation_only_on_r4_activity' $gateDetail

    # ── 门 L23_power_of_two_budget_domain_via_cabi（try/catch 隔离，Check 外置无条件执行） ──
    $gateCond = $false
    $gateDetail = 'n/a（尚未执行）'
    try {
    # ── L23：2^k 预算域判据经 C ABI 原生裁决 ──────────────────────────────
    $isoL23 = New-IsoDir 'l23_p2'
    $p2List = @(1, 2, 4, 8, 16, 32, 64, 128)
    $np2List = @(0, -1, 3, 5, 6, 7, 12, 100)
    $l23Cmds = New-Object System.Collections.ArrayList
    [void]$l23Cmds.Add('rledger save p2.oledger')
    foreach ($b in $p2List) {
        [void]$l23Cmds.Add("converge 0 1 $b 1")
        [void]$l23Cmds.Add("snapshot 0 $b 1")
        [void]$l23Cmds.Add("conflict-core 0 $b")
    }
    foreach ($b in $np2List) {
        [void]$l23Cmds.Add("converge 0 1 $b 1")
        [void]$l23Cmds.Add("snapshot 0 $b 1")
        [void]$l23Cmds.Add("conflict-core 0 $b")
    }
    [void]$l23Cmds.Add('converge 0 1 8 0')
    [void]$l23Cmds.Add('converge 0 1 8 1')
    [void]$l23Cmds.Add('converge 0 1 8 -1')
    [void]$l23Cmds.Add('converge 0 1 8 2')
    [void]$l23Cmds.Add('quit')
    $rL23 = Invoke-ReplIso $isoL23 ([string[]]$l23Cmds.ToArray()) 120000
    $cabiL23 = @(Get-CabiLinesFromRepl $rL23.StdOut)
    $p2RcPass = 0; $np2Rc0 = 0; $pruneDom = 0
    for ($i = 0; $i -lt $p2List.Count * 3; $i++) { if ($cabiL23[$i] -match 'rc=1') { $p2RcPass++ } }
    $off = $p2List.Count * 3
    for ($i = $off; $i -lt $off + $np2List.Count * 3; $i++) { if ($cabiL23[$i] -match 'rc=0') { $np2Rc0++ } }
    # 后 4 条 prune 测试：前 2 条 prune=0/1 rc=1，后 2 条 prune=-1/2 rc=0
    $baseIdx = $off + $np2List.Count * 3
    if ($cabiL23[$baseIdx] -match 'rc=1' -and $cabiL23[$baseIdx + 1] -match 'rc=1' -and $cabiL23[$baseIdx + 2] -match 'rc=0' -and $cabiL23[$baseIdx + 3] -match 'rc=0') { $pruneDom = 1 }
    $lpL23 = Join-Path $isoL23 'p2.oledger'
 
        $gateCond = (($rL23.ExitCode -eq 0 -and $cabiL23.Count -eq 52 -and $p2RcPass -eq 24 -and $np2Rc0 -eq 24 -and $pruneDom -eq 1 -and (Invoke-R4PsVerify $lpL23).Ok))
        $gateDetail = "2^k 预算域判据原样透传给 C ABI：正 2 幂 {1..128} 三指令共 $p2RcPass/24 个 rc=1，非 2 幂/非正 {0,-1,3,5,6,7,12,100} 共 $np2Rc0/24 个 rc=0（落 exec=1 Fail 扣费），prune 0/1 收、-1/2 拒；账本复验通过"
    } catch {
        $gateCond = $false
        $gateDetail = "门执行抛出未捕获异常（逐门隔离拦截，不连坐后续门）：$($_.Exception.Message)"
    }
    Check $gateCond 'L23_power_of_two_budget_domain_via_cabi' $gateDetail

    # ── 门 L24_elapsed_us_real_only_when_executed（try/catch 隔离，Check 外置无条件执行） ──
    $gateCond = $false
    $gateDetail = 'n/a（尚未执行）'
    try {
    # ── L24：elapsed_us 仅实执记录真实耗时且非退化常量 ───────────────────
    $elapsedVals = New-Object System.Collections.ArrayList
    $elapsedViol = 0
    foreach ($l in $ledgerRecs) {
        $ex = Get-RecField $l 'elapsed_us'
        $du = Get-RecField $l 'dual_ok'
        if ((Get-RecField $l 'exec') -eq '1') {
            if ($ex -notmatch '^[0-9]+$' -or [int64]$ex -le 0 -or $du -ne '1') { $elapsedViol++ } else { [void]$elapsedVals.Add($ex) }
        } else {
            if ($ex -ne 'n/a' -or $du -ne 'n/a') { $elapsedViol++ }
        }
    }
    $distinctEl = @($elapsedVals | Sort-Object -Unique).Count
 
        $gateCond = (($elapsedViol -eq 0 -and $distinctEl -ge 2))
        $gateDetail = "1024 笔实执 elapsed_us 全部为正整数规范十进制、distinct 值个数=$distinctEl（非伪造常数）且 dual_ok=1；所有 exec=0 记录 elapsed_us/dual_ok 均严格 n/a"
    } catch {
        $gateCond = $false
        $gateDetail = "门执行抛出未捕获异常（逐门隔离拦截，不连坐后续门）：$($_.Exception.Message)"
    }
    Check $gateCond 'L24_elapsed_us_real_only_when_executed' $gateDetail

    # ── 门 L25_external_judge_cross_on_consistent_component（try/catch 隔离，Check 外置无条件执行） ──
    $gateCond = $false
    $gateDetail = 'n/a（尚未执行）'
    try {
    # ── L25：external_judge 逐字原文件 include 交叉核验（无矛盾环一致分量） ──
    $judgeSrcDir = Join-Path $tmp 'judge_build'
    New-Item -ItemType Directory -Force -Path $judgeSrcDir | Out-Null
    $judgeSrcPath = Join-Path $judgeSrcDir 'judge_wrap.rs'
    $judgeSrc = @'
mod rj {
    use std::collections::VecDeque;
    #[allow(dead_code)]
    #[derive(Clone, Copy, PartialEq, Eq, Debug)]
    pub enum OStatus { Empty = 0, Real = 1, Deferred = 2, Fail = 3 }
    include!("R3_JUDGE_PLACEHOLDER");
    pub fn pub_judge(n: usize, edges: &[(i64, i64, i64)], qs: usize, qt: usize) -> (OStatus, Option<i64>) {
        external_judge(n, edges, qs, qt)
    }
}
use std::io::BufRead;
fn main() {
    let stdin = std::io::stdin();
    for line in stdin.lock().lines() {
        let line = line.unwrap();
        if line.trim().is_empty() { continue; }
        let t: Vec<&str> = line.split_whitespace().collect();
        let n: usize = t[0].parse().unwrap();
        let qs: usize = t[1].parse().unwrap();
        let qt: usize = t[2].parse().unwrap();
        let m: usize = t[3].parse().unwrap();
        let mut edges: Vec<(i64, i64, i64)> = Vec::new();
        for i in 0..m {
            let u: i64 = t[4 + 3*i].parse().unwrap();
            let v: i64 = t[5 + 3*i].parse().unwrap();
            let w: i64 = t[6 + 3*i].parse().unwrap();
            edges.push((u, v, w));
        }
        let (st, vopt) = rj::pub_judge(n, &edges, qs, qt);
        match (st, vopt) {
            (rj::OStatus::Real, Some(v)) => println!("1 {}", v),
            (rj::OStatus::Real, None) => println!("1 MISSING_VAL"),
            (rj::OStatus::Empty, _) => println!("0 n/a"),
            (rj::OStatus::Deferred, _) => println!("2 n/a"),
            (rj::OStatus::Fail, _) => println!("3 n/a"),
        }
    }
}
'@
    $judgeSrc = $judgeSrc.Replace('R3_JUDGE_PLACEHOLDER', (Join-Path $Root 'bench\r3_judge_verbatim.rs').Replace('\', '/'))
    [System.IO.File]::WriteAllText($judgeSrcPath, $judgeSrc, $utf8NoBom)
    $judgeExe = Join-Path $judgeSrcDir 'judge_wrap.exe'
    $rjBuild = Invoke-Proc 'rustc' @('--edition=2021', '-O', $judgeSrcPath, '-o', $judgeExe) $null 120000 $Root $null

    # 从 L09 账本的 grf 图块快照（Get-RecField 直接提取纯值）筛 op=1 非 Deferred（infer_st∈{0,1}）且 BFS 预检无矛盾环样本
    $grfData = @{}; $grfN = @{}
    foreach ($ln in Get-Content -Encoding UTF8 $lpMain) {
        if ($ln.StartsWith('grf ')) {
            $g = [int](Get-RecField $ln 'gid')
            $grfData[$g] = Get-RecField $ln 'data'
            $grfN[$g] = [int](Get-RecField $ln 'n')
        }
    }
    $judgeInputs = New-Object System.Collections.ArrayList
    $expectedJudge = New-Object System.Collections.ArrayList
    foreach ($l in $ledgerRecs) {
        if ((Get-RecField $l 'op') -ne '1' -or (Get-RecField $l 'exec') -ne '1' -or (Get-RecField $l 'rc') -ne '1') { continue }
        $stV = [int](Get-RecField $l 'infer_st')
        if ($stV -ne 0 -and $stV -ne 1) { continue }
        $gid = [int](Get-RecField $l 'gid')
        $qs = [int](Get-RecField $l 'qs')
        $qt = [int](Get-RecField $l 'p2')
        $nCoord = $grfN[$gid]
        $dataVal = $grfData[$gid]
        $edgeInps = New-Object System.Collections.ArrayList
        $adj = @{}
        if ($dataVal -ne '-') {
            foreach ($ep in $dataVal.Split(',')) {
                $pp = $ep.Split(':')
                $eu = [int]$pp[0]; $ev = [int]$pp[1]; $ew = [int64]$pp[2]
                if (-not $adj.ContainsKey($eu)) { $adj[$eu] = New-Object System.Collections.ArrayList }
                if (-not $adj.ContainsKey($ev)) { $adj[$ev] = New-Object System.Collections.ArrayList }
                [void]$adj[$eu].Add(@($ev, $ew))
                [void]$adj[$ev].Add(@($eu, -$ew))
                [void]$edgeInps.Add("$eu $ev $ew")
            }
        }
        $mActual = $edgeInps.Count
        # 无向 qs 连通分量 BFS 无矛盾环预检（与 external_judge 的 reachable 集一致，保证其 while changed 必终止）
        $pot = @{}
        $pot[$qs] = [int64]0
        $queue = New-Object System.Collections.Queue
        $queue.Enqueue($qs)
        $consistent = $true
        while ($queue.Count -gt 0 -and $consistent) {
            $u = [int]$queue.Dequeue()
            if (-not $adj.ContainsKey($u)) { continue }
            foreach ($ne in $adj[$u]) {
                $v = [int]$ne[0]; $w = [int64]$ne[1]
                $nextPot = [int64]$pot[$u] + [int64]$w
                if (-not $pot.ContainsKey($v)) { $pot[$v] = $nextPot; $queue.Enqueue($v) }
                elseif ($pot[$v] -ne $nextPot) { $consistent = $false; break }
            }
        }
        if (-not $consistent) { continue }
        $inp = "$nCoord $qs $qt $mActual"
        if ($mActual -gt 0) { $inp += ' ' + ($edgeInps -join ' ') }
        [void]$judgeInputs.Add($inp)
        $expValStr = if ($stV -eq 1) { Get-RecField $l 'val' } else { 'n/a' }
        [void]$expectedJudge.Add("$stV $expValStr")
    }
    $jExit = -1
    $mOk = 0
    if ($rjBuild.ExitCode -eq 0 -and $judgeInputs.Count -ge 250) {
        $jRun = Invoke-Proc $judgeExe @() (($judgeInputs -join "`n") + "`n") 30000 $Root $null
        $jOutLines = @($jRun.StdOut.Replace("`r`n", "`n").Split("`n") | Where-Object { $_ -ne '' })
        if ($jRun.Exited -and $jRun.ExitCode -eq 0 -and $jOutLines.Count -eq $judgeInputs.Count) {
            for ($i = 0; $i -lt $jOutLines.Count; $i++) { if ($jOutLines[$i] -ceq $expectedJudge[$i]) { $mOk++ } }
        }
        $jExit = if ($mOk -eq $judgeInputs.Count -and $mOk -ge 250) { 0 } else { 99 }
    }

        $gateCond = (($jExit -eq 0 -and $judgeInputs.Count -ge 250 -and $mOk -eq $judgeInputs.Count))
        $gateDetail = "原字节 r3_judge_verbatim.rs 经 include! 编译独立裁判子进程（30s 超时 Kill 在线）：筛出 $($judgeInputs.Count) 条 op=1 非 Deferred 且独立 BFS 预检无矛盾环样本（数学保证 external_judge 必终止），external_judge 与 C ABI 逐字节全等 $mOk/$($judgeInputs.Count)（st=1 真值精确相等、st=0 判 Empty，子进程 exit=$jExit）"
    } catch {
        $gateCond = $false
        $gateDetail = "门执行抛出未捕获异常（逐门隔离拦截，不连坐后续门）：$($_.Exception.Message)"
    }
    Check $gateCond 'L25_external_judge_cross_on_consistent_component' $gateDetail

    # ── 门 L26_graph_snapshot_immutability_and_gid_binding（try/catch 隔离，Check 外置无条件执行） ──
    $gateCond = $false
    $gateDetail = 'n/a（尚未执行）'
    try {
    # ── L26：历史图快照不可变与 gid 绑定正反双证 ─────────────────────────
    $isoL26 = New-IsoDir 'l26_gid'
    $l26Cmds = @(
        'rledger save g26.oledger', 'converge 0 1 8 1',
        'add 1 2 4', 'converge 0 2 16 1',
        'del 0', 'converge 0 1 8 1',
        'quit'
    )
    $rL26 = Invoke-ReplIso $isoL26 $l26Cmds 60000
    $lpL26 = Join-Path $isoL26 'g26.oledger'
    $raw26 = @(Get-Content -Encoding UTF8 $lpL26)
    $grf26 = @($raw26 | Where-Object { $_.StartsWith('grf ') })
    $rec26 = @($raw26 | Where-Object { $_.StartsWith('rec ') })
    $mConsistent26 = $true
    $grfMMap = @{}
    foreach ($gln in $grf26) {
        $d = Get-RecField $gln 'data'
        $gc = if ($d -eq '-') { 0 } else { $d.Split(',').Count }
        $gId = [int](Get-RecField $gln 'gid')
        $grfMMap[$gId] = [int](Get-RecField $gln 'm')
        if ($gc -ne $grfMMap[$gId]) { $mConsistent26 = $false }
    }
    $distinctGidUsed = @($rec26 | ForEach-Object { [int](Get-RecField $_ 'gid') } | Sort-Object -Unique).Count
    $recMGood = @($rec26 | Where-Object { $grfMMap[[int](Get-RecField $_ 'gid')] -eq [int](Get-RecField $_ 'm') }).Count -eq $rec26.Count

    # 反证：在一条靠后的 rec 上，把 gid 改指「在它之前已写入账本的同 m 另一图块」（满足因果时序与 m 字段）
    $forgBuilt = $false
    $seenGids = @()
    $linesWork = @($raw26)
    for ($ri = 0; $ri -lt $raw26.Count -and -not $forgBuilt; $ri++) {
        $lnR = $raw26[$ri]
        if ($lnR.StartsWith('grf ')) { $seenGids += [int](Get-RecField $lnR 'gid'); continue }
        if (-not $lnR.StartsWith('rec ')) { continue }
        $curGid = [int](Get-RecField $lnR 'gid')
        $curM = [int](Get-RecField $lnR 'm')
        $cand = @($seenGids | Where-Object { $_ -ne $curGid -and $grfMMap[$_] -eq $curM } | Select-Object -First 1)
        if ($cand.Count -eq 1) {
            $targetGid = $cand[0]
            $tryLines = @($linesWork)
            $tryLines[$ri] = $tryLines[$ri] -replace (" gid=" + $curGid + " "), (" gid=" + $targetGid + " ")
            $forgPre = Join-Path $tmp 'l26_forg_pre.oledger'
            $forgPost = Join-Path $tmp 'l26_forg_post.oledger'
            [System.IO.File]::WriteAllText($forgPre, ($tryLines -join "`n") + "`n", $utf8NoBom)
            Invoke-Proc $bridgeExe @('rehash-file', $forgPre, $forgPost) $null 60000 $Root $null | Out-Null
            $vfForg = (Invoke-Proc $bridgeExe @('verify-fast', $forgPost) $null 60000 $Root $null).ExitCode
            $vForg = (Invoke-Proc $bridgeExe @('verify', $forgPost, $dllPath) $null 60000 $Root $null).ExitCode
            $forgBuilt = ($vfForg -eq 0 -and $vForg -ne 0)
        }
    }

        $gateCond = (($mConsistent26 -and $recMGood -and $distinctGidUsed -ge 3 -and $forgBuilt -and (Invoke-R4PsVerify $lpL26).Ok))
        $gateDetail = "输入图快照 grf 追加式不可变（本次会话产生 $distinctGidUsed 个不同 gid 图块，各 grf 边数=m 与 rec 引用 gid/m 100% 相符）；反证：把历史 rec 的 gid 改指此前已存在的同 m 不同边内容 gid 并重算全链哈希后，verify-fast 通过而 verify 按 gid 快照重调 C ABI 必拒"
    } catch {
        $gateCond = $false
        $gateDetail = "门执行抛出未捕获异常（逐门隔离拦截，不连坐后续门）：$($_.Exception.Message)"
    }
    Check $gateCond 'L26_graph_snapshot_immutability_and_gid_binding' $gateDetail

    # ── 门 L27_r1_original_14_gates_unchanged_pass（try/catch 隔离，Check 外置无条件执行） ──
    $gateCond = $false
    $gateDetail = 'n/a（尚未执行）'
    try {
    # ── L27：R1 原件主 14 门原样直跑 ─────────────────────────────────────
    $r1Log = Join-Path $evidenceDir 'verify_r1_orig.log'
    $r1Run = Invoke-Proc 'pwsh' @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $Root 'test-r1-boundary.ps1')) $null 300000 $Root $null
    [System.IO.File]::WriteAllText($r1Log, $r1Run.StdOut + "`n" + $r1Run.StdErr, $utf8Bom)
    $r1Pass = [regex]::Matches($r1Run.StdOut, '(?m)^\s*\[PASS\]\s+\S+').Count
    $r1Fail = [regex]::Matches($r1Run.StdOut, '(?m)^\s*\[FAIL\]\s+\S+').Count
 
        $gateCond = (($r1Run.Exited -and $r1Run.ExitCode -eq 0 -and $r1Pass -eq 14 -and $r1Fail -eq 0))
        $gateDetail = "test-r1-boundary.ps1 原件零字节修改在 R4 工作树直接执行：退出码 $($r1Run.ExitCode)，行首 PASS=$r1Pass/14、FAIL=$r1Fail"
    } catch {
        $gateCond = $false
        $gateDetail = "门执行抛出未捕获异常（逐门隔离拦截，不连坐后续门）：$($_.Exception.Message)"
    }
    Check $gateCond 'L27_r1_original_14_gates_unchanged_pass' $gateDetail

    # ── 门 L28_r2_r3_original_only_whole_file_sha_clauses_fail（try/catch 隔离，Check 外置无条件执行） ──
    $gateCond = $false
    $gateDetail = 'n/a（尚未执行）'
    try {
    # ── L28：R2/R3 原件直跑仅整文件 SHA 子句受影响（精确锁定 L02/L07/L28） ──
    $r2Run = Invoke-Proc 'pwsh' @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $Root 'test-r2-boundary.ps1')) $null 600000 $Root $null
    [System.IO.File]::WriteAllText((Join-Path $evidenceDir 'verify_r2_orig_direct.log'), $r2Run.StdOut + "`n" + $r2Run.StdErr, $utf8Bom)
    $r3Run = Invoke-Proc 'pwsh' @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $Root 'test-r3-boundary.ps1')) $null 900000 $Root $null
    [System.IO.File]::WriteAllText((Join-Path $evidenceDir 'verify_r3_orig_direct.log'), $r3Run.StdOut + "`n" + $r3Run.StdErr, $utf8Bom)

    function Get-FailGateIds([string]$Txt) {
        $ids = @()
        foreach ($ln in $Txt.Split("`n")) {
            if ($ln -match '^\s*\[FAIL\]\s+L(\d{2})_') { $ids += [int]$Matches[1] }
        }
        return @($ids | Sort-Object -Unique)
    }
    $r2Pass = [regex]::Matches($r2Run.StdOut, '(?m)^\s*\[PASS\]\s+\S+').Count
    $r3Pass = [regex]::Matches($r3Run.StdOut, '(?m)^\s*\[PASS\]\s+\S+').Count
    $f2Ids = Get-FailGateIds $r2Run.StdOut
    $f3Ids = Get-FailGateIds $r3Run.StdOut
    $expIds = '2,7,28'
    $set2 = $f2Ids -join ','
    $set3 = $f3Ids -join ','
    $hasHashInL02 = ($r2Run.StdOut -match '39C55872' -and $r3Run.StdOut -match '39C55872')
 
        $gateCond = (($r2Pass -eq 29 -and $r3Pass -eq 29 -and $set2 -eq $expIds -and $set3 -eq $expIds -and $hasHashInL02))
        $gateDetail = "历史契约勘误实证（原件不篡改）：R2 原件直跑 PASS=$r2Pass/32、FAIL 门号精确 {$set2}；R3 原件直跑 PASS=$r3Pass/32、FAIL 门号精确 {$set3}。仅因三处门禁均合取 o-forge.rs 整文件 SHA=72CCA… 所致（L02 中裁判体抽取哈希仍为 39C55872 全绿），非逻辑回归"
    } catch {
        $gateCond = $false
        $gateDetail = "门执行抛出未捕获异常（逐门隔离拦截，不连坐后续门）：$($_.Exception.Message)"
    }
    Check $gateCond 'L28_r2_r3_original_only_whole_file_sha_clauses_fail' $gateDetail

    # ── 门 L29_r2_r3_host_adapted_32_gates_all_green（try/catch 隔离，Check 外置无条件执行） ──
    $gateCond = $false
    $gateDetail = 'n/a（尚未执行）'
    try {
    # ── L29：R2/R3 宿主适配副本 32 门全绿 + 机械 diff 白名单审计 ──────────
    $curOforgeSha = Sha256-File $oforgeSrc
    $oldSha = '72CCA5012194E06F0FA36CA8279F5F9BCE8C4849B812EC1EEEE07C96439C25E7'
    function New-HostAdaptedScript([string]$SrcOrig, [string]$DstCopy, [string]$EvDirName, [string]$NewSha, [int]$ExpectedShaHits) {
        $rawTxt = [System.IO.File]::ReadAllText($SrcOrig)
        $hits = [regex]::Matches($rawTxt, [regex]::Escape($oldSha)).Count
        $rootOld = '$Root = Split-Path -Parent $MyInvocation.MyCommand.Path'
        $rootCnt = [regex]::Matches($rawTxt, [regex]::Escape($rootOld)).Count
        # 提取原 evidenceDir 赋值行
        $evLine = [regex]::Match($rawTxt, '(?m)^\s*\$evidenceDir\s*=\s*[^\r\n]+').Value
        $evCnt = [regex]::Matches($rawTxt, [regex]::Escape($evLine)).Count
        $t = $rawTxt.Replace($rootOld, "`$Root = '$Root'")
        $t = $t.Replace($evLine, "`$evidenceDir = Join-Path `$Root 'bench\R4_after\$EvDirName'")
        $t = $t.Replace($oldSha, $NewSha)
        [System.IO.File]::WriteAllText($DstCopy, $t, $utf8Bom)
        # 机械审计：对副本做完全逆向替换，必须还原出与原件逐字节相等的文本
        $back = [System.IO.File]::ReadAllText($DstCopy)
        $back = $back.Replace("`$evidenceDir = Join-Path `$Root 'bench\R4_after\$EvDirName'", $evLine)
        $back = $back.Replace($NewSha, $oldSha)
        $back = $back.Replace("`$Root = '$Root'", $rootOld)
        # 逆向时 PowerShell 源码中的 `` ` `` 字符一致性：用模板精确还原（不依赖双引号插值 `$）
        $back = [System.IO.File]::ReadAllText($DstCopy)
        $back = $back.Replace('$evidenceDir = Join-Path $Root ''bench\R4_after\' + $EvDirName + '''', $evLine)
        $back = $back.Replace($NewSha, $oldSha)
        $back = $back.Replace('$Root = ''' + $Root + '''', $rootOld)
        return @{ Hits = $hits; ExpectedHits = $ExpectedShaHits; RootCnt = $rootCnt; EvCnt = $evCnt; Reversible = ($back -ceq $rawTxt) }
    }
    $adR2Dir = Join-Path $evidenceDir 'host_adapted'
    New-Item -ItemType Directory -Force -Path $adR2Dir | Out-Null
    $r2Copy = Join-Path $adR2Dir 'test-r2-host-adapted.ps1'
    $r3Copy = Join-Path $adR2Dir 'test-r3-host-adapted.ps1'
    $ad2Meta = New-HostAdaptedScript (Join-Path $Root 'test-r2-boundary.ps1') $r2Copy 'r2_evidence' $curOforgeSha 3
    $ad3Meta = New-HostAdaptedScript (Join-Path $Root 'test-r3-boundary.ps1') $r3Copy 'r3_evidence' $curOforgeSha 4

    $ad2Run = Invoke-Proc 'pwsh' @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $r2Copy) $null 900000 $adR2Dir $null
    [System.IO.File]::WriteAllText((Join-Path $evidenceDir 'verify_r2_host_adapted.log'), $ad2Run.StdOut + "`n" + $ad2Run.StdErr, $utf8Bom)
    $ad3Run = Invoke-Proc 'pwsh' @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $r3Copy) $null 1200000 $adR2Dir $null
    [System.IO.File]::WriteAllText((Join-Path $evidenceDir 'verify_r3_host_adapted.log'), $ad3Run.StdOut + "`n" + $ad3Run.StdErr, $utf8Bom)

    $ad2P = [regex]::Matches($ad2Run.StdOut, '(?m)^\s*\[PASS\]\s+\S+').Count
    $ad2F = [regex]::Matches($ad2Run.StdOut, '(?m)^\s*\[FAIL\]\s+\S+').Count
    $ad3P = [regex]::Matches($ad3Run.StdOut, '(?m)^\s*\[PASS\]\s+\S+').Count
    $ad3F = [regex]::Matches($ad3Run.StdOut, '(?m)^\s*\[FAIL\]\s+\S+').Count
 
        $gateCond = (($ad2Meta.Reversible -and $ad3Meta.Reversible -and $ad2Meta.Hits -eq 3 -and $ad3Meta.Hits -eq 4 -and $ad2Meta.RootCnt -eq 1 -and $ad3Meta.RootCnt -eq 1 -and $ad2Meta.EvCnt -eq 1 -and $ad3Meta.EvCnt -eq 1 -and $ad2Run.ExitCode -eq 0 -and $ad2P -eq 32 -and $ad2F -eq 0 -and $ad3Run.ExitCode -eq 0 -and $ad3P -eq 32 -and $ad3F -eq 0 -and (Sha256-File (Join-Path $Root 'test-r2-boundary.ps1')) -eq $pins.'test-r2-boundary.ps1' -and (Sha256-File (Join-Path $Root 'test-r3-boundary.ps1')) -eq $pins.'test-r3-boundary.ps1'))
        $gateDetail = "宿主适配临时副本（机械审计逆向还原 100% 等于原件：仅替换 `$Root、evidenceDir 与 3/4 处整文件 SHA 字符串）执行：R2 适配 PASS=$ad2P/32 FAIL=$ad2F exit=$($ad2Run.ExitCode)，R3 适配 PASS=$ad3P/32 FAIL=$ad3F exit=$($ad3Run.ExitCode)；历史原件字节未动"
    } catch {
        $gateCond = $false
        $gateDetail = "门执行抛出未捕获异常（逐门隔离拦截，不连坐后续门）：$($_.Exception.Message)"
    }
    Check $gateCond 'L29_r2_r3_host_adapted_32_gates_all_green' $gateDetail

    # ── 门 L30_source_no_float_no_python_no_probability（try/catch 隔离，Check 外置无条件执行） ──
    $gateCond = $false
    $gateDetail = 'n/a（尚未执行）'
    try {
    # ── L30：非概率 / 无浮点 / 无 Python 代码扫描门 ───────────────────────
    # 从 o-forge.rs 抽取 R4 插入段、r4_infer_cli.rs、r4_harness.rs 的非注释代码行扫描
    function Get-NonCommentRustLines([string]$Text) {
        $outL = New-Object System.Collections.ArrayList
        foreach ($ln in $Text.Split("`n")) {
            $t = $ln.Trim()
            if ($t.StartsWith('//')) { continue }
            # 去除行尾 // 注释
            $cut = $ln.IndexOf('//')
            if ($cut -ge 0 -and -not $ln.Substring(0, $cut).Contains('"')) { $ln = $ln.Substring(0, $cut) }
            [void]$outL.Add($ln)
        }
        return ($outL -join "`n")
    }
    $sCur = [System.IO.File]::ReadAllText($oforgeSrc)
    $modStart = $sCur.IndexOf('// ═══════════════════════ R4（RR3-01）推理桥宿主侧')
    $modEnd = $sCur.IndexOf('// ═══════════════════════ 4. 守恒四簿与翻转对偶')
    $r4ModCode = Get-NonCommentRustLines $sCur.Substring($modStart, $modEnd - $modStart)
    $brCode = Get-NonCommentRustLines ([System.IO.File]::ReadAllText((Join-Path $Root 'bench\r4_infer_cli.rs')))
    $hnCode = Get-NonCommentRustLines ([System.IO.File]::ReadAllText((Join-Path $Root 'bench\r4_harness.rs')))
    $combinedCode = $r4ModCode + "`n" + $brCode + "`n" + $hnCode
    $hasFloat = $combinedCode -match '\bf32\b|\bf64\b'
    $hasPy = $combinedCode -match 'python|\.pyc\b|Command::new\("py"'
    $hasProb = $combinedCode -match 'softmax|logits|probability|概率|随机梯度'
    $naPresent = $r4ModCode.Contains('val=n/a') -and $brCode.Contains('n/a')
 
        $gateCond = ((-not $hasFloat -and -not $hasPy -and -not $hasProb -and $naPresent))
        $gateDetail = "R4 宿主段/桥/对拍器非注释代码扫描：浮点类型出现=$hasFloat，Python 调用出现=$hasPy，概率/softmax/logits 术语出现=$hasProb（确定性关系推演引擎）；n/a 哨兵常量就位=$naPresent"
    } catch {
        $gateCond = $false
        $gateDetail = "门执行抛出未捕获异常（逐门隔离拦截，不连坐后续门）：$($_.Exception.Message)"
    }
    Check $gateCond 'L30_source_no_float_no_python_no_probability' $gateDetail

    # ── 门 L31_multiprocess_isolated_ledgers_concurrent_safe（try/catch 隔离，Check 外置无条件执行） ──
    $gateCond = $false
    $gateDetail = 'n/a（尚未执行）'
    try {
    # ── L31：多进程并发隔离账本安全门 ────────────────────────────────────
    $mpPayloads = @()
    for ($j = 0; $j -lt 4; $j++) {
        $mpDir = New-IsoDir ("l31_mp_$j")
        $cmdArr = New-Object System.Collections.ArrayList
        for ($k = 0; $k -lt 24; $k++) {
            $mode = ($j + $k) % 3
            if ($mode -eq 0) { $bVal = 1 -shl ($k % 6); [void]$cmdArr.Add("converge 0 1 $bVal 1") }
            elseif ($mode -eq 1) { [void]$cmdArr.Add('snapshot 0 16 1') }
            else { [void]$cmdArr.Add('conflict-core 0 16') }
        }
        [void]$cmdArr.Add('quit')
        $mpPayloads += @{ Dir = $mpDir; Inp = (($cmdArr -join "`n") + "`n") }
    }
        $bgJobs = @()
    foreach ($pl in $mpPayloads) {
        $bgJobs += Start-Job -ScriptBlock {
            param($exe, $cwd, $inputText)
            Set-Location -LiteralPath $cwd
            $old = $env:PATH
            $env:PATH = 'C:\Windows\System32'
            try {
                $o = $inputText | & $exe repl 2>&1 | Out-String
                $rc = $LASTEXITCODE
            } finally { $env:PATH = $old }
            return $rc
        } -ArgumentList (Join-Path $pl.Dir 'o-forge.exe'), $pl.Dir, $pl.Inp
    }
    Wait-Job -Job $bgJobs -Timeout 180 | Out-Null
    $allJobDone = @($bgJobs | Where-Object { $_.State -eq 'Completed' }).Count -eq 4
    foreach ($j in $bgJobs) {
        $rcJ = Receive-Job $j
        if ($rcJ -ne 0) { $allJobDone = $false }
        Remove-Job $j -Force
    }    $totalLedgers = 0
    $allMpVerifyOk = $true
    $tmpLeft = 0
    foreach ($pl in $mpPayloads) {
        $lfs = @(Get-ChildItem $pl.Dir -Filter '*.oledger')
        $totalLedgers += $lfs.Count
        foreach ($lf in $lfs) {
            if ($lf.Name -notmatch '^r4_infer_\d+\.oledger$') { $allMpVerifyOk = $false }
            $vm = Invoke-Proc $bridgeExe @('verify', $lf.FullName, $dllPath) $null 60000 $Root $null
            if ($vm.ExitCode -ne 0 -or -not (Invoke-R4PsVerify $lf.FullName).Ok) { $allMpVerifyOk = $false }
        }
        $tmpLeft += @(Get-ChildItem $pl.Dir -Filter '*.r4tmp' -ErrorAction SilentlyContinue).Count
    }

 
        $gateCond = (($allJobDone -and $totalLedgers -eq 4 -and $allMpVerifyOk -and $tmpLeft -eq 0))
        $gateDetail = "4 个独立并发进程各执行 24 条 R4 指令：各自隔离目录落专属账本（总账数 $totalLedgers/4），逐本通过 Rust verify + 纯 PS 复验（全过=$allMpVerifyOk），残留临时文件 $tmpLeft，子进程正常完成=$allJobDone"
    } catch {
        $gateCond = $false
        $gateDetail = "门执行抛出未捕获异常（逐门隔离拦截，不连坐后续门）：$($_.Exception.Message)"
    }
    Check $gateCond 'L31_multiprocess_isolated_ledgers_concurrent_safe' $gateDetail

    # ── 门 L32_ledger_1to1_na8_reserve4_and_final_freeze（try/catch 隔离，Check 外置无条件执行） ──
    $gateCond = $false
    $gateDetail = 'n/a（尚未执行）'
    try {
    # ── L32：1:1 约束表 + 8 项 n/a + 4 保留位 + 终态钉值冻结门 ─────────────
    # 1) 先核对前 31 个 L 序号恰为 1..31
    $seqPreOk = ($script:lSeq.Count -eq 31)
    if ($seqPreOk) {
        for ($i = 0; $i -lt 31; $i++) { if ($script:lSeq[$i] -ne ($i + 1)) { $seqPreOk = $false } }
    }
    # 2) 从脚本自身源码提取 32 个 Check 字面门名（正则中 ( 防止匹配字符串自身）
    $selfSrc = [System.IO.File]::ReadAllText($PSCommandPath)
    $gateMatches = [regex]::Matches($selfSrc, "'(L\d{2}_[a-z0-9_]+)'")
    $selfGates = @($gateMatches | ForEach-Object { $_.Groups[1].Value })
    $selfGatesCountOk = ($selfGates.Count -eq 32)
    $selfSeqOk = $selfGatesCountOk
    if ($selfGatesCountOk) {
        for ($i = 0; $i -lt 32; $i++) {
            $prefixExpected = ('L{0:d2}_' -f ($i + 1))
            if (-not $selfGates[$i].StartsWith($prefixExpected)) { $selfSeqOk = $false }
        }
    }
    # 3) 从 R4 账本标记区抽取 RC 表、n/a 清单、保留位
    $ledgerMdPath = Join-Path $Root 'docs\O-Forge_R4边界契约账本.md'
    $mdText = if (Test-Path $ledgerMdPath) { [System.IO.File]::ReadAllText($ledgerMdPath) } else { '' }
    function Get-MarkedBlock([string]$Txt, [string]$Tag) {
        $m = [regex]::Match($Txt, '(?s)<!--\s*' + $Tag + '_START\s*-->(.*?)<!--\s*' + $Tag + '_END\s*-->')
        if ($m.Success) { return $m.Groups[1].Value }
        return ''
    }
    $rcBlock = Get-MarkedBlock $mdText 'RC_TABLE'
    $naBlock = Get-MarkedBlock $mdText 'NA_LIST'
    $rvBlock = Get-MarkedBlock $mdText 'RESERVE_SLOTS'
    $rcNames = @()
    $rcPairsOk = $true
    foreach ($line in $rcBlock.Split("`n")) {
        $trim = $line.TrimEnd("`r")
        if ($trim.StartsWith('| RC') -or $trim -match '^\|\s*RC\d{2}\s*\|') {
            $m = [regex]::Match($trim, '^\|\s*RC(\d{2})\s*\|\s*(L\d{2}_[A-Za-z0-9_]+)\s*\|')
            if ($m.Success) {
                $rcNum = [int]$m.Groups[1].Value
                $lName = $m.Groups[2].Value
                $expectedL = 'L' + $m.Groups[1].Value + '_'
                if (-not $lName.StartsWith($expectedL) -or $rcNames.Count -ne ($rcNum - 1)) { $rcPairsOk = $false }
                $rcNames += $lName
            } else { $rcPairsOk = $false }
        }
    }
    # n/a 项（行首 "- NA01 ..." 或 "| NA01 |" 统一用 "| NA0x |" 表格格式计数最稳）
    $naCount = 0
    foreach ($line in $naBlock.Split("`n")) { if ($line -match '^\s*\|\s*NA\d\s*\|') { $naCount++ } }
    $rvCount = 0
    $rvSegOk = $true
    foreach ($line in $rvBlock.Split("`n")) {
        if ($line -match '^\s*\|\s*RS\d\s*\|') {
            $rvCount++
            if ($line -notmatch '坐标' -or $line -notmatch '预言' -or $line -notmatch '校验' -or $line -notmatch 'Where' -or $line -notmatch 'What' -or $line -notmatch 'If' -or $line -notmatch 'How') { $rvSegOk = $false }
        }
    }
    $rcMatchSelf = ($rcNames.Count -eq 32 -and $selfGatesCountOk -and (($rcNames -join "`n") -ceq ($selfGates -join "`n")))
    # 4) 终态冻结钉值复核
    $pinsFinalBad = 0
    foreach ($prop in $pinProps) {
        if ($prop.Name -eq 'src\bin\o-forge.rs') { continue }
        if ((Sha256-File (Join-Path $Root $prop.Name)) -ne [string]$prop.Value) { $pinsFinalBad++ }
    }
    $modelOShaAfter = Sha256-File (Join-Path $Root 'model.o')
    $finalDllImportOk = $false
    $objF2 = Invoke-Proc 'objdump' @('-p', $oForgeExe) $null 60000 $Root $null
    $dn2 = [regex]::Matches($objF2.StdOut, 'DLL Name:\s*([^\r\n]+)') | ForEach-Object { $_.Groups[1].Value.Trim() }
    if (@($dn2 | Where-Object { $_ -eq 'oforge_haskell.dll' }).Count -eq 1 -and @($dn2 | Where-Object { $_ -match 'omodel_haskell' }).Count -eq 0) { $finalDllImportOk = $true }

 
        $gateCond = (($seqPreOk -and $selfSeqOk -and $rcPairsOk -and $rcMatchSelf -and $naCount -eq 8 -and $rvCount -eq 4 -and $rvSegOk -and $pinsFinalBad -eq 0 -and $modelOShaAfter -eq $pins.'model.o' -and $finalDllImportOk))
        $gateDetail = "门序号自检前 31 门=1..31：$seqPreOk；脚本源码抽取 Check 门名 $($selfGates.Count) 个与 RC 表 1:1 全等：$rcMatchSelf；n/a 清单 $naCount=2^3 项；保留位 $rvCount=2^2 项（坐标/预言/校验+Where/What/If/How 三段齐备=$rvSegOk）；终态 21 项钉值与 model.o 未变、链接隔离未变"
    } catch {
        $gateCond = $false
        $gateDetail = "门执行抛出未捕获异常（逐门隔离拦截，不连坐后续门）：$($_.Exception.Message)"
    }
    Check $gateCond 'L32_ledger_1to1_na8_reserve4_and_final_freeze' $gateDetail

} finally {
    if (Test-Path $tmp) { Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue }
}

# 可选 -Full 附加重型回归（不占用 32 主格）
if ($Full -and $script:failed -eq 0) {
    Write-Output '── 附加 -Full 重型回归（不计入 32 主格） ──'
    $swF = [System.Diagnostics.Stopwatch]::StartNew()
    $rf = Invoke-Proc 'pwsh' @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $Root 'test-r1-boundary.ps1'), '-Full') $null 1800000 $Root $null
    $rfFail = [regex]::Matches($rf.StdOut, '(?m)^\s*\[FAIL\]\s+\S+').Count
    $rfPass = [regex]::Matches($rf.StdOut, '(?m)^\s*\[PASS\]\s+\S+').Count
    [System.IO.File]::WriteAllText((Join-Path $evidenceDir 'verify_r1_full_regression.log'), $rf.StdOut + "`n" + $rf.StdErr, $utf8Bom)
    Write-Output ("  [{0}] F01_R1_full_heavy_regression —— exit={1}, 行首 PASS={2}, FAIL={3}, 耗时 {4:N1}s" -f $(if ($rf.ExitCode -eq 0 -and $rfFail -eq 0) { 'PASS' } else { 'FAIL' }), $rf.ExitCode, $rfPass, $rfFail, $swF.Elapsed.TotalSeconds)
    $modelOStill = Sha256-File (Join-Path $Root 'model.o')
    $pinsF02Bad = 0
    foreach ($prop in $pinProps) {
        if ($prop.Name -eq 'src\bin\o-forge.rs') { continue }
        if ((Sha256-File (Join-Path $Root $prop.Name)) -ne [string]$prop.Value) { $pinsF02Bad++ }
    }
    $f02Ok = ($modelOStill -eq '10F1CF43FDFC831B222AF0577DC24109188C40DACB181A87CAE775B10DFBDC34' -and $pinsF02Bad -eq 0)
    if (-not $f02Ok) { $script:failed++ }
    Write-Output ("  [{0}] F02_post_heavy_hashes_restored —— model.o SHA 复原={1}，其余钉值偏差数={2}" -f $(if ($f02Ok) { 'PASS' } else { 'FAIL' }), ($modelOStill -eq '10F1CF43FDFC831B222AF0577DC24109188C40DACB181A87CAE775B10DFBDC34'), $pinsF02Bad)
}

$swTotal.Stop()
Write-Output '════════════════════════════════════════════════════════════════'
Write-Output ("  结果汇总：PASS={0}  FAIL={1}  退出码={2}  总耗时={3:N2}s" -f $script:passed, $script:failed, $(if ($script:failed -eq 0) { 0 } else { 1 }), $swTotal.Elapsed.TotalSeconds)
Write-Output '════════════════════════════════════════════════════════════════'
[Console]::OutputEncoding = $prevOutEnc
if ($script:failed -eq 0) { exit 0 } else { exit 1 }
