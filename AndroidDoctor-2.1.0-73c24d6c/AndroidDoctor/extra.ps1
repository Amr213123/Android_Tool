#Requires -Version 5.1
<#
  وحدة الإضافات - طبيب الأندرويد 2.1
  - تثبيت XAPK / APKS (حزمة فيها base + split + obb)
  - التطبيق المساعد على الموبايل من غير تثبيت (صفحة بتتفتح في متصفح الموبايل عن طريق adb reverse)
  - دليل الإعلانات: مقيس مقابل مستنتج
  - تحديثات سامسونج التلقائية
#>

$script:CompanionToken = ''

# ---------------------------------------------------------------- XAPK / APKS

function Expand-XapkPackage {
    param([string]$Path)
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) {
        return [ordered]@{ ok = $false; error = 'الملف مش موجود.' }
    }
    if ($Path -notmatch '\.(xapk|apks|apkm)$') {
        return [ordered]@{ ok = $false; error = 'الملف لازم يكون xapk أو apks أو apkm.' }
    }
    $dir = Join-Path (Join-Path $script:DataDir 'xapk') ([System.IO.Path]::GetFileNameWithoutExtension($Path) + '-' + (Get-Date).ToString('HHmmss'))
    if (-not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
    try {
        Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
        [System.IO.Compression.ZipFile]::ExtractToDirectory($Path, $dir)
    } catch {
        return [ordered]@{ ok = $false; error = ('مقدرتش أفك ضغط الحزمة: ' + $_.Exception.Message) }
    }
    $apks = @(Get-ChildItem -LiteralPath $dir -Recurse -Filter '*.apk' -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
    $obbs = @(Get-ChildItem -LiteralPath $dir -Recurse -Filter '*.obb' -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
    $pkg = ''
    $label = ''
    $manifestPath = Join-Path $dir 'manifest.json'
    if (Test-Path -LiteralPath $manifestPath) {
        try {
            $m = [System.IO.File]::ReadAllText($manifestPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
            if ($m.PSObject.Properties['package_name']) { $pkg = [string]$m.package_name }
            if (-not $pkg -and $m.PSObject.Properties['package']) { $pkg = [string]$m.package }
            if ($m.PSObject.Properties['name']) { $label = [string]$m.name }
        } catch { }
    }
    if (-not $pkg -and $apks.Count -gt 0) {
        $r = Invoke-Adb -Arguments @('shell', 'aapt', 'dump', 'badging', $apks[0]) -TimeoutSec 10
        if ($r.ok -and $r.out -match "package: name='([^']+)'") { $pkg = $Matches[1] }
    }
    if (-not $apks.Count) {
        return [ordered]@{ ok = $false; error = 'الحزمة مفيهاش أي ملف APK جوه.' }
    }
    return [ordered]@{
        ok    = $true
        dir   = $dir
        apks  = $apks
        obbs  = $obbs
        package = $pkg
        label = $label
    }
}

function Invoke-XapkInstall {
    param([string]$Path)
    $ex = Expand-XapkPackage -Path $Path
    if (-not $ex.ok) { return $ex }
    $serial = Get-SelectedSerial
    if (-not $serial) { return [ordered]@{ ok = $false; error = 'مفيش جهاز موصول.' } }
    $name = [System.IO.Path]::GetFileName($Path)
    Add-Log ('بيتثبت حزمة: ' + $name + ' (' + $ex.apks.Count + ' ملف APK)') 'info'

    $txt = ''
    $ok = $false
    if ($ex.apks.Count -eq 1) {
        $r = Invoke-Adb -Arguments @('-s', $serial, 'install', '-r', $ex.apks[0]) -TimeoutSec 900
        $txt = ([string]$r.out + ' ' + [string]$r.err).Trim()
        $ok = ($txt -match 'Success')
    } else {
        $args = @('-s', $serial, 'install-multiple', '-r')
        foreach ($a in $ex.apks) { $args += $a }
        $r = Invoke-Adb -Arguments $args -TimeoutSec 900
        $txt = ([string]$r.out + ' ' + [string]$r.err).Trim()
        $ok = ($txt -match 'Success')
    }

    $obbNote = ''
    if ($ok -and $ex.obbs.Count -gt 0 -and $ex.package) {
        $remoteDir = '/sdcard/Android/obb/' + $ex.package
        $null = Invoke-AdbShell -Command ('mkdir -p "' + $remoteDir + '"') -TimeoutSec 30
        $done = 0
        foreach ($o in $ex.obbs) {
            $p = Invoke-Adb -Arguments @('-s', $serial, 'push', $o, ($remoteDir + '/' + [System.IO.Path]::GetFileName($o))) -TimeoutSec 900
            if ($p.ok) { $done++ }
        }
        $obbNote = ('اتنقل ' + $done + ' من ' + $ex.obbs.Count + ' ملف obb لـ ' + $remoteDir + '.')
    } elseif ($ex.obbs.Count -gt 0) {
        $obbNote = 'الحزمة فيها ملفات obb، ومااتنقلتش لأن التثبيت فشل.'
    }

    if ($ok) { Add-Log ('اتثبتت الحزمة: ' + $name) 'ok' } else { Add-Log ('فشل تثبيت الحزمة: ' + $txt) 'err' }
    try { Remove-Item -LiteralPath $ex.dir -Recurse -Force -ErrorAction SilentlyContinue } catch { }
    return [ordered]@{
        ok      = $ok
        message = $txt
        apkCount = $ex.apks.Count
        obbNote = $obbNote
        package = $ex.package
    }
}

# ---------------------------------------------------------------- التطبيق المساعد

function New-CompanionToken {
    if (-not $script:CompanionToken) {
        $script:CompanionToken = [guid]::NewGuid().ToString('N').Substring(0, 10)
    }
    return $script:CompanionToken
}

# بيفتح مسار عكسي من الموبايل للسيرفر: الموبايل بيشوف localhost:PORT وهو على الكمبيوتر.
function Enable-CompanionLink {
    param([int]$Port = 8787)
    $serial = Get-SelectedSerial
    if (-not $serial) { return [ordered]@{ ok = $false; error = 'مفيش جهاز موصول.' } }
    $r = Invoke-Adb -Arguments @('-s', $serial, 'reverse', ('tcp:' + $Port), ('tcp:' + $Port)) -TimeoutSec 20
    $out = ([string]$r.out + ' ' + [string]$r.err).Trim()
    if (-not $r.ok) {
        return [ordered]@{
            ok = $false
            error = 'الجهاز رفض فتح المسار العكسي (adb reverse). ده بيشتغل على USB. جرّب تعيد توصيل الكابل أو تستخدم الاختبارات على الكمبيوتر.'
            detail = $out
        }
    }
    $tok = New-CompanionToken
    Add-Log 'اتفتح التطبيق المساعد على الموبايل' 'ok'
    return [ordered]@{
        ok  = $true
        url = ('http://localhost:' + $Port + '/companion?k=' + $tok)
        note = 'افتح اللينك في متصفح الموبايل. الصفحة بتقرا الاختبارات من الأداة وبترجّع النتيجة للسيرفر.'
        detail = $out
    }
}

function Test-CompanionToken {
    param([string]$Token)
    if (-not $Token) { return $false }
    if (-not $script:CompanionToken) { return $false }
    return ($Token -eq $script:CompanionToken)
}

# ---------------------------------------------------------------- الإعلانات: مقيس ولا مستنتج

function Get-AdEvidence {
    $scan = Get-ScanState
    $rows = @()
    foreach ($it in @($scan.items)) {
        $rows += [ordered]@{
            ts      = [string]$it.last
            first   = [string]$it.first
            package = [string]$it.package
            label   = [string]$it.label
            hits    = [int]$it.hits
            kind    = 'measured'
            kindAr  = 'مقيس'
            basis   = ('التطبيق ده كان في المقدمة ' + [int]$it.hits + ' مرة أثناء الفحص، وآخر مرة ' + [string]$it.last + '. ده اللي اتقرا من النظام.')
            activity = [string]$it.activity
        }
    }
    foreach ($c in @($script:Captures)) {
        $pkg = [string]$c.package
        $rows += [ordered]@{
            ts      = [string]$c.ts
            first   = [string]$c.ts
            package = $pkg
            label   = [string]$c.label
            hits    = 1
            kind    = 'measured'
            kindAr  = 'مقيس'
            basis   = 'لقطة شاشة اتاخدت والتطبيق ده كان في المقدمة في نفس اللحظة.'
            activity = ''
        }
    }
    $sus = @(Get-SuspectRanking)
    foreach ($s in $sus) {
        $known = $false
        foreach ($r in $rows) { if ($r.package -eq [string]$s.package) { $known = $true } }
        if ($known) { continue }
        $rows += [ordered]@{
            ts      = ''
            first   = ''
            package = [string]$s.package
            label   = [string]$s.label
            hits    = 0
            kind    = 'inferred'
            kindAr  = 'مستنتج'
            basis   = ('ترشيح من الصلاحيات وسلوك التطبيق (درجة ' + [string]$s.score + '). مش دليل إنه عرض إعلان في الفحص ده.')
            activity = ''
        }
    }
    return [ordered]@{ ok = $true; items = @($rows) }
}

# ---------------------------------------------------------------- تحديثات سامسونج

function Get-SamsungUpdateState {
    $brand = (Get-Prop 'ro.product.brand').ToLower()
    $isSamsung = ($brand -match 'samsung')
    $val = ''
    $r = Invoke-AdbShell -Command 'settings get global ota_disable_automatic_update' -TimeoutSec 10
    if ($r.ok -and $r.out) { $val = $r.out.Trim() }
    $pkgs = @('com.wssyncmldm', 'com.sec.android.soagent')
    $states = @()
    foreach ($p in $pkgs) {
        $en = Invoke-AdbShell -Command ('pm list packages -d ' + $p) -TimeoutSec 15
        $disabled = ($en.ok -and $en.out -match [regex]::Escape($p))
        $states += [ordered]@{ package = $p; disabled = [bool]$disabled }
    }
    return [ordered]@{
        ok = $true
        isSamsung = $isSamsung
        brand = $brand
        otaDisabled = ($val -eq '1')
        raw = $val
        packages = @($states)
    }
}

function Set-SamsungUpdate {
    param([string]$Mode = 'off')
    $st = Get-SamsungUpdateState
    if (-not $st.isSamsung) {
        return [ordered]@{ ok = $false; error = 'الجهاز مش سامسونج، فمفيش تحديثات سامسونج تتحكم فيها.' }
    }
    $steps = @()
    $target = '1'
    if ($Mode -eq 'on') { $target = '0' }
    $r1 = Invoke-AdbShell -Command ('settings put global ota_disable_automatic_update ' + $target) -TimeoutSec 15
    $steps += [ordered]@{ step = 'settings ota_disable_automatic_update=' + $target; ok = [bool]$r1.ok; detail = (([string]$r1.err).Trim()) }
    foreach ($p in @('com.wssyncmldm', 'com.sec.android.soagent')) {
        $cmd = 'pm disable-user --user 0 ' + $p
        if ($Mode -eq 'on') { $cmd = 'pm enable ' + $p }
        $r = Invoke-AdbShell -Command $cmd -TimeoutSec 20
        $steps += [ordered]@{ step = $cmd; ok = [bool]$r.ok; detail = (([string]$r.err + [string]$r.out).Trim()) }
    }
    $okN = 0
    foreach ($s in $steps) { if ($s.ok) { $okN++ } }
    $word = 'اتقفلت'
    if ($Mode -eq 'on') { $word = 'اتفتحت' }
    Add-Log ('تحديثات سامسونج ' + $word + ': ' + $okN + ' من ' + $steps.Count + ' خطوة') 'ok'
    return [ordered]@{ ok = $true; steps = @($steps); state = (Get-SamsungUpdateState) }
}
