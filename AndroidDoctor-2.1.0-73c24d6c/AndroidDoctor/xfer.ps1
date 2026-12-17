#Requires -Version 5.1
<#
  محرك نقل البيانات بين جهازين أندرويد — بيشتغل كعملية منفصلة عن السيرفر
  عشان النقل الطويل ميقفلش الواجهة.

  المسار: سحب من الجهاز القديم للكمبيوتر، ودفع للجهاز الجديد.
  الملفات بتتحط في فولدر جديد على الجهاز الجديد، فمفيش أي ملف قديم بيتكتب فوقه.
  الجهاز القديم ما بيتغيرش فيه حاجة.

  كل الأوامر المستخدمة هي أوامر ADB المعلنة: pull / push / shell du / df / find / pm path.
  مفيش أي تجاوز لصلاحيات النظام ولا قراءة لبيانات التطبيقات الخاصة.
#>
[CmdletBinding()]
param(
    [string]$AdbPath = '',
    [string]$Source = '',
    [string]$Dest = '',
    [string]$StatePath = '',
    [string]$WorkRoot = '',
    [string]$Categories = '',
    [string]$Mode = 'run',
    [string]$LocalDir = ''
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }

$script:AdbPath   = $AdbPath
$script:Source    = $Source
$script:Dest      = $Dest
$script:StatePath = $StatePath
$script:WorkRoot  = $WorkRoot
$script:St        = $null
$script:LastSave  = 0
$script:Lock      = $null

# ------------------------------------------------------------------ أدوات

function ConvertTo-ArgLine {
    param([string[]]$Arguments)
    $parts = @()
    foreach ($a in $Arguments) {
        if ($null -eq $a) { continue }
        if ($a -eq '') { $parts += '""'; continue }
        if ($a -match '[\s"]') { $parts += ('"' + ($a -replace '"', '\"') + '"') } else { $parts += $a }
    }
    return ($parts -join ' ')
}

function Invoke-Adb {
    param([string[]]$Arguments = @(), [int]$TimeoutSec = 120)
    $res = [ordered]@{ ok = $false; code = -1; out = ''; err = '' }
    if (-not $script:AdbPath -or -not (Test-Path -LiteralPath $script:AdbPath)) { $res.err = 'ADB_NOT_FOUND'; return $res }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $script:AdbPath
    $psi.Arguments = ConvertTo-ArgLine $Arguments
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    try { $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8 } catch { }
    try { $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8 } catch { }
    $p = New-Object System.Diagnostics.Process
    $p.StartInfo = $psi
    try {
        [void]$p.Start()
        $outTask = $p.StandardOutput.ReadToEndAsync()
        $errTask = $p.StandardError.ReadToEndAsync()
        if (-not $p.WaitForExit([Math]::Max(5000, $TimeoutSec * 1000))) {
            try { $p.Kill() } catch { }
            $res.err = 'انتهت المهلة.'
            $res.code = 124
            return $res
        }
        $p.WaitForExit()
        $res.out = [string]$outTask.Result
        $res.err = [string]$errTask.Result
        $res.code = $p.ExitCode
        $res.ok = ($p.ExitCode -eq 0)
    } catch { $res.err = $_.Exception.Message } finally { try { $p.Dispose() } catch { } }
    return $res
}

function Invoke-On {
    param([string]$Serial, [string]$Command, [int]$TimeoutSec = 120)
    return Invoke-Adb -Arguments @('-s', $Serial, 'shell', $Command) -TimeoutSec $TimeoutSec
}

function Format-Bytes {
    param([double]$Bytes)
    if ($Bytes -ge 1GB) { return ([Math]::Round($Bytes / 1GB, 2)).ToString() + ' جيجا' }
    if ($Bytes -ge 1MB) { return ([Math]::Round($Bytes / 1MB, 1)).ToString() + ' ميجا' }
    if ($Bytes -ge 1KB) { return ([Math]::Round($Bytes / 1KB, 0)).ToString() + ' كيلو' }
    return ([long]$Bytes).ToString() + ' بايت'
}

# ------------------------------------------------------------------ الحالة

function Save-State {
    param([switch]$Force)
    $now = [DateTime]::UtcNow.Ticks / 10000
    if (-not $Force -and ($now - $script:LastSave) -lt 700) { return }
    $script:LastSave = $now
    try {
        $json = $script:St | ConvertTo-Json -Depth 8 -Compress
        $tmp = $script:StatePath + '.tmp'
        [System.IO.File]::WriteAllText($tmp, $json, (New-Object System.Text.UTF8Encoding($false)))
        Move-Item -LiteralPath $tmp -Destination $script:StatePath -Force -ErrorAction SilentlyContinue
    } catch { }
}

function Add-XLog {
    param([string]$Message)
    $log = @($script:St['log'])
    $log += ((Get-Date).ToString('HH:mm:ss') + '  ' + $Message)
    if ($log.Count -gt 60) { $log = @($log[($log.Count - 60)..($log.Count - 1)]) }
    $script:St['log'] = $log
    $script:St['message'] = $Message
}

function Update-Percent {
    $total = [double]$script:St['plannedBytes']
    $done = [double]0
    foreach ($c in $script:St['categories']) { $done += [double]$c['doneBytes'] }
    $pct = 0
    if ($total -gt 0) { $pct = [int][Math]::Round($done / $total * 100) }
    if ($pct -gt 99 -and $script:St['phase'] -ne 'done') { $pct = 99 }
    $script:St['percent'] = $pct
}

# ------------------------------------------------------------------ الفئات

function Get-CatDefs {
    return [ordered]@{
        dcim      = [ordered]@{ label = 'الصور وفيديو الكاميرا'; note = '/sdcard/DCIM'; dirs = @('/sdcard/DCIM') }
        pictures  = [ordered]@{ label = 'ألبومات الصور'; note = '/sdcard/Pictures'; dirs = @('/sdcard/Pictures') }
        movies    = [ordered]@{ label = 'فيديوهات محفوظة'; note = '/sdcard/Movies'; dirs = @('/sdcard/Movies') }
        music     = [ordered]@{ label = 'الصوتيات'; note = '/sdcard/Music'; dirs = @('/sdcard/Music') }
        documents = [ordered]@{ label = 'المستندات'; note = '/sdcard/Documents'; dirs = @('/sdcard/Documents') }
        download  = [ordered]@{ label = 'التنزيلات'; note = '/sdcard/Download'; dirs = @('/sdcard/Download') }
        whatsapp  = [ordered]@{ label = 'وسائط واتساب'; note = '/sdcard/Android/media/com.whatsapp/WhatsApp/Media'; dirs = @('/sdcard/Android/media/com.whatsapp/WhatsApp/Media', '/sdcard/WhatsApp/Media') }
        viber     = [ordered]@{ label = 'وسائط فايبر'; note = '/sdcard/Android/media/com.viber.voip'; dirs = @('/sdcard/Android/media/com.viber.voip', '/sdcard/viber') }
        apk       = [ordered]@{ label = 'ملفات تثبيت التطبيقات (APK)'; note = 'من بيانات التطبيقات المثبتة'; dirs = @() }
    }
}

function Measure-Dir {
    param([string]$Serial, [string]$Path)
    $res = [ordered]@{ exists = $false; bytes = [long]0; files = 0 }
    $d = Invoke-On -Serial $Serial -Command ('du -sk ' + $Path) -TimeoutSec 180
    if (-not $d.ok -or -not $d.out) { return $res }
    $first = ($d.out -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -First 1)
    if (-not $first) { return $res }
    $m = [regex]::Match([string]$first, '^\s*(\d+)\s+')
    if (-not $m.Success) { return $res }
    $res.bytes = [long]$m.Groups[1].Value * 1024
    $res.exists = $true
    $f = Invoke-On -Serial $Serial -Command ('find ' + $Path + ' -type f 2>/dev/null | wc -l') -TimeoutSec 240
    if ($f.ok -and $f.out) {
        $m2 = [regex]::Match($f.out, '(\d+)')
        if ($m2.Success) { $res.files = [int]$m2.Groups[1].Value }
    }
    return $res
}

function Measure-Apk {
    $res = [ordered]@{ exists = $false; bytes = [long]0; files = 0; packages = @() }
    $r = Invoke-On -Serial $script:Source -Command 'pm list packages -3' -TimeoutSec 120
    if (-not $r.ok -or -not $r.out) { return $res }
    $pkgs = @()
    foreach ($line in ($r.out -split "`r?`n")) {
        $t = $line.Trim()
        if ($t -match '^package:(.+)$') { $pkgs += $Matches[1].Trim() }
    }
    $pkgs = @($pkgs | Select-Object -First 60)
    if ($pkgs.Count -eq 0) { return $res }
    $res.exists = $true

    # مسارات كل التطبيقات في أمر واحد بدل أمر لكل حزمة
    $cmd = ''
    foreach ($pkg in $pkgs) { $cmd += ('echo @@' + $pkg + '; pm path ' + $pkg + '; ') }
    $pr = Invoke-On -Serial $script:Source -Command $cmd -TimeoutSec 240
    $map = [ordered]@{}
    $cur = ''
    if ($pr.ok -and $pr.out) {
        foreach ($line in ($pr.out -split "`r?`n")) {
            $t = $line.Trim()
            if (-not $t) { continue }
            if ($t -match '^@@(.+)$') {
                $cur = $Matches[1]
                if (-not $map.Contains($cur)) { $map[$cur] = @() }
                continue
            }
            if ($t -match '^package:(.+)$' -and $cur) { $map[$cur] = @($map[$cur]) + $Matches[1].Trim() }
        }
    }
    $allPaths = @()
    foreach ($k in @($map.Keys)) { foreach ($p in @($map[$k])) { $allPaths += [string]$p } }
    if ($allPaths.Count -eq 0) { return $res }
    if ($allPaths.Count -gt 240) { $allPaths = @($allPaths[0..239]) }

    # الأحجام كمان في أمر واحد
    $sizes = @{}
    $scmd = 'stat -c "%s %n" ' + ($allPaths -join ' ')
    $sr = Invoke-On -Serial $script:Source -Command $scmd -TimeoutSec 240
    if ($sr.ok -and $sr.out) {
        foreach ($line in ($sr.out -split "`r?`n")) {
            $t = $line.Trim()
            if ($t -match '^(\d+)\s+(.+)$') { $sizes[$Matches[2].Trim()] = [long]$Matches[1] }
        }
    }

    foreach ($k in @($map.Keys)) {
        $paths = @($map[$k])
        if ($paths.Count -eq 0) { continue }
        $size = [long]0
        foreach ($p in $paths) { if ($sizes.ContainsKey([string]$p)) { $size += [long]$sizes[[string]$p] } }
        $res.packages += [ordered]@{ name = $k; paths = $paths; bytes = $size }
        $res.bytes += $size
        $res.files += $paths.Count
    }
    return $res
}

# ------------------------------------------------------------------ التنفيذ

function Invoke-AdbStream {
    param(
        [string[]]$Arguments = @(),
        [int]$CatIndex = -1,
        [string]$Step = 'pull',
        [long]$StepBytes = 0
    )
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $script:AdbPath
    $psi.Arguments = ConvertTo-ArgLine $Arguments
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    try { $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8 } catch { }
    try { $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8 } catch { }
    $p = New-Object System.Diagnostics.Process
    $p.StartInfo = $psi
    $res = [ordered]@{ ok = $false; out = ''; err = ''; code = -1 }
    try {
        [void]$p.Start()
        $errTask = $p.StandardError.ReadToEndAsync()
        $sb = New-Object System.Text.StringBuilder
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        $lastPct = -1
        $tail = @()
        while ($true) {
            $ch = -1
            try { $ch = $p.StandardOutput.Read() } catch { break }
            if ($ch -lt 0) { break }
            if ($ch -eq 13 -or $ch -eq 10) {
                $line = $sb.ToString()
                [void]$sb.Clear()
                if ($line) {
                    $tail += $line
                    if ($tail.Count -gt 4) { $tail = @($tail[1..3]) }
                    $m = [regex]::Match($line, '\[\s*(\d+)%\]')
                    if ($m.Success -and $CatIndex -ge 0 -and $StepBytes -gt 0) {
                        $pct = [int]$m.Groups[1].Value
                        if ($pct -ne $lastPct -and $sw.ElapsedMilliseconds -gt 500) {
                            $lastPct = $pct
                            $sw.Restart()
                            $c = $script:St['categories'][$CatIndex]
                            $half = [double]$c['bytes'] * 0.5
                            if ($Step -eq 'pull') { $c['doneBytes'] = [long]($half * ($pct / 100.0)) }
                            else { $c['doneBytes'] = [long]($half + $half * ($pct / 100.0)) }
                            Update-Percent
                            Save-State
                        }
                    }
                }
            } else {
                [void]$sb.Append([char]$ch)
            }
        }
        if (-not $p.WaitForExit(600000)) { try { $p.Kill() } catch { } }
        $res.err = [string]$errTask.Result
        $res.code = $p.ExitCode
        $res.ok = ($p.ExitCode -eq 0)
        $res.out = ($tail -join ' | ')
    } catch {
        $res.err = $_.Exception.Message
    } finally { try { $p.Dispose() } catch { } }
    return $res
}

function Copy-LocalDirToDest {
    param([string]$LocalDir, [string]$RemoteDir, [int]$CatIndex)
    $children = @(Get-ChildItem -LiteralPath $LocalDir -Force -ErrorAction SilentlyContinue)
    if ($children.Count -eq 0) {
        # الفولدر جواه ملفات على طول
        $r = Invoke-AdbStream -Arguments @('-s', $script:Dest, 'push', $LocalDir, $RemoteDir) -CatIndex $CatIndex -Step 'push'
        return $r
    }
    $last = [ordered]@{ ok = $true; err = '' }
    foreach ($c in $children) {
        $r = Invoke-AdbStream -Arguments @('-s', $script:Dest, 'push', $c.FullName, $RemoteDir) -CatIndex $CatIndex -Step 'push'
        if (-not $r.ok) { $last = $r }
    }
    return $last
}

function Get-LocalFiles {
    param([string]$Dir)
    $out = @()
    $base = $Dir.TrimEnd('\', '/')
    foreach ($f in (Get-ChildItem -LiteralPath $Dir -Recurse -File -Force -ErrorAction SilentlyContinue)) {
        $rel = $f.FullName.Substring($base.Length).TrimStart('\', '/')
        $out += ($rel -replace '\\', '/')
    }
    return $out
}

function Get-RemoteFiles {
    param([string]$Path)
    $f = Invoke-On -Serial $script:Dest -Command ('find ' + $Path + ' -type f 2>/dev/null') -TimeoutSec 240
    if (-not $f.ok -or -not $f.out) { return $null }
    $out = @()
    $prefix = $Path.TrimEnd('/') + '/'
    foreach ($line in ($f.out -split "`r?`n")) {
        $t = $line.Trim()
        if (-not $t) { continue }
        if ($t.StartsWith($prefix)) { $out += $t.Substring($prefix.Length) } else { $out += $t }
    }
    return $out
}

function Count-Local {
    param([string]$Dir)
    if (-not (Test-Path -LiteralPath $Dir)) { return 0 }
    return @(Get-ChildItem -LiteralPath $Dir -Recurse -File -Force -ErrorAction SilentlyContinue).Count
}

function Count-Remote {
    param([string]$Path)
    $f = Invoke-On -Serial $script:Dest -Command ('find ' + $Path + ' -type f 2>/dev/null | wc -l') -TimeoutSec 240
    if ($f.ok -and $f.out -and $f.out -match '(\d+)') { return [int]$Matches[1] }
    return -1
}

function Move-DirCategory {
    param([int]$Index, $Cat, $Def)
    $c = $script:St['categories'][$Index]
    $payload = Join-Path (Join-Path $script:WorkRoot 'payload') ([string]$Cat)
    if (Test-Path -LiteralPath $payload) { Remove-Item -LiteralPath $payload -Recurse -Force -ErrorAction SilentlyContinue }
    [void](New-Item -ItemType Directory -Path $payload -Force)
    $destCat = $script:St['destRoot'] + '/' + $Cat
    $moved = 0
    foreach ($dir in $Def.dirs) {
        $info = Measure-Dir -Serial $script:Source -Path $dir
        if (-not $info.exists -or $info.bytes -le 0) { continue }
        $base = ($dir.TrimEnd('/') -split '/')[-1]
        $local = Join-Path $payload $base
        $c['step'] = 'pull'
        Add-XLog ('بيسحب ' + $Def.label + ' من ' + $dir + ' (' + (Format-Bytes $info.bytes) + ')')
        Save-State -Force
        $r = Invoke-AdbStream -Arguments @('-s', $script:Source, 'pull', $dir, $local) -CatIndex $Index -Step 'pull' -StepBytes $info.bytes
        if (-not $r.ok -or -not (Test-Path -LiteralPath $local)) {
            $c['status'] = 'error'
            $c['message'] = ('فشل السحب من ' + $dir + ': ' + (($r.err + ' ' + $r.out).Trim()))
            Add-XLog ('فشل السحب من ' + $dir + ': ' + (($r.err + ' ' + $r.out).Trim()))
            Save-State -Force
            return $false
        }
        $c['doneBytes'] = [long]($c['bytes'] * 0.5)
        $c['step'] = 'push'
        Update-Percent
        Add-XLog ('بيرفع ' + $Def.label + ' على الجهاز الجديد')
        Save-State -Force
        $pr = Copy-LocalDirToDest -LocalDir $local -RemoteDir $destCat -CatIndex $Index
        if (-not $pr.ok) {
            $c['status'] = 'error'
            $c['message'] = ('فشل الرفع: ' + (($pr.err + ' ' + $pr.out).Trim()))
            Add-XLog ('فشل الرفع: ' + (($pr.err + ' ' + $pr.out).Trim()))
            Save-State -Force
            return $false
        }
        $localFiles = @(Get-LocalFiles -Dir $local)
        $moved += $localFiles.Count
        $remoteFiles = Get-RemoteFiles -Path $destCat
        if ($null -ne $remoteFiles -and $localFiles.Count -gt 0) {
            $missing = @($localFiles | Where-Object { $remoteFiles -notcontains $_ })
            if ($missing.Count -gt 0) {
                # محاولة تانية للملفات الناقصة بس، ملف ملف
                Add-XLog ('التحقق لقى ' + $missing.Count + ' ملف ناقص — بيجرب يبعته تاني.')
                Save-State
                foreach ($m in $missing) {
                    $sep = [System.IO.Path]::DirectorySeparatorChar
                    $srcFile = Join-Path $local ($m -replace '/', [string]$sep)
                    if (-not (Test-Path -LiteralPath $srcFile)) { continue }
                    $relDir = Split-Path -Parent $m
                    $targetDir = $destCat
                    if ($relDir) { $targetDir = $destCat + '/' + ($relDir -replace '\\', '/') }
                    $null = Invoke-Adb -Arguments @('-s', $script:Dest, 'push', $srcFile, $targetDir) -TimeoutSec 300
                }
                $remoteFiles = Get-RemoteFiles -Path $destCat
                if ($null -ne $remoteFiles) {
                    $missing = @($localFiles | Where-Object { $remoteFiles -notcontains $_ })
                } else {
                    # مش قادرين نقرا قائمة الملفات على الجهاز — بنقول كده، مش بنعتبرها نجحت
                    $c['status'] = 'warn'
                    $c['warnFiles'] = -1
                    $c['message'] = 'اترفعوا، بس مش قادر أتحقق من عدد الملفات على الجهاز الجديد.'
                    Add-XLog ($Def.label + ': ' + $c['message'])
                    Save-State -Force
                    continue
                }
            }
            if ($missing.Count -gt 0) {
                $names = @($missing | Select-Object -First 4) -join '، '
                if ($missing.Count -gt 4) { $names = $names + ' وكمان ' + ($missing.Count - 4) + ' ملف' }
                $c['status'] = 'warn'
                $c['warnFiles'] = $missing.Count
                $c['message'] = ('اتنقل ' + ($localFiles.Count - $missing.Count) + ' من ' + $localFiles.Count + ' ملف. ناقص: ' + $names)
                Add-XLog ($Def.label + ': ' + $c['message'])
                $c['message'] = $c['message'] + ' — الملفات الناقصة محفوظة على الكمبيوتر في فولدر data\xfer'
                Save-State -Force
                continue
            }
        }
        Remove-Item -LiteralPath $payload -Recurse -Force -ErrorAction SilentlyContinue
    }
    if ($c['status'] -ne 'warn') {
        if ($moved -eq 0) {
            $c['status'] = 'empty'
            $c['message'] = 'مفيش ملفات في الفولدر ده على الجهاز القديم.'
        } else {
            $c['status'] = 'done'
            $c['doneFiles'] = $moved
            $c['message'] = ($moved.ToString() + ' ملف اتنقلوا.')
        }
    }
    $c['doneBytes'] = [long]$c['bytes']
    Update-Percent
    Add-XLog ($Def.label + ': ' + $c['message'])
    Save-State -Force
    return ($c['status'] -ne 'error')
}

function Move-ApkCategory {
    param([int]$Index, $Cat, $Def)
    $c = $script:St['categories'][$Index]
    $payload = Join-Path (Join-Path $script:WorkRoot 'payload') 'apk'
    if (Test-Path -LiteralPath $payload) { Remove-Item -LiteralPath $payload -Recurse -Force -ErrorAction SilentlyContinue }
    [void](New-Item -ItemType Directory -Path $payload -Force)
    $destCat = $script:St['destRoot'] + '/apk'
    $done = 0
    $movedPkgs = 0
    $pkgs = @($Cat['apkPackages'])
    foreach ($pk in $pkgs) {
        $pkg = [string]$pk['name']
        $localDir = Join-Path $payload $pkg
        [void](New-Item -ItemType Directory -Path $localDir -Force)
        $okPull = $true
        foreach ($remote in @($pk['paths'])) {
            $fname = ($remote -split '/')[-1]
            if (-not $fname) { $fname = 'base.apk' }
            $target = Join-Path $localDir $fname
            $r = Invoke-Adb -Arguments @('-s', $script:Source, 'pull', $remote, $target) -TimeoutSec 300
            if (-not $r.ok -or -not (Test-Path -LiteralPath $target)) { $okPull = $false }
        }
        if ($okPull) {
            $pr = Invoke-Adb -Arguments @('-s', $script:Dest, 'push', $localDir, $destCat) -TimeoutSec 300
            if ($pr.ok) { $movedPkgs++ }
        }
        $done += [long]$pk['bytes']
        $c['doneBytes'] = $done
        $c['doneFiles'] = $movedPkgs
        $c['message'] = ('خلص ' + $movedPkgs + ' تطبيق من ' + $pkgs.Count)
        Update-Percent
        Save-State
    }
    Remove-Item -LiteralPath $payload -Recurse -Force -ErrorAction SilentlyContinue
    if ($movedPkgs -eq 0) {
        $c['status'] = 'empty'
        $c['message'] = 'مفيش ملفات APK اتنسخت.'
    } else {
        $c['status'] = 'done'
        $c['message'] = ($movedPkgs.ToString() + ' تطبيق اتنقلوا كملفات APK — من غير بياناتهم.')
    }
    $c['doneBytes'] = [long]$c['bytes']
    Update-Percent
    Add-XLog ('ملفات APK: ' + $c['message'])
    Save-State -Force
    return ($c['status'] -ne 'error')
}

# ------------------------------------------------------------------ التشغيل

if ($Mode -eq 'ping') {
    $ping = [ordered]@{
        ok = $true; mode = 'ping'; pid = $PID
        psver = [string]$PSVersionTable.PSVersion
        time = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    }
    try {
        [System.IO.File]::WriteAllText($StatePath, ($ping | ConvertTo-Json -Compress), (New-Object System.Text.UTF8Encoding($false)))
    } catch { }
    exit 0
}

if ($WorkRoot) {
    try {
        $lockPath = Join-Path $WorkRoot 'run.lock'
        $script:Lock = [System.IO.File]::Open($lockPath, 'OpenOrCreate', 'ReadWrite', 'None')
    } catch { }
}

# ------------------------------------------------------------------ نسخ فولدر من الكمبيوتر للجهاز
if ($Mode -eq 'pushlocal') {
    $script:St = [ordered]@{
        ok = $true; running = $true; phase = 'transfer'; percent = 0
        message = 'بيبدأ النسخ...'
        startedAt = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'); finishedAt = ''
        source = ''; dest = $script:Dest; destRoot = ''; plannedBytes = 0
        categories = @(); log = @(); error = ''
    }
    $cat = [ordered]@{
        id = 'import'; label = 'الملفات المستوردة'; note = ''
        status = 'running'; step = 'push'
        bytes = [long]0; files = 0; doneBytes = [long]0; doneFiles = 0; message = ''
    }
    $script:St['categories'] = @($cat)
    Save-State -Force

    function Clean-Text {
        param([string]$Text)
        $t = [string]$Text
        if ($LocalDir) { $t = $t.Replace($LocalDir, '<folder>') }
        if ($script:WorkRoot) { $t = $t.Replace($script:WorkRoot, '<work>') }
        return $t
    }

    try {
        if (-not $LocalDir -or -not (Test-Path -LiteralPath $LocalDir)) { throw 'الفولدر مش موجود على الكمبيوتر.' }
        $files = @(Get-ChildItem -LiteralPath $LocalDir -Recurse -File -ErrorAction SilentlyContinue)
        if ($files.Count -eq 0) { throw 'الفولدر فاضي — مفيش ملفات تنسخها.' }
        if ($files.Count -gt 20000) { throw 'الفولدر فيه أكتر من 20000 ملف. اختار فولدر أصغر.' }
        $total = [long]0
        foreach ($f in $files) { $total += [long]$f.Length }
        $cat['bytes'] = $total
        $cat['files'] = $files.Count
        $script:St['plannedBytes'] = $total
        $name = Split-Path -Leaf ($LocalDir.TrimEnd('\', '/'))
        if (-not $name) { $name = 'files' }
        $stamp = (Get-Date).ToString('yyyyMMdd-HHmm')
        $script:St['destRoot'] = '/sdcard/AndroidDoctor-Import-' + $stamp
        $remote = $script:St['destRoot']
        Add-XLog ('بينسخ ' + $files.Count + ' ملف (' + (Format-Bytes $total) + ') إلى فولدر جديد على الجهاز')
        Save-State -Force
        $r = Invoke-AdbStream -Arguments @('-s', $script:Dest, 'push', $LocalDir, $remote) -CatIndex 0 -Step 'push' -StepBytes $total
        if (-not $r.ok) { throw (Clean-Text ('فشل النسخ: ' + (($r.err + ' ' + $r.out).Trim()))) }
        $cnt = Count-Remote -Path $remote
        if ($cnt -ge 0 -and $cnt -lt $files.Count) {
            throw ('التحقق فشل: ' + $files.Count + ' ملف على الكمبيوتر، و' + $cnt + ' وصلوا للجهاز.')
        }
        $cat['status'] = 'done'
        $cat['doneFiles'] = $files.Count
        $cat['doneBytes'] = $total
        $cat['message'] = ($files.Count.ToString() + ' ملف اتنقلوا.')
        $script:St['phase'] = 'done'
        $script:St['running'] = $false
        $script:St['percent'] = 100
        $script:St['finishedAt'] = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
        $script:St['message'] = 'خلص النسخ. الملفات على الجهاز الجديد في ' + $script:St['destRoot']
        Add-XLog $script:St['message']
        Save-State -Force
        exit 0
    } catch {
        $msg = Clean-Text $_.Exception.Message
        $cat['status'] = 'error'
        $cat['message'] = $msg
        $script:St['phase'] = 'error'
        $script:St['running'] = $false
        $script:St['error'] = $msg
        $script:St['message'] = 'وقف: ' + $msg
        Add-XLog $script:St['message']
        Save-State -Force
        exit 5
    }
}

$defs = Get-CatDefs
$want = @()
foreach ($x in ($Categories -split ',')) { $t = $x.Trim(); if ($t -and $defs.Contains($t)) { $want += $t } }
if ($want.Count -eq 0) { $want = @('dcim') }

$script:St = [ordered]@{
    ok          = $true
    running     = $true
    phase       = 'scan'
    percent     = 0
    message     = 'بيجهّز النقل...'
    startedAt   = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    finishedAt  = ''
    source      = $script:Source
    dest        = $script:Dest
    destRoot    = ''
    plannedBytes = 0
    categories  = @()
    log         = @()
    error       = ''
}

foreach ($id in $want) {
    $d = $defs[$id]
    $script:St['categories'] += [ordered]@{
        id = $id; label = $d.label; note = $d.note
        status = 'pending'; step = 'scan'
        bytes = [long]0; files = 0; doneBytes = [long]0; doneFiles = 0
        message = ''
    }
}
Save-State -Force

try {
    $stamp = (Get-Date).ToString('yyyyMMdd-HHmm')
    $script:St['destRoot'] = '/sdcard/AndroidDoctor-Transfer-' + $stamp
    Add-XLog 'بيقرا أحجام الفولدرات على الجهاز القديم...'
    Save-State -Force

    for ($i = 0; $i -lt $script:St['categories'].Count; $i++) {
        $c = $script:St['categories'][$i]
        $d = $defs[$c['id']]
        if ($c['id'] -eq 'apk') {
            $m = Measure-Apk
            $c['bytes'] = $m.bytes
            $c['files'] = $m.files
            if ($m.exists) { $c['apkPackages'] = @($m.packages) }
        } else {
            $totalB = [long]0; $totalF = 0; $found = $false
            foreach ($dir in $d.dirs) {
                $m = Measure-Dir -Serial $script:Source -Path $dir
                if ($m.exists) { $found = $true; $totalB += $m.bytes; $totalF += $m.files }
            }
            $c['bytes'] = $totalB
            $c['files'] = $totalF
            if (-not $found -or $totalB -le 0) { $c['status'] = 'empty'; $c['message'] = 'مفيش ملفات في الفولدر ده على الجهاز القديم.' }
        }
        if ($c['status'] -eq 'pending') { $script:St['plannedBytes'] = [long]$script:St['plannedBytes'] + [long]$c['bytes'] }
        Save-State
    }

    $planned = [long]$script:St['plannedBytes']

    if ($Mode -eq 'scan') {
        $script:St['phase'] = 'scan-done'
        $script:St['running'] = $false
        $script:St['message'] = 'الأحجام اتقرأت.'
        Save-State -Force
        exit 0
    }

    if ($planned -le 0) {
        $script:St['phase'] = 'done'
        $script:St['running'] = $false
        $script:St['percent'] = 100
        $script:St['message'] = 'مفيش حاجة تتنقل: الفولدرات المختارة فاضية على الجهاز القديم.'
        Add-XLog $script:St['message']
        Save-State -Force
        exit 0
    }

    $df = Invoke-On -Serial $script:Dest -Command 'df -k /sdcard' -TimeoutSec 60
    if ($df.ok -and $df.out) {
        foreach ($line in ($df.out -split "`r?`n")) {
            $m = [regex]::Match($line, '^\S+\s+\d+\s+\d+\s+(\d+)\s+\d+%')
            if ($m.Success) {
                $free = [long]$m.Groups[1].Value * 1024
                if ($free -lt ($planned * 1.05)) {
                    $script:St['phase'] = 'error'
                    $script:St['running'] = $false
                    $script:St['error'] = ('مساحة الجهاز الجديد مش كفاية: فاضي ' + (Format-Bytes $free) + ' ومحتاج ' + (Format-Bytes $planned) + '.')
                    $script:St['message'] = $script:St['error']
                    Add-XLog $script:St['error']
                    Save-State -Force
                    exit 2
                }
                break
            }
        }
    }

    $script:St['phase'] = 'transfer'
    $script:St['message'] = 'بيبدأ النقل...'
    Add-XLog ('بيبدأ النقل إلى ' + $script:St['destRoot'] + ' (' + (Format-Bytes $planned) + ')')
    Save-State -Force

    for ($i = 0; $i -lt $script:St['categories'].Count; $i++) {
        $c = $script:St['categories'][$i]
        if ($c['status'] -ne 'pending') { continue }
        $d = $defs[$c['id']]
        $c['status'] = 'running'
        $c['step'] = 'pull'
        Save-State -Force
        if ($c['id'] -eq 'apk') { $okRun = Move-ApkCategory -Index $i -Cat $c -Def $d }
        else { $okRun = Move-DirCategory -Index $i -Cat $c['id'] -Def $d }
        if (-not $okRun) {
            $script:St['phase'] = 'error'
            $script:St['error'] = $c['message']
            $script:St['running'] = $false
            $script:St['message'] = $c['message']
            Save-State -Force
            exit 3
        }
    }

    $script:St['phase'] = 'done'
    $script:St['running'] = $false
    $script:St['percent'] = 100
    $script:St['finishedAt'] = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    $warnCats = @($script:St['categories'] | Where-Object { $_.status -eq 'warn' })
    $warnFiles = 0
    foreach ($w in $warnCats) { $warnFiles += [int]$w['warnFiles'] }
    $script:St['warnCategories'] = $warnCats.Count
    $script:St['warnFiles'] = $warnFiles
    if ($warnCats.Count -gt 0) {
        $script:St['message'] = 'خلص النقل، بس ' + $warnCats.Count + ' فئة فيها ' + $warnFiles + ' ملف ما وصلوش. بص على السطور اللي فوق، والملفات لسه على الكمبيوتر في فولدر data\xfer.'
    } else {
        $script:St['message'] = 'خلص النقل. الملفات على الجهاز الجديد في ' + $script:St['destRoot']
    }
    Add-XLog $script:St['message']
    Save-State -Force
    exit 0
} catch {
    $script:St['phase'] = 'error'
    $script:St['running'] = $false
    $script:St['error'] = $_.Exception.Message
    $script:St['message'] = 'وقفت بسبب خطأ: ' + $_.Exception.Message
    Add-XLog $script:St['message']
    Save-State -Force
    exit 4
}
