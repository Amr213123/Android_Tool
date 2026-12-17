#Requires -Version 5.1
<#
  طبيب الأندرويد - Android Doctor
  أداة صيانة أندرويد بالـ ADB، واجهة عربية محلية، من غير تثبيت أي حاجة على الموبايل.
  التشغيل: start.bat  أو  powershell -ExecutionPolicy Bypass -File server.ps1
  بيشتغل على PowerShell 5.1 (الموجود أصلاً في ويندوز 10 و 11) - مش محتاج Node ولا Python.
#>
[CmdletBinding()]
param(
    [int]$Port = 8787,
    [switch]$NoBrowser
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }

$script:Root       = Split-Path -Parent $MyInvocation.MyCommand.Path
$script:WebDir     = Join-Path $script:Root 'web'
$script:DataDir    = Join-Path $script:Root 'data'
$script:ReportsDir = Join-Path $script:DataDir 'reports'
$script:StatePath  = Join-Path $script:DataDir 'state.json'
$script:AdbPath    = ''
$script:Version    = '2.1.0'

try {
    [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12
} catch { }

foreach ($d in @($script:DataDir, $script:ReportsDir)) {
    if (-not (Test-Path -LiteralPath $d)) { [void](New-Item -ItemType Directory -Path $d -Force) }
}

# ---------------------------------------------------------------- ثوابت ومعرفة

$script:StockLaunchers = [ordered]@{
    'com.sec.android.app.launcher'          = 'لانشر سامسونج (One UI Home)'
    'com.android.launcher3'                 = 'لانشر أندرويد'
    'com.android.launcher'                  = 'لانشر أندرويد (قديم)'
    'com.google.android.apps.nexuslauncher' = 'لانشر جوجل'
    'com.miui.home'                         = 'لانشر شاومي'
    'com.oppo.launcher'                     = 'لانشر أوبو'
    'com.coloros.launcher'                  = 'لانشر ColorOS'
    'com.realme.launcher'                   = 'لانشر ريلمي'
    'com.vivo.launcher'                     = 'لانشر فيفو'
    'com.bbk.launcher2'                     = 'لانشر فيفو'
    'com.transsion.XOSLauncher'             = 'لانشر XOS (تكنو / إنفينكس)'
    'com.transsion.hilauncher'              = 'لانشر HiOS'
    'com.transsion.oslauncher'              = 'لانشر تكنو'
    'com.huawei.android.launcher'           = 'لانشر هواوي'
    'com.hihonor.android.launcher'          = 'لانشر هونر'
    'com.tblenovo.launcher'                 = 'لانشر لينوفو'
    'com.zui.launcher'                      = 'لانشر ZUI'
    'com.lge.launcher3'                     = 'لانشر LG'
    'com.sonymobile.home'                   = 'لانشر سوني'
    'com.motorola.launcher3'                = 'لانشر موتورولا'
    'net.oneplus.launcher'                  = 'لانشر ون بلس'
    'com.nothing.launcher'                  = 'لانشر Nothing'
}

$script:FriendlyNames = [ordered]@{
    'com.facebook.katana'                  = 'فيسبوك'
    'com.facebook.orca'                    = 'ماسنجر'
    'com.facebook.appmanager'              = 'مدير تطبيقات فيسبوك'
    'com.facebook.services'                = 'خدمات فيسبوك'
    'com.facebook.system'                  = 'فيسبوك (نظام)'
    'com.whatsapp'                         = 'واتساب'
    'com.whatsapp.w4b'                     = 'واتساب بزنس'
    'com.instagram.android'                = 'إنستجرام'
    'com.zhiliaoapp.musically'             = 'تيك توك'
    'com.ss.android.ugc.trill'             = 'تيك توك'
    'com.snapchat.android'                 = 'سناب شات'
    'com.twitter.android'                  = 'إكس (تويتر)'
    'com.android.chrome'                   = 'كروم'
    'com.google.android.youtube'           = 'يوتيوب'
    'com.google.android.gm'                = 'جيميل'
    'com.google.android.apps.maps'         = 'خرايط جوجل'
    'com.google.android.apps.photos'       = 'صور جوجل'
    'com.google.android.dialer'            = 'تليفون جوجل'
    'com.samsung.android.dialer'           = 'تليفون سامسونج'
    'com.samsung.android.messaging'        = 'رسايل سامسونج'
    'com.sec.android.gallery3d'            = 'معرض سامسونج'
    'com.sec.android.app.camera'           = 'كاميرا سامسونج'
    'com.android.settings'                 = 'الإعدادات'
    'com.android.vending'                  = 'جوجل بلاي'
    'com.sec.android.app.samsungapps'      = 'متجر سامسونج'
    'com.google.android.gms'               = 'خدمات جوجل بلاي'
    'com.google.android.gsf'               = 'خدمات جوجل'
    'com.android.systemui'                 = 'واجهة النظام'
    'com.android.packageinstaller'         = 'مثبّت الحزم'
    'com.google.android.packageinstaller'  = 'مثبّت الحزم'
    'com.google.android.apps.youtube.music'= 'يوتيوب ميوزيك'
    'com.spotify.music'                    = 'سبوتيفاي'
    'com.netflix.mediaclient'              = 'نتفليكس'
    'com.telegram.messenger'               = 'تيليجرام'
    'org.telegram.messenger'               = 'تيليجرام'
    'com.microsoft.office.officehubrow'    = 'أوفيس'
    'com.adobe.reader'                     = 'أدوبي ريدر'
    'com.google.android.apps.docs'         = 'درايف'
    'com.google.android.calendar'          = 'تقويم جوجل'
    'com.google.android.contacts'          = 'جهات الاتصال'
    'com.google.android.apps.messaging'    = 'رسايل جوجل'
}

$script:InstallerLabels = [ordered]@{
    'com.android.vending'                 = 'جوجل بلاي'
    'com.google.android.feedback'         = 'جوجل بلاي'
    'com.sec.android.app.samsungapps'     = 'متجر سامسونج'
    'com.huawei.appmarket'                = 'متجر هواوي'
    'com.xiaomi.market'                   = 'متجر شاومي'
    'com.oppo.market'                     = 'متجر أوبو'
    'com.heytap.market'                   = 'متجر HeyTap'
    'com.vivo.appstore'                   = 'متجر فيفو'
    'com.transsion.market'                = 'متجر تكنو'
    'com.amazon.venezia'                  = 'متجر أمازون'
    'com.android.packageinstaller'        = 'ملف APK (مثبّت النظام)'
    'com.google.android.packageinstaller' = 'ملف APK (مثبّت النظام)'
    'com.miui.packageinstaller'           = 'ملف APK (مثبّت النظام)'
    'com.facebook.system'                 = 'متثبت مع النظام'
    'com.facebook.appmanager'             = 'مدير تطبيقات فيسبوك'
    'com.google.android.gms'              = 'خدمات جوجل'
    'com.android.shell'                   = 'أمر ADB'
    'null'                                = 'مش معروف (غالباً APK)'
}

$script:PreinstallInstallers = @(
    'com.facebook.system','com.facebook.appmanager','com.facebook.services',
    'com.samsung.android.*','com.sec.*','com.google.android.gms','com.android.shell'
)

$script:ProtectedPackages = @(
    'android','com.android.systemui','com.android.settings','com.android.phone',
    'com.android.shell','com.android.packageinstaller','com.google.android.packageinstaller',
    'com.google.android.gms','com.google.android.gsf','com.android.providers.settings',
    'com.android.providers.contacts','com.android.providers.telephony','com.android.bluetooth',
    'com.sec.android.app.launcher','com.android.launcher3','com.android.launcher',
    'com.google.android.apps.nexuslauncher'
)

$script:DangerousPerms = @(
    'android.permission.SYSTEM_ALERT_WINDOW',
    'android.permission.BIND_ACCESSIBILITY_SERVICE',
    'android.permission.REQUEST_INSTALL_PACKAGES',
    'android.permission.READ_SMS',
    'android.permission.RECEIVE_BOOT_COMPLETED',
    'android.permission.PACKAGE_USAGE_STATS',
    'android.permission.BIND_DEVICE_ADMIN'
)

# ---------------------------------------------------------------- حالة و سجل

function Get-DefaultState {
    return [ordered]@{
        adbPath        = ''
        selectedSerial = ''
        blocklist      = @()
        log            = @()
        uninstallHistory = @()
        knoxBlocked    = @()
        knoxAuto       = $false
    }
}

$script:State = Get-DefaultState

function Load-State {
    if (-not (Test-Path -LiteralPath $script:StatePath)) { return }
    try {
        $raw = Get-Content -LiteralPath $script:StatePath -Raw -Encoding UTF8
        if (-not $raw -or -not $raw.Trim()) { return }
        $obj = $raw | ConvertFrom-Json
        if ($obj.PSObject.Properties['adbPath'] -and $obj.adbPath) { $script:State['adbPath'] = [string]$obj.adbPath }
        if ($obj.PSObject.Properties['selectedSerial']) { $script:State['selectedSerial'] = [string]$obj.selectedSerial }
        foreach ($k in @('blocklist','log','uninstallHistory')) {
            if ($obj.PSObject.Properties[$k]) {
                $v = $obj.$k
                if ($null -ne $v) { $script:State[$k] = @($v) }
            }
        }
    } catch {
        Write-Host "  [warn] state.json could not be read, starting clean."
    }
}

function Save-State {
    try {
        $json = $script:State | ConvertTo-Json -Depth 8
        [System.IO.File]::WriteAllText($script:StatePath, $json, (New-Object System.Text.UTF8Encoding($false)))
    } catch {
        Write-Host "  [warn] could not save state: $($_.Exception.Message)"
    }
}

function Protect-Text {
    param([string]$Text)
    if (-not $Text) { return $Text }
    $t = [regex]::Replace($Text, '(?i)([A-Za-z]:\\Users\\)[^\\\s]+', '$1…')
    $t = [regex]::Replace($t, '(?i)(/home/)[^/\s]+', '$1…')
    return $t
}

function Add-Log {
    param([string]$Text, [string]$Kind = 'info')
    $Text = Protect-Text $Text
    $entry = [ordered]@{
        ts   = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
        kind = $Kind
        text = $Text
    }
    $all = @($entry) + @($script:State['log'])
    if ($all.Count -gt 400) { $all = $all[0..399] }
    $script:State['log'] = $all
    $tag = 'OK  '
    if ($Kind -eq 'err')  { $tag = 'FAIL' }
    if ($Kind -eq 'warn') { $tag = 'WARN' }
    Write-Host ("  [{0}] {1} {2}" -f $entry.ts, $tag, $Text)
}

# ---------------------------------------------------------------- محرك الأدلة و فحص AI
# ملفين منفصلين عشان الكود يفضل مقروء: engine.ps1 (الأدلة) و ai.ps1 (الموديل).
foreach ($part in @('engine.ps1', 'ai.ps1', 'diag.ps1', 'desk.ps1', 'backup.ps1', 'extra.ps1')) {
    $p = Join-Path $script:Root $part
    if (Test-Path -LiteralPath $p) { . $p }
    else { Write-Host ("  [warn] missing " + $part) }
}

# ---------------------------------------------------------------- ADB

function Find-AdbCandidates {
    $list = @()
    if ($script:State['adbPath']) { $list += [string]$script:State['adbPath'] }
    $list += (Join-Path $script:Root 'tools\adb.exe')
    $list += (Join-Path $script:Root 'platform-tools\adb.exe')
    foreach ($env in @('ANDROID_HOME','ANDROID_SDK_ROOT')) {
        $v = [Environment]::GetEnvironmentVariable($env)
        if ($v) { $list += (Join-Path $v 'platform-tools\adb.exe') }
    }
    if ($env:LOCALAPPDATA) { $list += (Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe') }
    if ($env:USERPROFILE)  { $list += (Join-Path $env:USERPROFILE 'AppData\Local\Android\Sdk\platform-tools\adb.exe') }
    $list += 'C:\platform-tools\adb.exe'
    $list += 'C:\adb\adb.exe'
    $list += 'C:\Program Files\Android\platform-tools\adb.exe'
    try {
        $cmd = Get-Command adb.exe -ErrorAction SilentlyContinue
        if ($cmd) { $list += $cmd.Source }
        $cmd2 = Get-Command adb -ErrorAction SilentlyContinue
        if ($cmd2) { $list += $cmd2.Source }
    } catch { }
    return @($list | Where-Object { $_ } | Select-Object -Unique)
}

function Resolve-Adb {
    foreach ($c in (Find-AdbCandidates)) {
        try { if (Test-Path -LiteralPath $c) { return $c } } catch { }
    }
    return ''
}

function ConvertTo-ArgLine {
    param([string[]]$Arguments)
    $parts = @()
    foreach ($a in $Arguments) {
        if ($null -eq $a) { continue }
        if ($a -eq '') { $parts += '""'; continue }
        if ($a -match '[\s"]') {
            $parts += ('"' + ($a -replace '"', '\"') + '"')
        } else {
            $parts += $a
        }
    }
    return ($parts -join ' ')
}

function Invoke-Adb {
    param([string[]]$Arguments = @(), [int]$TimeoutSec = 30)
    $result = [ordered]@{ ok = $false; code = -1; out = ''; err = ''; cmd = '' }
    if (-not $script:AdbPath -or -not (Test-Path -LiteralPath $script:AdbPath)) {
        $result.err = 'ADB_NOT_FOUND'
        return $result
    }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $script:AdbPath
    $psi.Arguments = ConvertTo-ArgLine $Arguments
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    try { $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8 } catch { }
    try { $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8 } catch { }
    $result.cmd = $psi.FileName + ' ' + $psi.Arguments
    $p = New-Object System.Diagnostics.Process
    $p.StartInfo = $psi
    try {
        [void]$p.Start()
        $outTask = $p.StandardOutput.ReadToEndAsync()
        $errTask = $p.StandardError.ReadToEndAsync()
        $ms = [Math]::Max(2000, $TimeoutSec * 1000)
        if (-not $p.WaitForExit($ms)) {
            try { $p.Kill() } catch { }
            $result.err = 'انتهت المهلة: الأمر خد وقت أطول من اللازم.'
            $result.code = 124
            return $result
        }
        $p.WaitForExit()
        $result.out = [string]$outTask.Result
        $result.err = [string]$errTask.Result
        $result.code = $p.ExitCode
        $result.ok = ($p.ExitCode -eq 0)
    } catch {
        $result.err = $_.Exception.Message
    } finally {
        try { $p.Dispose() } catch { }
    }
    return $result
}

function Get-SelectedSerial {
    if ($script:State['selectedSerial']) {
        $want = [string]$script:State['selectedSerial']
        foreach ($d in (Get-Devices)) { if ($d.serial -eq $want) { return $want } }
    }
    $online = @(Get-Devices | Where-Object { $_.state -eq 'device' })
    if ($online.Count -ge 1) { return $online[0].serial }
    return ''
}

function Invoke-AdbShell {
    param([string]$Command, [int]$TimeoutSec = 30)
    $serial = Get-SelectedSerial
    $a = @()
    if ($serial) { $a += @('-s', $serial) }
    $a += @('shell', $Command)
    return Invoke-Adb -Arguments $a -TimeoutSec $TimeoutSec
}

function Get-Devices {
    $list = @()
    $r = Invoke-Adb -Arguments @('devices','-l') -TimeoutSec 15
    if (-not $r.ok -or -not $r.out) { return $list }
    foreach ($line in ($r.out -split "`r?`n")) {
        $t = $line.Trim()
        if (-not $t) { continue }
        if ($t -like 'List of devices*') { continue }
        if ($t.StartsWith('*')) { continue }
        if ($t -like 'adb server*') { continue }
        $f = $t -split '\s+'
        if ($f.Count -lt 2) { continue }
        $model = ''
        foreach ($x in $f) { if ($x -like 'model:*') { $model = ($x.Substring(6)) -replace '_', ' ' } }
        $list += [ordered]@{ serial = $f[0]; state = $f[1]; model = $model }
    }
    return $list
}

function Get-Prop {
    param([string]$Name)
    $r = Invoke-AdbShell -Command ("getprop " + $Name) -TimeoutSec 10
    if ($r.ok -and $r.out) { return $r.out.Trim() }
    return ''
}

# ---------------------------------------------------------------- الحزم

function Get-PackageSets {
    $third = @(); $sys = @(); $disabled = @(); $installer = @{}
    $r3 = Invoke-AdbShell -Command 'pm list packages -3' -TimeoutSec 40
    if ($r3.ok -and $r3.out) {
        foreach ($l in ($r3.out -split "`r?`n")) {
            $t = $l.Trim()
            if ($t -match '^package:(.+)$') { $third += $Matches[1].Trim() }
        }
    }
    $rs = Invoke-AdbShell -Command 'pm list packages -s' -TimeoutSec 40
    if ($rs.ok -and $rs.out) {
        foreach ($l in ($rs.out -split "`r?`n")) {
            $t = $l.Trim()
            if ($t -match '^package:(.+)$') { $sys += $Matches[1].Trim() }
        }
    }
    $rd = Invoke-AdbShell -Command 'pm list packages -d' -TimeoutSec 30
    if ($rd.ok -and $rd.out) {
        foreach ($l in ($rd.out -split "`r?`n")) {
            $t = $l.Trim()
            if ($t -match '^package:(.+)$') { $disabled += $Matches[1].Trim() }
        }
    }
    $ri = Invoke-AdbShell -Command 'pm list packages -i' -TimeoutSec 40
    if ($ri.ok -and $ri.out) {
        foreach ($l in ($ri.out -split "`r?`n")) {
            $t = $l.Trim()
            $m = [regex]::Match($t, '^package:(\S+)(?:\s+installer=(\S+))?$')
            if ($m.Success) {
                $pk = $m.Groups[1].Value
                $ins = $m.Groups[2].Value
                if ($ins) { $installer[$pk] = $ins }
            }
        }
    }
    return [ordered]@{ thirdParty = $third; system = $sys; disabled = $disabled; installer = $installer }
}

function Get-ForegroundPackage {
    $r = Invoke-AdbShell -Command "dumpsys window | grep -E 'mCurrentFocus|mFocusedApp'" -TimeoutSec 20
    $pkg = ''; $act = ''; $raw = ''
    if ($r.ok -and $r.out) {
        $raw = $r.out.Trim()
        $m = [regex]::Match($r.out, 'mCurrentFocus=Window\{[^}]*?\su\d+\s+([A-Za-z0-9_.]+)/([^}\s]+)\}')
        if (-not $m.Success) { $m = [regex]::Match($r.out, 'mFocusedApp=.*?\su\d+\s+([A-Za-z0-9_.]+)/([^}\s]+)') }
        if ($m.Success) { $pkg = $m.Groups[1].Value; $act = $m.Groups[2].Value }
    }
    if (-not $pkg) {
        $r2 = Invoke-AdbShell -Command "dumpsys activity activities | grep -E 'topResumedActivity|mResumedActivity'" -TimeoutSec 20
        if ($r2.ok -and $r2.out) {
            $raw = $r2.out.Trim()
            $m2 = [regex]::Match($r2.out, 'u0\s+([A-Za-z0-9_.]+)/([A-Za-z0-9_.$]+)')
            if ($m2.Success) { $pkg = $m2.Groups[1].Value; $act = $m2.Groups[2].Value }
        }
    }
    return [ordered]@{ package = $pkg; activity = $act; raw = $raw }
}

function Get-CurrentHome {
    $r = Invoke-AdbShell -Command 'cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.HOME' -TimeoutSec 25
    if (-not $r.ok -or -not $r.out) { return $null }
    $lines = @($r.out -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    for ($i = $lines.Count - 1; $i -ge 0; $i--) {
        $m = [regex]::Match($lines[$i], '^([A-Za-z0-9_.]+)/([A-Za-z0-9_.$]+)$')
        if ($m.Success) {
            return [ordered]@{ package = $m.Groups[1].Value; activity = $m.Groups[2].Value }
        }
    }
    return $null
}

function Get-HomeHandlersFromDump {
    $out = @()
    $r = Invoke-AdbShell -Command 'dumpsys package' -TimeoutSec 60
    if (-not $r.ok -or -not $r.out) { return $out }
    $current = ''
    foreach ($line in ($r.out -split "`r?`n")) {
        $m = [regex]::Match($line, '^\s+\S+\s+([A-Za-z0-9_.]+)/([A-Za-z0-9_.$]+)\s+filter')
        if ($m.Success) { $current = $m.Groups[1].Value + '|' + $m.Groups[2].Value; continue }
        if ($line -match 'android\.intent\.category\.HOME' -and $current) {
            $parts = $current -split '\|'
            if (-not ($out | Where-Object { $_.package -eq $parts[0] })) {
                $out += [ordered]@{ package = $parts[0]; activity = $parts[1] }
            }
        }
    }
    return $out
}

function Get-HomeHandlers {
    $out = @()
    $r = Invoke-AdbShell -Command 'cmd package query-activities -a android.intent.action.MAIN -c android.intent.category.HOME' -TimeoutSec 30
    if ($r.ok -and $r.out) {
        foreach ($line in ($r.out -split "`r?`n")) {
            $m = [regex]::Match($line.Trim(), '^([A-Za-z0-9_.]+)/([A-Za-z0-9_.$]+)$')
            if ($m.Success) {
                $pk = $m.Groups[1].Value
                if (-not ($out | Where-Object { $_.package -eq $pk })) {
                    $out += [ordered]@{ package = $pk; activity = $m.Groups[2].Value }
                }
            }
        }
    }
    if ($out.Count -eq 0) { $out = Get-HomeHandlersFromDump }
    return $out
}

function Get-DeviceAdmins {
    $res = [ordered]@{ admins = @(); deviceOwner = ''; profileOwner = ''; raw = '' }
    $r = Invoke-AdbShell -Command 'dumpsys device_policy' -TimeoutSec 30
    if (-not $r.ok -or -not $r.out) { return $res }
    $res.raw = $r.out
    foreach ($line in ($r.out -split "`r?`n")) {
        foreach ($m in [regex]::Matches($line, 'admin=ComponentInfo\{([A-Za-z0-9_.]+)/([A-Za-z0-9_.$]+)\}')) {
            $comp = $m.Groups[1].Value + '/' + $m.Groups[2].Value
            if (-not ($res.admins | Where-Object { $_.component -eq $comp })) {
                $res.admins += [ordered]@{ package = $m.Groups[1].Value; component = $comp }
            }
        }
        $dm = [regex]::Match($line, 'Device Owner:\s*admin=ComponentInfo\{([A-Za-z0-9_.]+)/([A-Za-z0-9_.$]+)\}')
        if ($dm.Success) { $res.deviceOwner = $dm.Groups[1].Value }
        $pm2 = [regex]::Match($line, 'Profile Owner:\s*admin=ComponentInfo\{([A-Za-z0-9_.]+)/([A-Za-z0-9_.$]+)\}')
        if ($pm2.Success) { $res.profileOwner = $pm2.Groups[1].Value }
        $dn = [regex]::Match($line, 'mDeviceOwnerName=(\S+)')
        if ($dn.Success -and -not $res.deviceOwner) { $res.deviceOwner = $dn.Groups[1].Value }
    }
    return $res
}

# ---------------------------------------------------------------- تقييم اللانشر

function Get-LauncherReview {
    $sets = Get-PackageSets
    $current = Get-CurrentHome
    $handlers = Get-HomeHandlers
    $admins = Get-DeviceAdmins

    if ($current -and -not ($handlers | Where-Object { $_.package -eq $current.package })) {
        $handlers = @($handlers) + @([ordered]@{ package = $current.package; activity = $current.activity })
    }
    $sysSet = @{}
    foreach ($p in $sets.system) { $sysSet[$p] = $true }
    $disabledSet = @{}
    foreach ($p in $sets.disabled) { $disabledSet[$p] = $true }

    $rows = @()
    foreach ($h in $handlers) {
        $isSystem = $false
        if ($sysSet.ContainsKey($h.package)) { $isSystem = $true }
        $isStock = $script:StockLaunchers.Contains($h.package)
        $label = ''
        if ($script:StockLaunchers.Contains($h.package)) { $label = $script:StockLaunchers[$h.package] }
        if ($script:FriendlyNames.Contains($h.package)) { $label = $script:FriendlyNames[$h.package] }
        if (-not $label) { $label = $h.package }
        $isCurrent = $false
        if ($current -and $current.package -eq $h.package) { $isCurrent = $true }
        $adminComp = ''
        foreach ($a in $admins.admins) { if ($a.package -eq $h.package) { $adminComp = $a.component } }
        $rows += [ordered]@{
            package    = $h.package
            activity   = $h.activity
            label      = $label
            isSystem   = $isSystem
            isStock    = $isStock
            isCurrent  = $isCurrent
            enabled    = (-not $disabledSet.ContainsKey($h.package))
            isAdmin    = [bool]$adminComp
            adminComponent = $adminComp
            installer  = $sets.installer[$h.package]
        }
    }
    $rows = @($rows | Sort-Object @{ Expression = { $_.isCurrent }; Descending = $true }, @{ Expression = { $_.isStock }; Descending = $true })

    $stockRow = $null
    foreach ($r in $rows) { if ($r.isStock -and $r.enabled -and -not $stockRow) { $stockRow = $r } }
    if (-not $stockRow) { foreach ($r in $rows) { if ($r.isSystem -and $r.enabled -and -not $stockRow) { $stockRow = $r } } }

    $currentRow = $null
    foreach ($r in $rows) { if ($r.isCurrent) { $currentRow = $r } }

    $verdictLevel = 'ok'
    $verdictTitle = ''
    $verdictDetail = ''
    if (-not $current) {
        $verdictLevel = 'warn'
        $verdictTitle = 'مش قادر أقرأ اللانشر الحالي'
        $verdictDetail = 'الجهاز ممكن يكون مقفول أو أمر ADB محتاج إذن على الشاشة. افتح الموبايل ووافق على بصمة الكمبيوتر، وبعدها اضغط تحديث.'
    } elseif ($currentRow -and $currentRow.isStock) {
        $verdictTitle = 'اللانشر الحالي هو لانشر النظام'
        $verdictDetail = 'اللانشر الافتراضي سليم. لو المشكلة إعلانات، مصدرها مش اللانشر.'
    } elseif ($currentRow -and $currentRow.isSystem) {
        $verdictLevel = 'warn'
        $verdictTitle = 'اللانشر الحالي تطبيق نظام، بس مش من اللانشرات المعروفة'
        $verdictDetail = 'ممكن يكون لانشر الشركة المصنعة، وممكن يكون لانشر متثبت مع النظام. راجع القائمة قبل أي تغيير.'
    } else {
        $verdictLevel = 'alert'
        $verdictTitle = 'اللانشر الافتراضي مش لانشر النظام'
        $verdictDetail = 'ده أقوى مؤشر على فيروس لانشر. الخطوة الصح: رجّع لانشر النظام كافتراضي، وبعدها عطّل أو احذف اللانشر الغريب.'
        if (-not $stockRow) {
            $verdictLevel = 'warn'
            $verdictDetail = 'اللانشر الحالي مش لانشر النظام، ومش لاقي لانشر نظام متاح أرجعله. متعطّلش اللانشر الحالي قبل ما تحدد البديل.'
        }
    }

    return [ordered]@{
        current      = $currentRow
        handlers     = $rows
        stock        = $stockRow
        admins       = $admins.admins
        deviceOwner  = $admins.deviceOwner
        profileOwner = $admins.profileOwner
        verdict      = [ordered]@{ level = $verdictLevel; title = $verdictTitle; detail = $verdictDetail }
    }
}

# ---------------------------------------------------------------- الطبقات و تسهيل الاستخدام

function Get-OverlayPackages {
    $res = [ordered]@{ packages = @(); method = ''; partial = $false }
    $r = Invoke-AdbShell -Command 'cmd appops query-op SYSTEM_ALERT_WINDOW allow' -TimeoutSec 40
    if ($r.ok -and $r.out) {
        foreach ($l in ($r.out -split "`r?`n")) {
            $t = $l.Trim()
            if ($t -match '^[A-Za-z0-9_.]+$') { $res.packages += $t }
        }
        if ($res.packages.Count -gt 0) { $res.method = 'appops'; return $res }
    }
    $res.method = 'fallback'
    $sets = Get-PackageSets
    $candidates = @($sets.thirdParty)
    if ($candidates.Count -gt 150) { $candidates = $candidates[0..149]; $res.partial = $true }
    foreach ($p in $candidates) {
        $a = Invoke-AdbShell -Command ("appops get " + $p + " SYSTEM_ALERT_WINDOW") -TimeoutSec 10
        if ($a.ok -and $a.out -and ($a.out -match 'SYSTEM_ALERT_WINDOW:\s*allow')) { $res.packages += $p }
    }
    return $res
}

function Get-AccessibilityPackages {
    $out = @()
    $r = Invoke-AdbShell -Command 'settings get secure enabled_accessibility_services' -TimeoutSec 15
    if ($r.ok -and $r.out) {
        $v = $r.out.Trim()
        if ($v -and $v -ne 'null') {
            foreach ($part in ($v -split ':')) {
                $c = $part.Trim()
                if ($c -match '^([A-Za-z0-9_.]+)/(.+)$') { $out += $Matches[1] }
            }
        }
    }
    return @($out | Select-Object -Unique)
}

# ---------------------------------------------------------------- أدلة التطبيق

function Get-PackageEvidence {
    param([string]$Package, [switch]$WithHash)
    $ctx = Get-DeviceContext
    $d = Build-Dossier -Package $Package -Ctx $ctx -Deep -WithHash:$WithHash
    return $d
}

function Get-FriendlyLabel {
    param([string]$Package)
    if ($script:FriendlyNames.Contains($Package)) { return $script:FriendlyNames[$Package] }
    $parts = @($Package -split '\.')
    $generic = @('speed','pro','app','apps','free','lite','plus','hd','new','tool','tools','booster','cleaner','clean','master','update','player','video','music','photo','file','files','manager','security','vpn','browser','launcher','home','theme','wallpaper')
    if ($parts.Count -ge 2) {
        $last = $parts[$parts.Count - 1]
        if ($generic -contains $last.ToLower()) { return ($parts[$parts.Count - 2] + ' ' + $last) }
        return $last
    }
    return $Package
}

# ---------------------------------------------------------------- حراسة الأوامر

function Test-ActionAllowed {
    param([string]$Package, [string]$Action, $Sets, $Handlers)
    if (-not $Package) { return [ordered]@{ allowed = $false; reason = 'مفيش اسم حزمة.' } }
    if ($script:ProtectedPackages -contains $Package) {
        return [ordered]@{ allowed = $false; reason = 'دي حزمة نظام أساسية. الأداة مش هتلمسها عشان الجهاز ميبوظش.' }
    }
    if (-not $Handlers) { $Handlers = @(Get-HomeHandlers) }
    $handlers = @($Handlers)
    if (-not $Sets) { $Sets = Get-PackageSets }
    $enabledHandlers = @()
    foreach ($h in $handlers) {
        if (-not ($Sets.disabled -contains $h.package)) { $enabledHandlers += $h.package }
    }
    $isHandler = ($handlers | Where-Object { $_.package -eq $Package })
    if ($isHandler -and ($enabledHandlers.Count -le 1)) {
        return [ordered]@{ allowed = $false; reason = 'ده اللانشر الشغال الوحيد على الجهاز. لو وقفته، الشاشة الرئيسية هتفضل فاضية. رجّع لانشر تاني الأول.' }
    }
    return [ordered]@{ allowed = $true; reason = '' }
}

function Get-AppList {
    param([switch]$Force)
    $ctx = Get-DeviceContext -Light -Force:$Force
    $sets = $ctx.sets
    $all = @()
    $all += @($sets.thirdParty)
    $all += @($sets.system)
    foreach ($k in $ctx.index.packages.Keys) { $all += [string]$k }
    $all = @($all | Where-Object { $_ } | Select-Object -Unique)

    $items = @()
    foreach ($p in $all) {
        $d = Build-Dossier -Package $p -Ctx $ctx
        $items += [ordered]@{
            package        = $d.package
            label          = $d.label
            isSystem       = $d.isSystem
            isTrusted      = $d.isTrusted
            enabled        = $d.enabled
            blocked        = $d.blocked
            installer      = $d.install.installer
            installerLabel = $d.install.installerLabel
            sideloaded     = $d.install.sideloaded
            overlay        = $d.perms.overlay
            accessibility  = $d.perms.accessibility
            deviceAdmin    = $d.perms.deviceAdmin
            notifListener  = $d.perms.notifListener
            isLauncher     = ($ctx.homePkg -eq $d.package)
            firstInstall   = $d.install.firstInstall
            installDays    = $d.install.daysSince
            daysAfterBuild = $d.install.daysAfterBuild
            targetSdk      = $d.install.targetSdk
            dataOnly       = $d.install.dataOnly
            kb             = $d.kb
            score          = $d.score
            level          = $d.level
            levelLabel     = $d.levelLabel
            suspicion      = [ordered]@{ level = $d.level; label = $d.levelLabel; score = $d.score }
            evidence       = @($d.evidence)
            signals        = @($d.signals)
            unknowns       = @($d.unknowns)
        }
    }

    $suspects = @()
    foreach ($s in (Get-SuspectRanking -Dossiers $items -Top 5)) {
        $suspects += [ordered]@{
            package = $s.package; label = $s.label; score = $s.score
            level = $s.level; levelLabel = $s.levelLabel; evidence = @($s.evidence)
        }
    }

    return [ordered]@{
        items         = $items
        suspects      = $suspects
        overlayMethod = $ctx.flags.overlayMethod
        partial       = [bool]$ctx.flags.overlayPartial
        source        = [string]$ctx.index.source
        readAt        = [string]$ctx.at
        buildDate     = [string]$ctx.buildDateText
        homePackage   = [string]$ctx.homePkg
        limits        = @($script:LimitsList)
        caps          = (Get-DeviceCaps)
        counts        = [ordered]@{
            total       = $items.Count
            third       = @($items | Where-Object { -not $_.isSystem }).Count
            disabled    = @($items | Where-Object { -not $_.enabled }).Count
            review      = @($items | Where-Object { $_.score -ge 40 }).Count
            strong      = @($items | Where-Object { $_.score -ge 65 }).Count
        }
    }
}

# ---------------------------------------------------------------- تنفيذ الأوامر

function Invoke-AppAction {
    param([string]$Package, [string]$Action, $Sets, $Handlers)
    $guard = Test-ActionAllowed -Package $Package -Action $Action -Sets $Sets -Handlers $Handlers
    if (-not $guard.allowed) {
        Add-Log ("مرفوض: " + $Package + " — " + $guard.reason) 'err'
        return [ordered]@{ package = $Package; action = $Action; ok = $false; message = $guard.reason }
    }
    $r = $null
    $okMsg = ''
    switch ($Action) {
        'freeze' {
            $d = Invoke-DisablePackage -Package $Package
            $r = [ordered]@{ ok = $d.ok; out = $d.out; err = '' }
            if ($d.ok -and $d.method -ne 'pm disable-user --user 0') { $okMsg = ('اتجمّد (بطريقة ' + $d.method + ')') }
            else { $okMsg = 'اتجمّد' }
            if (-not $d.ok) {
                $tried = @()
                foreach ($a in $d.attempts) { $tried += ($a.cmd + ' → ' + $a.out) }
                $r.err = ('الجهاز رفض كل الطرق: ' + ($tried -join ' | '))
            }
        }
        'unfreeze' {
            $en = Invoke-EnablePackage -Package $Package
            $r = [ordered]@{ ok = $en.ok; out = $en.out; err = '' }
            $okMsg = 'اتفك تجميده'
            if (-not $en.ok) { $r.err = $en.out }
        }
        'uninstall' {
            $r = Invoke-AdbShell -Command ("pm uninstall --user 0 " + $Package) -TimeoutSec 90
            $okMsg = 'اتشال للمستخدم الحالي (ينفع يترجع)'
        }
        'restore' {
            $r = Invoke-AdbShell -Command ("cmd package install-existing --user 0 " + $Package) -TimeoutSec 90
            if (-not ($r.ok -and ($r.out -match 'installed'))) {
                $r2 = Invoke-AdbShell -Command ("pm install-existing --user 0 " + $Package) -TimeoutSec 90
                if ($r2.ok -and ($r2.out -match 'installed')) { $r = $r2 }
            }
            $okMsg = 'رجّع التطبيق'
        }
        default {
            return [ordered]@{ package = $Package; action = $Action; ok = $false; message = 'أمر مش معروف.' }
        }
    }
    $out = ''
    if ($r.out) { $out = $r.out.Trim() }
    $err = ''
    if ($r.err) { $err = $r.err.Trim() }
    $success = $false
    if ($r.ok) {
        if ($out -match 'Success' -or $out -match 'new state' -or $out -match 'installed' -or $out -match 'enabled') { $success = $true }
        elseif ($out -match 'hidden state|unhidden|now hidden') { $success = $true }
        elseif ($out -eq '' -and $err -eq '') { $success = $true }
    }
    if ($success) {
        if ($Action -eq 'freeze' -and $Sets) {
            $Sets.disabled = @(@($Sets.disabled) + $Package)
        }
        if ($Action -eq 'unfreeze' -and $Sets) {
            $Sets.disabled = @($Sets.disabled | Where-Object { $_ -ne $Package })
        }
        Add-Log ($okMsg + ': ' + $Package) 'ok'
        if ($Action -eq 'uninstall') {
            $hist = @([ordered]@{
                package = $Package
                ts      = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
                label   = (Get-FriendlyLabel $Package)
                installer = ''
            }) + @($script:State['uninstallHistory'])
            if ($hist.Count -gt 200) { $hist = $hist[0..199] }
            $script:State['uninstallHistory'] = $hist
            Save-State
        }
    } else {
        $msg = $out
        if (-not $msg) { $msg = $err }
        if (-not $msg) { $msg = 'الأمر فشل.' }
        Add-Log ('فشل: ' + $Action + ' ' + $Package + ' — ' + $msg) 'err'
        return [ordered]@{ package = $Package; action = $Action; ok = $false; message = $msg }
    }
    return [ordered]@{ package = $Package; action = $Action; ok = $true; message = $out }
}

function Get-DeviceInfo {
    $serial = Get-SelectedSerial
    $info = [ordered]@{
        serial   = $serial
        model    = ''
        brand    = ''
        android  = ''
        sdk      = ''
        build    = ''
        connected = [bool]$serial
    }
    if (-not $serial) { return $info }
    $info.model   = Get-Prop 'ro.product.model'
    $info.brand   = Get-Prop 'ro.product.brand'
    $info.android = Get-Prop 'ro.build.version.release'
    $info.sdk     = Get-Prop 'ro.build.version.sdk'
    $info.build   = Get-Prop 'ro.build.display.id'
    return $info
}

# ---------------------------------------------------------------- شاشة الجهاز

function Invoke-AdbBinary {
    param([string[]]$Arguments = @(), [int]$TimeoutSec = 30)
    $res = [ordered]@{ ok = $false; bytes = $null; err = '' }
    if (-not $script:AdbPath) { $res.err = 'ADB_NOT_FOUND'; return $res }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $script:AdbPath
    $psi.Arguments = ConvertTo-ArgLine $Arguments
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $p = New-Object System.Diagnostics.Process
    $p.StartInfo = $psi
    try {
        [void]$p.Start()
        $ms = New-Object System.IO.MemoryStream
        $p.StandardOutput.BaseStream.CopyTo($ms)
        $errTask = $p.StandardError.ReadToEndAsync()
        if (-not $p.WaitForExit($TimeoutSec * 1000)) { try { $p.Kill() } catch { } }
        $res.bytes = $ms.ToArray()
        $res.err = [string]$errTask.Result
        $res.ok = ($res.bytes.Length -gt 100)
    } catch {
        $res.err = $_.Exception.Message
    } finally {
        try { $p.Dispose() } catch { }
    }
    return $res
}

function Get-ScreenPng {
    $serial = Get-SelectedSerial
    if (-not $serial) { return $null }
    $r = Invoke-AdbBinary -Arguments @('-s', $serial, 'exec-out', 'screencap', '-p') -TimeoutSec 25
    if ($r.ok -and $r.bytes.Length -gt 8 -and $r.bytes[0] -eq 0x89 -and $r.bytes[1] -eq 0x50) { return $r.bytes }
    $tmp = Join-Path $script:DataDir 'screen.png'
    $rm = Invoke-AdbShell -Command 'rm -f /sdcard/.androiddoctor.png' -TimeoutSec 15
    $cap = Invoke-AdbShell -Command 'screencap -p /sdcard/.androiddoctor.png' -TimeoutSec 30
    if (-not $cap.ok) { return $null }
    $pull = Invoke-Adb -Arguments @('-s', $serial, 'pull', '/sdcard/.androiddoctor.png', $tmp) -TimeoutSec 40
    if (-not $pull.ok) { return $null }
    $null = Invoke-AdbShell -Command 'rm -f /sdcard/.androiddoctor.png' -TimeoutSec 15
    if (Test-Path -LiteralPath $tmp) {
        $bytes = [System.IO.File]::ReadAllBytes($tmp)
        if ($bytes.Length -gt 8 -and $bytes[0] -eq 0x89) { return $bytes }
    }
    return $null
}

# ---------------------------------------------------------------- APK و النقل

function Get-ApkDir {
    $info = Get-DeviceInfo
    $name = 'device'
    if ($info.model) { $name = ($info.model -replace '[\\/:*?"<>|]', '_').Trim() }
    $dir = Join-Path (Join-Path $script:DataDir 'apk') $name
    if (-not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
    return $dir
}

function Get-ApkBackups {
    $root = Join-Path $script:DataDir 'apk'
    $out = @()
    if (-not (Test-Path -LiteralPath $root)) { return [ordered]@{ items = $out } }
    foreach ($f in (Get-ChildItem -LiteralPath $root -Recurse -File -Filter *.apk -ErrorAction SilentlyContinue)) {
        $out += [ordered]@{
            name    = $f.Name
            folder  = $f.Directory.Name
            path    = $f.FullName
            size    = [Math]::Round($f.Length / 1MB, 2)
            ts      = $f.LastWriteTime.ToString('yyyy-MM-dd HH:mm')
        }
    }
    return [ordered]@{ items = $out }
}

function Get-TransferDir {
    $dir = Join-Path $script:DataDir 'files'
    if (-not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
    return $dir
}

function Get-DeviceListing {
    param([string]$Path = '/sdcard')
    $p = $Path
    if (-not $p) { $p = '/sdcard' }
    $r = Invoke-AdbShell -Command ("ls -la " + $p) -TimeoutSec 30
    $items = @()
    if ($r.ok -and $r.out) {
        foreach ($line in ($r.out -split "`r?`n")) {
            $t = $line.Trim()
            if (-not $t) { continue }
            if ($t -match '^total\s') { continue }
            $m = [regex]::Match($t, '^([dl-])\S*\s+\d+\s+\S+\s+\S+\s+(\d+)\s+(\d{4}-\d{2}-\d{2}\s+\d{2}:\d{2}|\S+\s+\d+\s+\S+)\s+(.+)$')
            if ($m.Success) {
                $name = $m.Groups[4].Value.Trim()
                if ($name -eq '.' -or $name -eq '..') { continue }
                $isDir = ($m.Groups[1].Value -eq 'd')
                $full = $p
                if (-not $full.EndsWith('/')) { $full = $full + '/' }
                $items += [ordered]@{
                    name  = $name
                    dir   = $isDir
                    size  = [long]$m.Groups[2].Value
                    date  = $m.Groups[3].Value.Trim()
                    path  = $full + $name
                }
            }
        }
    }
    return [ordered]@{ path = $p; items = $items; error = $r.err; ok = $r.ok }
}

# ---------------------------------------------------------------- صيانة الهاتف

function Get-Maintenance {
    $res = [ordered]@{ battery = [ordered]@{}; storage = @(); memory = @(); uptime = ''; notes = @() }
    $b = Invoke-AdbShell -Command 'dumpsys battery' -TimeoutSec 25
    if ($b.ok -and $b.out) {
        foreach ($line in ($b.out -split "`r?`n")) {
            $t = $line.Trim()
            if ($t -match '^level:\s*(\d+)') { $res.battery['level'] = [int]$Matches[1] }
            if ($t -match '^health:\s*(\d+)') { $res.battery['health'] = [int]$Matches[1] }
            if ($t -match '^temperature:\s*(\d+)') { $res.battery['temperature'] = ([int]$Matches[1] / 10) }
            if ($t -match '^status:\s*(\d+)') { $res.battery['status'] = [int]$Matches[1] }
            if ($t -match '^voltage:\s*(\d+)') { $res.battery['voltage'] = [int]$Matches[1] }
        }
        if ($res.battery['health'] -ne $null) {
            if ($res.battery['health'] -eq 2) { $res.notes += 'حالة البطارية: كويسة' }
            elseif ($res.battery['health'] -ne 1) { $res.notes += 'حالة البطارية مش طبيعية (كود ' + $res.battery['health'] + ') — تستاهل فحص' }
        }
        if ($res.battery['temperature'] -ne $null -and $res.battery['temperature'] -ge 42) {
            $res.notes += ('حرارة البطارية عالية: ' + $res.battery['temperature'] + '°م')
        }
    }
    $df = Invoke-AdbShell -Command 'df -k /data /storage/emulated' -TimeoutSec 25
    if ($df.ok -and $df.out) {
        foreach ($line in ($df.out -split "`r?`n")) {
            $t = $line.Trim()
            if ($t -match '^(\S+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)%?\s+(\S+)') {
                $res.storage += [ordered]@{
                    mount = $Matches[6]
                    totalMb = [Math]::Round([long]$Matches[2] / 1024)
                    usedMb  = [Math]::Round([long]$Matches[3] / 1024)
                    freeMb  = [Math]::Round([long]$Matches[4] / 1024)
                    usedPct = [int]$Matches[5]
                }
            }
        }
    }
    $mem = Invoke-AdbShell -Command 'cat /proc/meminfo' -TimeoutSec 20
    if ($mem.ok -and $mem.out) {
        foreach ($line in ($mem.out -split "`r?`n")) {
            $t = $line.Trim()
            if ($t -match '^(MemTotal|MemFree|MemAvailable|SwapTotal|SwapFree):\s+(\d+)') {
                $res.memory += [ordered]@{ name = $Matches[1]; mb = [Math]::Round([long]$Matches[2] / 1024) }
            }
        }
    }
    $up = Invoke-AdbShell -Command 'uptime' -TimeoutSec 15
    if ($up.ok -and $up.out) { $res.uptime = $up.out.Trim() }
    return $res
}

# ---------------------------------------------------------------- التقرير

function ConvertTo-HtmlText {
    param($Value)
    if ($null -eq $Value) { return '' }
    $s = [string]$Value
    $s = $s -replace '&', '&amp;'
    $s = $s -replace '<', '&lt;'
    $s = $s -replace '>', '&gt;'
    $s = $s -replace '"', '&quot;'
    return $s
}

function Find-PrintBrowser {
    $cands = @()
    foreach ($n in @('msedge.exe', 'chrome.exe', 'google-chrome', 'chromium', 'chromium-browser', 'chrome', 'msedge')) {
        try {
            $c = Get-Command $n -ErrorAction SilentlyContinue
            if ($c -and $c.Source) { $cands += $c.Source }
        } catch { }
    }
    $roots = @()
    if ($env:ProgramFiles) { $roots += $env:ProgramFiles }
    if (${env:ProgramFiles(x86)}) { $roots += ${env:ProgramFiles(x86)} }
    if ($env:LOCALAPPDATA) { $roots += $env:LOCALAPPDATA }
    foreach ($r in $roots) {
        $cands += (Join-Path $r 'Microsoft\Edge\Application\msedge.exe')
        $cands += (Join-Path $r 'Google\Chrome\Application\chrome.exe')
    }
    foreach ($c in $cands) {
        try { if ($c -and (Test-Path -LiteralPath $c)) { return $c } } catch { }
    }
    return ''
}

# بيحول تقرير HTML لملف PDF عن طريق Edge/Chrome في وضع headless.
# نفس المسار اللي زرار الطباعة بيمشي فيه، بس من غير نافذة ومن غير رأس وتذييل.
function Convert-ReportToPdf {
    param([string]$Name)
    if (-not $Name -or $Name -notmatch '^[A-Za-z0-9\-_\.]+\.html$') {
        return [ordered]@{ ok = $false; error = 'اسم تقرير غير صالح.' }
    }
    $src = Join-Path $script:ReportsDir $Name
    if (-not (Test-Path -LiteralPath $src)) {
        return [ordered]@{ ok = $false; error = 'ملف التقرير مش موجود.' }
    }
    $browser = Find-PrintBrowser
    if (-not $browser) {
        return [ordered]@{ ok = $false; error = 'مفيش Edge ولا Chrome على الجهاز، فمش قادر أولد PDF من غير نافذة الطباعة.' }
    }
    $pdfName = [System.IO.Path]::GetFileNameWithoutExtension($Name) + '.pdf'
    $pdfFull = Join-Path $script:ReportsDir $pdfName
    if (Test-Path -LiteralPath $pdfFull) { try { Remove-Item -LiteralPath $pdfFull -Force } catch { } }
    $profile = Join-Path $script:DataDir ('print-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    # بنفتح الملف نفسه بـ file:// مش عن طريق السيرفر: السيرفر بيشتغل في Thread واحد،
    # فلو استنى المتصفح يخلص والمتصفح مستني السيرفر يرد، الاتنين يقفوا على بعض.
    $fwd = $src -replace '\\', '/'
    if ($fwd -notmatch '^/') { $fwd = '/' + $fwd }
    $url = 'file://' + $fwd

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $browser
    $psi.Arguments = ConvertTo-ArgLine @(
        '--headless=new', '--disable-gpu', '--no-first-run', '--no-default-browser-check',
        ('--user-data-dir=' + $profile), '--no-pdf-header-footer',
        ('--print-to-pdf=' + $pdfFull), $url
    )
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $ok = $false
    $dbg = ''
    try {
        $proc = New-Object System.Diagnostics.Process
        $proc.StartInfo = $psi
        [void]$proc.Start()
        $outTask = $proc.StandardOutput.ReadToEndAsync()
        $errTask = $proc.StandardError.ReadToEndAsync()
        if (-not $proc.WaitForExit(45000)) { try { $proc.Kill() } catch { } }
        else { $proc.WaitForExit() }
        $code = -1
        try { $code = $proc.ExitCode } catch { }
        try { $proc.Dispose() } catch { }
        $dbg = ('exit=' + $code + ' out=' + ([string]$outTask.Result) + ' err=' + ([string]$errTask.Result))
        if (Test-Path -LiteralPath $pdfFull) {
            $len = (Get-Item -LiteralPath $pdfFull).Length
            if ($len -gt 4000) { $ok = $true }
        }
    } catch {
        return [ordered]@{ ok = $false; error = ('فشل توليد PDF: ' + $_.Exception.Message) }
    } finally {
        try { if (Test-Path -LiteralPath $profile) { Remove-Item -LiteralPath $profile -Recurse -Force -ErrorAction SilentlyContinue } } catch { }
    }
    if (-not $ok) {
        Add-Log ('PDF فشل — ' + (Protect-Text $dbg 300)) 'err'
        return [ordered]@{ ok = $false; error = 'المتصفح مطلّعش ملف PDF. جرّب زرار الطباعة واختار Save as PDF.' }
    }
    Add-Log ('اتولد PDF للتقرير: ' + $pdfFull) 'ok'
    return [ordered]@{ ok = $true; file = $pdfName; path = $pdfFull; url = ('/reports/' + $pdfName) }
}

function Build-ReportHtml {
    param($Payload, [string]$FileName = 'report.html')
    $now = (Get-Date).ToString('yyyy-MM-dd HH:mm')
    $dev = $Payload.device
    $lau = $Payload.launcher
    $scan = @()
    if ($Payload.scan) { $scan = @($Payload.scan) }
    $acts = @()
    if ($Payload.actions) { $acts = @($Payload.actions) }
    $suspects = @()
    if ($Payload.suspects) { $suspects = @($Payload.suspects) }
    $ai = @()
    if ($Payload.ai) { $ai = @($Payload.ai) }
    $caps = @()
    if ($Payload.captures) { $caps = @($Payload.captures) }
    $limits = @($script:LimitsList)

    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8">')
    [void]$sb.AppendLine('<title>تقرير فحص الجهاز - طبيب الأندرويد</title>')
    [void]$sb.AppendLine('<style>')
    [void]$sb.AppendLine('body{font-family:"Segoe UI",Tahoma,Arial,sans-serif;background:#f6f7f9;color:#1c2530;margin:0;padding:28px;line-height:1.7}')
    [void]$sb.AppendLine('.wrap{max-width:1040px;margin:0 auto;background:#fff;border:1px solid #e2e6ea;border-radius:14px;padding:26px 30px}')
    [void]$sb.AppendLine('h1{font-size:22px;margin:0 0 4px}h2{font-size:17px;margin:26px 0 10px;border-bottom:2px solid #0f766e;padding-bottom:6px;display:inline-block}')
    [void]$sb.AppendLine('h3{font-size:14px;margin:16px 0 6px}')
    [void]$sb.AppendLine('.meta{color:#5b6b7c;font-size:13px}')
    [void]$sb.AppendLine('table{width:100%;border-collapse:collapse;font-size:13px;margin-top:8px}')
    [void]$sb.AppendLine('th,td{border:1px solid #e2e6ea;padding:7px 9px;text-align:right;vertical-align:top}')
    [void]$sb.AppendLine('th{background:#eef2f5;font-weight:600}')
    [void]$sb.AppendLine('.ltr{direction:ltr;unicode-bidi:embed;text-align:left;font-family:Consolas,monospace;font-size:12px}')
    [void]$sb.AppendLine('.tag{display:inline-block;padding:1px 8px;border-radius:20px;font-size:11px;font-weight:600}')
    [void]$sb.AppendLine('.t-ok{background:#e6f4ef;color:#0f766e}.t-warn{background:#fdf1dc;color:#a2630a}.t-bad{background:#fde8e6;color:#a82a1d}.t-neutral{background:#eef2f5;color:#43536a}.t-ai{background:#eef0fd;color:#3b3f9e}')
    [void]$sb.AppendLine('ul{margin:4px 0;padding-right:18px}li{font-size:13px}')
    [void]$sb.AppendLine('.note{background:#f6f7f9;border-right:3px solid #0f766e;padding:8px 12px;font-size:13px;border-radius:6px;margin:8px 0}')
    [void]$sb.AppendLine('.ai{border:1px dashed #3b3f9e;border-radius:8px;padding:10px 12px;margin:10px 0;background:#fbfbff}')
    [void]$sb.AppendLine('.toolbar{position:sticky;top:0;z-index:9;display:flex;gap:10px;align-items:center;flex-wrap:wrap;background:#0f1b26;color:#eaf1f7;padding:10px 16px;border-radius:0 0 10px 10px;margin:-28px -30px 18px;box-shadow:0 4px 14px rgba(9,20,32,.18)}')
    [void]$sb.AppendLine('.toolbar .tbtn{background:#0f766e;color:#fff;border:none;border-radius:8px;padding:8px 16px;font-size:13.5px;font-weight:700;cursor:pointer;font-family:inherit}')
    [void]$sb.AppendLine('.toolbar .tbtn.alt{background:#1d3348;border:1px solid #2c4a63}')
    [void]$sb.AppendLine('.toolbar .tbtn:hover{filter:brightness(1.08)}')
    [void]$sb.AppendLine('.toolbar .thint{font-size:11.5px;color:#9fb6cc;line-height:1.6}')
    [void]$sb.AppendLine('@media print{')
    [void]$sb.AppendLine('  @page{size:A4;margin:14mm 12mm}')
    [void]$sb.AppendLine('  html,body{background:#fff !important;color:#111 !important;padding:0 !important;margin:0 !important;font-size:10.5pt}')
    [void]$sb.AppendLine('  .toolbar,.noprint{display:none !important}')
    [void]$sb.AppendLine('  .wrap{max-width:none !important;margin:0 !important;padding:0 !important;border:none !important;border-radius:0 !important;box-shadow:none !important}')
    [void]$sb.AppendLine('  h1{font-size:17pt;margin:0 0 2mm} h2{font-size:12.5pt;margin:6mm 0 2mm;page-break-after:avoid;display:block}')
    [void]$sb.AppendLine('  h3{font-size:10.5pt;page-break-after:avoid}')
    [void]$sb.AppendLine('  p,li{orphans:3;widows:3}')
    [void]$sb.AppendLine('  table{width:100% !important;table-layout:auto !important;font-size:8.6pt;page-break-inside:auto}')
    [void]$sb.AppendLine('  thead{display:table-header-group} tfoot{display:table-footer-group}')
    [void]$sb.AppendLine('  tr,.ai,.note,.tag{page-break-inside:avoid}')
    [void]$sb.AppendLine('  th,td{padding:3px 5px;border:1px solid #b9c3cc !important}')
    [void]$sb.AppendLine('  th{white-space:nowrap}')
    [void]$sb.AppendLine('  th{background:#eef2f5 !important;color:#111 !important}')
    [void]$sb.AppendLine('  .ltr{word-break:normal;overflow-wrap:anywhere;font-size:8pt}')
    [void]$sb.AppendLine('  th:last-child,td:last-child{min-width:16mm}')
    [void]$sb.AppendLine('  .tag{border:1px solid #8a97a3 !important;font-size:8pt}')
    [void]$sb.AppendLine('  .note,.ai{background:#f7f9fa !important;border-color:#8a97a3 !important}')
    [void]$sb.AppendLine('  .pagebreak{page-break-before:always}')
    [void]$sb.AppendLine('  a{color:inherit !important;text-decoration:none}')
    [void]$sb.AppendLine('  *{-webkit-print-color-adjust:exact;print-color-adjust:exact}')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('</style></head><body><div class="wrap">')
    [void]$sb.AppendLine('<div class="toolbar noprint">')
    [void]$sb.AppendLine('<button class="tbtn" id="pdfBtn">تنزيل PDF</button>')
    [void]$sb.AppendLine('<a class="tbtn alt" style="text-decoration:none;display:inline-block" href="/reports/' + (ConvertTo-HtmlText $FileName) + '" download="' + (ConvertTo-HtmlText $FileName) + '">تنزيل HTML</a>')
    [void]$sb.AppendLine('<span class="thint" id="pdfHint">«تنزيل PDF» بيعمل ملف PDF نضيف من غير تاريخ ولا رابط. لو مطلعتش نافذة الطباعة، اختار <b>Save as PDF</b> وشيل علامة <b>Headers and footers</b>. و«تنزيل HTML» بينزّل التقرير نفسه وينفع تبعته لحد.</span>')
    [void]$sb.AppendLine('</div>')
    [void]$sb.AppendLine('<script>')
    [void]$sb.AppendLine('var REPORT_FILE = ' + (ConvertTo-Json $FileName) + ';')
    [void]$sb.AppendLine('function dlPdf(){')
    [void]$sb.AppendLine('  var b=document.getElementById("pdfBtn"), h=document.getElementById("pdfHint");')
    [void]$sb.AppendLine('  var old=b.textContent; b.disabled=true; b.textContent="بيتولد...";')
    [void]$sb.AppendLine('  fetch("/api/report/pdf",{method:"POST",headers:{"Content-Type":"application/json","X-AndroidDoctor":"1"},body:JSON.stringify({file:REPORT_FILE})})')
    [void]$sb.AppendLine('    .then(function(r){return r.json();})')
    [void]$sb.AppendLine('    .then(function(d){')
    [void]$sb.AppendLine('      b.disabled=false; b.textContent=old;')
    [void]$sb.AppendLine('      if(d && d.ok && d.url){ window.location.href=d.url; return; }')
    [void]$sb.AppendLine('      h.innerHTML=(d && d.error ? d.error+"<br>" : "")+"بنفتح نافذة الطباعة: اختار Save as PDF وشيل علامة Headers and footers.";')
    [void]$sb.AppendLine('      window.print();')
    [void]$sb.AppendLine('    })')
    [void]$sb.AppendLine('    .catch(function(){ b.disabled=false; b.textContent=old; window.print(); });')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('document.getElementById("pdfBtn").addEventListener("click",dlPdf);')
    [void]$sb.AppendLine('</script>')
    [void]$sb.AppendLine('<h1>تقرير فحص الجهاز</h1>')
    $devLine = ''
    if ($dev) {
        $bits = @()
        if ($dev.brand) { $bits += [string]$dev.brand }
        if ($dev.model) { $bits += [string]$dev.model }
        if ($dev.android) { $bits += ('أندرويد ' + [string]$dev.android) }
        if ($dev.sdk) { $bits += ('API ' + [string]$dev.sdk) }
        if ($bits.Count -gt 0) { $devLine = ($bits -join ' — ') + ' — ' }
    }
    [void]$sb.AppendLine('<div class="meta">' + (ConvertTo-HtmlText $devLine) + 'تقرير اتولد ' + $now + ' — طبيب الأندرويد ' + (ConvertTo-HtmlText $script:Version) + '</div>')

    [void]$sb.AppendLine('<h2>الجهاز</h2><table>')
    [void]$sb.AppendLine('<tr><th style="width:150px">الموديل</th><td>' + (ConvertTo-HtmlText $dev.model) + '</td></tr>')
    [void]$sb.AppendLine('<tr><th>الماركة</th><td>' + (ConvertTo-HtmlText $dev.brand) + '</td></tr>')
    [void]$sb.AppendLine('<tr><th>أندرويد</th><td>' + (ConvertTo-HtmlText $dev.android) + ' (API ' + (ConvertTo-HtmlText $dev.sdk) + ')</td></tr>')
    [void]$sb.AppendLine('<tr><th>السيريال</th><td class="ltr">' + (ConvertTo-HtmlText $dev.serial) + '</td></tr>')
    [void]$sb.AppendLine('</table>')

    if ($lau) {
        [void]$sb.AppendLine('<h2>اللانشر</h2><table>')
        [void]$sb.AppendLine('<tr><th style="width:150px">الحكم</th><td>' + (ConvertTo-HtmlText $lau.verdict.title) + '</td></tr>')
        [void]$sb.AppendLine('<tr><th>التفاصيل</th><td>' + (ConvertTo-HtmlText $lau.verdict.detail) + '</td></tr>')
        if ($lau.current) {
            [void]$sb.AppendLine('<tr><th>اللانشر الحالي</th><td class="ltr">' + (ConvertTo-HtmlText $lau.current.package) + ' / ' + (ConvertTo-HtmlText $lau.current.activity) + '</td></tr>')
        }
        if ($lau.stock) {
            [void]$sb.AppendLine('<tr><th>لانشر النظام</th><td class="ltr">' + (ConvertTo-HtmlText $lau.stock.package) + '</td></tr>')
        }
        [void]$sb.AppendLine('</table>')
    }

    if ($suspects.Count -gt 0) {
        [void]$sb.AppendLine('<h2 class="pagebreak">أقوى المرشحين (من قراءة حالة الجهاز)</h2>')
        [void]$sb.AppendLine('<table><tr><th>التطبيق</th><th>معرف الحزمة</th><th>الدرجة</th><th>الحكم</th><th>الأدلة</th></tr>')
        foreach ($s in $suspects) {
            $cls = 't-warn'
            if ([int]$s.score -ge 65) { $cls = 't-bad' }
            elseif ([int]$s.score -lt 22) { $cls = 't-neutral' }
            $ev = '<ul>'
            foreach ($e in @($s.evidence)) { $ev += '<li>' + (ConvertTo-HtmlText $e) + '</li>' }
            $ev += '</ul>'
            [void]$sb.AppendLine('<tr><td>' + (ConvertTo-HtmlText $s.label) + '</td><td class="ltr">' + (ConvertTo-HtmlText $s.package) + '</td><td class="ltr">' + (ConvertTo-HtmlText $s.score) + '</td><td><span class="tag ' + $cls + '">' + (ConvertTo-HtmlText $s.levelLabel) + '</span></td><td>' + $ev + '</td></tr>')
        }
        [void]$sb.AppendLine('</table>')
    }

    [void]$sb.AppendLine('<h2>نتيجة فحص الإعلانات</h2>')
    $sm = $null
    if ($Payload.PSObject.Properties['scanMeta']) { $sm = $Payload.scanMeta }
    if ($sm) {
        $line = 'نافذة الفحص: '
        if ($sm.started) { $line += 'بدأت ' + [string]$sm.started + ' — ' }
        if ($sm.durationSec) { $line += ('المدة ' + [string]$sm.durationSec + ' ثانية — ') }
        if ($sm.samples) { $line += ('اتاخدت ' + [string]$sm.samples + ' قراءة — ') }
        $line += ('ظهر ' + $scan.Count + ' تطبيق في مقدمة الشاشة.')
        [void]$sb.AppendLine('<div class="note">' + (ConvertTo-HtmlText $line) + '</div>')
        [void]$sb.AppendLine('<div class="note">الفحص ده بيسجل اللي ظهر في المقدمة وقت الفحص بس. لو المدة كانت قصيرة أو انت مش بتستخدم الجهاز، الجدول الفاضي أو القصير مش معناه إن مفيش إعلانات — سيب الفحص شغال وانت بتعمل نفس اللي بيجيب الإعلان.</div>')
    }
    if ($scan.Count -eq 0) {
        [void]$sb.AppendLine('<p class="meta">مفيش فحص مسجل.</p>')
    } else {
        [void]$sb.AppendLine('<table><tr><th>التطبيق</th><th>معرف الحزمة</th><th>الاشتباه</th><th>الأدلة</th><th>آخر ظهور</th></tr>')
        foreach ($row in $scan) {
            $cls = 't-neutral'
            $lvl = ''
            if ($row.suspicion) { $lvl = [string]$row.suspicion.level }
            if ($lvl -eq 'strong') { $cls = 't-bad' }
            elseif ($lvl -eq 'review') { $cls = 't-bad' }
            elseif ($lvl -eq 'watch') { $cls = 't-warn' }
            elseif ($lvl -eq 'low') { $cls = 't-ok' }
            $ev = ''
            if ($row.evidence) {
                $ev = '<ul>'
                foreach ($e in @($row.evidence)) { $ev += '<li>' + (ConvertTo-HtmlText $e) + '</li>' }
                $ev += '</ul>'
            }
            $sl = ''
            if ($row.suspicion) { $sl = [string]$row.suspicion.label }
            [void]$sb.AppendLine('<tr><td>' + (ConvertTo-HtmlText $row.label) + '</td><td class="ltr">' + (ConvertTo-HtmlText $row.package) + '</td><td><span class="tag ' + $cls + '">' + (ConvertTo-HtmlText $sl) + '</span></td><td>' + $ev + '</td><td class="ltr">' + (ConvertTo-HtmlText $row.lastSeen) + '</td></tr>')
        }
        [void]$sb.AppendLine('</table>')
    }

    if ($caps.Count -gt 0) {
        [void]$sb.AppendLine('<h2 class="pagebreak">إعلانات اتلقطت وقت ما كانت على الشاشة</h2>')
        [void]$sb.AppendLine('<div class="note">دي أقوى حاجة في التقرير: انت ضغطت «التقاط» والتطبيق اللي كان على الشاشة وقتها هو اللي اتسجل.</div>')
        [void]$sb.AppendLine('<table><tr><th>الوقت</th><th>التطبيق</th><th>معرف الحزمة</th><th>النشاط</th></tr>')
        foreach ($c in $caps) {
            [void]$sb.AppendLine('<tr><td class="ltr">' + (ConvertTo-HtmlText $c.ts) + '</td><td>' + (ConvertTo-HtmlText $c.label) + '</td><td class="ltr">' + (ConvertTo-HtmlText $c.package) + '</td><td class="ltr">' + (ConvertTo-HtmlText $c.activity) + '</td></tr>')
        }
        [void]$sb.AppendLine('</table>')
    }

    if ($ai.Count -gt 0) {
        [void]$sb.AppendLine('<h2 class="pagebreak">فحص AI</h2>')
        [void]$sb.AppendLine('<div class="note"><strong>رأي موديل، مش دليل.</strong> الأداة بعتت ملف الأدلة (أسماء حزم وصلاحيات وأرقام) لموديل لغوي، والموديل رجّع الحكم ده. الموديل مش بيشوف الجهاز ولا بيقرا بياناتك، وممكن يغلط. الحكم النهائي ليك.</div>')
        foreach ($a in $ai) {
            [void]$sb.AppendLine('<div class="ai">')
            [void]$sb.AppendLine('<div><strong>' + (ConvertTo-HtmlText $a.label) + '</strong> <span class="ltr">' + (ConvertTo-HtmlText $a.package) + '</span> — <span class="tag t-ai">' + (ConvertTo-HtmlText $a.verdict) + '</span> <span class="meta">(' + (ConvertTo-HtmlText $a.provider) + ' / ' + (ConvertTo-HtmlText $a.model) + ' — ' + (ConvertTo-HtmlText $a.ts) + ')</span></div>')
            if ($a.reasons) {
                [void]$sb.AppendLine('<ul>')
                foreach ($r in @($a.reasons)) { [void]$sb.AppendLine('<li>' + (ConvertTo-HtmlText $r) + '</li>') }
                [void]$sb.AppendLine('</ul>')
            }
            if ($a.action) { [void]$sb.AppendLine('<div class="meta">الخطوة المقترحة: ' + (ConvertTo-HtmlText $a.action) + '</div>') }
            if ($a.whatWouldChange) { [void]$sb.AppendLine('<div class="meta">اللي هيغيّر الحكم: ' + (ConvertTo-HtmlText $a.whatWouldChange) + '</div>') }
            [void]$sb.AppendLine('</div>')
        }
    }

    if ($acts.Count -gt 0) {
        [void]$sb.AppendLine('<h2>العمليات اللي اتعملت</h2><table><tr><th>الوقت</th><th>النتيجة</th><th>الوصف</th></tr>')
        foreach ($a in $acts) {
            $cls = 't-ok'
            if ($a.kind -eq 'err') { $cls = 't-bad' }
            if ($a.kind -eq 'warn') { $cls = 't-warn' }
            [void]$sb.AppendLine('<tr><td class="ltr">' + (ConvertTo-HtmlText $a.ts) + '</td><td><span class="tag ' + $cls + '">' + (ConvertTo-HtmlText $a.kind) + '</span></td><td>' + (ConvertTo-HtmlText $a.text) + '</td></tr>')
        }
        [void]$sb.AppendLine('</table>')
    }

    if ($Payload.notes) {
        [void]$sb.AppendLine('<h2>ملاحظات</h2><p>' + (ConvertTo-HtmlText $Payload.notes) + '</p>')
    }

    [void]$sb.AppendLine('<h2>قاعدة معرفة الحزم</h2>')
    [void]$sb.AppendLine('<div class="note">الأداة معاها قاعدة معرفة مبدئية لحزم الشركات المصنعة (شاومي، تكنو/إنفينكس، ريلمي، سامسونج، هواوي): الحزمة بتعمل إيه، وهل تعطيلها آمن. البنود اللي مش متأكدة معلّمة «غير متأكد» ولازم تتراجع قبل أي تعطيل.</div>')
    [void]$sb.AppendLine('<h2>إيه اللي الأداة مش شايفاه</h2>')
    [void]$sb.AppendLine('<div class="note">الفحص ده بيقرا حالة الجهاز من بره بـADB من غير روت. يعني في حاجات مش ممكن يشوفها، ومهما كانت النتيجة نضيفة مش معناها ضمان.</div><ul>')
    foreach ($l in $limits) { [void]$sb.AppendLine('<li>' + (ConvertTo-HtmlText $l) + '</li>') }
    [void]$sb.AppendLine('</ul>')
    [void]$sb.AppendLine('<div class="meta">ملحوظة: مفتاح فحص AI مش مكتوب في التقرير ولا في أي سجل — بيتحفظ في ملف إعدادات محلي على الكمبيوتر بس.</div>')
    [void]$sb.AppendLine('</div></body></html>')
    return $sb.ToString()
}

# ---------------------------------------------------------------- HTTP

function Send-Bytes {
    param($Ctx, [byte[]]$Bytes, [string]$ContentType = 'application/octet-stream', [int]$Status = 200)
    try {
        $res = $Ctx.Response
        $res.StatusCode = $Status
        $res.ContentType = $ContentType
        $res.Headers.Add('Cache-Control', 'no-store, no-cache, must-revalidate')
        $res.ContentLength64 = $Bytes.Length
        $res.OutputStream.Write($Bytes, 0, $Bytes.Length)
        $res.OutputStream.Close()
    } catch { }
}

function Send-Json {
    param($Ctx, $Obj, [int]$Status = 200)
    $json = ''
    try { $json = $Obj | ConvertTo-Json -Depth 10 -Compress } catch { $json = '{"ok":false,"error":"json error"}' }
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
    Send-Bytes -Ctx $Ctx -Bytes $bytes -ContentType 'application/json; charset=utf-8' -Status $Status
}

function Send-Text {
    param($Ctx, [string]$Text, [string]$ContentType = 'text/plain; charset=utf-8', [int]$Status = 200)
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($Text)
    Send-Bytes -Ctx $Ctx -Bytes $bytes -ContentType $ContentType -Status $Status
}

function Send-LocalFile {
    param($Ctx, [string]$Path, [string]$ContentType)
    if (-not (Test-Path -LiteralPath $Path)) { Send-Text $Ctx 'Not found' 'text/plain; charset=utf-8' 404; return }
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    Send-Bytes -Ctx $Ctx -Bytes $bytes -ContentType $ContentType
}

function Read-JsonBody {
    param($Ctx)
    try {
        $reader = New-Object System.IO.StreamReader($Ctx.Request.InputStream, [System.Text.Encoding]::UTF8)
        $body = $reader.ReadToEnd()
        $reader.Close()
        if (-not $body -or -not $body.Trim()) { return [ordered]@{} }
        return ($body | ConvertFrom-Json)
    } catch {
        return [ordered]@{}
    }
}

function Test-LocalRequest {
    param($Ctx)
    try {
        $ep = $Ctx.Request.RemoteEndPoint
        if ($ep -and -not [System.Net.IPAddress]::IsLoopback($ep.Address)) { return $false }
    } catch { }
    try {
        $origin = $Ctx.Request.Headers['Origin']
        if ($origin -and $origin -notmatch '^http://(localhost|127\.0\.0\.1)(:\d+)?$') { return $false }
    } catch { }
    return $true
}

function Get-ContentType {
    param([string]$Path)
    $ext = [System.IO.Path]::GetExtension($Path).ToLower()
    if ($ext -eq '.html' -or $ext -eq '.htm') { return 'text/html; charset=utf-8' }
    if ($ext -eq '.js') { return 'application/javascript; charset=utf-8' }
    if ($ext -eq '.css') { return 'text/css; charset=utf-8' }
    if ($ext -eq '.json') { return 'application/json; charset=utf-8' }
    if ($ext -eq '.png') { return 'image/png' }
    if ($ext -eq '.pdf') { return 'application/pdf' }
    if ($ext -eq '.svg') { return 'image/svg+xml' }
    if ($ext -eq '.ico') { return 'image/x-icon' }
    return 'application/octet-stream'
}

# ---------------------------------------------------------------- النقل بين جهازين

function Get-XferDir {
    $dir = Join-Path $script:DataDir 'xfer'
    if (-not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
    return $dir
}

function Get-XferCatDefs {
    return [ordered]@{
        dcim      = [ordered]@{ label = 'الصور وفيديو الكاميرا'; note = '/sdcard/DCIM' }
        pictures  = [ordered]@{ label = 'ألبومات الصور'; note = '/sdcard/Pictures' }
        movies    = [ordered]@{ label = 'فيديوهات محفوظة'; note = '/sdcard/Movies' }
        music     = [ordered]@{ label = 'الصوتيات'; note = '/sdcard/Music' }
        documents = [ordered]@{ label = 'المستندات'; note = '/sdcard/Documents' }
        download  = [ordered]@{ label = 'التنزيلات'; note = '/sdcard/Download' }
        whatsapp  = [ordered]@{ label = 'وسائط واتساب'; note = '/sdcard/Android/media/com.whatsapp/WhatsApp/Media'; hint = 'الصور والفيديو والصوت اللي في محادثات واتساب (والمسار القديم لو موجود). المحادثات نفسها مش هنا — بتتنسخ من جوه واتساب.' }
        viber     = [ordered]@{ label = 'وسائط فايبر'; note = '/sdcard/Android/media/com.viber.voip'; hint = 'صور وفيديو وصوت فايبر. المحادثات مش هنا — بتتنسخ من جوه فايبر.' }
        apk       = [ordered]@{ label = 'ملفات تثبيت التطبيقات (APK)'; note = 'من التطبيقات المثبتة' }
    }
}

function Get-XferDeviceInfo {
    param([string]$Serial)
    $info = [ordered]@{ serial = $Serial; model = ''; brand = ''; android = ''; sdk = ''; freeBytes = [long]0; totalBytes = [long]0; ok = $false }
    $r = Invoke-Adb -Arguments @('-s', $Serial, 'shell', 'getprop ro.product.model; getprop ro.product.brand; getprop ro.build.version.release; getprop ro.build.version.sdk') -TimeoutSec 20
    if ($r.ok -and $r.out) {
        $lines = @($r.out -split "`r?`n" | Where-Object { $_.Trim() })
        if ($lines.Count -ge 1) { $info.model = $lines[0].Trim() }
        if ($lines.Count -ge 2) { $info.brand = $lines[1].Trim() }
        if ($lines.Count -ge 3) { $info.android = $lines[2].Trim() }
        if ($lines.Count -ge 4) { $info.sdk = $lines[3].Trim() }
        $info.ok = [bool]$info.model
    }
    $df = Invoke-Adb -Arguments @('-s', $Serial, 'shell', 'df -k /sdcard') -TimeoutSec 20
    if ($df.ok -and $df.out) {
        foreach ($line in ($df.out -split "`r?`n")) {
            $m = [regex]::Match($line, '^\S+\s+(\d+)\s+\d+\s+(\d+)\s+\d+%')
            if ($m.Success) {
                $info.totalBytes = [long]$m.Groups[1].Value * 1024
                $info.freeBytes = [long]$m.Groups[2].Value * 1024
                break
            }
        }
    }
    return $info
}

function Get-XferPid {
    $f = Join-Path (Get-XferDir) 'pid.txt'
    if (-not (Test-Path -LiteralPath $f)) { return 0 }
    try { return [int](([System.IO.File]::ReadAllText($f)).Trim()) } catch { return 0 }
}

function Test-XferRunning {
    # قفل الملف بيتقفل طول ما المحرك شغال، وبيتحرر لو العملية ماتت أو اتقفلت.
    # مش بنعتمد على رقم العملية لوحده: الرقم بيتعاد استخدامه في ويندوز.
    $lock = Join-Path (Get-XferDir) 'run.lock'
    if (-not (Test-Path -LiteralPath $lock)) { return $false }
    try {
        $fs = [System.IO.File]::Open($lock, [System.IO.FileMode]::OpenOrCreate, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
        $fs.Close()
        $fs.Dispose()
        return $false
    } catch {
        return $true
    }
}

function Get-XferScanPid {
    $f = Join-Path (Get-XferDir) 'scan-pid.txt'
    if (-not (Test-Path -LiteralPath $f)) { return 0 }
    try { return [int](([System.IO.File]::ReadAllText($f)).Trim()) } catch { return 0 }
}

function Test-XferScanRunning {
    $id = Get-XferScanPid
    if (-not $id) { return $false }
    try { $null = Get-Process -Id $id -ErrorAction Stop; return $true } catch { return $false }
}

function Get-XferScanState {
    $f = Join-Path (Get-XferDir) 'scan.json'
    if (-not (Test-Path -LiteralPath $f)) { return $null }
    try {
        $raw = [System.IO.File]::ReadAllText($f, [System.Text.Encoding]::UTF8)
        if (-not $raw -or -not $raw.Trim()) { return $null }
        return ($raw | ConvertFrom-Json)
    } catch { return $null }
}

function Get-XferLogTail {
    $dir = Get-XferDir
    $parts = @()
    foreach ($n in @('engine.err.log', 'engine.out.log')) {
        $f = Join-Path $dir $n
        if (Test-Path -LiteralPath $f) {
            try {
                $txt = [System.IO.File]::ReadAllText($f, [System.Text.Encoding]::UTF8)
                if ($txt -and $txt.Trim()) {
                    $lines = @($txt -split "`r?`n" | Where-Object { $_.Trim() })
                    $last = @($lines | Select-Object -Last 6)
                    $parts += ($last -join ' / ')
                }
            } catch { }
        }
    }
    $out = ($parts -join ' / ')
    if ($out.Length -gt 600) { $out = $out.Substring($out.Length - 600) }
    return $out
}

function Get-XferState {
    $f = Join-Path (Get-XferDir) 'state.json'
    $empty = [ordered]@{ ok = $true; running = $false; phase = 'idle'; percent = 0; message = ''; categories = @(); log = @(); destRoot = ''; error = '' }
    if (-not (Test-Path -LiteralPath $f)) { return $empty }
    try {
        $raw = [System.IO.File]::ReadAllText($f, [System.Text.Encoding]::UTF8)
        if (-not $raw -or -not $raw.Trim()) { return $empty }
        return ($raw | ConvertFrom-Json)
    } catch { return $empty }
}

function Get-XferEngineArgs {
    param([string]$StatePath, [string]$Source, [string]$Dest, [string[]]$Categories, [string]$Mode, [string]$LocalDir = '')
    $engine = Join-Path $script:Root 'xfer.ps1'
    $args = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $engine + '"'),
              '-AdbPath', ('"' + $script:AdbPath + '"'),
              '-StatePath', ('"' + $StatePath + '"'),
              '-WorkRoot', ('"' + (Get-XferDir) + '"'),
              '-Mode', $Mode)
    if ($Categories -and @($Categories).Count -gt 0) { $args += @('-Categories', ($Categories -join ',')) }
    if ($Source) { $args += @('-Source', $Source) }
    if ($Dest) { $args += @('-Dest', $Dest) }
    if ($LocalDir) { $args += @('-LocalDir', ('"' + $LocalDir + '"')) }
    return $args
}

function Get-PsExe {
    try {
        $self = (Get-Process -Id $PID).Path
        if ($self -and (Test-Path -LiteralPath $self)) { return $self }
    } catch { }
    if ($PSHOME) {
        foreach ($n in @('powershell.exe', 'pwsh.exe', 'pwsh')) {
            $c = Join-Path $PSHOME $n
            if (Test-Path -LiteralPath $c) { return $c }
        }
    }
    return 'powershell.exe'
}

function Get-XferStartArgs {
    param([string[]]$ArgList)
    $h = @{ FilePath = (Get-PsExe); ArgumentList = $ArgList; PassThru = $true }
    if ($env:OS -eq 'Windows_NT') { $h['WindowStyle'] = 'Hidden' }
    return $h
}

function Start-XferScanRun {
    param([string]$Source, [string[]]$Categories)
    $dir = Get-XferDir
    $statePath = Join-Path $dir 'scan.json'
    if (Test-Path -LiteralPath $statePath) { Remove-Item -LiteralPath $statePath -Force -ErrorAction SilentlyContinue }
    $args = Get-XferEngineArgs -StatePath $statePath -Source $Source -Dest '' -Categories $Categories -Mode 'scan'
    try {
        $sa = Get-XferStartArgs -ArgList $args
        $sa['RedirectStandardOutput'] = (Join-Path $dir 'scan.out.log')
        $sa['RedirectStandardError'] = (Join-Path $dir 'scan.err.log')
        $p = Start-Process @sa
    } catch {
        return [ordered]@{ ok = $false; error = $_.Exception.Message }
    }
    if (-not $p) { return [ordered]@{ ok = $false; error = 'مش قادر أشغّل فحص الأحجام.' } }
    [System.IO.File]::WriteAllText((Join-Path $dir 'scan-pid.txt'), [string]$p.Id, (New-Object System.Text.UTF8Encoding($false)))
    return [ordered]@{ ok = $true; pid = $p.Id }
}

function Start-XferLocalRun {
    param([string]$Dest, [string]$LocalDir)
    $dir = Get-XferDir
    $statePath = Join-Path $dir 'state.json'
    if (Test-Path -LiteralPath $statePath) { Remove-Item -LiteralPath $statePath -Force -ErrorAction SilentlyContinue }
    $args = Get-XferEngineArgs -StatePath $statePath -Source '' -Dest $Dest -Categories @() -Mode 'pushlocal' -LocalDir $LocalDir
    $init = [ordered]@{
        ok = $true; running = $true; phase = 'starting'; percent = 0
        message = 'بيبدأ النسخ من الكمبيوتر...'
        startedAt = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'); finishedAt = ''
        source = ''; dest = $Dest; destRoot = ''; plannedBytes = 0
        categories = @(); log = @(); error = ''
    }
    try {
        [System.IO.File]::WriteAllText($statePath, ($init | ConvertTo-Json -Depth 6 -Compress), (New-Object System.Text.UTF8Encoding($false)))
    } catch { }
    try {
        $sa = Get-XferStartArgs -ArgList $args
        $sa['RedirectStandardOutput'] = (Join-Path $dir 'engine.out.log')
        $sa['RedirectStandardError'] = (Join-Path $dir 'engine.err.log')
        $p = Start-Process @sa
    } catch {
        return [ordered]@{ ok = $false; error = $_.Exception.Message }
    }
    if (-not $p) { return [ordered]@{ ok = $false; error = 'مش قادر أشغّل محرك النسخ.' } }
    [System.IO.File]::WriteAllText((Join-Path $dir 'pid.txt'), [string]$p.Id, (New-Object System.Text.UTF8Encoding($false)))
    return [ordered]@{ ok = $true; pid = $p.Id }
}

function Start-XferRun {
    param([string]$Source, [string]$Dest, [string[]]$Categories)
    $dir = Get-XferDir
    $statePath = Join-Path $dir 'state.json'
    if (Test-Path -LiteralPath $statePath) { Remove-Item -LiteralPath $statePath -Force -ErrorAction SilentlyContinue }
    $args = Get-XferEngineArgs -StatePath $statePath -Source $Source -Dest $Dest -Categories $Categories -Mode 'run'
    $init = [ordered]@{
        ok = $true; running = $true; phase = 'starting'; percent = 0
        message = 'بيبدأ محرك النقل...'
        startedAt = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'); finishedAt = ''
        source = $Source; dest = $Dest; destRoot = ''; plannedBytes = 0
        categories = @(); log = @(); error = ''
    }
    try {
        [System.IO.File]::WriteAllText($statePath, ($init | ConvertTo-Json -Depth 6 -Compress), (New-Object System.Text.UTF8Encoding($false)))
    } catch { }
    try {
        $sa = Get-XferStartArgs -ArgList $args
        $sa['RedirectStandardOutput'] = (Join-Path $dir 'engine.out.log')
        $sa['RedirectStandardError'] = (Join-Path $dir 'engine.err.log')
        $p = Start-Process @sa
    } catch {
        return [ordered]@{ ok = $false; error = $_.Exception.Message }
    }
    if (-not $p) { return [ordered]@{ ok = $false; error = 'مش قادر أشغّل محرك النقل.' } }
    [System.IO.File]::WriteAllText((Join-Path $dir 'pid.txt'), [string]$p.Id, (New-Object System.Text.UTF8Encoding($false)))
    return [ordered]@{ ok = $true; pid = $p.Id }
}

# ---------------------------------------------------------------- نوكس والوقت

$script:KnoxLabels = [ordered]@{
    'com.knox.vpn.proxyhandler'                     = 'Knox VPN'
    'com.samsung.android.knox.analytics.uploader'   = 'Knox Analytics'
    'com.samsung.android.knox.app.networkfilter'    = 'Knox Network Filter'
    'com.samsung.android.knox.attestation'          = 'Knox Attestation'
    'com.samsung.android.knox.container.core'       = 'Knox Container'
    'com.samsung.android.knox.er'                   = 'Knox ER'
    'com.samsung.android.knox.kpecore'              = 'Knox KPECore'
    'com.samsung.knox.securefolder'                 = 'Secure Folder'
    'com.sec.enterprise.knox.cloudmdm.smdms'        = 'Knox Cloud MDM'
    'com.samsung.android.knox.pushmanager'          = 'Knox Push'
    'com.samsung.android.knox.zt.service'           = 'Knox Zero Trust'
}

function Get-KnoxLabel {
    param([string]$Package)
    if ($script:KnoxLabels.Contains($Package)) { return $script:KnoxLabels[$Package] }
    return $Package
}

function Get-KnoxPackages {
    $out = @()
    $all = Invoke-AdbShell -Command 'pm list packages' -TimeoutSec 45
    if (-not $all.ok -or -not $all.out) { return $out }
    $disabled = @{}
    $d = Invoke-AdbShell -Command 'pm list packages -d' -TimeoutSec 30
    if ($d.ok -and $d.out) {
        foreach ($line in ($d.out -split "`r?`n")) {
            $t = $line.Trim()
            if ($t -match '^package:(.+)$') { $disabled[$Matches[1].Trim()] = $true }
        }
    }
    $blocked = @($script:State['knoxBlocked'])
    foreach ($line in ($all.out -split "`r?`n")) {
        $t = $line.Trim()
        if ($t -notmatch '^package:(.+)$') { continue }
        $pkg = $Matches[1].Trim()
        if ($pkg -notmatch 'knox|sec\.enterprise') { continue }
        $out += [ordered]@{
            package  = $pkg
            label    = (Get-KnoxLabel $pkg)
            disabled = [bool]$disabled[$pkg]
            byUs     = ($blocked -contains $pkg)
        }
    }
    return $out
}

function Invoke-KnoxApply {
    param([string]$Action)
    $block = ($Action -eq 'block')
    $pkgs = @(Get-KnoxPackages)
    $results = @()
    $stillBlocked = @()
    foreach ($k in $pkgs) {
        $pkg = [string]$k.package
        $done = $false
        $how = ''
        if ($block) {
            foreach ($cmd in @(('pm disable-user --user 0 ' + $pkg), ('pm disable --user 0 ' + $pkg), ('pm hide ' + $pkg))) {
                $r = Invoke-AdbShell -Command $cmd -TimeoutSec 45
                $txt = ($r.out + ' ' + $r.err)
                if ($r.ok -and $txt -notmatch 'Exception|Error|not allowed|Unknown') {
                    $done = $true
                    $how = ($cmd -split ' ')[0] + ' ' + ($cmd -split ' ')[1]
                    break
                }
            }
            if ($done) { $stillBlocked += $pkg }
        } else {
            foreach ($cmd in @(('pm enable ' + $pkg), ('pm unhide ' + $pkg), ('cmd package install-existing --user 0 ' + $pkg))) {
                $r = Invoke-AdbShell -Command $cmd -TimeoutSec 45
                $txt = ($r.out + ' ' + $r.err)
                if ($r.ok -and $txt -notmatch 'Exception|Unknown') {
                    $done = $true
                    $how = ($cmd -split ' ')[0] + ' ' + ($cmd -split ' ')[1]
                    break
                }
            }
        }
        $results += [ordered]@{ package = $pkg; label = [string]$k.label; ok = $done; how = $how }
    }
    $script:State['knoxBlocked'] = @($stillBlocked)
    if ($block) {
        Add-Log ('حظر باقات نوكس: ' + $stillBlocked.Count + ' من ' + $pkgs.Count + ' اتحظروا.') 'ok'
    } else {
        Add-Log ('إرجاع باقات نوكس: ' + @($results | Where-Object { $_.ok }).Count + ' من ' + $pkgs.Count + ' رجعوا.') 'ok'
    }
    Save-State
    return [ordered]@{ ok = $true; action = $Action; results = $results; blocked = @($stillBlocked) }
}

function Get-AutoTimeState {
    $res = [ordered]@{ auto = $false; zone = $false; readable = $false; raw = '' }
    $a = Invoke-AdbShell -Command 'settings get global auto_time' -TimeoutSec 20
    if ($a.ok -and $a.out) {
        $res.raw = $a.out.Trim()
        $res.readable = $true
        $res.auto = ($res.raw -eq '1')
    }
    $z = Invoke-AdbShell -Command 'settings get global auto_time_zone' -TimeoutSec 20
    if ($z.ok -and $z.out) { $res.zone = ($z.out.Trim() -eq '1') }
    return $res
}

# ---------------------------------------------------------------- الراوتر

function Handle-Api {
    param($Ctx, [string]$Path, [string]$Method)
    $req = $Ctx.Request
    $body = $null
    if ($Method -eq 'POST') {
        if ($req.Headers['X-AndroidDoctor'] -ne '1') {
            Send-Json $Ctx ([ordered]@{ ok = $false; error = 'طلب مرفوض: محتاج ترويسة الأداة.' }) 403
            return
        }
        $body = Read-JsonBody $Ctx
    }
    $q = $req.QueryString

    switch ($Path) {
        '/api/ping' {
            Send-Json $Ctx ([ordered]@{ ok = $true; version = $script:Version })
        }
        '/api/version' {
            Send-Json $Ctx ([ordered]@{ ok = $true; version = $script:Version })
        }
        '/api/status' {
            $ver = ''
            if ($script:AdbPath) {
                $r = Invoke-Adb -Arguments @('version') -TimeoutSec 10
                if ($r.out) {
                    $m = [regex]::Match($r.out, 'version\s+([0-9\.]+)')
                    if ($m.Success) { $ver = $m.Groups[1].Value }
                }
            }
            $devices = @(Get-Devices)
            $info = Get-DeviceInfo
            Send-Json $Ctx ([ordered]@{
                ok        = $true
                version   = $script:Version
                adbPath   = $script:AdbPath
                adbFound  = [bool]$script:AdbPath
                adbVersion = $ver
                devices   = $devices
                selected  = (Get-SelectedSerial)
                device    = $info
                blocklist = @($script:State['blocklist'])
                historyCount = @($script:State['uninstallHistory']).Count
                caps      = (Get-DeviceCaps)
            })
        }
        '/api/settings' {
            if ($body -and $body.PSObject.Properties['adbPath']) {
                $p = [string]$body.adbPath
                if ($p -and (Test-Path -LiteralPath $p)) {
                    $script:AdbPath = $p
                    $script:State['adbPath'] = $p
                    Add-Log ('مسار ADB: ' + (Split-Path -Leaf $p)) 'ok'
                } elseif ($p) {
                    Send-Json $Ctx ([ordered]@{ ok = $false; error = 'المسار ده مش موجود: ' + $p })
                    return
                }
            }
            if ($body -and $body.PSObject.Properties['selectedSerial']) {
                $script:State['selectedSerial'] = [string]$body.selectedSerial
            }
            Save-State
            Send-Json $Ctx ([ordered]@{ ok = $true; adbPath = $script:AdbPath; selected = (Get-SelectedSerial) })
        }
        '/api/detect-adb' {
            $found = Resolve-Adb
            if ($found) {
                $script:AdbPath = $found
                $script:State['adbPath'] = $found
                Save-State
                Add-Log ('اتلقى ADB في: ' + $found) 'ok'
                Send-Json $Ctx ([ordered]@{ ok = $true; adbPath = $found })
            } else {
                Add-Log 'مفيش ADB في الأماكن المعتادة.' 'warn'
                Send-Json $Ctx ([ordered]@{ ok = $false; adbPath = ''; error = 'مش لاقي adb.exe. نزّل platform-tools وحط فولدر platform-tools جوه فولدر الأداة، أو اكتب المسار يدوي.' })
            }
        }
        '/api/device/connect' {
            $addr = ''
            if ($body -and $body.PSObject.Properties['address']) { $addr = [string]$body.address }
            if (-not $addr) {
                Send-Json $Ctx ([ordered]@{ ok = $false; error = 'اكتب عنوان الجهاز، مثال: 192.168.1.5:5555' })
                return
            }
            $r = Invoke-Adb -Arguments @('connect', $addr) -TimeoutSec 30
            $txt = ($r.out + ' ' + $r.err).Trim()
            if ($txt -match 'connected to') { Add-Log ('اتصل بـ ' + $addr) 'ok' } else { Add-Log ('فشل الاتصال بـ ' + $addr + ': ' + $txt) 'err' }
            Send-Json $Ctx ([ordered]@{ ok = ($txt -match 'connected to'); message = $txt; devices = @(Get-Devices) })
        }
        '/api/device/disconnect' {
            $addr = ''
            if ($body -and $body.PSObject.Properties['address']) { $addr = [string]$body.address }
            if ($addr) { $r = Invoke-Adb -Arguments @('disconnect', $addr) -TimeoutSec 20 } else { $r = Invoke-Adb -Arguments @('disconnect') -TimeoutSec 20 }
            Add-Log 'تم قطع الاتصال.' 'info'
            Send-Json $Ctx ([ordered]@{ ok = $true; message = ($r.out + $r.err).Trim() })
        }
        '/api/launcher' {
            $review = Get-LauncherReview
            Send-Json $Ctx ([ordered]@{ ok = $true; review = $review; device = (Get-DeviceInfo) })
        }
        '/api/launcher/set' {
            $pkg = ''; $act = ''
            if ($body -and $body.PSObject.Properties['package']) { $pkg = [string]$body.package }
            if ($body -and $body.PSObject.Properties['activity']) { $act = [string]$body.activity }
            if (-not $pkg -or -not $act) {
                Send-Json $Ctx ([ordered]@{ ok = $false; error = 'محتاج اسم الحزمة والنشاط.' })
                return
            }
            $comp = $pkg + '/' + $act
            $r = Invoke-AdbShell -Command ('cmd package set-home-activity ' + $comp) -TimeoutSec 40
            $ok = $r.ok
            if ($r.out -match 'Error' -or $r.err -match 'Exception') { $ok = $false }
            if ($ok) {
                Add-Log ('اتغيّر اللانشر الافتراضي لـ ' + $pkg) 'ok'
                Send-Json $Ctx ([ordered]@{ ok = $true; message = 'تم. اللانشر الافتراضي بقى ' + $pkg; raw = $r.out.Trim() })
            } else {
                $msg = ($r.out + ' ' + $r.err).Trim()
                Add-Log ('فشل تغيير اللانشر: ' + $msg) 'err'
                Send-Json $Ctx ([ordered]@{ ok = $false; error = $msg; hint = 'ممكن الجهاز يحتاج تدخل يدوي: الإعدادات > التطبيقات > التطبيقات الافتراضية > تطبيق الشاشة الرئيسية.' })
            }
        }
        '/api/launcher/action' {
            $pkg = ''; $action = ''
            if ($body -and $body.PSObject.Properties['package']) { $pkg = [string]$body.package }
            if ($body -and $body.PSObject.Properties['action']) { $action = [string]$body.action }
            if ($action -eq 'clear-defaults') {
                $r = Invoke-AdbShell -Command ('cmd package clear-package-preferred-activities ' + $pkg) -TimeoutSec 40
                if ($r.ok) { Add-Log ('اتمسحت تفضيلات اللانشر لـ ' + $pkg) 'ok' }
                Send-Json $Ctx ([ordered]@{ ok = $r.ok; message = ($r.out + $r.err).Trim() })
                return
            }
            if ($action -eq 'home-settings') {
                $r = Invoke-AdbShell -Command 'am start -a android.settings.HOME_SETTINGS' -TimeoutSec 25
                if ($r.ok) { Add-Log 'اتفتحت إعدادات الشاشة الرئيسية على الموبايل.' 'ok' }
                Send-Json $Ctx ([ordered]@{ ok = $r.ok; message = ($r.out + ' ' + $r.err).Trim() })
                return
            }
            if ($action -eq 'disable' -or $action -eq 'enable') {
                $guard = Test-ActionAllowed -Package $pkg -Action $action
                if (-not $guard.allowed) {
                    Add-Log ('مرفوض: ' + $pkg + ' — ' + $guard.reason) 'err'
                    Send-Json $Ctx ([ordered]@{ ok = $false; error = $guard.reason })
                    return
                }
                if ($action -eq 'disable') {
                    $d = Invoke-DisablePackage -Package $pkg
                    $r = [ordered]@{ ok = $d.ok; out = $d.out; err = '' }
                } else {
                    $en = Invoke-EnablePackage -Package $pkg
                    $r = [ordered]@{ ok = $en.ok; out = $en.out; err = '' }
                }
                $ok = $r.ok
                if ($r.out -match 'Exception' -or $r.err -match 'Exception') { $ok = $false }
                if ($ok) { Add-Log (('تعطيل ' + $pkg + ' تم') ) 'ok' } else { Add-Log ('فشل تعطيل/تفعيل ' + $pkg + ': ' + ($r.out + $r.err).Trim()) 'err' }
                Send-Json $Ctx ([ordered]@{ ok = $ok; message = ($r.out + ' ' + $r.err).Trim() })
                return
            }
            Send-Json $Ctx ([ordered]@{ ok = $false; error = 'أمر مش معروف.' })
        }
        '/api/admin/remove' {
            $comp = ''
            if ($body -and $body.PSObject.Properties['component']) { $comp = [string]$body.component }
            $r = Invoke-AdbShell -Command ('dpm remove-active-admin ' + $comp) -TimeoutSec 40
            $ok = $r.ok -and -not ($r.out -match 'Error' -or $r.out -match 'Exception')
            if ($ok) { Add-Log ('اتشالت صلاحية مشرف الجهاز من ' + $comp) 'ok' }
            else { Add-Log ('فشل شيل صلاحية المشرف: ' + ($r.out + $r.err).Trim()) 'err' }
            Send-Json $Ctx ([ordered]@{ ok = $ok; message = ($r.out + ' ' + $r.err).Trim(); hint = 'لو فشل: الإعدادات > الأمان > تطبيقات إدارة الجهاز > اقفل الصلاحية يدويًا.' })
        }
        '/api/apps' {
            $list = Get-AppList
            Send-Json $Ctx ([ordered]@{ ok = $true; data = $list })
        }
        '/api/apps/action' {
            $pkgs = @(); $action = ''
            if ($body -and $body.PSObject.Properties['packages']) { $pkgs = @($body.packages) }
            if ($body -and $body.PSObject.Properties['action']) { $action = [string]$body.action }
            if ($pkgs.Count -eq 0) { Send-Json $Ctx ([ordered]@{ ok = $false; error = 'مفيش تطبيقات محددة.' }); return }
            if ($pkgs.Count -gt 40) { Send-Json $Ctx ([ordered]@{ ok = $false; error = 'الحد الأقصى 40 تطبيق في المرة.' }); return }
            $results = @()
            $sets = Get-PackageSets
            $handlers = @(Get-HomeHandlers)
            foreach ($p in $pkgs) {
                $results += (Invoke-AppAction -Package ([string]$p) -Action $action -Sets $sets -Handlers $handlers)
            }
            Send-Json $Ctx ([ordered]@{ ok = $true; results = $results; log = @($script:State['log']) })
        }
        '/api/evidence' {
            $pkg = ''
            if ($q['package']) { $pkg = [string]$q['package'] }
            if (-not $pkg) { Send-Json $Ctx ([ordered]@{ ok = $false; error = 'محتاج اسم الحزمة.' }); return }
            $withHash = $false
            if ($q['hash'] -eq '1') { $withHash = $true }
            $ev = Get-PackageEvidence -Package $pkg -WithHash:$withHash
            Send-Json $Ctx ([ordered]@{ ok = $true; evidence = $ev; limits = @($script:LimitsList) })
        }
        '/api/foreground' {
            $f = Get-ForegroundPackage
            if ($f.package) { Record-Foreground -Package $f.package -Activity $f.activity }
            Send-Json $Ctx ([ordered]@{
                ok = $true; package = $f.package; activity = $f.activity
                ts = (Get-Date).ToString('HH:mm:ss')
                scanning = [bool]$script:Scan.active
            })
        }
        '/api/overlays' {
            $o = Get-OverlayPackages
            $items = @()
            foreach ($p in $o.packages) {
                $items += [ordered]@{ package = $p; label = (Get-FriendlyLabel $p) }
            }
            Send-Json $Ctx ([ordered]@{ ok = $true; items = $items; method = $o.method; partial = $o.partial })
        }
        '/api/blocklist' {
            if ($Method -eq 'POST') {
                $pkgs = @(); $mode = 'set'
                if ($body -and $body.PSObject.Properties['packages']) { $pkgs = @($body.packages) }
                if ($body -and $body.PSObject.Properties['mode']) { $mode = [string]$body.mode }
                $current = @($script:State['blocklist'])
                if ($mode -eq 'set') { $current = $pkgs }
                elseif ($mode -eq 'add') { foreach ($p in $pkgs) { if ($current -notcontains $p) { $current += $p } } }
                elseif ($mode -eq 'remove') { $current = @($current | Where-Object { $pkgs -notcontains $_ }) }
                $script:State['blocklist'] = @($current | Select-Object -Unique)
                Save-State
                Add-Log ('قائمة الحظر اتحدثت (' + @($script:State['blocklist']).Count + ' تطبيق)') 'ok'
            }
            Send-Json $Ctx ([ordered]@{ ok = $true; blocklist = @($script:State['blocklist']) })
        }
        '/api/history' {
            Send-Json $Ctx ([ordered]@{ ok = $true; items = @($script:State['uninstallHistory']) })
        }
        '/api/log' {
            Send-Json $Ctx ([ordered]@{ ok = $true; items = @($script:State['log']) })
        }
        '/api/screen' {
            $png = Get-ScreenPng
            if ($png) { Send-Bytes -Ctx $Ctx -Bytes $png -ContentType 'image/png' }
            else { Send-Json $Ctx ([ordered]@{ ok = $false; error = 'مش قادر أخذ لقطة الشاشة. اتأكد إن الجهاز موصول ومفتوح.' }) 503 }
        }
        '/api/maintenance' {
            Send-Json $Ctx ([ordered]@{ ok = $true; data = (Get-Maintenance) })
        }
        '/api/apk/install' {
            $p = ''
            if ($body -and $body.PSObject.Properties['path']) { $p = [string]$body.path }
            if (-not $p -or -not (Test-Path -LiteralPath $p)) {
                Send-Json $Ctx ([ordered]@{ ok = $false; error = 'الملف مش موجود: ' + $p })
                return
            }
            Add-Log ('بيتثبت: ' + (Split-Path -Leaf $p)) 'info'
            $r = Invoke-Adb -Arguments @('install', '-r', '-d', $p) -TimeoutSec 300
            $txt = ($r.out + ' ' + $r.err).Trim()
            $ok = ($txt -match 'Success')
            if ($ok) { Add-Log ('اتثبت: ' + (Split-Path -Leaf $p)) 'ok' } else { Add-Log ('فشل التثبيت: ' + $txt) 'err' }
            Send-Json $Ctx ([ordered]@{ ok = $ok; message = $txt })
        }
        '/api/apk/pull' {
            $pkg = ''
            if ($body -and $body.PSObject.Properties['package']) { $pkg = [string]$body.package }
            $r = Invoke-AdbShell -Command ('pm path ' + $pkg) -TimeoutSec 30
            if (-not $r.ok -or -not $r.out) {
                Send-Json $Ctx ([ordered]@{ ok = $false; error = 'مش لاقي مسار الـ APK.' })
                return
            }
            $remote = ''
            foreach ($line in ($r.out -split "`r?`n")) {
                $t = $line.Trim()
                if ($t -match '^package:(.+)$') { $remote = $Matches[1].Trim(); break }
            }
            if (-not $remote) { Send-Json $Ctx ([ordered]@{ ok = $false; error = 'مفيش مسار APK.' }); return }
            $dir = Get-ApkDir
            $dest = Join-Path $dir ($pkg + '.apk')
            $pull = Invoke-Adb -Arguments @('pull', $remote, $dest) -TimeoutSec 300
            $ok = $pull.ok -and (Test-Path -LiteralPath $dest)
            if ($ok) { Add-Log ('اتسحبت نسخة من ' + $pkg + ' إلى ' + $dest) 'ok' }
            else { Add-Log ('فشل سحب ' + $pkg + ': ' + ($pull.out + $pull.err).Trim()) 'err' }
            Send-Json $Ctx ([ordered]@{ ok = $ok; path = $dest; message = ($pull.out + ' ' + $pull.err).Trim() })
        }
        '/api/apk/list' {
            Send-Json $Ctx ([ordered]@{ ok = $true; data = (Get-ApkBackups) })
        }
        '/api/transfer/list' {
            $p = '/sdcard'
            if ($body -and $body.PSObject.Properties['path'] -and $body.path) { $p = [string]$body.path }
            Send-Json $Ctx ([ordered]@{ ok = $true; data = (Get-DeviceListing -Path $p) })
        }
        '/api/transfer/pull' {
            $remote = ''
            if ($body -and $body.PSObject.Properties['remotePath']) { $remote = [string]$body.remotePath }
            $dir = Get-TransferDir
            $name = [System.IO.Path]::GetFileName($remote)
            if (-not $name) { $name = 'file.bin' }
            $dest = Join-Path $dir $name
            $pull = Invoke-Adb -Arguments @('pull', $remote, $dest) -TimeoutSec 300
            $ok = $pull.ok -and (Test-Path -LiteralPath $dest)
            if ($ok) { Add-Log ('اتسحب من الموبايل: ' + $remote) 'ok' }
            Send-Json $Ctx ([ordered]@{ ok = $ok; path = $dest; message = ($pull.out + ' ' + $pull.err).Trim() })
        }
        '/api/transfer/push' {
            $local = ''; $remoteDir = '/sdcard'
            if ($body -and $body.PSObject.Properties['localPath']) { $local = [string]$body.localPath }
            if ($body -and $body.PSObject.Properties['remoteDir'] -and $body.remoteDir) { $remoteDir = [string]$body.remoteDir }
            if (-not $local -or -not (Test-Path -LiteralPath $local)) {
                Send-Json $Ctx ([ordered]@{ ok = $false; error = 'الملف مش موجود: ' + $local })
                return
            }
            $push = Invoke-Adb -Arguments @('push', $local, $remoteDir) -TimeoutSec 600
            $ok = $push.ok
            if ($ok) { Add-Log ('اترفع للموبايل: ' + $local) 'ok' }
            Send-Json $Ctx ([ordered]@{ ok = $ok; message = ($push.out + ' ' + $push.err).Trim() })
        }
        '/api/file/browse' {
            $out = Join-Path $script:DataDir 'browse-result.txt'
            if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out -Force -ErrorAction SilentlyContinue }
            $helper = Join-Path $script:Root 'browse.ps1'
            $path = ''
            if (Test-Path -LiteralPath $helper) {
                try {
                    $mode = 'file'
                    if ($body -and $body.PSObject.Properties['mode']) {
                        $m = [string]$body.mode
                        if ($m -eq 'folder' -or $m -eq 'files') { $mode = $m }
                    }
                    $title = 'اختار فولدر'
                    if ($mode -eq 'files') { $title = 'اختار ملفات APK (ممكن أكتر من واحد)' }
                    $p = Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile','-STA','-ExecutionPolicy','Bypass','-File', ('"' + $helper + '"'), '-OutFile', ('"' + $out + '"'), '-Mode', $mode, '-Title', ('"' + $title + '"')) -PassThru
                    if (-not $p.WaitForExit(180000)) { try { $p.Kill() } catch { } }
                    if (Test-Path -LiteralPath $out) { $path = (Get-Content -LiteralPath $out -Raw -Encoding UTF8).Trim() }
                } catch { }
            }
            $list = @()
            if ($path) { $list = @($path -split "`r?`n" | Where-Object { $_.Trim() } | ForEach-Object { $_.Trim() }) }
            Send-Json $Ctx ([ordered]@{ ok = [bool]$path; path = $path; paths = $list; count = $list.Count })
        }
        '/api/report' {
            $payload = $body
            $name = 'report-' + (Get-Date).ToString('yyyyMMdd-HHmmss') + '.html'
            $html = Build-ReportHtml -Payload $payload -FileName $name
            $full = Join-Path $script:ReportsDir $name
            [System.IO.File]::WriteAllText($full, $html, (New-Object System.Text.UTF8Encoding($false)))
            Add-Log ('اتولد تقرير: ' + $name) 'ok'
            Send-Json $Ctx ([ordered]@{ ok = $true; file = $name; path = $full; url = ('/reports/' + $name) })
        }
        '/api/report/pdf' {
            $fname = ''
            if ($body -and $body.PSObject.Properties['file']) { $fname = [string]$body.file }
            $r = Convert-ReportToPdf -Name $fname
            Send-Json $Ctx $r
        }
        '/api/diag/session' {
            $s = Get-DiagSession
            $isNew = $false
            if (-not $s) { $s = Get-DiagNewSession; $isNew = $true }
            Send-Json $Ctx ([ordered]@{
                ok      = $true
                isNew   = $isNew
                session = $s
                manualDefs = @(Get-DiagManualDefs)
                scrcpy  = $null
            })
        }
        '/api/diag/workorder' {
            $s = Get-DiagSession
            if (-not $s) { $s = Get-DiagNewSession }
            foreach ($f in @('customer','phone','problem','condition','technician')) {
                if ($body -and $body.PSObject.Properties[$f]) {
                    Set-SessionField $s $f ([string]$body.$f)
                }
            }
            if ($body -and $body.PSObject.Properties['newOrder'] -and $body.newOrder) {
                Set-SessionField $s 'workOrder' (New-DiagWorkOrder)
            }
            Save-DiagSession $s
            Add-Log ('أمر شغل ' + $s.workOrder + ': اتحفظت بيانات العميل') 'ok'
            Send-Json $Ctx ([ordered]@{ ok = $true; session = $s })
        }
        '/api/diag/run' {
            $phase = 'before'
            if ($body -and $body.PSObject.Properties['phase'] -and $body.phase -eq 'after') { $phase = 'after' }
            $s = Get-DiagSession
            if (-not $s) { $s = Get-DiagNewSession }
            $run = Invoke-DiagRun -Phase $phase -Session $s
            Set-SessionField $s $phase $run
            Set-SessionField $s 'version' $script:Version
            Save-DiagSession $s
            Send-Json $Ctx ([ordered]@{ ok = $true; phase = $phase; run = $run; session = $s })
        }
        '/api/diag/manual' {
            $phase = 'before'
            $id = ''
            $val = 'na'
            if ($body) {
                if ($body.PSObject.Properties['phase'] -and $body.phase -eq 'after') { $phase = 'after' }
                if ($body.PSObject.Properties['id']) { $id = [string]$body.id }
                if ($body.PSObject.Properties['value']) { $val = [string]$body.value }
            }
            if (-not $id) { Send-Json $Ctx ([ordered]@{ ok = $false; error = 'مفيش اختبار محدد.' }); return }
            if ($val -notin @('pass','fail','na')) { $val = 'na' }
            $s = Get-DiagSession
            if (-not $s) { $s = Get-DiagNewSession }
            $run = $s.$phase
            if (-not $run) { Send-Json $Ctx ([ordered]@{ ok = $false; error = 'اعمل الفحص الأول بعدين سجّل الاختبارات اليدوية.' }); return }
            if (-not $run.manual) { Set-SessionField $run 'manual' (Get-DiagManualMap) }
            Set-SessionField $run.manual $id $val
            Save-DiagSession $s
            Send-Json $Ctx ([ordered]@{ ok = $true; phase = $phase; id = $id; value = $val; session = $s })
        }
        '/api/diag/report' {
            $s = Get-DiagSession
            if (-not $s) { Send-Json $Ctx ([ordered]@{ ok = $false; error = 'مفيش جلسة فحص.' }); return }
            $r = New-DiagReport -Session $s
            Send-Json $Ctx $r
        }
        '/api/diag/reset' {
            if (Test-Path -LiteralPath $script:DiagPath) { try { Remove-Item -LiteralPath $script:DiagPath -Force } catch { } }
            $s = Get-DiagNewSession
            Save-DiagSession $s
            Add-Log ('جلسة فحص جديدة: ' + $s.workOrder) 'ok'
            Send-Json $Ctx ([ordered]@{ ok = $true; session = $s })
        }
        '/api/desk/state' {
            Send-Json $Ctx ([ordered]@{ ok = $true; scrcpy = (Get-DeskState); serial = (Get-SelectedSerial) })
        }
        '/api/desk/mirror' {
            $act = 'start'
            if ($body -and $body.PSObject.Properties['action']) { $act = [string]$body.action }
            if ($act -eq 'stop') { Send-Json $Ctx (Stop-DeskMirror); return }
            $opts = $null
            if ($body -and $body.PSObject.Properties['options']) { $opts = $body.options }
            Send-Json $Ctx (Start-DeskMirror -Options $opts)
        }
        '/api/desk/stats' {
            Send-Json $Ctx (Get-DeskStats)
        }
        '/api/desk/apps' {
            Send-Json $Ctx ([ordered]@{ ok = $true; apps = @(Get-DeskApps) })
        }
        '/api/desk/launch' {
            $pkg = ''
            if ($body -and $body.PSObject.Properties['package']) { $pkg = [string]$body.package }
            Send-Json $Ctx (Invoke-DeskLaunch -Package $pkg)
        }
        '/api/desk/toggle' {
            $nm = ''
            $vl = 'on'
            if ($body) {
                if ($body.PSObject.Properties['name']) { $nm = [string]$body.name }
                if ($body.PSObject.Properties['value']) { $vl = [string]$body.value }
            }
            Send-Json $Ctx (Invoke-DeskToggle -Name $nm -Value $vl)
        }
        '/api/desk/files' {
            $p = '/sdcard'
            if ($body -and $body.PSObject.Properties['path']) { $p = [string]$body.path }
            Send-Json $Ctx (Get-DeskFiles -Path $p)
        }
        '/api/desk/pull' {
            $p = ''
            if ($body -and $body.PSObject.Properties['path']) { $p = [string]$body.path }
            Send-Json $Ctx (Invoke-DeskPull -Path $p)
        }
        '/api/desk/push' {
            $lp = ''
            $rd = '/sdcard/Download'
            if ($body) {
                if ($body.PSObject.Properties['localPath']) { $lp = [string]$body.localPath }
                if ($body.PSObject.Properties['remoteDir']) { $rd = [string]$body.remoteDir }
            }
            Send-Json $Ctx (Invoke-DeskPush -LocalPath $lp -RemoteDir $rd)
        }
        '/api/desk/remove' {
            $p = ''
            if ($body -and $body.PSObject.Properties['path']) { $p = [string]$body.path }
            Send-Json $Ctx (Invoke-DeskRemove -Path $p)
        }
        '/api/desk/mkdir' {
            $p = ''
            if ($body -and $body.PSObject.Properties['path']) { $p = [string]$body.path }
            Send-Json $Ctx (Invoke-DeskMkdir -Path $p)
        }
        '/api/backup/list' {
            Send-Json $Ctx ([ordered]@{ ok = $true; items = @(Get-BackupList) })
        }
        '/api/backup/run' {
            $items = @('apps','contacts','sms','calls')
            if ($body -and $body.PSObject.Properties['items'] -and $body.items) { $items = @($body.items) }
            $allow = @('apps','contacts','sms','calls')
            $items = @($items | Where-Object { $allow -contains $_ })
            if (-not $items.Count) { Send-Json $Ctx ([ordered]@{ ok = $false; error = 'اختار عنصر واحد على الأقل.' }); return }
            Send-Json $Ctx (Invoke-BackupRun -Items $items)
        }
        '/api/backup/restore' {
            $num = 0
            $items = @('apps')
            if ($body) {
                if ($body.PSObject.Properties['number']) { $num = [int]$body.number }
                if ($body.PSObject.Properties['items'] -and $body.items) { $items = @($body.items) }
            }
            $allow = @('apps','contacts','sms','calls')
            $items = @($items | Where-Object { $allow -contains $_ })
            Send-Json $Ctx (Invoke-BackupRestore -Number $num -Items $items)
        }
        '/api/backup/manifest' {
            $num = 0
            if ($body -and $body.PSObject.Properties['number']) { $num = [int]$body.number }
            $m = Get-BackupManifestByNumber -Number $num
            if (-not $m) { Send-Json $Ctx ([ordered]@{ ok = $false; error = 'النسخة دي مش موجودة.' }); return }
            Send-Json $Ctx ([ordered]@{ ok = $true; manifest = $m })
        }
        '/api/backup/import' {
            $out = Join-Path $script:DataDir 'browse-result.txt'
            if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out -Force -ErrorAction SilentlyContinue }
            $helper = Join-Path $script:Root 'browse.ps1'
            $path = ''
            if (Test-Path -LiteralPath $helper) {
                try {
                    $p = Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile','-STA','-ExecutionPolicy','Bypass','-File', ('"' + $helper + '"'), '-OutFile', ('"' + $out + '"'), '-Mode', 'file', '-Filter', 'Backup (*.zip)|*.zip', '-Title', 'اختار ملف نسخة') -PassThru
                    if (-not $p.WaitForExit(180000)) { try { $p.Kill() } catch { } }
                    if (Test-Path -LiteralPath $out) { $path = (Get-Content -LiteralPath $out -Raw -Encoding UTF8).Trim() }
                } catch { }
            }
            if (-not $path) { Send-Json $Ctx ([ordered]@{ ok = $false; error = 'مفيش ملف مختار.' }); return }
            Send-Json $Ctx (Invoke-BackupImport -ZipPath $path)
        }
        '/api/apk/install-xapk' {
            $p = ''
            if ($body -and $body.PSObject.Properties['path']) { $p = [string]$body.path }
            Send-Json $Ctx (Invoke-XapkInstall -Path $p)
        }
        '/api/companion/link' {
            $port = 8787
            if ($body -and $body.PSObject.Properties['port']) { try { $port = [int]$body.port } catch { $port = 8787 } }
            Send-Json $Ctx (Enable-CompanionLink -Port $port)
        }
        '/api/companion/session' {
            $tok = [string]$q['k']
            if ($body -and $body.PSObject.Properties['k']) { $tok = [string]$body.k }
            if (-not (Test-CompanionToken $tok)) { Send-Json $Ctx ([ordered]@{ ok = $false; error = 'اللينك مش صالح. افتحه من الأداة على الكمبيوتر.' }) 403; return }
            $s = Get-DiagSession
            if (-not $s) { Send-Json $Ctx ([ordered]@{ ok = $false; error = 'مفيش جلسة فحص. ابدأ فحص على الكمبيوتر الأول.' }); return }
            $phase = 'before'
            if ($s.after) { $phase = 'after' } elseif (-not $s.before) { $phase = 'before' }
            $man = $null
            if ($s.$phase) { $man = $s.$phase.manual }
            Send-Json $Ctx ([ordered]@{
                ok = $true
                workOrder = [string]$s.workOrder
                phase = $phase
                customer = [string]$s.customer
                defs = @(Get-DiagManualDefs)
                results = $man
            })
        }
        '/api/companion/result' {
            $tok = ''
            $id = ''
            $val = 'na'
            if ($body) {
                if ($body.PSObject.Properties['k']) { $tok = [string]$body.k }
                if ($body.PSObject.Properties['id']) { $id = [string]$body.id }
                if ($body.PSObject.Properties['value']) { $val = [string]$body.value }
            }
            if (-not (Test-CompanionToken $tok)) { Send-Json $Ctx ([ordered]@{ ok = $false; error = 'اللينك مش صالح.' }) 403; return }
            if ($val -notin @('pass','fail','na')) { $val = 'na' }
            $s = Get-DiagSession
            if (-not $s -or -not $id) { Send-Json $Ctx ([ordered]@{ ok = $false; error = 'مفيش جلسة أو اختبار.' }); return }
            $phase = 'before'
            if ($s.after) { $phase = 'after' }
            $run = $s.$phase
            if (-not $run) { Send-Json $Ctx ([ordered]@{ ok = $false; error = 'اعمل الفحص الأول.' }); return }
            if (-not $run.manual) { Set-SessionField $run 'manual' (Get-DiagManualMap) }
            Set-SessionField $run.manual $id $val
            Save-DiagSession $s
            Add-Log ('اختبار من الموبايل: ' + $id + ' = ' + $val) 'ok'
            Send-Json $Ctx ([ordered]@{ ok = $true; phase = $phase; id = $id; value = $val })
        }
        '/api/scan/evidence' {
            Send-Json $Ctx (Get-AdEvidence)
        }
        '/api/samsung/update' {
            if ($Method -eq 'POST') {
                $mode = 'off'
                if ($body -and $body.PSObject.Properties['mode']) { $mode = [string]$body.mode }
                Send-Json $Ctx (Set-SamsungUpdate -Mode $mode)
            } else {
                Send-Json $Ctx (Get-SamsungUpdateState)
            }
        }
        '/api/shutdown' {
            Add-Log 'الأداة بتقفل.' 'info'
            Save-State
            Send-Json $Ctx ([ordered]@{ ok = $true; message = 'تم الإغلاق.' })
            $script:StopRequested = $true
        }
        '/api/kb' {
            $kb = Get-KnowledgeBase
            Send-Json $Ctx ([ordered]@{ ok = $true; meta = $kb.meta; count = $kb.count; error = $kb.error })
        }
        '/api/inventory' {
            $csv = $false
            if ($body -and $body.PSObject.Properties['csv']) { $csv = [bool]$body.csv }
            $r = Export-Inventory -AsCsv:$csv
            Send-Json $Ctx $r
        }
        '/api/capabilities' {
            Send-Json $Ctx ([ordered]@{ ok = $true; caps = (Get-DeviceCaps); device = (Get-DeviceInfo) })
        }
        '/api/limits' {
            Send-Json $Ctx ([ordered]@{ ok = $true; limits = @($script:LimitsList) })
        }
        '/api/deep' {
            $pkgs = @()
            if ($body -and $body.PSObject.Properties['packages']) { $pkgs = @($body.packages) }
            if ($pkgs.Count -eq 0) { Send-Json $Ctx ([ordered]@{ ok = $false; error = 'مفيش تطبيقات محددة.' }); return }
            if ($pkgs.Count -gt 30) { $pkgs = $pkgs[0..29] }
            $withHash = $false
            if ($body -and $body.PSObject.Properties['hash']) { $withHash = [bool]$body.hash }
            $ctx = Get-DeviceContext
            $out = @()
            foreach ($p in $pkgs) {
                $out += (Build-Dossier -Package ([string]$p) -Ctx $ctx -Deep -WithHash:$withHash)
            }
            Send-Json $Ctx ([ordered]@{
                ok       = $true
                items    = $out
                suspects = @(Get-SuspectRanking -Dossiers $out -Top 5)
                limits   = @($script:LimitsList)
            })
        }
        '/api/scan/start' {
            $secs = 120
            if ($body -and $body.PSObject.Properties['seconds']) { try { $secs = [int]$body.seconds } catch { $secs = 120 } }
            $st = Start-ScanSession -Seconds $secs
            Send-Json $Ctx ([ordered]@{ ok = $true; scan = $st })
        }
        '/api/scan/stop' {
            $st = Stop-ScanSession
            Send-Json $Ctx ([ordered]@{ ok = $true; scan = $st })
        }
        '/api/scan/state' {
            Send-Json $Ctx ([ordered]@{ ok = $true; scan = (Get-ScanState) })
        }
        '/api/capture' {
            $note = ''
            if ($body -and $body.PSObject.Properties['note']) { $note = [string]$body.note }
            $r = Add-Capture -Note $note
            Send-Json $Ctx $r
        }
        '/api/captures' {
            Send-Json $Ctx ([ordered]@{ ok = $true; items = @($script:Captures) })
        }
        '/api/ai/settings' {
            if ($Method -eq 'POST') {
                if ($body) {
                    foreach ($k in @('provider', 'baseUrl', 'model')) {
                        if ($body.PSObject.Properties[$k]) {
                            $v = [string]$body.$k
                            if ($v) { $script:AiConfig[$k] = $v.Trim() }
                        }
                    }
                    if ($body.PSObject.Properties['provider']) {
                        $pv = [string]$body.provider
                        if ($pv -eq 'openai') { $script:AiConfig['provider'] = 'openai' } else { $script:AiConfig['provider'] = 'gemini' }
                        if (-not $body.PSObject.Properties['baseUrl'] -or -not [string]$body.baseUrl) {
                            if ($script:AiConfig['provider'] -eq 'openai') { $script:AiConfig['baseUrl'] = 'https://api.openai.com/v1' }
                            else { $script:AiConfig['baseUrl'] = 'https://generativelanguage.googleapis.com' }
                        }
                    }
                    if ($body.PSObject.Properties['apiKey']) {
                        $k = [string]$body.apiKey
                        if ($k -and $k.Trim()) { $script:AiConfig['apiKey'] = $k.Trim() }
                    }
                    if ($body.PSObject.Properties['clearKey'] -and [bool]$body.clearKey) { $script:AiConfig['apiKey'] = '' }
                }
                $saved = Save-AiConfig
                if ($saved) { Add-Log ('إعدادات فحص AI اتحدثت (المزود: ' + $script:AiConfig['provider'] + '، الموديل: ' + $script:AiConfig['model'] + ').') 'ok' }
                Send-Json $Ctx ([ordered]@{ ok = $saved; settings = (Get-AiPublic) })
                return
            }
            Send-Json $Ctx ([ordered]@{ ok = $true; settings = (Get-AiPublic) })
        }
        '/api/ai/test' {
            $r = Test-AiConnection
            Send-Json $Ctx $r
        }
        '/api/ai/analyze' {
            $pkg = ''
            $force = $false
            if ($body -and $body.PSObject.Properties['package']) { $pkg = [string]$body.package }
            if ($body -and $body.PSObject.Properties['force']) { $force = [bool]$body.force }
            $r = Invoke-AiAnalyze -Package $pkg -Force:$force
            Send-Json $Ctx $r
        }
        '/api/ai/results' {
            Send-Json $Ctx ([ordered]@{ ok = $true; results = $script:AiResults; settings = (Get-AiPublic) })
        }
        '/api/ai/clear' {
            Clear-AiResults
            Add-Log 'نتايج فحص AI اتمسحت.' 'info'
            Send-Json $Ctx ([ordered]@{ ok = $true })
        }
        '/api/xfer/diag' {
            $dir = Get-XferDir
            $engine = Join-Path $script:Root 'xfer.ps1'
            $pingPath = Join-Path $dir 'ping.json'
            if (Test-Path -LiteralPath $pingPath) { Remove-Item -LiteralPath $pingPath -Force -ErrorAction SilentlyContinue }
            $engineOk = $false
            $engineMsg = ''
            $psver = ''
            if (Test-Path -LiteralPath $engine) {
                try {
                    $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $engine + '"'),
                           '-StatePath', ('"' + $pingPath + '"'), '-WorkRoot', ('"' + $dir + '"'), '-Mode', 'ping')
                    $sa = Get-XferStartArgs -ArgList $a
                    $sa['RedirectStandardOutput'] = (Join-Path $dir 'ping.out.log')
                    $sa['RedirectStandardError'] = (Join-Path $dir 'ping.err.log')
                    $p = Start-Process @sa
                    if (-not $p.WaitForExit(30000)) { try { $p.Kill() } catch { } }
                } catch { $engineMsg = $_.Exception.Message }
                if (Test-Path -LiteralPath $pingPath) {
                    try {
                        $pj = ([System.IO.File]::ReadAllText($pingPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json)
                        $engineOk = [bool]$pj.ok
                        $psver = [string]$pj.psver
                    } catch { }
                }
                if (-not $engineOk) {
                    foreach ($n in @('ping.err.log', 'ping.out.log')) {
                        $f = Join-Path $dir $n
                        if (Test-Path -LiteralPath $f) {
                            try {
                                $t = [System.IO.File]::ReadAllText($f, [System.Text.Encoding]::UTF8)
                                if ($t -and $t.Trim()) {
                                    $engineMsg = ((@($t -split "`r?`n" | Where-Object { $_.Trim() }) | Select-Object -Last 5) -join ' / ')
                                }
                            } catch { }
                        }
                        if ($engineMsg) { break }
                    }
                }
            } else {
                $engineMsg = 'ملف محرك النقل مش موجود في فولدر الأداة.'
            }
            $devs = @()
            foreach ($d in @(Get-Devices)) { $devs += [ordered]@{ serial = [string]$d.serial; state = [string]$d.state } }
            $writable = $true
            try {
                $tf = Join-Path $dir 'write-test.txt'
                [System.IO.File]::WriteAllText($tf, 'x')
                Remove-Item -LiteralPath $tf -Force -ErrorAction SilentlyContinue
            } catch { $writable = $false }
            Send-Json $Ctx ([ordered]@{
                ok         = $true
                adb        = $script:AdbPath
                adbOk      = [bool]$script:AdbPath
                engine     = $engineOk
                enginePath = $engine
                engineMsg  = $engineMsg
                psver      = $psver
                writable   = $writable
                devices    = $devs
                running    = (Test-XferRunning)
            })
        }
        '/api/xfer/pushlocal' {
            $dst = ''
            $local = ''
            if ($body -and $body.PSObject.Properties['dest']) { $dst = [string]$body.dest }
            if ($body -and $body.PSObject.Properties['localPath']) { $local = [string]$body.localPath }
            if (-not $script:AdbPath) { Send-Json $Ctx ([ordered]@{ ok = $false; error = 'ADB مش موجود.' }); return }
            if (-not $dst) { Send-Json $Ctx ([ordered]@{ ok = $false; error = 'اختار الجهاز اللي هيستقبل الملفات.' }); return }
            if (-not $local -or -not (Test-Path -LiteralPath $local)) {
                Send-Json $Ctx ([ordered]@{ ok = $false; error = 'الفولدر اللي اخترته مش موجود.' })
                return
            }
            if (-not (Get-Item -LiteralPath $local).PSIsContainer) {
                Send-Json $Ctx ([ordered]@{ ok = $false; error = 'اختار فولدر، مش ملف.' })
                return
            }
            $online = @(Get-Devices | Where-Object { $_.state -eq 'device' } | ForEach-Object { [string]$_.serial })
            if ($online -notcontains $dst) { Send-Json $Ctx ([ordered]@{ ok = $false; error = 'الجهاز اللي هيستقبل الملفات مش موصول دلوقتي.' }); return }
            if (Test-XferRunning) { Send-Json $Ctx ([ordered]@{ ok = $false; error = 'في عملية نقل شغالة بالفعل. استنى تخلص أو وقفها.' }); return }
            $cnt = 0
            try { $cnt = @(Get-ChildItem -LiteralPath $local -Recurse -File -ErrorAction SilentlyContinue).Count } catch { $cnt = 0 }
            if ($cnt -eq 0) { Send-Json $Ctx ([ordered]@{ ok = $false; error = 'الفولدر فاضي — مفيش ملفات تنسخها.' }); return }
            if ($cnt -gt 20000) { Send-Json $Ctx ([ordered]@{ ok = $false; error = 'الفولدر فيه أكتر من 20000 ملف. اختار فولدر أصغر.' }); return }
            $r = Start-XferLocalRun -Dest $dst -LocalDir $local
            if ($r.ok) {
                Add-Log ('بدأ نسخ فولدر من الكمبيوتر إلى ' + $dst + ' (' + $cnt + ' ملف)') 'ok'
                Send-Json $Ctx ([ordered]@{ ok = $true; pid = $r.pid; files = $cnt })
            } else {
                Add-Log ('فشل تشغيل نسخ الفولدر: ' + $r.error) 'err'
                Send-Json $Ctx $r
            }
        }
        '/api/ios/scan' {
            $iosDir = Join-Path $script:DataDir 'ios'
            if (-not (Test-Path -LiteralPath $iosDir)) { [void](New-Item -ItemType Directory -Path $iosDir -Force) }
            $out = Join-Path $iosDir 'scan.json'
            if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out -Force -ErrorAction SilentlyContinue }
            $iosScript = Join-Path $script:Root 'ios.ps1'
            if (-not (Test-Path -LiteralPath $iosScript)) {
                Send-Json $Ctx ([ordered]@{ ok = $false; error = 'ملف فحص الآيفون مش موجود في فولدر الأداة.' })
                return
            }
            try {
                $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $iosScript + '"'), '-OutPath', ('"' + $out + '"'))
                $sa = Get-XferStartArgs -ArgList $a
                $sa['RedirectStandardOutput'] = (Join-Path $iosDir 'scan.out.log')
                $sa['RedirectStandardError'] = (Join-Path $iosDir 'scan.err.log')
                $p = Start-Process @sa
                if (-not $p.WaitForExit(90000)) { try { $p.Kill() } catch { } }
            } catch { }
            if (-not (Test-Path -LiteralPath $out)) {
                $msg = 'فحص الآيفون مارجعش نتيجة.'
                $ef = Join-Path $iosDir 'scan.err.log'
                if (Test-Path -LiteralPath $ef) {
                    try {
                        $t = [System.IO.File]::ReadAllText($ef, [System.Text.Encoding]::UTF8)
                        if ($t -and $t.Trim()) { $msg = $msg + ' ' + ((@($t -split "`r?`n" | Where-Object { $_.Trim() }) | Select-Object -Last 3) -join ' / ') }
                    } catch { }
                }
                Send-Json $Ctx ([ordered]@{ ok = $false; error = $msg })
                return
            }
            try {
                $res = ([System.IO.File]::ReadAllText($out, [System.Text.Encoding]::UTF8) | ConvertFrom-Json)
                $appleCount = @($res.devices | Where-Object { $_.apple }).Count
                Add-Log ('فحص الآيفون: ' + $appleCount + ' جهاز آبل ظاهر في ويندوز.') 'info'
                Send-Json $Ctx $res
            } catch {
                Send-Json $Ctx ([ordered]@{ ok = $false; error = 'نتيجة فحص الآيفون مش مقروءة.' })
            }
        }
        '/api/xfer/devices' {
            $items = @()
            foreach ($d in @(Get-Devices)) {
                if ($d.state -ne 'device') { continue }
                $items += (Get-XferDeviceInfo -Serial ([string]$d.serial))
            }
            $st = Get-XferState
            Send-Json $Ctx ([ordered]@{ ok = $true; devices = $items; running = (Test-XferRunning); state = $st })
        }
        '/api/xfer/scan' {
            $src = ''
            $cats = @()
            if ($body -and $body.PSObject.Properties['source']) { $src = [string]$body.source }
            if ($body -and $body.PSObject.Properties['categories']) { $cats = @($body.categories) }
            if (-not $src) { Send-Json $Ctx ([ordered]@{ ok = $false; error = 'اختار الجهاز القديم الأول.' }); return }
            if (Test-XferRunning) { Send-Json $Ctx ([ordered]@{ ok = $false; error = 'في عملية نقل شغالة دلوقتي.' }); return }
            $defs = Get-XferCatDefs
            $want = @()
            foreach ($c in $cats) { $id = [string]$c; if ($defs.Contains($id)) { $want += $id } }
            if ($want.Count -eq 0) { $want = @('dcim', 'pictures', 'movies', 'music', 'documents', 'download', 'whatsapp', 'apk') }
            if (Test-XferScanRunning) { Send-Json $Ctx ([ordered]@{ ok = $true; started = $false; running = $true }); return }
            $r = Start-XferScanRun -Source $src -Categories $want
            if (-not $r.ok) { Send-Json $Ctx ([ordered]@{ ok = $false; error = $r.error }); return }
            Send-Json $Ctx ([ordered]@{ ok = $true; started = $true; running = $true })
        }
        '/api/xfer/scan/state' {
            $running = Test-XferScanRunning
            $st = Get-XferScanState
            $items = @()
            $total = [long]0
            $phase = 'idle'
            if ($st) {
                $phase = [string]$st.phase
                $total = [long]$st.plannedBytes
                foreach ($c in @($st.categories)) {
                    $items += [ordered]@{
                        id = $c.id; label = $c.label; note = $c.note
                        exists = ([long]$c.bytes -gt 0)
                        files = [int]$c.files; bytes = [long]$c.bytes
                        message = [string]$c.message
                    }
                }
            }
            $err = ''
            if (-not $running -and $items.Count -eq 0) {
                $err = 'الفحص مارجعش نتيجة.'
                $tail = Get-XferLogTail
                if ($tail) { $err = $err + ' (' + $tail + ')' }
                if (Test-Path -LiteralPath (Join-Path (Get-XferDir) 'scan-pid.txt')) {
                    Remove-Item -LiteralPath (Join-Path (Get-XferDir) 'scan-pid.txt') -Force -ErrorAction SilentlyContinue
                }
            }
            if (-not $running -and $items.Count -gt 0 -and (Test-Path -LiteralPath (Join-Path (Get-XferDir) 'scan-pid.txt'))) {
                Remove-Item -LiteralPath (Join-Path (Get-XferDir) 'scan-pid.txt') -Force -ErrorAction SilentlyContinue
            }
            Send-Json $Ctx ([ordered]@{ ok = $true; running = $running; phase = $phase; items = $items; totalBytes = $total; error = $err })
        }
        '/api/xfer/start' {
            $src = ''; $dst = ''; $cats = @()
            if ($body -and $body.PSObject.Properties['source']) { $src = [string]$body.source }
            if ($body -and $body.PSObject.Properties['dest']) { $dst = [string]$body.dest }
            if ($body -and $body.PSObject.Properties['categories']) { $cats = @($body.categories) }
            if (-not $script:AdbPath) { Send-Json $Ctx ([ordered]@{ ok = $false; error = 'ADB مش موجود.' }); return }
            if (-not $src -or -not $dst) { Send-Json $Ctx ([ordered]@{ ok = $false; error = 'اختار الجهاز القديم والجهاز الجديد.' }); return }
            if ($src -eq $dst) { Send-Json $Ctx ([ordered]@{ ok = $false; error = 'الجهازين لازم يكونوا مختلفين.' }); return }
            $online = @(Get-Devices | Where-Object { $_.state -eq 'device' } | ForEach-Object { [string]$_.serial })
            if ($online -notcontains $src -or $online -notcontains $dst) {
                Send-Json $Ctx ([ordered]@{ ok = $false; error = 'جهاز من الاتنين مش موصول دلوقتي. اتأكد من الكابلين.' })
                return
            }
            if (Test-XferRunning) { Send-Json $Ctx ([ordered]@{ ok = $false; error = 'في عملية نقل شغالة بالفعل. استنى تخلص أو وقفها.' }); return }
            $defs = Get-XferCatDefs
            $want = @()
            foreach ($c in $cats) { $id = [string]$c; if ($defs.Contains($id)) { $want += $id } }
            if ($want.Count -eq 0) { Send-Json $Ctx ([ordered]@{ ok = $false; error = 'اختار حاجة واحدة على الأقل تتنقل.' }); return }
            $r = Start-XferRun -Source $src -Dest $dst -Categories $want
            if ($r.ok) {
                Add-Log ('بدأ نقل بيانات من ' + $src + ' إلى ' + $dst + ' (' + ($want -join ', ') + ')') 'ok'
                Send-Json $Ctx ([ordered]@{ ok = $true; pid = $r.pid; categories = $want })
            } else {
                Add-Log ('فشل تشغيل النقل: ' + $r.error) 'err'
                Send-Json $Ctx $r
            }
        }
        '/api/xfer/state' {
            $st = Get-XferState
            $alive = Test-XferRunning
            # المحرك بياخد لحظة عقبال ما يقفل ملف القفل بعد التشغيل،
            # ففي أول ثواني من مرحلة "starting" بنعتبره شغال ومش بنعلن إنه وقف.
            $grace = $false
            if ([string]$st.phase -eq 'starting') {
                try {
                    $t0 = [datetime]::ParseExact([string]$st.startedAt, 'yyyy-MM-dd HH:mm:ss', $null)
                    if (((Get-Date) - $t0).TotalSeconds -lt 15) { $grace = $true }
                } catch { }
            }
            if ($st.running -and -not $alive -and -not $grace) {
                $st | Add-Member -NotePropertyName running -NotePropertyValue $false -Force
                if (@('starting', 'scan', 'transfer') -contains [string]$st.phase) {
                    $tail = Get-XferLogTail
                    $msg = 'محرك النقل وقف قبل ما يبدأ أو قبل ما يخلص.'
                    if ($tail) { $msg = $msg + ' — ' + $tail }
                    $st | Add-Member -NotePropertyName phase -NotePropertyValue 'error' -Force
                    $st | Add-Member -NotePropertyName error -NotePropertyValue $msg -Force
                    $st | Add-Member -NotePropertyName message -NotePropertyValue $msg -Force
                    $pf = Join-Path (Get-XferDir) 'pid.txt'
                    if (Test-Path -LiteralPath $pf) { Remove-Item -LiteralPath $pf -Force -ErrorAction SilentlyContinue }
                }
            }
            if (-not $alive -and (@('done', 'error', 'interrupted') -contains [string]$st.phase)) {
                $f = Join-Path (Get-XferDir) 'pid.txt'
                if (Test-Path -LiteralPath $f) {
                    if ([string]$st.phase -eq 'done') { Add-Log ('خلص نقل البيانات: ' + [string]$st.destRoot) 'ok' }
                    else { Add-Log ('نقل البيانات وقف: ' + [string]$st.message) 'err' }
                    Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue
                }
            }
            Send-Json $Ctx ([ordered]@{ ok = $true; running = ($alive -or $grace); state = $st })
        }
        '/api/xfer/cancel' {
            $id = Get-XferPid
            if ($id) {
                if ($env:OS -eq 'Windows_NT') {
                    try { Start-Process -FilePath 'taskkill.exe' -ArgumentList @('/PID', [string]$id, '/T', '/F') -Wait -WindowStyle Hidden } catch { }
                }
                try {
                    $proc = Get-Process -Id $id -ErrorAction Stop
                    if (-not $proc.HasExited) { $proc.Kill() }
                } catch { }
                for ($i = 0; $i -lt 20; $i++) {
                    try { $null = Get-Process -Id $id -ErrorAction Stop; Start-Sleep -Milliseconds 150 } catch { break }
                }
            }
            $f = Join-Path (Get-XferDir) 'pid.txt'
            if (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue }
            $st = Get-XferState
            $st | Add-Member -NotePropertyName running -NotePropertyValue $false -Force
            $st | Add-Member -NotePropertyName phase -NotePropertyValue 'canceled' -Force
            foreach ($c in @($st.categories)) {
                if ([string]$c.status -eq 'running') {
                    $c | Add-Member -NotePropertyName status -NotePropertyValue 'canceled' -Force
                    $c | Add-Member -NotePropertyName message -NotePropertyValue 'اتوقف قبل ما يخلص.' -Force
                }
            }
            $st | Add-Member -NotePropertyName message -NotePropertyValue 'النقل اتوقف بطلب منك. الملفات اللي وصلت فضلت على الجهاز الجديد.' -Force
            try {
                $sp = Join-Path (Get-XferDir) 'state.json'
                [System.IO.File]::WriteAllText($sp, ($st | ConvertTo-Json -Depth 8 -Compress), (New-Object System.Text.UTF8Encoding($false)))
            } catch { }
            Add-Log 'اتوقف نقل البيانات بطلب من المستخدم.' 'warn'
            Send-Json $Ctx ([ordered]@{ ok = $true; state = $st })
        }
        '/api/knox/state' {
            $items = @(Get-KnoxPackages)
            Send-Json $Ctx ([ordered]@{
                ok = $true
                items = $items
                auto = [bool]$script:State['knoxAuto']
                blocked = @($script:State['knoxBlocked'])
            })
        }
        '/api/knox/apply' {
            $action = 'block'
            $auto = $null
            if ($body -and $body.PSObject.Properties['action']) { $action = [string]$body.action }
            if ($body -and $body.PSObject.Properties['auto']) { $auto = [bool]$body.auto }
            if (-not $script:AdbPath) { Send-Json $Ctx ([ordered]@{ ok = $false; error = 'ADB مش موجود.' }); return }
            if ($null -ne $auto) {
                $script:State['knoxAuto'] = [bool]$auto
                Save-State
                Add-Log ('الحظر التلقائي بعد الريستارت: ' + $(if ($auto) { 'مفعّل' } else { 'متوقف' })) 'info'
            }
            if ($action -eq 'block' -or $action -eq 'restore') {
                $r = Invoke-KnoxApply -Action $action
                Send-Json $Ctx $r
            } else {
                Send-Json $Ctx ([ordered]@{ ok = $true; auto = [bool]$script:State['knoxAuto'] })
            }
        }
        '/api/time/auto' {
            $st = Get-AutoTimeState
            Send-Json $Ctx ([ordered]@{ ok = $true; state = $st })
        }
        '/api/time/auto/set' {
            $on = $true
            if ($body -and $body.PSObject.Properties['on']) { $on = [bool]$body.on }
            $v = '0'
            if ($on) { $v = '1' }
            $r1 = Invoke-AdbShell -Command ('settings put global auto_time ' + $v) -TimeoutSec 25
            $r2 = Invoke-AdbShell -Command ('settings put global auto_time_zone ' + $v) -TimeoutSec 25
            $st = Get-AutoTimeState
            $ok = ($st.auto -eq $on)
            if ($ok) { Add-Log ('الوقت والتاريخ التلقائي: ' + $(if ($on) { 'اتفعّل' } else { 'اتوقف' })) 'ok' }
            else { Add-Log 'فشل تغيير إعداد الوقت التلقائي.' 'err' }
            Send-Json $Ctx ([ordered]@{ ok = $ok; state = $st; message = (($r1.out + ' ' + $r1.err + ' ' + $r2.out + ' ' + $r2.err).Trim()) })
        }
        '/api/apk/install-batch' {
            $paths = @()
            if ($body -and $body.PSObject.Properties['paths']) { $paths = @($body.paths) }
            if ($paths.Count -eq 0) { Send-Json $Ctx ([ordered]@{ ok = $false; error = 'مفيش ملفات محددة.' }); return }
            if ($paths.Count -gt 30) { Send-Json $Ctx ([ordered]@{ ok = $false; error = 'الحد الأقصى 30 ملف في الدفعة.' }); return }
            $results = @()
            $okCount = 0
            $failCount = 0
            foreach ($p in $paths) {
                $p = [string]$p
                $name = [System.IO.Path]::GetFileName($p)
                if (-not $p -or -not (Test-Path -LiteralPath $p)) {
                    $results += [ordered]@{ path = $p; name = $name; ok = $false; message = 'الملف مش موجود.' }
                    $failCount++
                    continue
                }
                Add-Log ('بيتثبت من الدفعة: ' + $name) 'info'
                $r = Invoke-Adb -Arguments @('install', '-r', '-d', $p) -TimeoutSec 300
                $txt = ($r.out + ' ' + $r.err).Trim()
                $ok = ($txt -match 'Success')
                if (-not $ok) {
                    $dir = Split-Path -Parent $p
                    $sibs = @(Get-ChildItem -LiteralPath $dir -Filter *.apk -File -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
                    if ($sibs.Count -gt 1) {
                        $multi = @('install-multiple', '-r', '-d') + $sibs
                        $r2 = Invoke-Adb -Arguments $multi -TimeoutSec 600
                        $txt2 = ($r2.out + ' ' + $r2.err).Trim()
                        if ($txt2 -match 'Success') { $ok = $true; $txt = $txt2 + ' (اتثبت مع ملفات التقسيم)' }
                    }
                }
                if ($ok) { $okCount++ } else { $failCount++ }
                if ($ok) { Add-Log ('اتثبت: ' + $name) 'ok' } else { Add-Log ('فشل تثبيت ' + $name + ': ' + $txt) 'err' }
                $results += [ordered]@{ path = $p; name = $name; ok = $ok; message = $txt }
            }
            Add-Log ('دفعة APK خلصت: ' + $okCount + ' نجحوا، ' + $failCount + ' فشلوا.') 'info'
            Send-Json $Ctx ([ordered]@{ ok = ($failCount -eq 0); results = $results; okCount = $okCount; failCount = $failCount })
        }
        default {
            Send-Json $Ctx ([ordered]@{ ok = $false; error = 'مسار مش معروف: ' + $Path }) 404
        }
    }
}

function Handle-Request {
    param($Ctx)
    $req = $Ctx.Request
    try { $req.Headers.Add('X-Frame-Options', 'SAMEORIGIN') } catch { }
    if (-not (Test-LocalRequest $Ctx)) {
        Send-Json $Ctx ([ordered]@{ ok = $false; error = 'forbidden' }) 403
        return
    }
    $path = $req.Url.AbsolutePath
    if ($path -like '/api/*') { Handle-Api -Ctx $Ctx -Path $path -Method $req.HttpMethod; return }
    if ($path -like '/reports/*') {
        $name = $path.Substring(9)
        if ($name -match '^[A-Za-z0-9\-_\.]+$') {
            $full = Join-Path $script:ReportsDir $name
            Send-LocalFile -Ctx $Ctx -Path $full -ContentType (Get-ContentType $full)
        } else { Send-Text $Ctx 'bad name' 'text/plain; charset=utf-8' 400 }
        return
    }
    if ($path -like '/backups/*') {
        $name = $path.Substring(9)
        $full = Find-BackupFile -Name $name
        if ($full) { Send-LocalFile -Ctx $Ctx -Path $full -ContentType 'application/zip' }
        else { Send-Text $Ctx 'not found' 'text/plain; charset=utf-8' 404 }
        return
    }
    if ($path -like '/desk/*') {
        $name = $path.Substring(6)
        if ($name -match '^[A-Za-z0-9\-_\.]+\.png$') {
            $full = Join-Path $script:DeskShotsDir $name
            Send-LocalFile -Ctx $Ctx -Path $full -ContentType 'image/png'
        } else { Send-Text $Ctx 'bad name' 'text/plain; charset=utf-8' 400 }
        return
    }
    if ($path -eq '/companion') {
        $full = Join-Path $script:WebDir 'companion.html'
        Send-LocalFile -Ctx $Ctx -Path $full -ContentType 'text/html; charset=utf-8'
        return
    }
    $name = 'index.html'
    if ($path -and $path -ne '/' -and $path -ne '') { $name = $path.TrimStart('/') }
    if ($name -notmatch '^[A-Za-z0-9\-_\.]+$') { Send-Text $Ctx 'not found' 'text/plain; charset=utf-8' 404; return }
    $full = Join-Path $script:WebDir $name
    Send-LocalFile -Ctx $Ctx -Path $full -ContentType (Get-ContentType $full)
}

# ---------------------------------------------------------------- التشغيل

function Test-ExistingInstance {
    param([int]$P)
    $url = 'http://localhost:' + $P + '/api/ping'
    $r = Invoke-HttpJson -Url $url -Method 'GET' -TimeoutSec 3
    if ($r.ok -and $r.json -and $r.json.ok -and $r.json.PSObject.Properties['version']) { return [string]$r.json.version }
    return ''
}

function Start-Server {
    # منفذ ثابت: لو الأداة شغالة أصلاً على نفس المنفذ بنفتح عليها بدل ما نفتح نسخة تانية.
    $existing = Test-ExistingInstance -P $Port
    if ($existing) {
        $url = 'http://localhost:' + $Port + '/'
        Write-Host ''
        Write-Host '  ============================================' -ForegroundColor DarkGray
        Write-Host '   Android Doctor - طبيب الأندرويد' -ForegroundColor Green
        Write-Host ("   Already running at {0} (version {1})" -f $url, $existing) -ForegroundColor Cyan
        Write-Host '   Opening the running copy - not starting a second one.' -ForegroundColor DarkGray
        Write-Host '  ============================================' -ForegroundColor DarkGray
        if (-not $NoBrowser) { try { Start-Process $url } catch { } }
        return
    }
    $listener = $null
    $bound = 0
    $l = New-Object System.Net.HttpListener
    try {
        $l.Prefixes.Add("http://localhost:$Port/")
        $l.Start()
        $listener = $l
        $bound = $Port
    } catch {
        try { $l.Close() } catch { }
    }
    if (-not $listener) {
        Write-Host ''
        Write-Host ("  ERROR: port {0} is taken by something else (not this tool)." -f $Port) -ForegroundColor Red
        Write-Host '  Close whatever is using it, then run start.bat again.' -ForegroundColor Red
        Write-Host ("  Check with:  netstat -ano | findstr :{0}" -f $Port) -ForegroundColor DarkGray
        return
    }
    $script:BoundPort = $bound
    $url = "http://localhost:$bound/"
    Write-Host ''
    Write-Host '  ============================================' -ForegroundColor DarkGray
    Write-Host '   Android Doctor - طبيب الأندرويد' -ForegroundColor Green
    Write-Host ("   Running at {0}" -f $url) -ForegroundColor Cyan
    Write-Host '   Close this window or press Ctrl+C to stop.' -ForegroundColor DarkGray
    Write-Host '  ============================================' -ForegroundColor DarkGray
    if ($script:AdbPath) { Write-Host ("   adb: {0}" -f $script:AdbPath) -ForegroundColor DarkGray }
    else { Write-Host '   adb: not found yet - set it from the Device tab.' -ForegroundColor Yellow }
    Write-Host ''
    if (-not $NoBrowser) { try { Start-Process $url } catch { } }
    try {
        while ($listener.IsListening -and -not $script:StopRequested) {
            $ctx = $null
            try { $ctx = $listener.GetContext() } catch { break }
            try { Handle-Request -Ctx $ctx }
            catch {
                $msg = $_.Exception.Message
                try { Send-Json $ctx ([ordered]@{ ok = $false; error = $msg }) 500 } catch { }
            }
        }
    } finally {
        try { $listener.Stop() } catch { }
        try { $listener.Close() } catch { }
    }
}

$script:StopRequested = $false
Load-State
Load-AiConfig
Load-AiResults
Load-Captures
$script:AdbPath = Resolve-Adb
Add-Log ('طبيب الأندرويد ' + $script:Version + ' بيبدأ.') 'info'
if ($script:AdbPath) { Add-Log ('ADB: ' + (Split-Path -Leaf $script:AdbPath)) 'info' } else { Add-Log 'مفيش adb.exe — حدده من تبويب الجهاز.' 'warn' }
Start-Server
