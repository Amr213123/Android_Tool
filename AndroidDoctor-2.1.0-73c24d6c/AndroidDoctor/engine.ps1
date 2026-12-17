# =====================================================================
#  engine.ps1 — محرك الأدلة (بيقرا حالة الجهاز الحقيقية عبر ADB)
#  بيتحمّل من server.ps1 بـ dot-source. كل الدوال بتشتغل في نفس الـ scope.
# =====================================================================

# حزم نظام معروفة: الصلاحيات الخطرة عندها عادية، فوزنها بيقل ومش بتتصدر القائمة.
$script:TrustedSystem = @(
    'com.android.systemui','com.google.android.gms','com.google.android.gsf',
    'com.android.settings','com.android.phone','com.android.vending',
    'com.google.android.packageinstaller','com.android.packageinstaller',
    'com.android.providers.settings','com.android.providers.media',
    'com.samsung.accessibility','com.google.android.googlequicksearchbox',
    'com.samsung.android.kgclient','com.samsung.android.mobileservice',
    'com.sec.android.app.launcher','com.android.launcher3','com.google.android.apps.nexuslauncher'
)

# تطبيقات مشهورة متثبتة من جوجل بلاي وواسعة الانتشار: الصلاحيات المعتادة عندها
# (فقاعات الشات، استثناء البطارية، إشعارات) وزنها قليل جدًا ومكتوب في الأدلة إنها طبيعية.
$script:KnownGood = @(
    'com.whatsapp','com.whatsapp.w4b','org.telegram.messenger','com.telegram.messenger',
    'com.android.chrome','com.google.android.youtube','com.google.android.gm',
    'com.google.android.apps.maps','com.google.android.apps.photos','com.google.android.dialer',
    'com.google.android.apps.messaging','com.google.android.calendar','com.google.android.contacts',
    'com.google.android.apps.docs','com.google.android.apps.youtube.music','com.google.android.apps.drive',
    'com.spotify.music','com.netflix.mediaclient','com.instagram.android','com.facebook.katana',
    'com.facebook.orca','com.zhiliaoapp.musically','com.ss.android.ugc.trill','com.snapchat.android',
    'com.twitter.android','com.microsoft.office.officehubrow','com.adobe.reader',
    'com.samsung.android.dialer','com.samsung.android.messaging','com.sec.android.gallery3d',
    'com.sec.android.app.camera','com.samsung.android.app.notes','com.samsung.android.calendar',
    'com.google.android.apps.tachyon','com.viber.voip','com.discord','com.slack',
    'com.microsoft.teams','com.zhiliaoapp.musically.go','com.imo.android.imoim'
)

$script:PermLabels = [ordered]@{
    'android.permission.SYSTEM_ALERT_WINDOW'        = 'الرسم فوق التطبيقات'
    'android.permission.BIND_ACCESSIBILITY_SERVICE' = 'خدمة تسهيل استخدام'
    'android.permission.REQUEST_INSTALL_PACKAGES'   = 'تثبيت تطبيقات من خارج المتجر'
    'android.permission.READ_SMS'                   = 'قراءة الرسايل'
    'android.permission.RECEIVE_SMS'                = 'استقبال الرسايل'
    'android.permission.SEND_SMS'                   = 'إرسال رسايل'
    'android.permission.RECEIVE_BOOT_COMPLETED'     = 'يشتغل مع تشغيل الجهاز'
    'android.permission.PACKAGE_USAGE_STATS'        = 'معرفة التطبيقات المستخدمة'
    'android.permission.BIND_DEVICE_ADMIN'          = 'مشرف جهاز'
    'android.permission.BIND_NOTIFICATION_LISTENER_SERVICE' = 'قراءة الإشعارات'
    'android.permission.READ_CONTACTS'              = 'قراءة جهات الاتصال'
    'android.permission.READ_CALL_LOG'              = 'قراءة سجل المكالمات'
    'android.permission.CAMERA'                     = 'الكاميرا'
    'android.permission.RECORD_AUDIO'               = 'تسجيل الصوت'
    'android.permission.ACCESS_FINE_LOCATION'       = 'الموقع الدقيق'
    'android.permission.QUERY_ALL_PACKAGES'         = 'رؤية كل التطبيقات'
    'android.permission.WRITE_SETTINGS'             = 'تغيير إعدادات النظام'
    'android.permission.SYSTEM_ALERT_WINDOW '       = 'الرسم فوق التطبيقات'
}

$script:LimitsList = @(
    'محتوى بيانات التطبيق (إعداداته وقواعده) — مش مقروء من غير روت.',
    'الكود نفسه وإيه شبكات الإعلانات المدمجة جواه — ده محتاج تحليل ملف الـAPK على الكمبيوتر، والأداة مش بتعمله تلقائيًا.',
    'العمليات اللي شغالة في الخلفية دلوقتي — من أندرويد 7 الـshell بيشوف عملياته هو بس.',
    'النوافذ اللي تطبيق بيرسمها جوه نفسه (مش نافذة نظام) — مش ممكن تمييزها من برة التطبيق.',
    'استهلاك الشبكة لكل تطبيق بالتفصيل — محتاج صلاحية خاصة أو روت.',
    'شهادة توقيع الـAPK — محتاجة apksigner على الكمبيوتر (الأداة بتقرا بصمة الملف sha256 بس).'
)

# ------------------------------------------------------------------ كاش

if (-not $script:Cache) { $script:Cache = @{} }

function Get-Cached {
    param([string]$Key, [int]$TtlSec = 90)
    $c = $script:Cache[$Key]
    if (-not $c) { return $null }
    if (((Get-Date) - $c.at).TotalSeconds -gt $TtlSec) { return $null }
    return $c.data
}

function Set-Cached {
    param([string]$Key, $Data)
    $script:Cache[$Key] = @{ at = (Get-Date); data = $Data }
}

function Clear-DeviceCache {
    $script:Cache = @{}
}

# ------------------------------------------------------------------ قراءة الحزم

# بيقرا "dumpsys package" مرة واحدة لكل الحزم ويفكها. لو فشل، بيرجع لحزمة حزمة.
function Get-PackageIndex {
    param([switch]$Force)
    if (-not $Force) {
        $c = Get-Cached 'pkgindex' 120
        if ($c) { return $c }
    }
    $map = [ordered]@{}
    $r = Invoke-AdbShell -Command 'dumpsys package' -TimeoutSec 150
    $text = ''
    if ($r.ok -and $r.out) { $text = [string]$r.out }

    if ($text.Length -gt 200) {
        $cur = $null
        foreach ($line in ($text -split "`r?`n")) {
            if ($line -match '^\s*Package \[([^\]]+)\]') {
                $name = $Matches[1].Trim()
                if ($map.Contains($name)) { $cur = $null; continue }
                $cur = [ordered]@{
                    package = $name; userId = 0; codePath = ''; versionName = ''
                    targetSdk = 0; minSdk = 0; versionCode = 0
                    firstInstall = ''; lastUpdate = ''; installer = ''
                    flags = ''; enabledState = -1; granted = @(); sharedUser = ''
                }
                $map[$name] = $cur
                continue
            }
            if (-not $cur) { continue }
            if ($line -match '^\s*userId=(\d+)') { $cur.userId = [int]$Matches[1]; continue }
            if ($line -match '^\s*codePath=(\S+)') { $cur.codePath = $Matches[1]; continue }
            if ($line -match '^\s*versionCode=(\d+)\s+minSdk=(\d+)\s+targetSdk=(\d+)') {
                $cur.versionCode = [int]$Matches[1]; $cur.minSdk = [int]$Matches[2]; $cur.targetSdk = [int]$Matches[3]; continue
            }
            if ($line -match '^\s*versionName=(\S+)') { $cur.versionName = $Matches[1]; continue }
            if ($line -match '^\s*firstInstallTime=(.+)$') { $cur.firstInstall = $Matches[1].Trim(); continue }
            if ($line -match '^\s*lastUpdateTime=(.+)$') { $cur.lastUpdate = $Matches[1].Trim(); continue }
            if ($line -match '^\s*installerPackageName=(\S+)') { $cur.installer = $Matches[1].Trim(); continue }
            if ($line -match '^\s*flags=\[(.*)\]') { $cur.flags = $Matches[1]; continue }
            if ($line -match '^\s*sharedUser=(.+)$') { $cur.sharedUser = $Matches[1].Trim(); continue }
            if ($line -match '^\s*User 0:.*enabled=(-?\d+)') { $cur.enabledState = [int]$Matches[1]; continue }
            if ($line -match '^\s*(android\.permission\.[A-Za-z0-9_]+):\s*granted=true') {
                $p = $Matches[1]
                if ($cur.granted -notcontains $p) { $cur.granted = @($cur.granted) + $p }
                continue
            }
        }
    }

    # احتياطي: لو القراءة الكبيرة فشلت أو رجعت حزم قليلة
    if ($map.Count -lt 3) {
        $sets = Get-PackageSets
        $all = @($sets.thirdParty) + @($sets.system)
        $all = @($all | Select-Object -Unique)
        if ($all.Count -gt 400) { $all = $all[0..399] }
        foreach ($p in $all) {
            if ($map.Contains($p)) { continue }
            $one = Get-PackageDumpOne -Package $p
            if ($one) { $map[$p] = $one }
        }
    }

    $data = [ordered]@{ packages = $map; source = $(if ($text.Length -gt 200) { 'bulk' } else { 'per-package' }) }
    Set-Cached 'pkgindex' $data
    return $data
}

function Get-PackageDumpOne {
    param([string]$Package)
    $r = Invoke-AdbShell -Command ('dumpsys package ' + $Package) -TimeoutSec 45
    if (-not $r.ok -or -not $r.out) { return $null }
    $cur = [ordered]@{
        package = $Package; userId = 0; codePath = ''; versionName = ''
        targetSdk = 0; minSdk = 0; versionCode = 0
        firstInstall = ''; lastUpdate = ''; installer = ''
        flags = ''; enabledState = -1; granted = @(); sharedUser = ''
    }
    foreach ($line in ([string]$r.out -split "`r?`n")) {
        if ($line -match '^\s*userId=(\d+)') { $cur.userId = [int]$Matches[1]; continue }
        if ($line -match '^\s*codePath=(\S+)') { $cur.codePath = $Matches[1]; continue }
        if ($line -match '^\s*versionCode=(\d+)\s+minSdk=(\d+)\s+targetSdk=(\d+)') {
            $cur.versionCode = [int]$Matches[1]; $cur.minSdk = [int]$Matches[2]; $cur.targetSdk = [int]$Matches[3]; continue
        }
        if ($line -match '^\s*versionName=(\S+)') { $cur.versionName = $Matches[1]; continue }
        if ($line -match '^\s*firstInstallTime=(.+)$') { $cur.firstInstall = $Matches[1].Trim(); continue }
        if ($line -match '^\s*lastUpdateTime=(.+)$') { $cur.lastUpdate = $Matches[1].Trim(); continue }
        if ($line -match '^\s*installerPackageName=(\S+)') { $cur.installer = $Matches[1].Trim(); continue }
        if ($line -match '^\s*flags=\[(.*)\]') { $cur.flags = $Matches[1]; continue }
        if ($line -match '^\s*sharedUser=(.+)$') { $cur.sharedUser = $Matches[1].Trim(); continue }
        if ($line -match '^\s*User 0:.*enabled=(-?\d+)') { $cur.enabledState = [int]$Matches[1]; continue }
        if ($line -match '^\s*(android\.permission\.[A-Za-z0-9_]+):\s*granted=true') {
            $p = $Matches[1]
            if ($cur.granted -notcontains $p) { $cur.granted = @($cur.granted) + $p }
        }
    }
    return $cur
}

# ------------------------------------------------------------------ حالة الجهاز العامة

function Get-DeviceFlags {
    param([switch]$Force)
    if (-not $Force) {
        $c = Get-Cached 'devflags' 120
        if ($c) { return $c }
    }
    $flags = [ordered]@{
        overlays = @(); overlayMethod = ''; overlayPartial = $false
        accessibility = @(); notifListeners = @(); usageAccess = @()
        dozeWhitelist = @(); admins = @(); deviceOwner = ''; profileOwner = ''
        home = $null; homeHandlers = @()
        buildDateText = ''; buildDateMs = 0
    }

    $o = Get-OverlayPackages
    $flags.overlays = @($o.packages)
    $flags.overlayMethod = $o.method
    $flags.overlayPartial = [bool]$o.partial
    $flags.accessibility = @(Get-AccessibilityPackages)

    $n = Invoke-AdbShell -Command 'settings get secure enabled_notification_listeners' -TimeoutSec 20
    if ($n.ok -and $n.out) {
        $v = $n.out.Trim()
        if ($v -and $v -ne 'null') {
            foreach ($part in ($v -split ':')) {
                if ($part -match '^\s*([A-Za-z0-9_.]+)/') { $flags.notifListeners += $Matches[1] }
            }
        }
    }
    $flags.notifListeners = @($flags.notifListeners | Select-Object -Unique)

    $u = Invoke-AdbShell -Command 'cmd appops query-op GET_USAGE_STATS allow' -TimeoutSec 40
    if ($u.ok -and $u.out) {
        foreach ($l in ($u.out -split "`r?`n")) {
            $t = $l.Trim()
            if ($t -match '^[A-Za-z0-9_.]+$') { $flags.usageAccess += $t }
        }
    }
    $flags.usageAccess = @($flags.usageAccess | Select-Object -Unique)

    $d = Invoke-AdbShell -Command 'dumpsys deviceidle whitelist' -TimeoutSec 25
    if ($d.ok -and $d.out) {
        foreach ($l in ($d.out -split "`r?`n")) {
            $t = $l.Trim()
            if ($t -match '^[a-z\-]+,([A-Za-z0-9_.]+)(,\d+)?$') { $flags.dozeWhitelist += $Matches[1] }
        }
    }
    $flags.dozeWhitelist = @($flags.dozeWhitelist | Select-Object -Unique)

    $adm = Get-DeviceAdmins
    $flags.admins = @($adm.admins)
    $flags.deviceOwner = $adm.deviceOwner
    $flags.profileOwner = $adm.profileOwner

    $flags.home = Get-CurrentHome
    $flags.homeHandlers = @(Get-HomeHandlers)

    $flags.buildDateText = Get-Prop 'ro.build.date'
    $utc = Get-Prop 'ro.build.date.utc'
    if ($utc -match '^\d+$') {
        $epoch = [long]$utc
        $origin = New-Object System.DateTime(1970, 1, 1, 0, 0, 0, [System.DateTimeKind]::Utc)
        $flags.buildDateMs = [long]($origin.AddSeconds($epoch) - (Get-Date '1970-01-01')).TotalMilliseconds
    }

    Set-Cached 'devflags' $flags
    return $flags
}

# ------------------------------------------------------------------ الاستهلاك في الخلفية

function ConvertTo-Ms {
    param([string]$Text)
    $ms = 0.0
    if ($Text -match '(\d+)h') { $ms += [double]$Matches[1] * 3600000 }
    if ($Text -match '(\d+)m') { $ms += [double]$Matches[1] * 60000 }
    if ($Text -match '(\d+)s') { $ms += [double]$Matches[1] * 1000 }
    if ($Text -match '(\d+)ms') { $ms += [double]$Matches[1] }
    return [long]$ms
}

function Get-BatteryIndex {
    param([switch]$Force)
    if (-not $Force) {
        $c = Get-Cached 'battery' 120
        if ($c) { return $c }
    }
    $res = [ordered]@{ power = @{}; wakeLocks = @{}; ok = $false }
    $r = Invoke-AdbShell -Command 'dumpsys batterystats --charged' -TimeoutSec 120
    if (-not $r.ok -or -not $r.out) {
        Set-Cached 'battery' $res
        return $res
    }
    $res.ok = $true
    foreach ($line in ([string]$r.out -split "`r?`n")) {
        if ($line -match '^\s*Uid\s+(u\d+a\d+|u\d+|1000|\d+):\s*([0-9\.]+)') {
            $uidKey = $Matches[1]
            $mah = [double]$Matches[2]
            $uidNum = 0
            if ($uidKey -match '^u(\d+)a(\d+)$') {
                $usr = [int]$Matches[1]; $appid = [int]$Matches[2]
                if ($usr -eq 0) { $uidNum = 10000 + $appid } else { $uidNum = $usr * 100000 + 10000 + $appid }
            }
            elseif ($uidKey -match '^u(\d+)$') { $uidNum = [int]$Matches[1] }
            elseif ($uidKey -match '^\d+$') { $uidNum = [int]$uidKey }
            if ($uidNum -gt 0) {
                $prev = 0.0
                if ($res.power.ContainsKey([string]$uidNum)) { $prev = [double]$res.power[[string]$uidNum] }
                if ($mah -gt $prev) { $res.power[[string]$uidNum] = $mah }
            }
            continue
        }
        if ($line -match '^\s*Wake lock \d+\s+(.+?):\s*(.+?)\s*\((\d+) times\)') {
            $tag = $Matches[1].Trim()
            $durMs = ConvertTo-Ms $Matches[2]
            $count = [int]$Matches[3]
            $pkg = ''
            $best = ''
            foreach ($m in [regex]::Matches($tag, '[A-Za-z_][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+')) {
                $cand = $m.Value
                if ($cand.Length -gt $best.Length) { $best = $cand }
            }
            $pkg = $best
            if (-not $pkg) { continue }
            if (-not $res.wakeLocks.ContainsKey($pkg)) { $res.wakeLocks[$pkg] = @() }
            $res.wakeLocks[$pkg] = @($res.wakeLocks[$pkg]) + @([ordered]@{ tag = $tag; ms = $durMs; count = $count })
            continue
        }
    }
    Set-Cached 'battery' $res
    return $res
}

function Get-AlarmIndex {
    param([switch]$Force)
    if (-not $Force) {
        $c = Get-Cached 'alarms' 120
        if ($c) { return $c }
    }
    $counts = @{}
    $r = Invoke-AdbShell -Command 'dumpsys alarm' -TimeoutSec 90
    if ($r.ok -and $r.out) {
        foreach ($m in [regex]::Matches([string]$r.out, 'PendingIntentRecord\{[0-9a-fA-F]+\s+([A-Za-z0-9_.]+)')) {
            $p = $m.Groups[1].Value
            if ($counts.ContainsKey($p)) { $counts[$p] = [int]$counts[$p] + 1 } else { $counts[$p] = 1 }
        }
    }
    Set-Cached 'alarms' $counts
    return $counts
}

function Get-ExitInfo {
    param([string]$Package)
    $res = [ordered]@{ available = $false; crash = 0; anr = 0; other = 0; total = 0; note = '' }
    if (-not $Package) { return $res }
    $caps = Get-DeviceCaps
    if ($caps.features -and -not $caps.features['exitInfo']) {
        $res.note = ('سجل الأعطال مش مدعوم على أندرويد ' + $caps.release + ' (API ' + $caps.sdk + ') — محتاج أندرويد 11 أو أحدث.')
        return $res
    }
    $key = 'exit:' + $Package
    $c = Get-Cached $key 120
    if ($c) { return $c }
    $r = Invoke-AdbShell -Command ('dumpsys activity exit-info ' + $Package) -TimeoutSec 45
    if (-not $r.ok -or -not $r.out) {
        $res.note = 'الأمر مش مدعوم على النسخة دي من أندرويد.'
        Set-Cached $key $res
        return $res
    }
    $txt = [string]$r.out
    if ($txt -match 'Unknown command|Unknown option|No exit info|Error:') {
        $res.note = 'مفيش بيانات خروج مسجلة للتطبيق ده.'
        Set-Cached $key $res
        return $res
    }
    $found = 0
    foreach ($m in [regex]::Matches($txt, '(?<![A-Za-z])reason=(\d+)(?:\s*\(([A-Z_]+)\))?')) {
        $code = [int]$m.Groups[1].Value
        $lbl = $m.Groups[2].Value
        $found++
        if ($code -eq 4 -or $code -eq 5 -or $lbl -like '*CRASH*') { $res.crash++ }
        elseif ($code -eq 6 -or $lbl -eq 'ANR') { $res.anr++ }
        else { $res.other++ }
    }
    if ($found -gt 0) {
        $res.available = $true
        $res.total = $found
    } else {
        $res.note = 'مفيش بيانات خروج مسجلة للتطبيق ده.'
    }
    Set-Cached $key $res
    return $res
}

function Get-ApkHash {
    param([string]$Package)
    $res = [ordered]@{ sha256 = ''; available = $false; note = '' }
    $key = 'hash:' + $Package
    $c = Get-Cached $key 600
    if ($c) { return $c }
    $p = Invoke-AdbShell -Command ('pm path ' + $Package) -TimeoutSec 30
    $path = ''
    if ($p.ok -and $p.out) {
        foreach ($l in ([string]$p.out -split "`r?`n")) {
            $t = $l.Trim()
            if ($t -match '^package:(.+)$') { $path = $Matches[1].Trim(); break }
        }
    }
    if (-not $path) { $res.note = 'مش لاقي مسار الـAPK على الجهاز.'; Set-Cached $key $res; return $res }
    $h = Invoke-AdbShell -Command ('sha256sum ' + $path) -TimeoutSec 90
    if ($h.ok -and $h.out -and ([string]$h.out -match '([0-9a-fA-F]{64})')) {
        $res.sha256 = $Matches[1].ToLower()
        $res.available = $true
    } else {
        $res.note = 'الجهاز مش بيدعم sha256sum من غير روت.'
    }
    Set-Cached $key $res
    return $res
}

# ------------------------------------------------------------------ سياق الجهاز (كل حاجة مرة واحدة)

function Get-DeviceContext {
    param([switch]$Force, [switch]$Light)
    $ck = 'ctx'
    if ($Light) { $ck = 'ctxlight' }
    if (-not $Force) {
        $c = Get-Cached $ck 60
        if ($c) { return $c }
    }
    $idx = Get-PackageIndex -Force:$Force
    $flags = Get-DeviceFlags -Force:$Force
    if ($Light) {
        $bat = [ordered]@{ power = @{}; wakeLocks = @{}; ok = $false }
        $alm = @{}
    } else {
        $bat = Get-BatteryIndex -Force:$Force
        $alm = Get-AlarmIndex -Force:$Force
    }
    $sets = Get-PackageSets

    $byUid = @{}
    foreach ($k in $idx.packages.Keys) {
        $u = [int]$idx.packages[$k].userId
        if ($u -gt 0) { $byUid[[string]$u] = $k }
    }
    $powerByPkg = @{}
    foreach ($u in $bat.power.Keys) {
        if ($byUid.ContainsKey([string]$u)) {
            $pk = $byUid[[string]$u]
            $powerByPkg[$pk] = [double]$bat.power[$u]
        }
    }
    $adminPkgs = @()
    foreach ($a in $flags.admins) { $adminPkgs += $a.package }
    $homePkg = ''
    if ($flags.home) { $homePkg = [string]$flags.home.package }

    $ctx = [ordered]@{
        at            = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
        index         = $idx
        flags         = $flags
        sets          = $sets
        power         = $powerByPkg
        wakeLocks     = $bat.wakeLocks
        batteryOk     = $bat.ok
        alarms        = $alm
        adminPkgs     = @($adminPkgs | Select-Object -Unique)
        homePkg       = $homePkg
        buildDateMs   = [long]$flags.buildDateMs
        buildDateText = [string]$flags.buildDateText
        light         = [bool]$Light
    }
    Set-Cached $ck $ctx
    return $ctx
}

# ------------------------------------------------------------------ ملف الأدلة لتطبيق واحد

function Build-Dossier {
    param([string]$Package, $Ctx, [switch]$WithHash, [switch]$Deep)

    if (-not $Ctx) { $Ctx = Get-DeviceContext }
    $idx = $Ctx.index
    $flags = $Ctx.flags
    $sets = $Ctx.sets

    $info = $null
    if ($idx.packages.Contains($Package)) { $info = $idx.packages[$Package] }

    $isSystem = ($sets.system -contains $Package)
    $isDisabled = ($sets.disabled -contains $Package)
    $installer = ''
    if ($info -and $info.installer) { $installer = [string]$info.installer }
    if (-not $installer -and $sets.installer.ContainsKey($Package)) { $installer = [string]$sets.installer[$Package] }
    $installerIsNull = (-not $installer -or $installer -eq 'null')
    $installerLabel = 'مش معروف'
    if (-not $installerIsNull -and $script:InstallerLabels.Contains($installer)) { $installerLabel = $script:InstallerLabels[$installer] }
    elseif (-not $installerIsNull) { $installerLabel = $installer }
    elseif ($isSystem) { $installerLabel = 'متثبت مع النظام' }

    $granted = @()
    if ($info) { $granted = @($info.granted) }
    $codePath = ''
    if ($info) { $codePath = [string]$info.codePath }
    $inSystemImage = $false
    if ($codePath -match '^/(system|product|vendor|system_ext|odm|oem|apex|system_dlkm)/') { $inSystemImage = $true }
    $dataOnly = ($codePath -match '^/data/')

    $installMs = [long]0
    if ($info -and $info.firstInstall) {
        try {
            $ci = [System.Globalization.CultureInfo]::InvariantCulture
            $dt = [datetime]::ParseExact([string]$info.firstInstall, 'yyyy-MM-dd HH:mm:ss', $ci)
            $installMs = [long]($dt - (Get-Date '1970-01-01')).TotalMilliseconds
        } catch { $installMs = 0 }
    }
    $daysSinceInstall = -1
    if ($installMs -gt 0) {
        $instLocal = (Get-Date '1970-01-01').AddMilliseconds([double]$installMs)
        $daysSinceInstall = [int][Math]::Round(((Get-Date) - $instLocal).TotalDays)
    }
    $daysAfterBuild = -1
    if ($installMs -gt 0 -and $Ctx.buildDateMs -gt 0) {
        $daysAfterBuild = [int][Math]::Round(($installMs - $Ctx.buildDateMs) / 86400000.0)
    }

    $sideloaded = $false
    if (-not $isSystem) {
        if ($installerIsNull) { $sideloaded = $true }
        if ($installer -eq 'com.android.packageinstaller' -or $installer -eq 'com.google.android.packageinstaller') { $sideloaded = $true }
    }

    $hasOverlay = ($flags.overlays -contains $Package) -or ($granted -contains 'android.permission.SYSTEM_ALERT_WINDOW')
    $hasA11y = ($flags.accessibility -contains $Package)
    $hasNotif = ($flags.notifListeners -contains $Package)
    $hasUsage = ($flags.usageAccess -contains $Package)
    $hasAdmin = ($Ctx.adminPkgs -contains $Package)
    $inDoze = ($flags.dozeWhitelist -contains $Package)
    $isHome = ($Ctx.homePkg -eq $Package)
    $isStockLauncher = $script:StockLaunchers.Contains($Package)
    $isTrusted = ($script:TrustedSystem -contains $Package)
    $debuggable = ($info -and ([string]$info.flags -match 'DEBUGGABLE'))
    $targetSdk = 0
    if ($info) { $targetSdk = [int]$info.targetSdk }

    $signals = New-Object System.Collections.ArrayList
    $unknowns = New-Object System.Collections.ArrayList
    $add = {
        param([string]$k, [string]$t, [int]$w, [string]$kind)
        if (-not $kind) { $kind = 'risk' }
        [void]$signals.Add([ordered]@{ key = $k; text = $t; weight = $w; kind = $kind })
    }

    # --- هوية الحزمة
    if (-not $info) { [void]$unknowns.Add('مفيش قراءة كاملة لبيانات الحزمة من الجهاز.') }

    # --- اللانشر
    if ($isHome -and -not $isStockLauncher) {
        & $add 'home' 'اللانشر الافتراضي على الجهاز دلوقتي (بيستقبل زرار الهوم)' 30
    } elseif ($isHome) {
        & $add 'home_stock' 'اللانشر الافتراضي، وهو لانشر النظام الأصلي' 0 'info'
    }
    $isHandler = $false
    foreach ($h in $flags.homeHandlers) { if ($h.package -eq $Package) { $isHandler = $true } }
    if ($isHandler -and -not $isHome -and -not $isStockLauncher) {
        & $add 'home_handler' 'مسجل على إنه شاشة رئيسية بديلة (HOME) بس مش هو الافتراضي' 8
    }

    # --- التثبيت
    if ($isSystem) {
        & $add 'preinstalled' 'متثبت مع النظام (تطبيق جاي مع الروم) — ده مش دليل إعلانات بحد ذاته' 0 'info'
        if ($dataOnly -and -not $isTrusted -and $installerIsNull) {
            & $add 'sys_data_only' 'مصنّف كتطبيق نظام، بس ملف الـAPK بتاعه في /data/app ومفيش متجر مسجل — يعني مش من صورة النظام' 14
        }
        if ($daysAfterBuild -ge 30 -and -not $isTrusted) {
            & $add 'sys_late' ('اتثبت بعد بناء النظام بـ' + $daysAfterBuild + ' يوم') 8
        }
    } else {
        if ($sideloaded) {
            if ($installerIsNull) { & $add 'sideload' 'متثبت من ملف APK — مفيش متجر مسجل كمصدر التثبيت' 12 }
            else { & $add 'sideload' ('متثبت من ملف APK (المثبّت: ' + $installer + ')') 10 }
        } elseif ($installer -eq 'com.android.vending') {
            & $add 'play' 'متثبت من جوجل بلاي' 0 'info'
        } elseif (-not $installerIsNull) {
            & $add 'store' ('متثبت من: ' + $installerLabel) 0 'info'
        }
        if ($daysSinceInstall -ge 0 -and $daysSinceInstall -le 14) {
            & $add 'recent' ('اتثبت قبل ' + $daysSinceInstall + ' يوم') 8
        }
    }
    if ($debuggable) { & $add 'debug' 'النسخة دي debuggable (مبنية للتطوير) — نادر في تطبيق عادي' 8 }
    if ($targetSdk -gt 0 -and $targetSdk -le 25) {
        & $add 'oldsdk' ('بيستهدف أندرويد قديم جدًا (targetSdk ' + $targetSdk + ')') 5
    }

    # --- الصلاحيات
    $isKnownGood = ($script:KnownGood -contains $Package)
    $wOverlay = 14; $wA11y = 20; $wNotif = 10; $wAdmin = 16
    $wUsage = 4; $wDoze = 4; $wInstall = 8; $wSms = 10; $wBoot = 2
    if ($isTrusted) { $wOverlay = 3; $wA11y = 4; $wNotif = 3; $wAdmin = 6 }
    if ($isKnownGood -and -not $isTrusted) {
        # الوزن بيقل، والسبب بيتكتب في الأدلة نفسها
        $wOverlay = 2; $wNotif = 2; $wUsage = 1; $wDoze = 1; $wInstall = 2; $wSms = 3; $wBoot = 0
    }
    if ($isKnownGood -and ($hasOverlay -or $inDoze -or $hasNotif -or $hasUsage)) {
        & $add 'known_good' 'تطبيق مشهور من جوجل بلاي: الصلاحيات دي معروفة وطبيعية ليه، مش محسوبة كدليل' 0 'info'
    }
    if ($hasOverlay) { & $add 'overlay' 'عنده صلاحية الرسم فوق التطبيقات (SYSTEM_ALERT_WINDOW) مفعّلة' $wOverlay }
    if ($hasA11y) { & $add 'a11y' 'خدمة تسهيل استخدام مفعّلة — بتقدر تقرا الشاشة وتضغط بدالك' $wA11y }
    if ($hasAdmin) { & $add 'admin' 'ماسك صلاحية مشرف الجهاز (Device Admin) — بتمنع حذفه' $wAdmin }
    if ($hasNotif) { & $add 'notif' 'مسجل كقارئ إشعارات (بيشوف إشعارات كل التطبيقات)' $wNotif }
    if ($hasUsage) { & $add 'usage' 'عنده صلاحية إحصاءات الاستخدام' $wUsage }
    if ($inDoze) { & $add 'doze' 'مستثنى من توفير البطارية (بيشتغل في الخلفية من غير قيود)' $wDoze }
    if ($granted -contains 'android.permission.REQUEST_INSTALL_PACKAGES') {
        & $add 'install_pkgs' 'بيقدر يثبّت تطبيقات تانية من داخل نفسه' $wInstall
    }
    if (($granted -contains 'android.permission.READ_SMS') -or ($granted -contains 'android.permission.RECEIVE_SMS')) {
        & $add 'sms' 'عنده صلاحية على الرسايل (SMS)' $wSms
    }
    if ($granted -contains 'android.permission.RECEIVE_BOOT_COMPLETED' -and $wBoot -gt 0) {
        & $add 'boot' 'بيشتغل تلقائي مع تشغيل الجهاز' $wBoot
    }

    # --- النشاط المرصود
    $hits = 0; $firstSeen = ''; $lastSeen = ''
    if ($script:Scan -and $script:Scan.hits.ContainsKey($Package)) {
        $h = $script:Scan.hits[$Package]
        $hits = [int]$h.hits; $firstSeen = [string]$h.first; $lastSeen = [string]$h.last
    }
    if ($hits -gt 0) {
        $w = $hits * 6
        if ($w -gt 18) { $w = 18 }
        & $add 'fg' ('ظهر في مقدمة الشاشة ' + $hits + ' مرة وقت الفحص') $w
    }
    $caps = 0
    foreach ($cp in $script:Captures) { if ($cp.package -eq $Package) { $caps++ } }
    if ($caps -gt 0) {
        & $add 'capture' ('اتالتقط ' + $caps + ' مرة والإعلان على الشاشة (انت اللي ضغطت الالتقاط)') 40
    }

    # --- الاستهلاك والاستقرار
    $power = 0.0
    if ($Ctx.power.ContainsKey($Package)) { $power = [double]$Ctx.power[$Package] }
    $wlCount = 0; $wlMs = [long]0
    if ($Ctx.wakeLocks.ContainsKey($Package)) {
        foreach ($l in $Ctx.wakeLocks[$Package]) { $wlCount += [int]$l.count; $wlMs += [long]$l.ms }
    }
    if ($wlCount -gt 0) {
        $w = $wlCount * 2
        if ($w -gt 8) { $w = 8 }
        if ($isKnownGood) { $w = [int][Math]::Round($w / 2) }
        & $add 'wakelock' ('مسك الجهاز صاحي ' + $wlCount + ' مرة (wake locks)') $w
    }
    $powerW = 6
    if ($isKnownGood) { $powerW = 2 }
    if ($power -ge 80) { & $add 'power' ('استهلاك بطارية تقديري ' + [Math]::Round($power, 1) + ' مللي أمبير') $powerW }
    elseif ($power -gt 0) { & $add 'power_low' ('استهلاك بطارية تقديري ' + [Math]::Round($power, 1) + ' مللي أمبير') 0 'info' }
    $alarms = 0
    if ($Ctx.alarms.ContainsKey($Package)) { $alarms = [int]$Ctx.alarms[$Package] }
    if ($alarms -ge 3) { & $add 'alarm' ('عنده ' + $alarms + ' منبه (alarm) مسجل بيصحّي الجهاز') 3 }

    $exit = [ordered]@{ available = $false; crash = 0; anr = 0; other = 0; total = 0; note = 'سجل الأعطال بيتقرا في الفحص العميق.' }
    if ($Deep) {
        $exit = Get-ExitInfo -Package $Package
        if ($exit.note) { [void]$unknowns.Add('سجل الأعطال: ' + $exit.note) }
    }
    if ($exit.available -and ($exit.crash + $exit.anr) -ge 2) {
        & $add 'stability' ('بيقع أو بيتعلق: ' + $exit.anr + ' ANR و' + $exit.crash + ' كراش') 4
    }

    if ($Deep -and -not $Ctx.batteryOk) { [void]$unknowns.Add('إحصاءات البطارية مش متاحة على الجهاز ده.') }

    # --- بصمة الملف
    $hash = [ordered]@{ sha256 = ''; available = $false; note = '' }
    if ($WithHash) {
        $hash = Get-ApkHash -Package $Package
        if (-not $hash.available -and $hash.note) { [void]$unknowns.Add('بصمة الـAPK: ' + $hash.note) }
    }

    # --- الحكم
    $score = 0
    foreach ($s in $signals) { $score += [int]$s.weight }
    if ($isTrusted -and $score -gt 0) { $score = [int][Math]::Round($score * 0.6) }
    if ($score -gt 100) { $score = 100 }

    # "دليل قوي" محتاج دليل مساند، مش صلاحية شائعة + نشاط خلفية بس.
    $anchors = 0
    if ($sideloaded) { $anchors++ }
    if ($targetSdk -gt 0 -and $targetSdk -le 25) { $anchors++ }
    if ($isHome -and -not $isStockLauncher) { $anchors++ }
    if ($caps -gt 0) { $anchors++ }
    if ($hasA11y -and $hasAdmin) { $anchors++ }
    if ($hasOverlay -and -not $isKnownGood -and -not $isTrusted) { $anchors++ }

    $level = 'low'; $levelLabel = 'مفيش دليل'
    if ($score -ge 65 -and $anchors -ge 1) { $level = 'strong'; $levelLabel = 'دليل قوي' }
    elseif ($score -ge 40) { $level = 'review'; $levelLabel = 'محتاج مراجعة' }
    elseif ($score -ge 22) { $level = 'watch'; $levelLabel = 'مؤشر ضعيف' }
    elseif ($isSystem) { $level = 'preinstalled'; $levelLabel = 'متثبت مع النظام' }
    if ($score -ge 65 -and $anchors -eq 0) {
        & $add 'no_anchor' 'الدرجة عالية بس مفيش دليل مساند (مصدر تثبيت، أو نسخة قديمة، أو ظهور فعلي) — مش هنسميه دليل قوي' 0 'info'
    }

    $texts = @()
    foreach ($s in $signals) {
        $k = [string]$s.key
        if ([int]$s.weight -gt 0 -or $k -eq 'known_good' -or $k -eq 'preinstalled') { $texts += [string]$s.text }
    }

    $wlList = @()
    if ($Ctx.wakeLocks.ContainsKey($Package)) {
        foreach ($l in $Ctx.wakeLocks[$Package]) {
            $wlList += [ordered]@{ tag = [string]$l.tag; minutes = [Math]::Round([long]$l.ms / 60000.0, 1); count = [int]$l.count }
        }
    }

    $kbEntry = Get-KbEntry -Package $Package
    $kb = $null
    if ($kbEntry) {
        $kb = [ordered]@{
            name         = [string]$kbEntry.name
            what         = [string]$kbEntry.what
            tier         = [string]$kbEntry.tier
            tierLabel    = (Get-KbTierLabel ([string]$kbEntry.tier))
            confirmed    = [bool]$kbEntry.confirmed
            source       = [string]$kbEntry.source
            breakIfDisabled = [string]$kbEntry.breakIfDisabled
        }
        if ($kbEntry.tier -eq 'dangerous') {
            & $add 'kb_danger' ('قاعدة المعرفة: ' + $kbEntry.name + ' — ' + (Get-KbTierLabel 'dangerous')) 0 'info'
        } elseif ($kbEntry.tier -eq 'caution') {
            & $add 'kb_caution' ('قاعدة المعرفة: ' + $kbEntry.name + ' — ' + (Get-KbTierLabel 'caution')) 0 'info'
        } else {
            & $add 'kb_safe' ('قاعدة المعرفة: ' + $kbEntry.name + ' — ' + (Get-KbTierLabel 'safe')) 0 'info'
        }
    }

    return [ordered]@{
        package    = $Package
        label      = (Get-FriendlyLabel $Package)
        kb         = $kb
        isSystem   = $isSystem
        isTrusted  = $isTrusted
        isStockLauncher = $isStockLauncher
        enabled    = (-not $isDisabled)
        blocked    = (@($script:State['blocklist']) -contains $Package)
        score      = $score
        level      = $level
        levelLabel = $levelLabel
        evidence   = $texts
        signals    = @($signals)
        install    = [ordered]@{
            installer      = $installer
            installerLabel = $installerLabel
            sideloaded     = $sideloaded
            firstInstall   = $(if ($info) { [string]$info.firstInstall } else { '' })
            lastUpdate     = $(if ($info) { [string]$info.lastUpdate } else { '' })
            daysSince      = $daysSinceInstall
            daysAfterBuild = $daysAfterBuild
            buildDate      = $Ctx.buildDateText
            codePath       = $codePath
            inSystemImage  = $inSystemImage
            dataOnly       = $dataOnly
            versionName    = $(if ($info) { [string]$info.versionName } else { '' })
            targetSdk      = $targetSdk
            minSdk         = $(if ($info) { [int]$info.minSdk } else { 0 })
            debuggable     = [bool]$debuggable
        }
        perms      = [ordered]@{
            granted       = $granted
            overlay       = [bool]$hasOverlay
            accessibility = [bool]$hasA11y
            deviceAdmin   = [bool]$hasAdmin
            notifListener = [bool]$hasNotif
            usageAccess   = [bool]$hasUsage
            dozeWhitelist = [bool]$inDoze
            count         = @($granted).Count
        }
        activity   = [ordered]@{
            foregroundHits = $hits
            firstSeen      = $firstSeen
            lastSeen       = $lastSeen
            captures       = $caps
        }
        usage      = [ordered]@{
            powerMah     = [Math]::Round($power, 1)
            wakeLockCount = $wlCount
            wakeLockMinutes = [Math]::Round($wlMs / 60000.0, 1)
            wakeLocks    = $wlList
            alarms       = $alarms
        }
        stability  = $exit
        apk        = $hash
        unknowns   = @($unknowns)
    }
}

function Get-SuspectRanking {
    param($Dossiers, [int]$Top = 5)
    $list = @()
    foreach ($d in @($Dossiers)) {
        if (-not $d) { continue }
        if ($script:ProtectedPackages -contains $d.package) { continue }
        if ($d.isStockLauncher) { continue }
        if ([int]$d.score -lt 22) { continue }
        $list += $d
    }
    $sorted = @($list | Sort-Object -Property @{ Expression = { [int]$_.score }; Descending = $true })
    if ($sorted.Count -gt $Top) { $sorted = $sorted[0..($Top - 1)] }
    return $sorted
}

# ------------------------------------------------------------------ جلسة الفحص والالتقاط

if (-not $script:Scan) {
    $script:Scan = @{ active = $false; endsAt = 0; started = ''; hits = @{} }
}
if (-not $script:Captures) { $script:Captures = @() }

function Start-ScanSession {
    param([int]$Seconds = 120)
    if ($Seconds -lt 20) { $Seconds = 20 }
    if ($Seconds -gt 1800) { $Seconds = 1800 }
    $script:Scan = @{
        active  = $true
        endsAt  = (Get-Date).AddSeconds($Seconds)
        started = (Get-Date).ToString('HH:mm:ss')
        hits    = @{}
    }
    Add-Log ('بدأ فحص الإعلانات لمدة ' + $Seconds + ' ثانية.') 'info'
    return (Get-ScanState)
}

function Stop-ScanSession {
    if (-not $script:Scan.active) { return (Get-ScanState) }
    $script:Scan.active = $false
    $n = @($script:Scan.hits.Keys).Count
    Add-Log ('خلص الفحص: ' + $n + ' تطبيق ظهر في المقدمة.') 'ok'
    return (Get-ScanState)
}

function Update-ScanExpiry {
    if ($script:Scan.active -and $script:Scan.endsAt -and ((Get-Date) -gt $script:Scan.endsAt)) {
        $script:Scan.active = $false
        Add-Log 'خلص وقت الفحص لوحده.' 'info'
    }
}

function Record-Foreground {
    param([string]$Package, [string]$Activity)
    if (-not $Package) { return }
    if (-not $script:Scan.active) { return }
    Update-ScanExpiry
    $now = (Get-Date).ToString('HH:mm:ss')
    if (-not $script:Scan.hits.ContainsKey($Package)) {
        $script:Scan.hits[$Package] = @{ hits = 0; first = $now; last = $now; activity = $Activity }
    }
    $h = $script:Scan.hits[$Package]
    $h.hits = [int]$h.hits + 1
    $h.last = $now
    if ($Activity) { $h.activity = $Activity }
}

function Get-ScanState {
    Update-ScanExpiry
    $items = @()
    foreach ($k in $script:Scan.hits.Keys) {
        $h = $script:Scan.hits[$k]
        $items += [ordered]@{
            package  = $k
            label    = (Get-FriendlyLabel $k)
            hits     = [int]$h.hits
            first    = [string]$h.first
            last     = [string]$h.last
            activity = [string]$h.activity
        }
    }
    $items = @($items | Sort-Object -Property @{ Expression = { [int]$_.hits }; Descending = $true })
    $left = 0
    if ($script:Scan.active -and $script:Scan.endsAt) {
        $left = [int][Math]::Max(0, ($script:Scan.endsAt - (Get-Date)).TotalSeconds)
    }
    return [ordered]@{
        active    = [bool]$script:Scan.active
        secondsLeft = $left
        started   = [string]$script:Scan.started
        items     = $items
        captures  = @($script:Captures)
    }
}

function Save-Captures {
    try {
        $p = Join-Path $script:DataDir 'captures.json'
        $json = @($script:Captures) | ConvertTo-Json -Depth 6
        [System.IO.File]::WriteAllText($p, $json, (New-Object System.Text.UTF8Encoding($false)))
    } catch { }
}

function Load-Captures {
    $p = Join-Path $script:DataDir 'captures.json'
    if (-not (Test-Path -LiteralPath $p)) { return }
    try {
        $raw = Get-Content -LiteralPath $p -Raw -Encoding UTF8
        if ($raw -and $raw.Trim()) { $script:Captures = @($raw | ConvertFrom-Json) }
    } catch { $script:Captures = @() }
}

function Add-Capture {
    param([string]$Note = '')
    $fg = Get-ForegroundPackage
    if (-not $fg.package) {
        return [ordered]@{ ok = $false; error = 'مش قادر أقرا التطبيق اللي على الشاشة دلوقتي. اتأكد إن الموبايل مفتوح ومتصل.' }
    }
    $shot = ''
    try {
        $png = Get-ScreenPng
        if ($png) {
            $name = 'capture-' + (Get-Date).ToString('yyyyMMdd-HHmmss') + '.png'
            $dir = Join-Path $script:DataDir 'captures'
            if (-not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
            $full = Join-Path $dir $name
            [System.IO.File]::WriteAllBytes($full, $png)
            $shot = $full
        }
    } catch { }
    $item = [ordered]@{
        ts       = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
        package  = [string]$fg.package
        activity = [string]$fg.activity
        label    = (Get-FriendlyLabel $fg.package)
        note     = $Note
        shot     = $shot
    }
    $script:Captures = @($item) + @($script:Captures)
    if ($script:Captures.Count -gt 60) { $script:Captures = $script:Captures[0..59] }
    Save-Captures
    Add-Log ('اتالتقط إعلان: ' + $fg.package + ' كان على الشاشة.') 'ok'
    Clear-DeviceCache
    return [ordered]@{ ok = $true; item = $item }
}

# ------------------------------------------------------------------ قدرات الجهاز (Probe)
# كل جهاز بيختلف: إصدار أندرويد، الشركة المصنعة، والواجهة. الدالة دي بتقرا الجهاز
# مرة واحدة وتحدد أي أوامر وأي قراءات بتشتغل عليه، واللي مش بيشتغل بيتقال صريح.

function Test-ShellHas {
    param([string]$Command, [string]$Expect = '')
    $r = Invoke-AdbShell -Command $Command -TimeoutSec 25
    if (-not $r.ok) { return $false }
    $out = [string]$r.out
    if ($out -match 'not found|Unknown command|unknown option|inaccessible|Permission denied') { return $false }
    if ($Expect -and $out -notmatch $Expect) { return $false }
    return $true
}

function Get-DeviceCaps {
    param([switch]$Force)
    if (-not $Force) {
        $c = Get-Cached 'caps' 240
        if ($c) { return $c }
    }
    $sdk = 0
    $sdkRaw = Get-Prop 'ro.build.version.sdk'
    if ($sdkRaw -match '^\d+$') { $sdk = [int]$sdkRaw }
    $rel = Get-Prop 'ro.build.version.release'
    $brand = (Get-Prop 'ro.product.brand')
    $manu = (Get-Prop 'ro.product.manufacturer')
    $model = (Get-Prop 'ro.product.model')
    $chars = Get-Prop 'ro.build.characteristics'

    $oem = 'other'
    $skin = ''
    $miui = Get-Prop 'ro.miui.ui.version.name'
    if (-not $miui) { $miui = Get-Prop 'ro.mi.os.version.name' }
    if (-not $miui) { $miui = Get-Prop 'ro.miui.ui.version.code' }
    if ($miui) { $oem = 'xiaomi'; $skin = 'MIUI/HyperOS ' + $miui }
    $emui = Get-Prop 'ro.build.version.emui'
    if (-not $emui) { $emui = Get-Prop 'hw_sc.build.platform.version' }
    if ($emui -and $oem -eq 'other') { $oem = 'huawei'; $skin = $emui }
    $hios = Get-Prop 'ro.build.version.hios'
    if (-not $hios) { $hios = Get-Prop 'ro.build.version.hiosversion' }
    if (-not $hios) { $hios = Get-Prop 'ro.build.version.infinix' }
    if ($hios -and $oem -eq 'other') { $oem = 'transsion'; $skin = 'HiOS/XOS ' + $hios }
    $realme = Get-Prop 'ro.build.version.realmeui'
    if ($realme -and $oem -eq 'other') { $oem = 'realme'; $skin = 'realme UI ' + $realme }
    $oplus = Get-Prop 'ro.build.version.oplusrom'
    if (-not $oplus) { $oplus = Get-Prop 'ro.build.version.opporom' }
    if (-not $oplus) { $oplus = Get-Prop 'ro.build.version.coloros' }
    if ($oplus -and $oem -eq 'other') { $oem = 'oppo'; $skin = 'ColorOS ' + $oplus }
    $vivo = Get-Prop 'ro.vivo.os.version'
    if ($vivo -and $oem -eq 'other') { $oem = 'vivo'; $skin = 'Funtouch ' + $vivo }
    $oneui = Get-Prop 'ro.build.version.oneui'
    if ($oem -eq 'other') {
        $b = ([string]$brand).ToLower(); $m = ([string]$manu).ToLower()
        if ($b -match 'samsung' -or $m -match 'samsung') { $oem = 'samsung'; if ($oneui) { $skin = 'One UI ' + $oneui } }
        elseif ($b -match 'tecno|infinix|itel|transsion' -or $m -match 'tecno|infinix|itel|transsion') { $oem = 'transsion' }
        elseif ($b -match 'xiaomi|redmi|poco' -or $m -match 'xiaomi') { $oem = 'xiaomi' }
        elseif ($b -match 'realme' -or $m -match 'realme') { $oem = 'realme' }
        elseif ($b -match 'huawei|honor' -or $m -match 'huawei|honor') { $oem = 'huawei' }
        elseif ($b -match 'oppo' -or $m -match 'oppo') { $oem = 'oppo' }
        elseif ($b -match 'vivo|iqoo' -or $m -match 'vivo') { $oem = 'vivo' }
        elseif ($b -match 'google' -or $m -match 'google') { $oem = 'google' }
        elseif ($b -match 'motorola' -or $m -match 'motorola') { $oem = 'motorola' }
        elseif ($b -match 'oneplus' -or $m -match 'oneplus') { $oem = 'oneplus' }
        elseif ($b -match 'nokia' -or $m -match 'hmd') { $oem = 'nokia' }
    }

    $oemLabel = @{
        samsung = 'سامسونج'; xiaomi = 'شاومي / ريدمي / بوكو'; transsion = 'تكنو / إنفينكس / itel'
        realme = 'ريلمي'; huawei = 'هواوي / هونر'; oppo = 'أوبو'; vivo = 'فيفو'; google = 'جوجل'
        motorola = 'موتورولا'; oneplus = 'ون بلس'; nokia = 'نوكيا'; other = 'شركة تانية'
    }
    $oemName = 'شركة تانية'
    if ($oemLabel.ContainsKey($oem)) { $oemName = $oemLabel[$oem] }

    $isTablet = $false
    if ($chars -match 'tablet') { $isTablet = $true }
    $wm = Invoke-AdbShell -Command 'wm size' -TimeoutSec 20
    $res = ''
    if ($wm.ok -and $wm.out -and ([string]$wm.out -match '(\d+)x(\d+)')) {
        $w = [int]$Matches[1]; $h = [int]$Matches[2]
        $res = ($w.ToString() + 'x' + $h)
        if ($w -gt $h) { $w2 = $h } else { $w2 = $w }
        if ($w2 -ge 800 -and $sdk -ge 26) { $isTablet = $true }
    }

    $features = [ordered]@{}
    $reasons = [ordered]@{}

    $ok = Test-ShellHas -Command 'cmd appops query-op SYSTEM_ALERT_WINDOW allow' -Expect 'com\.|android'
    $features['overlayQuery'] = $ok
    if (-not $ok) { $reasons['overlayQuery'] = 'الجهاز مش بيدعم قراءة النوافذ العائمة بسرعة — بنقراها تطبيق تطبيق (أبطأ).' }

    $ok = Test-ShellHas -Command 'cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.HOME' -Expect '/'
    $features['cmdResolve'] = $ok
    if (-not $ok) { $reasons['cmdResolve'] = 'قراءة اللانشر الافتراضي بتتم بالطريقة القديمة (dumpsys package).' }

    $ok = Test-ShellHas -Command 'dumpsys activity exit-info' -Expect 'EXIT|ApplicationExitInfo|No exit'
    if ($ok) {
        $t = Invoke-AdbShell -Command 'dumpsys activity exit-info' -TimeoutSec 45
        if ($t.ok -and ([string]$t.out -match 'Unknown command|Unknown option')) { $ok = $false }
    }
    $features['exitInfo'] = $ok
    if (-not $ok) { $reasons['exitInfo'] = 'سجل الأعطال (ANR/كراش) محتاج أندرويد 11 أو أحدث — مش متاح على الجهاز ده.' }

    $ok = Test-ShellHas -Command 'dumpsys deviceidle whitelist' -Expect ',|system'
    $features['dozeList'] = $ok
    if (-not $ok) { $reasons['dozeList'] = 'قائمة استثناءات توفير البطارية مش مقروءة على الجهاز ده.' }

    $ok = Test-ShellHas -Command 'dumpsys batterystats --charged' -Expect 'Estimated power|Battery History|Uid'
    $features['battery'] = $ok
    if (-not $ok) { $reasons['battery'] = 'إحصاءات البطارية مش مقروءة على الجهاز ده — استهلاك التطبيقات هيظهر غير متاح.' }

    $ok = Test-ShellHas -Command 'sha256sum /system/build.prop' -Expect '[0-9a-fA-F]{32}'
    $features['sha256'] = $ok
    if (-not $ok) { $reasons['sha256'] = 'الجهاز مش بيدعم sha256sum — بصمة الـAPK هتظهر غير متاحة.' }

    $ok = Test-ShellHas -Command 'settings get secure enabled_notification_listeners'
    $features['notifListeners'] = $ok
    if (-not $ok) { $reasons['notifListeners'] = 'قراءة قارئات الإشعارات مش متاحة على الجهاز ده.' }

    $ok = Test-ShellHas -Command 'settings get secure enabled_accessibility_services'
    $features['a11y'] = $ok
    if (-not $ok) { $reasons['a11y'] = 'قراءة خدمات تسهيل الاستخدام مش متاحة على الجهاز ده.' }

    $ok = Test-ShellHas -Command 'dumpsys alarm' -Expect 'Alarm|alarm'
    $features['alarms'] = $ok
    if (-not $ok) { $reasons['alarms'] = 'قراءة المنبهات (alarms) مش متاحة على الجهاز ده.' }

    # إستراتيجية التعطيل حسب الشركة
    $disableChain = @('pm disable-user --user 0', 'pm disable --user 0', 'pm hide --user 0')
    $disableNote = ''
    if ($oem -eq 'xiaomi') {
        $disableNote = 'شاومي بترفض تعطيل بعض حزم النظام بأمر disable-user. الأداة بتجرب disable بعدين hide، وبتقولك أي واحد نجح.'
    } elseif ($oem -eq 'transsion') {
        $disableNote = 'تكنو/إنفينكس أحيانًا بترفض تعطيل حزم النظام. الأداة بتجرب الطرق التانية وبتقولك النتيجة.'
    } elseif ($oem -eq 'huawei') {
        $disableNote = 'هواوي بتقفل بعض حزم النظام؛ لو disable-user فشل بنجرب hide.'
    } elseif ($sdk -gt 0 -and $sdk -lt 23) {
        $disableNote = 'الجهاز قديم (أندرويد أقل من 6) — بعض الصلاحيات والقراءات مش هتكون متاحة.'
    }

    $caps = [ordered]@{
        sdk          = $sdk
        release      = $rel
        brand        = $brand
        manufacturer = $manu
        model        = $model
        oem          = $oem
        oemName      = $oemName
        skin         = $skin
        isTablet     = $isTablet
        resolution   = $res
        features     = $features
        reasons      = $reasons
        disableChain = @($disableChain)
        disableNote  = $disableNote
    }
    Set-Cached 'caps' $caps
    return $caps
}

# ------------------------------------------------------------------ تعطيل/تفعيل بطرق متعددة

function Invoke-DisablePackage {
    param([string]$Package)
    $caps = Get-DeviceCaps
    $chain = @($caps.disableChain)
    $attempts = @()
    foreach ($base in $chain) {
        $r = Invoke-AdbShell -Command ($base + ' ' + $Package) -TimeoutSec 60
        $out = (([string]$r.out) + ' ' + ([string]$r.err)).Trim()
        $attempts += [ordered]@{ cmd = $base; ok = $false; out = $out }
        if ($out -match 'new state: disabled|hidden state|now hidden|Success') {
            $attempts[$attempts.Count - 1].ok = $true
            return [ordered]@{ ok = $true; method = $base; out = $out; attempts = $attempts }
        }
        if ($out -match 'Exception|Error|not allowed|cannot') { continue }
        if ($r.ok -and -not $out) {
            $attempts[$attempts.Count - 1].ok = $true
            return [ordered]@{ ok = $true; method = $base; out = $out; attempts = $attempts }
        }
    }
    return [ordered]@{ ok = $false; method = ''; out = ''; attempts = $attempts }
}

function Invoke-EnablePackage {
    param([string]$Package)
    $r = Invoke-AdbShell -Command ('pm enable ' + $Package) -TimeoutSec 60
    $out = (([string]$r.out) + ' ' + ([string]$r.err)).Trim()
    if ($out -match 'new state: enabled|Success') { return [ordered]@{ ok = $true; method = 'pm enable'; out = $out } }
    $r2 = Invoke-AdbShell -Command ('pm unhide ' + $Package) -TimeoutSec 60
    $out2 = (([string]$r2.out) + ' ' + ([string]$r2.err)).Trim()
    if ($out2 -match 'unhidden|Success|new state') { return [ordered]@{ ok = $true; method = 'pm unhide'; out = $out2 } }
    return [ordered]@{ ok = $false; method = ''; out = ($out + ' / ' + $out2) }
}

# ------------------------------------------------------------------ قاعدة معرفة الحزم
# ملف kb\packages.json بيتبعت مع الأداة. كل بند فيه مصدره وحالته (متأكد / غير متأكد).

$script:KbPath = Join-Path $script:Root 'kb\packages.json'
$script:KbCache = $null

function Get-KnowledgeBase {
    param([switch]$Force)
    if ($script:KbCache -and -not $Force) { return $script:KbCache }
    $res = [ordered]@{ byPackage = @{}; meta = $null; count = 0; error = '' }
    $path = $script:KbPath
    if (-not (Test-Path -LiteralPath $path)) {
        $alt = Join-Path $script:Root 'kb/packages.json'
        if (Test-Path -LiteralPath $alt) { $path = $alt }
    }
    if (-not (Test-Path -LiteralPath $path)) {
        $res.error = 'ملف قاعدة المعرفة مش موجود (kb\packages.json).'
        $script:KbCache = $res
        return $res
    }
    try {
        $raw = Get-Content -LiteralPath $path -Raw -Encoding UTF8
        $obj = $raw | ConvertFrom-Json
        $res.meta = $obj.meta
        $map = @{}
        foreach ($e in @($obj.packages)) {
            if (-not $e.package) { continue }
            $map[[string]$e.package] = $e
        }
        $res.byPackage = $map
        $res.count = $map.Count
    } catch {
        $res.error = ('قاعدة المعرفة مش مقروءة: ' + $_.Exception.Message)
    }
    $script:KbCache = $res
    return $res
}

function Get-KbEntry {
    param([string]$Package)
    $kb = Get-KnowledgeBase
    if (-not $Package) { return $null }
    if ($kb.byPackage.ContainsKey($Package)) { return $kb.byPackage[$Package] }
    return $null
}

function Get-KbTierLabel {
    param([string]$Tier)
    if ($Tier -eq 'safe') { return 'تعطيله آمن غالبًا' }
    if ($Tier -eq 'dangerous') { return 'متعطلهوش' }
    return 'بحذر — ممكن يأثر على وظيفة'
}

# تصدير جرد الحزم: أسماء الحزم والنسخ والشركة وإصدار أندرويد بس (مفيش أي بيانات شخصية)
function Export-Inventory {
    param([switch]$AsCsv)
    $ctx = Get-DeviceContext -Light
    $caps = Get-DeviceCaps
    $dev = Get-DeviceInfo
    $dir = Join-Path $script:DataDir 'exports'
    if (-not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
    $stamp = (Get-Date).ToString('yyyyMMdd-HHmmss')
    $rows = @()
    foreach ($k in $ctx.index.packages.Keys) {
        $info = $ctx.index.packages[$k]
        $kbEntry = Get-KbEntry -Package $k
        $rows += [ordered]@{
            package      = $k
            versionName  = [string]$info.versionName
            isSystem     = [bool]($ctx.sets.system -contains $k)
            enabled      = (-not ($ctx.sets.disabled -contains $k))
            installer    = [string]$info.installer
            kbTier       = $(if ($kbEntry) { [string]$kbEntry.tier } else { '' })
            kbConfirmed  = $(if ($kbEntry) { [bool]$kbEntry.confirmed } else { $false })
        }
    }
    $rows = @($rows | Sort-Object -Property package)
    $payload = [ordered]@{
        tool        = 'AndroidDoctor'
        version     = $script:Version
        exportedAt  = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
        device      = [ordered]@{
            oem       = $caps.oem
            brand     = [string]$dev.brand
            model     = [string]$dev.model
            android   = [string]$caps.release
            api       = [int]$caps.sdk
            skin      = [string]$caps.skin
            isTablet  = [bool]$caps.isTablet
        }
        packageCount = $rows.Count
        packages    = $rows
    }
    $name = 'inventory-' + $stamp + '.json'
    $full = Join-Path $dir $name
    $json = $payload | ConvertTo-Json -Depth 8
    [System.IO.File]::WriteAllText($full, $json, (New-Object System.Text.UTF8Encoding($false)))

    $csvPath = ''
    if ($AsCsv) {
        $sb = New-Object System.Text.StringBuilder
        [void]$sb.AppendLine('package,versionName,isSystem,enabled,installer,kbTier,kbConfirmed')
        foreach ($r in $rows) {
            [void]$sb.AppendLine(($r.package + ',' + $r.versionName + ',' + $r.isSystem + ',' + $r.enabled + ',' + $r.installer + ',' + $r.kbTier + ',' + $r.kbConfirmed))
        }
        $csvName = 'inventory-' + $stamp + '.csv'
        $csvPath = Join-Path $dir $csvName
        [System.IO.File]::WriteAllText($csvPath, $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))
    }
    Add-Log ('اتصدّر جرد الحزم: ' + $rows.Count + ' حزمة → ' + $full) 'ok'
    return [ordered]@{ ok = $true; path = $full; csv = $csvPath; count = $rows.Count; device = $payload.device }
}
