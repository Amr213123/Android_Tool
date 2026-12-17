#Requires -Version 5.1
<#
  وضع الديسكتوب (Desktop Mode) - طبيب الأندرويد
  مرآة شاشة الموبايل بالماوس والكيبورد (عن طريق scrcpy)، مشغّل تطبيقات، مدير ملفات،
  مفاتيح سريعة، وإحصائيات لايف من الجهاز.
  scrcpy برنامج مجاني مستقل مش بنوزّعه جوه الأداة: لو مش موجود، الأداة بتقولك تجيبه منين.
#>

$script:DeskShotsDir = Join-Path $script:DataDir 'desk'
$script:DeskPullDir  = Join-Path $script:DataDir 'files'
$script:DeskMirrorPid = 0

foreach ($d in @($script:DeskShotsDir, $script:DeskPullDir)) {
    if (-not (Test-Path -LiteralPath $d)) { [void](New-Item -ItemType Directory -Path $d -Force) }
}

function Find-Scrcpy {
    $cands = @()
    $cands += (Join-Path $script:Root 'scrcpy\scrcpy.exe')
    $cands += (Join-Path $script:Root 'scrcpy.exe')
    $cands += (Join-Path $script:Root 'tools\scrcpy.exe')
    $cands += (Join-Path $script:Root 'platform-tools\scrcpy.exe')
    try {
        $c = Get-Command 'scrcpy.exe' -ErrorAction SilentlyContinue
        if ($c -and $c.Source) { $cands += $c.Source }
    } catch { }
    foreach ($env1 in @($env:LOCALAPPDATA, $env:ProgramFiles, ${env:ProgramFiles(x86)})) {
        if (-not $env1) { continue }
        $cands += (Join-Path $env1 'Microsoft\WinGet\Links\scrcpy.exe')
        $cands += (Join-Path $env1 'scrcpy\scrcpy.exe')
    }
    foreach ($p in $cands) {
        try { if ($p -and (Test-Path -LiteralPath $p)) { return $p } } catch { }
    }
    return ''
}

function Get-DeskState {
    $path = Find-Scrcpy
    $ver = ''
    if ($path) {
        try {
            $psi = New-Object System.Diagnostics.ProcessStartInfo
            $psi.FileName = $path
            $psi.Arguments = '--version'
            $psi.UseShellExecute = $false
            $psi.RedirectStandardOutput = $true
            $psi.RedirectStandardError = $true
            $psi.CreateNoWindow = $true
            $p = New-Object System.Diagnostics.Process
            $p.StartInfo = $psi
            [void]$p.Start()
            if ($p.WaitForExit(4000)) {
                $o = $p.StandardOutput.ReadToEnd()
                if ($o -match 'scrcpy\s+([0-9\.]+)') { $ver = $Matches[1] }
            } else { try { $p.Kill() } catch { } }
            try { $p.Dispose() } catch { }
        } catch { }
    }
    $running = $false
    if ($script:DeskMirrorPid -gt 0) {
        try { $pr = Get-Process -Id $script:DeskMirrorPid -ErrorAction Stop; if (-not $pr.HasExited) { $running = $true } } catch { $script:DeskMirrorPid = 0 }
    }
    return [ordered]@{
        found   = [bool]$path
        path    = $path
        version = $ver
        running = $running
        pid     = $script:DeskMirrorPid
        downloadUrl = 'https://github.com/Genymobile/scrcpy/releases'
    }
}

function Start-DeskMirror {
    param($Options)
    $path = Find-Scrcpy
    if (-not $path) {
        return [ordered]@{ ok = $false; error = 'scrcpy مش موجود. نزّله مرة واحدة من صفحة التحميل، وفك الضغط في فولدر اسمه scrcpy جوه فولدر الأداة.'; needScrcpy = $true }
    }
    $serial = Get-SelectedSerial
    if (-not $serial) { return [ordered]@{ ok = $false; error = 'مفيش جهاز موصول.' } }
    if ((Get-DeskState).running) { return [ordered]@{ ok = $true; running = $true; message = 'المرآة شغالة بالفعل.' } }

    $maxSize = 1280
    $bitrate = '8M'
    $audio = $true
    $turnOff = $false
    $readOnly = $false
    if ($Options) {
        if ($Options.PSObject.Properties['maxSize'] -and $Options.maxSize) { $maxSize = [int]$Options.maxSize }
        if ($Options.PSObject.Properties['bitrate'] -and $Options.bitrate) { $bitrate = [string]$Options.bitrate }
        if ($Options.PSObject.Properties['audio']) { $audio = [bool]$Options.audio }
        if ($Options.PSObject.Properties['turnScreenOff']) { $turnOff = [bool]$Options.turnScreenOff }
        if ($Options.PSObject.Properties['readOnly']) { $readOnly = [bool]$Options.readOnly }
    }
    $sargs = @('-s', $serial, '--window-title', 'طبيب الأندرويد - شاشة الجهاز', '--stay-awake')
    $sargs += @('--max-size', [string]$maxSize)
    $sargs += @('--video-bit-rate', $bitrate)
    if (-not $audio) { $sargs += '--no-audio' }
    if ($turnOff) { $sargs += '--turn-screen-off' }
    if ($readOnly) { $sargs += '--no-control' }

    try {
        $sa = @{
            FilePath         = $path
            ArgumentList     = $sargs
            PassThru         = $true
            WorkingDirectory = (Split-Path -Parent $path)
        }
        $p = Start-Process @sa
        $script:DeskMirrorPid = $p.Id
        Add-Log ('المرآة اشتغلت (scrcpy، جودة ' + $maxSize + ')') 'ok'
        return [ordered]@{ ok = $true; running = $true; pid = $p.Id }
    } catch {
        return [ordered]@{ ok = $false; error = ('مقدرتش أشغل scrcpy: ' + $_.Exception.Message) }
    }
}

function Stop-DeskMirror {
    if ($script:DeskMirrorPid -gt 0) {
        try { Stop-Process -Id $script:DeskMirrorPid -Force -ErrorAction Stop } catch { }
        $script:DeskMirrorPid = 0
        Add-Log 'المرآة اتقفلت.' 'info'
    }
    return [ordered]@{ ok = $true; running = $false }
}

function Get-DeskStats {
    $s = [ordered]@{
        ok = $true
        battery = [ordered]@{ level = ''; temp = ''; voltage = ''; current = ''; status = '' }
        thermal = [ordered]@{ max = ''; zone = '' }
        mem     = [ordered]@{ used = ''; total = ''; pct = '' }
        storage = [ordered]@{ free = ''; total = '' }
        cpu     = [ordered]@{ load = ''; cores = '' }
        screen  = [ordered]@{ on = ''; refresh = ''; size = '' }
        net     = [ordered]@{ wifi = ''; ip = '' }
        uptime  = ''
        ts      = (Get-Date).ToString('HH:mm:ss')
    }
    if (-not (Get-SelectedSerial)) { $s.ok = $false; return $s }

    $bat = Invoke-AdbShell -Command 'dumpsys battery' -TimeoutSec 12
    if ($bat.ok -and $bat.out) {
        $lvl = Get-DiagLine $bat.out 'level'
        if ($lvl) { $s.battery.level = $lvl }
        $t = Get-DiagLine $bat.out 'temperature'
        if ($t) { $s.battery.temp = ([Math]::Round(([double]$t) / 10, 1)).ToString() }
        $v = Get-DiagLine $bat.out 'voltage'
        if ($v) { $s.battery.voltage = ([Math]::Round(([double]$v) / 1000, 2)).ToString() }
        $c = Get-DiagLine $bat.out 'current now'
        if ($c) { $s.battery.current = ([Math]::Round(([double]$c) / 1000, 0)).ToString() }
        $st = Get-DiagLine $bat.out 'status'
        if ($st) {
            $map = @{ '2' = 'بتشحن'; '3' = 'بتفرّغ'; '4' = 'مش بتشحن'; '5' = 'ممتلئة' }
            $s.battery.status = $map[$st]
            if (-not $s.battery.status) { $s.battery.status = 'حالة ' + $st }
        }
    }
    $th = Invoke-AdbShell -Command 'cat /sys/class/thermal/thermal_zone0/temp' -TimeoutSec 8
    if ($th.ok -and $th.out -match '^\s*(-?\d+)') {
        $tv = [double]$Matches[1]
        if ($tv -gt 1000) { $tv = $tv / 1000 }
        $s.thermal.max = [Math]::Round($tv, 1).ToString()
        $s.thermal.zone = 'thermal_zone0'
    }
    $mem = Invoke-AdbShell -Command 'cat /proc/meminfo' -TimeoutSec 10
    if ($mem.ok -and $mem.out) {
        $tot = 0.0; $av = 0.0
        foreach ($l in ($mem.out -split "`r?`n")) {
            if ($l -match '^MemTotal:\s+(\d+)') { $tot = [double]$Matches[1] }
            if ($l -match '^MemAvailable:\s+(\d+)') { $av = [double]$Matches[1] }
        }
        if ($tot -gt 0) {
            $s.mem.total = [Math]::Round($tot / 1048576, 1).ToString()
            $s.mem.used = [Math]::Round(($tot - $av) / 1048576, 1).ToString()
            $s.mem.pct = [Math]::Round((($tot - $av) / $tot) * 100, 0).ToString()
        }
    }
    $df = Invoke-AdbShell -Command 'df -k /data' -TimeoutSec 12
    if ($df.ok -and $df.out) {
        foreach ($l in ($df.out -split "`r?`n")) {
            if ($l -match '^\S+\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)%') {
                $s.storage.total = [Math]::Round([double]$Matches[1] / 1048576, 1).ToString()
                $s.storage.free = [Math]::Round([double]$Matches[3] / 1048576, 1).ToString()
            }
        }
    }
    $load = Invoke-AdbShell -Command 'cat /proc/loadavg' -TimeoutSec 8
    if ($load.ok -and $load.out -match '^([0-9\.]+)') { $s.cpu.load = $Matches[1] }
    $cores = Invoke-AdbShell -Command 'cat /proc/cpuinfo' -TimeoutSec 10
    if ($cores.ok -and $cores.out) {
        $n = 0
        foreach ($l in ($cores.out -split "`r?`n")) { if ($l -match '^processor\s*:') { $n++ } }
        if ($n -gt 0) { $s.cpu.cores = $n.ToString() }
    }
    $dsp = Invoke-AdbShell -Command 'dumpsys power' -TimeoutSec 15
    if ($dsp.ok -and $dsp.out) {
        if ($dsp.out -match 'mWakefulness=(\w+)') {
            if ($Matches[1] -eq 'Awake') { $s.screen.on = 'شغالة' } else { $s.screen.on = 'مقفولة' }
        }
    }
    $wm = Invoke-AdbShell -Command 'wm size' -TimeoutSec 10
    if ($wm.ok -and $wm.out -match '(\d+x\d+)') { $s.screen.size = $Matches[1] }
    $ip = Invoke-AdbShell -Command 'ip -o -4 addr show wlan0' -TimeoutSec 8
    if ($ip.ok -and $ip.out -match 'inet\s+([0-9\.]+)') { $s.net.ip = $Matches[1] }
    $up = Invoke-AdbShell -Command 'cat /proc/uptime' -TimeoutSec 8
    if ($up.ok -and $up.out -match '^([0-9\.]+)') {
        $secs = [double]$Matches[1]
        $s.uptime = ([int][Math]::Floor($secs / 3600)).ToString() + 'س ' + ([int][Math]::Floor(($secs % 3600) / 60)).ToString() + 'د'
    }
    return $s
}

function Get-DeskApps {
    $pkgs = @()
    $r = Invoke-AdbShell -Command 'cmd package query-activities -a android.intent.action.MAIN -c android.intent.category.LAUNCHER' -TimeoutSec 45
    if ($r.ok -and $r.out) {
        foreach ($l in ($r.out -split "`r?`n")) {
            if ($l -match 'packageName=([A-Za-z0-9_\.]+)') { $pkgs += $Matches[1] }
        }
    }
    if (-not $pkgs.Count) {
        $r2 = Invoke-AdbShell -Command 'pm list packages -3' -TimeoutSec 40
        if ($r2.ok -and $r2.out) {
            foreach ($l in ($r2.out -split "`r?`n")) {
                if ($l -match '^package:(.+)$') { $pkgs += $Matches[1].Trim() }
            }
        }
    }
    $pkgs = @($pkgs | Select-Object -Unique)
    $list = @()
    foreach ($p in $pkgs) {
        $label = ''
        try { $label = Get-FriendlyLabel -Package $p } catch { }
        if (-not $label -or $label -eq $p) { $label = $p }
        $list += [ordered]@{ package = $p; label = $label }
    }
    return @($list | Sort-Object { $_.label })
}

function Invoke-DeskLaunch {
    param([string]$Package)
    if (-not $Package) { return [ordered]@{ ok = $false; error = 'اختار تطبيق الأول.' } }
    if ($Package -notmatch '^[A-Za-z0-9_\.]+$') { return [ordered]@{ ok = $false; error = 'اسم حزمة غير صالح.' } }
    $r = Invoke-AdbShell -Command ('monkey -p ' + $Package + ' -c android.intent.category.LAUNCHER 1') -TimeoutSec 25
    if ($r.ok -and $r.out -notmatch 'No activities found') {
        Add-Log ('فتح تطبيق: ' + $Package) 'ok'
        return [ordered]@{ ok = $true; message = 'اتفتح على الجهاز.' }
    }
    $alt = Invoke-AdbShell -Command ('cmd package resolve-activity --brief ' + $Package) -TimeoutSec 15
    if ($alt.ok -and $alt.out -match '/([A-Za-z0-9_\.]+)') {
        $act = $Matches[1]
        $r2 = Invoke-AdbShell -Command ('am start -n ' + $Package + '/' + $act) -TimeoutSec 20
        if ($r2.ok) { Add-Log ('فتح تطبيق: ' + $Package) 'ok'; return [ordered]@{ ok = $true; message = 'اتفتح على الجهاز.' } }
        return [ordered]@{ ok = $false; error = ([string]$r2.err + [string]$r2.out).Trim() }
    }
    return [ordered]@{ ok = $false; error = 'التطبيق مش عنده شاشة تتفتح، أو النظام رفض.' }
}

function Invoke-DeskToggle {
    param([string]$Name, [string]$Value)
    $name2 = [string]$Name
    $v = [string]$Value
    $cmds = @()
    switch ($name2) {
        'wifi'      { $cmds = @('svc wifi ' + $(if ($v -eq 'on') { 'enable' } else { 'disable' })) }
        'data'      { $cmds = @('svc data ' + $(if ($v -eq 'on') { 'enable' } else { 'disable' })) }
        'bluetooth' { $cmds = @('cmd bluetooth_manager ' + $(if ($v -eq 'on') { 'enable' } else { 'disable' })) }
        'airplane'  { $cmds = @('cmd connectivity airplane-mode ' + $(if ($v -eq 'on') { 'enable' } else { 'disable' })) }
        'night'     { $cmds = @('cmd uimode night ' + $(if ($v -eq 'on') { 'yes' } else { 'no' })) }
        'stayon'    { $cmds = @('svc power stayon ' + $(if ($v -eq 'on') { 'true' } else { 'false' })) }
        'rotate'    { $cmds = @('settings put system accelerometer_rotation ' + $(if ($v -eq 'on') { '1' } else { '0' })) }
        'screen'    { $cmds = @('input keyevent 26') }
        'home'      { $cmds = @('input keyevent 3') }
        'back'      { $cmds = @('input keyevent 4') }
        'recents'   { $cmds = @('input keyevent 187') }
        'volumeup'  { $cmds = @('input keyevent 24') }
        'volumedown' { $cmds = @('input keyevent 25') }
        'brightness' {
            $n = 128
            if ($v -match '^\d+$') { $n = [int]$v }
            $cmds = @('settings put system screen_brightness_mode 0', 'settings put system screen_brightness ' + $n)
        }
        'mediavol' {
            $n = 10
            if ($v -match '^\d+$') { $n = [int]$v }
            $cmds = @('cmd media_session volume --stream 3 --set ' + $n)
        }
        'screenshot' { $cmds = @() }
        default { return [ordered]@{ ok = $false; error = 'أمر مش معروف: ' + $name2 } }
    }
    if ($name2 -eq 'screenshot') {
        $bytes = Get-ScreenPng
        if (-not $bytes) { return [ordered]@{ ok = $false; error = 'مقدرتش آخد لقطة من الجهاز.' } }
        $fname = 'shot-' + (Get-Date).ToString('yyyyMMdd-HHmmss') + '.png'
        $full = Join-Path $script:DeskShotsDir $fname
        try {
            [System.IO.File]::WriteAllBytes($full, $bytes)
        } catch {
            return [ordered]@{ ok = $false; error = 'مقدرتش أحفظ اللقطة.' }
        }
        Add-Log ('لقطة شاشة: ' + $fname) 'ok'
        return [ordered]@{ ok = $true; file = $fname; url = ('/desk/' + $fname) }
    }
    $errs = @()
    foreach ($c in $cmds) {
        $r = Invoke-AdbShell -Command $c -TimeoutSec 15
        if (-not $r.ok) { $errs += ($c + ': ' + ([string]$r.err + [string]$r.out).Trim()) }
        elseif ($r.err -and $r.err.Trim()) { $errs += ($c + ': ' + $r.err.Trim()) }
    }
    $label = $name2
    Add-Log ('تحكم سريع: ' + $label + ' ' + $v) 'ok'
    if ($errs.Count -gt 0) {
        return [ordered]@{ ok = $true; warning = ($errs -join ' | ') }
    }
    return [ordered]@{ ok = $true }
}

# ---------------------------------------------------------------- مدير الملفات

function Get-DeskFiles {
    param([string]$Path = '/sdcard')
    $p = $Path
    if (-not $p) { $p = '/sdcard' }
    if ($p -notmatch '^/[A-Za-z0-9_\-\./]*$') { return [ordered]@{ ok = $false; error = 'مسار غير صالح.' } }
    $r = Invoke-AdbShell -Command ('ls -la ' + $p) -TimeoutSec 20
    if (-not $r.ok) {
        $msg = ([string]$r.err + [string]$r.out).Trim()
        if (-not $msg) { $msg = 'مقدرتش أقرا الفولدر.' }
        return [ordered]@{ ok = $false; error = $msg }
    }
    $items = @()
    foreach ($l in ($r.out -split "`r?`n")) {
        if ($l -match '^([dl\-][rwxst\-]{9}[\.\+]?)\s+\d+\s+\S+\s+\S+\s+(\d+)\s+(\d{4}-\d{2}-\d{2})\s+(\d{2}:\d{2})\s+(.+)$') {
            $perms = $Matches[1]
            $size = [double]$Matches[2]
            $date = $Matches[3] + ' ' + $Matches[4]
            $name = $Matches[5].Trim()
            if ($name -eq '.' -or $name -eq '..') { continue }
            if ($name -match ' -> ') { $name = ($name -split ' -> ')[0] }
            $isDir = $perms.StartsWith('d')
            $items += [ordered]@{
                name  = $name
                isDir = $isDir
                size  = $size
                sizeText = $(if ($isDir) { '' } else { Format-DeskSize $size })
                date  = $date
                path  = $(if ($p -eq '/') { '/' + $name } else { $p + '/' + $name })
            }
        }
    }
    $items = @($items | Sort-Object @{ Expression = { $_.isDir }; Descending = $true }, @{ Expression = { $_.name } })
    $parent = '/'
    if ($p -ne '/') {
        $i = $p.LastIndexOf('/')
        if ($i -le 0) { $parent = '/' } else { $parent = $p.Substring(0, $i) }
    }
    return [ordered]@{ ok = $true; path = $p; parent = $parent; items = @($items) }
}

function Format-DeskSize {
    param([double]$b)
    if ($b -ge 1073741824) { return ([Math]::Round($b / 1073741824, 2)).ToString() + ' جيجا' }
    if ($b -ge 1048576) { return ([Math]::Round($b / 1048576, 1)).ToString() + ' ميجا' }
    if ($b -ge 1024) { return ([Math]::Round($b / 1024, 0)).ToString() + ' كيلو' }
    return ([int]$b).ToString() + ' بايت'
}

function Get-DeskSafePath {
    param([string]$Path)
    if (-not $Path) { return '' }
    if ($Path -notmatch '^/sdcard(/[^<>:"|?*]*)?$') { return '' }
    if ($Path -match '\.\.') { return '' }
    return $Path
}

function Invoke-DeskPull {
    param([string]$Path)
    $safe = Get-DeskSafePath $Path
    if (-not $safe) { return [ordered]@{ ok = $false; error = 'السحب مسموح من /sdcard بس.' } }
    $serial = Get-SelectedSerial
    $dest = Join-Path $script:DeskPullDir ([System.IO.Path]::GetFileName($safe))
    if (-not $dest -or $dest.EndsWith('\') -or $dest.EndsWith('/')) { $dest = $script:DeskPullDir }
    $r = Invoke-Adb -Arguments @('-s', $serial, 'pull', $safe, $dest) -TimeoutSec 600
    if (-not $r.ok) { return [ordered]@{ ok = $false; error = (([string]$r.err + [string]$r.out).Trim()) } }
    Add-Log ('تنزيل من الجهاز: ' + [System.IO.Path]::GetFileName($safe)) 'ok'
    return [ordered]@{ ok = $true; folder = $script:DeskPullDir; message = 'اتنزّل في فولدر data\files جوه الأداة.' }
}

function Invoke-DeskPush {
    param([string]$LocalPath, [string]$RemoteDir)
    if (-not $LocalPath -or -not (Test-Path -LiteralPath $LocalPath)) { return [ordered]@{ ok = $false; error = 'الملف المحلي مش موجود.' } }
    $dir = Get-DeskSafePath $RemoteDir
    if (-not $dir) { $dir = '/sdcard/Download' }
    $serial = Get-SelectedSerial
    $r = Invoke-Adb -Arguments @('-s', $serial, 'push', $LocalPath, $dir) -TimeoutSec 600
    if (-not $r.ok) { return [ordered]@{ ok = $false; error = (([string]$r.err + [string]$r.out).Trim()) } }
    Add-Log ('رفع للجهاز: ' + [System.IO.Path]::GetFileName($LocalPath)) 'ok'
    return [ordered]@{ ok = $true; message = 'اترفع في ' + $dir }
}

function Invoke-DeskRemove {
    param([string]$Path)
    $safe = Get-DeskSafePath $Path
    if (-not $safe -or $safe -eq '/sdcard') { return [ordered]@{ ok = $false; error = 'مش هينفع أمسح المسار ده.' } }
    $r = Invoke-AdbShell -Command ('rm -rf "' + $safe + '"') -TimeoutSec 60
    if (-not $r.ok) { return [ordered]@{ ok = $false; error = (([string]$r.err + [string]$r.out).Trim()) } }
    Add-Log ('مسح من الجهاز: ' + [System.IO.Path]::GetFileName($safe)) 'warn'
    return [ordered]@{ ok = $true }
}

function Invoke-DeskMkdir {
    param([string]$Path)
    $safe = Get-DeskSafePath $Path
    if (-not $safe) { return [ordered]@{ ok = $false; error = 'المسار لازم يبقى جوه /sdcard.' } }
    $r = Invoke-AdbShell -Command ('mkdir -p "' + $safe + '"') -TimeoutSec 30
    if (-not $r.ok) { return [ordered]@{ ok = $false; error = (([string]$r.err + [string]$r.out).Trim()) } }
    Add-Log ('فولدر جديد على الجهاز: ' + [System.IO.Path]::GetFileName($safe)) 'ok'
    return [ordered]@{ ok = $true }
}
