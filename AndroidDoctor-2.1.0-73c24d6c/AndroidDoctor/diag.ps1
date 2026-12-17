#Requires -Version 5.1
<#
  وحدة الفحص الذكي (Smart Diagnostics) - طبيب الأندرويد
  فحص قبل الصيانة وفحص بعدها لنفس الجهاز، بأمر شغل، وتقرير PDF.
  القاعدة: كل حاجة بتتقاس فعلاً من الجهاز بتتكتب بقيمتها. اللي ADB مش بيقدر يقيسه
  بيتكتب صريح "مش مقيس" مع السبب، ومش بيتحسب ناجح.
#>

$script:DiagPath = Join-Path $script:DataDir 'diag-session.json'

# ---------------------------------------------------------------- جلسة الفحص

function Get-DiagSession {
    if (Test-Path -LiteralPath $script:DiagPath) {
        try {
            $raw = [System.IO.File]::ReadAllText($script:DiagPath, [System.Text.Encoding]::UTF8)
            if ($raw) { return ($raw | ConvertFrom-Json) }
        } catch { }
    }
    return $null
}

function Save-DiagSession {
    param($Session)
    if (-not $Session) { return }
    try {
        $json = $Session | ConvertTo-Json -Depth 12
        [System.IO.File]::WriteAllText($script:DiagPath, $json, (New-Object System.Text.UTF8Encoding($false)))
    } catch { }
}


# بيحط قيمة في الجلسة سواء كانت hashtable (جلسة جديدة) أو PSCustomObject (جلسة محمّلة من ملف)
function Set-SessionField {
    param($Session, [string]$Name, $Value)
    if (-not $Session) { return }
    if ($Session -is [System.Collections.IDictionary]) { $Session[$Name] = $Value }
    else { $Session | Add-Member -NotePropertyName $Name -NotePropertyValue $Value -Force }
}

function New-DiagWorkOrder {
    $d = Get-Date
    $n = 1
    $s = Get-DiagSession
    if ($s -and $s.workOrder -match '(\d{4})$') { $n = [int]$Matches[1] + 1 }
    return ('WO-' + $d.ToString('yyyyMMdd') + '-' + $n.ToString('0000'))
}

function Get-DiagNewSession {
    $info = Get-DeviceInfo
    $ser = [string]$info.serial
    $masked = $ser
    if ($ser.Length -gt 6) { $masked = $ser.Substring(0, 3) + '…' + $ser.Substring($ser.Length - 2) }
    return [ordered]@{
        workOrder  = (New-DiagWorkOrder)
        customer   = ''
        phone      = ''
        problem    = ''
        condition  = ''
        technician = ''
        device     = [ordered]@{
            serial = $masked
            model  = [string]$info.model
            brand  = [string]$info.brand
            android = [string]$info.android
        }
        createdAt  = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
        before     = $null
        after      = $null
        version    = $script:Version
    }
}

# ---------------------------------------------------------------- اختبارات يدوية

function Get-DiagManualDefs {
    return @(
        [ordered]@{ id = 'touch';    label = 'اللمس';        hint = 'افتح تطبيق الرسم وارسم خط بإصبعك على كل الشاشة، من الحواف للوسط. لو في بقعة مش بتستجيب اكتبها في الملاحظات.' },
        [ordered]@{ id = 'display';  label = 'الشاشة والبكسلات'; hint = 'هتفتح شاشة ألوان كاملة (أبيض، أسود، أحمر، أخضر، أزرق). دوّر على أي بقعة أو خط أو لون مش ثابت.' },
        [ordered]@{ id = 'speaker';  label = 'السماعة الخارجية'; hint = 'شغّل أغنية أو فيديو بأعلى صوت واسمع: صوت نضيف من غير خشخشة؟' },
        [ordered]@{ id = 'earpiece'; label = 'سماعة الأذن';   hint = 'اعمل مكالمة أو شغّل تسجيل على سماعة الأذن، واسمع الصوت منها.' },
        [ordered]@{ id = 'mic';      label = 'المايك';       hint = 'سجّل ٥ ثواني صوت من مسجّل الصوت واسمعه. جرّب كمان مكالمة.' },
        [ordered]@{ id = 'buttons';  label = 'الأزرار';      hint = 'اضغط: الباور، الصوت أعلى، الصوت أقل. ولو فيه زر تنشيط اضغطه كمان.' },
        [ordered]@{ id = 'vibrate';  label = 'الاهتزاز';     hint = 'شغّل اهتزاز تجريبي وحسّه في إيدك.' },
        [ordered]@{ id = 'charge';   label = 'الشحن والكابل'; hint = 'وصّل الشاحن، وتأكد إن نسبة البطارية بتزيد أو لمبة الشحن نورت.' },
        [ordered]@{ id = 'cameras';  label = 'الكاميرات';    hint = 'افتح الكاميرا، صوّر بالأمامية والخلفية، وجرّب الفلاش.' },
        [ordered]@{ id = 'wifi';     label = 'الواي فاي';    hint = 'وصّل على شبكة واتأكد إن النت شغال، وجرّب تقفله وتشغله.' },
        [ordered]@{ id = 'bluetooth'; label = 'البلوتوث';    hint = 'شغّل البلوتوث واعمل بحث عن جهاز قريب.' },
        [ordered]@{ id = 'sensors';  label = 'السينسورز';    hint = 'دوّر الجهاز (الشاشة تلف) وقرّبه من ودنك في مكالمة (الشاشة تقفل).' }
    )
}

function Get-DiagManualMap {
    $map = [ordered]@{}
    foreach ($d in (Get-DiagManualDefs)) { $map[$d.id] = 'na' }
    return $map
}

# ---------------------------------------------------------------- الفحص الآلي

function Get-DiagLine {
    param([string]$Text, [string]$Key)
    if (-not $Text) { return '' }
    foreach ($l in ($Text -split "`r?`n")) {
        if ($l -match ('^\s*' + [regex]::Escape($Key) + '\s*[:=]\s*(.+)$')) { return $Matches[1].Trim() }
    }
    return ''
}

function New-DiagCheck {
    param([string]$Section, [string]$Label, [string]$Value, [string]$Status = 'pass', [string]$Detail = '')
    return [ordered]@{ section = $Section; label = $Label; value = $Value; status = $Status; detail = $Detail }
}

# بيشغّل كل الفحوصات الآلية على الجهاز الموصول ويرجع قايمة واحدة.
function Get-DiagAutoChecks {
    $out = @()
    $serial = Get-SelectedSerial
    if (-not $serial) {
        return @( (New-DiagCheck 'الجهاز' 'الاتصال' 'مفيش جهاز موصول' 'fail' 'وصّل الجهاز بكابل وفعّل تصحيح USB.') )
    }

    # ---- الجهاز
    $model = Get-Prop 'ro.product.model'
    $brand = Get-Prop 'ro.product.brand'
    $rel   = Get-Prop 'ro.build.version.release'
    $sdk   = Get-Prop 'ro.build.version.sdk'
    $build = Get-Prop 'ro.build.display.id'
    $patch = Get-Prop 'ro.build.version.security_patch'
    $out += New-DiagCheck 'الجهاز' 'الموديل' ($brand + ' ' + $model).Trim()
    $out += New-DiagCheck 'الجهاز' 'أندرويد' ('نسخة ' + $rel + ' (API ' + $sdk + ')')
    if ($build) { $out += New-DiagCheck 'الجهاز' 'رقم البناء' $build }
    if ($patch) {
        $st = 'pass'; $dt = ''
        try {
            $pd = [datetime]::ParseExact($patch, 'yyyy-MM-dd', $null)
            $days = ([datetime]::Today - $pd).Days
            if ($days -gt 730) { $st = 'warn'; $dt = 'تحديث أمان أقدم من سنتين (' + $days + ' يوم).' }
        } catch { }
        $out += New-DiagCheck 'الجهاز' 'تحديث الأمان' $patch $st $dt
    } else {
        $out += New-DiagCheck 'الجهاز' 'تحديث الأمان' 'مش مقروء' 'na' 'الجهاز مش بيقول تاريخ تحديث الأمان.'
    }
    $root = Invoke-AdbShell -Command 'id' -TimeoutSec 10
    if ($root.ok -and $root.out) {
        if ($root.out -match 'uid=0') { $out += New-DiagCheck 'الجهاز' 'صلاحيات root' 'موجودة' 'warn' 'الجهاز متجذّر — ده بيغيّر سلوك كتير من الفحوصات.' }
        else { $out += New-DiagCheck 'الجهاز' 'صلاحيات root' 'مش متجذّر' }
    }
    $up = Invoke-AdbShell -Command 'cat /proc/uptime' -TimeoutSec 10
    if ($up.ok -and $up.out -match '^([0-9\.]+)') {
        $secs = [double]$Matches[1]
        $h = [int][Math]::Floor($secs / 3600)
        $m = [int][Math]::Floor(($secs % 3600) / 60)
        $out += New-DiagCheck 'الجهاز' 'مدة التشغيل' ($h.ToString() + ' ساعة و ' + $m + ' دقيقة')
    }

    # ---- البطارية
    $bat = Invoke-AdbShell -Command 'dumpsys battery' -TimeoutSec 20
    if ($bat.ok -and $bat.out) {
        $level = Get-DiagLine $bat.out 'level'
        $health = Get-DiagLine $bat.out 'health'
        $status = Get-DiagLine $bat.out 'status'
        $temp = Get-DiagLine $bat.out 'temperature'
        $volt = Get-DiagLine $bat.out 'voltage'
        $cur  = Get-DiagLine $bat.out 'current now'
        if ($level) {
            $lv = 0; [void][int]::TryParse($level, [ref]$lv)
            $st = 'pass'; $dt = ''
            if ($lv -le 15) { $st = 'warn'; $dt = 'النسبة قليلة — اشحن الجهاز قبل الفحص.' }
            $out += New-DiagCheck 'البطارية' 'نسبة الشحن' ($lv.ToString() + '%') $st $dt
        }
        $hMap = @{ '1' = 'غير معروفة'; '2' = 'جيدة'; '3' = 'سخونة زايدة'; '4' = 'تالفة'; '5' = 'جهد عالي'; '6' = 'فشل'; '7' = 'برودة زايدة' }
        if ($health) {
            $hv = $hMap[$health]
            if (-not $hv) { $hv = 'قيمة ' + $health }
            $st = 'pass'; $dt = ''
            if ($health -ne '2') { $st = 'fail'; $dt = 'النظام نفسه بيقول البطارية مش في حالة جيدة.' }
            $out += New-DiagCheck 'البطارية' 'حالة البطارية' $hv $st $dt
        }
        $sMap = @{ '1' = 'غير معروفة'; '2' = 'بتشحن'; '3' = 'بتفرّغ'; '4' = 'مش بتشحن'; '5' = 'ممتلئة' }
        if ($status) {
            $sv = $sMap[$status]
            if (-not $sv) { $sv = 'قيمة ' + $status }
            $out += New-DiagCheck 'البطارية' 'حالة الشحن' $sv
        }
        if ($temp) {
            $tv = 0.0
            [void][double]::TryParse($temp, [ref]$tv)
            $c = [Math]::Round($tv / 10, 1)
            $st = 'pass'; $dt = ''
            if ($c -ge 40) { $st = 'warn'; $dt = 'حرارة عالية.' }
            if ($c -ge 45) { $st = 'fail'; $dt = 'حرارة عالية جدًا.' }
            $out += New-DiagCheck 'البطارية' 'حرارة البطارية' ($c.ToString() + ' °م') $st $dt
        }
        if ($volt) {
            $vv = 0.0; [void][double]::TryParse($volt, [ref]$vv)
            $out += New-DiagCheck 'البطارية' 'الجهد' ([Math]::Round($vv / 1000, 2).ToString() + ' فولت')
        }
        if ($cur) {
            $cv = 0.0; [void][double]::TryParse($cur, [ref]$cv)
            $out += New-DiagCheck 'البطارية' 'التيار' ([Math]::Round($cv / 1000, 0).ToString() + ' مللي أمبير')
        }
    } else {
        $out += New-DiagCheck 'البطارية' 'بيانات البطارية' 'مش مقروءة' 'na' 'dumpsys battery مرجّعش بيانات.'
    }
    $full = Invoke-AdbShell -Command 'cat /sys/class/power_supply/battery/charge_full' -TimeoutSec 10
    $design = Invoke-AdbShell -Command 'cat /sys/class/power_supply/battery/charge_full_design' -TimeoutSec 10
    if ($full.ok -and $design.ok -and $full.out -match '^\s*(\d+)' -and $design.out -match '^\s*(\d+)') {
        $f = [double]$Matches[1]
        $d = [double]$Matches[1]
        $fnum = [double]($full.out.Trim())
        $dnum = [double]($design.out.Trim())
        if ($dnum -gt 0) {
            $pct = [Math]::Round(($fnum / $dnum) * 100, 0)
            $st = 'pass'; $dt = 'السعة الحالية مقابل السعة الأصلية.'
            if ($pct -lt 80) { $st = 'warn' }
            if ($pct -lt 60) { $st = 'fail' }
            $out += New-DiagCheck 'البطارية' 'صحة البطارية' ($pct.ToString() + '%') $st $dt
        }
    } else {
        $out += New-DiagCheck 'البطارية' 'صحة البطارية' 'مش مقاسة' 'na' 'الجهاز مش بيسمح بقراءة سعة البطارية من مسار النظام. ده مش معناه إنها سليمة.'
    }

    # ---- التخزين
    $df = Invoke-AdbShell -Command 'df -k /data' -TimeoutSec 20
    if ($df.ok -and $df.out) {
        $line = ''
        foreach ($l in ($df.out -split "`r?`n")) { if ($l -match '\s/\S*\s*$' -or $l -match '/data') { $line = $l } }
        if ($line -match '^\S+\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)%') {
            $total = [double]$Matches[1] / 1048576
            $used = [double]$Matches[2] / 1048576
            $free = [double]$Matches[3] / 1048576
            $pct = [int]$Matches[4]
            $st = 'pass'; $dt = ''
            if ($pct -ge 90) { $st = 'warn'; $dt = 'المساحة شبه متملية.' }
            if ($pct -ge 97) { $st = 'fail'; $dt = 'مفيش مساحة فاضية كفاية.' }
            $out += New-DiagCheck 'التخزين' 'المساحة الداخلية' ([Math]::Round($used, 0).ToString() + ' من ' + [Math]::Round($total, 0) + ' جيجا (' + $pct + '% مستخدم)') $st $dt
            $out += New-DiagCheck 'التخزين' 'المساحة الفاضية' ([Math]::Round($free, 1).ToString() + ' جيجا') $st ''
        } else {
            $out += New-DiagCheck 'التخزين' 'المساحة الداخلية' 'مش مقروءة' 'na' 'مخرج df مش بالشكل المتوقع.'
        }
    } else {
        $out += New-DiagCheck 'التخزين' 'المساحة الداخلية' 'مش مقروءة' 'na' 'df مرجّعش بيانات.'
    }

    # ---- الشبكة
    $air = Get-Prop 'ro.airplane_mode' 
    $airSet = Invoke-AdbShell -Command 'settings get global airplane_mode_on' -TimeoutSec 10
    if ($airSet.ok -and $airSet.out -match '([01])') {
        if ($Matches[1] -eq '1') { $out += New-DiagCheck 'الشبكة' 'وضع الطيران' 'مفعّل' 'warn' 'الجهاز في وضع الطيران، فكل فحوصات الشبكة مش هتشتغل.' }
        else { $out += New-DiagCheck 'الشبكة' 'وضع الطيران' 'مقفول' }
    }
    $ip = Invoke-AdbShell -Command 'ip -o -4 addr show wlan0' -TimeoutSec 10
    if ($ip.ok -and $ip.out -match 'inet\s+([0-9\.]+)') {
        $out += New-DiagCheck 'الشبكة' 'عنوان الواي فاي' $Matches[1]
    } else {
        $out += New-DiagCheck 'الشبكة' 'عنوان الواي فاي' 'مفيش اتصال' 'warn' 'الجهاز مش متصل على واي فاي دلوقتي. جرّب توصّله وافحص تاني.'
    }
    $wifi = Invoke-AdbShell -Command 'settings get global wifi_on' -TimeoutSec 10
    if ($wifi.ok -and $wifi.out -match '([01])') {
        $out += New-DiagCheck 'الشبكة' 'الواي فاي' ($(if ($Matches[1] -eq '1') { 'مفعّل' } else { 'مقفول' }))
    }
    $data = Invoke-AdbShell -Command 'settings get global mobile_data' -TimeoutSec 10
    if ($data.ok -and $data.out -match '([01])') {
        $out += New-DiagCheck 'الشبكة' 'بيانات الموبايل' ($(if ($Matches[1] -eq '1') { 'مفعّلة' } else { 'مقفولة' }))
    }
    $ping = Invoke-AdbShell -Command 'ping -c 1 -W 2 8.8.8.8' -TimeoutSec 15
    if ($ping.ok -and $ping.out -match '(\d+)\s+received') {
        $recv = [int]$Matches[1]
        if ($recv -ge 1) { $out += New-DiagCheck 'الشبكة' 'الوصول للإنترنت' 'شغال' }
        else { $out += New-DiagCheck 'الشبكة' 'الوصول للإنترنت' 'مفيش رد' 'warn' 'الجهاز متصل بس مفيش وصول للإنترنت.' }
    }

    # ---- السينسورز
    $sen = Invoke-AdbShell -Command 'dumpsys sensorservice' -TimeoutSec 25
    if ($sen.ok -and $sen.out) {
        $names = @()
        foreach ($l in ($sen.out -split "`r?`n")) {
            if ($l -match '^\s*0x[0-9a-fA-F]{8}\)\s*([^|]+)') { $names += $Matches[1].Trim() }
        }
        if ($names.Count -gt 0) {
            $show = ($names | Select-Object -First 6) -join '، '
            $out += New-DiagCheck 'السينسورز' 'عدد السينسورز' ($names.Count.ToString() + ' سينسور') 'pass' $show
        } else {
            $out += New-DiagCheck 'السينسورز' 'قايمة السينسورز' 'مش مقروءة' 'na' 'dumpsys sensorservice مرجّعش قايمة بالشكل المتوقع على الجهاز ده.'
        }
    } else {
        $out += New-DiagCheck 'السينسورز' 'قايمة السينسورز' 'مش مقروءة' 'na' 'الجهاز مش بيسمح بقراءة السينسورز من ADB.'
    }

    # ---- الكاميرات
    $feat = Invoke-AdbShell -Command 'pm list features' -TimeoutSec 20
    if ($feat.ok -and $feat.out) {
        $back = ($feat.out -match 'android\.hardware\.camera\.any')
        $front = ($feat.out -match 'android\.hardware\.camera\.front')
        $flash = ($feat.out -match 'android\.hardware\.camera\.flash')
        if ($back) {
            $out += New-DiagCheck 'الكاميرات' 'كاميرا خلفية' 'موجودة'
            $out += New-DiagCheck 'الكاميرات' 'كاميرا أمامية' ($(if ($front) { 'موجودة' } else { 'مش موجودة' }))
            $out += New-DiagCheck 'الكاميرات' 'فلاش' ($(if ($flash) { 'موجود' } else { 'مش موجود' }))
        } else {
            $out += New-DiagCheck 'الكاميرات' 'كاميرا' 'النظام مش بيقول فيه كاميرا' 'warn' 'pm list features مفيهوش تعريف كاميرا — جرّب تفتح الكاميرا بنفسك.'
        }
        if ($feat.out -match 'android\.hardware\.nfc') { $out += New-DiagCheck 'الكاميرات' 'NFC' 'موجود' }
    } else {
        $out += New-DiagCheck 'الكاميرات' 'خصائص الجهاز' 'مش مقروءة' 'na' 'pm list features مرجّعش بيانات.'
    }
    $cam = Invoke-AdbShell -Command 'dumpsys media.camera' -TimeoutSec 20
    if ($cam.ok -and $cam.out) {
        $ids = @([regex]::Matches($cam.out, 'Camera\s+(\d+)\s+information') | ForEach-Object { $_.Groups[1].Value })
        if ($ids.Count -gt 0) {
            $out += New-DiagCheck 'الكاميرات' 'كاميرات مسجّلة في النظام' ($ids.Count.ToString() + ' كاميرا') 'pass' ('معرّفاتها: ' + ($ids -join '، '))
        }
    }

    # ---- الشاشة
    $wm = Invoke-AdbShell -Command 'wm size' -TimeoutSec 15
    if ($wm.ok -and $wm.out -match '(\d+)x(\d+)') {
        $out += New-DiagCheck 'الشاشة' 'دقة الشاشة' ($Matches[1] + ' × ' + $Matches[2])
    }
    $dens = Invoke-AdbShell -Command 'wm density' -TimeoutSec 15
    if ($dens.ok -and $dens.out -match '(\d+)') {
        $out += New-DiagCheck 'الشاشة' 'كثافة البكسل' ($Matches[1] + ' dpi')
    }

    # ---- الصوت
    $vol = Invoke-AdbShell -Command 'dumpsys audio' -TimeoutSec 20
    if ($vol.ok -and $vol.out -match 'STREAM_MUSIC:[\s\S]{0,200}?streamVolume:(\d+)') {
        $out += New-DiagCheck 'الصوت' 'مستوى صوت الوسائط' $Matches[1]
    } else {
        $out += New-DiagCheck 'الصوت' 'مستوى صوت الوسائط' 'مش مقروء' 'na' 'الجهاز مش بيرجّع مستوى الصوت بالشكل المتوقع.'
    }

    return $out
}

# ---------------------------------------------------------------- تشغيل الفحص

function Invoke-DiagRun {
    param([string]$Phase = 'before', $Session = $null)
    $checks = Get-DiagAutoChecks
    $pass = 0; $warn = 0; $fail = 0; $na = 0
    foreach ($c in $checks) {
        switch ($c.status) {
            'pass' { $pass++ }
            'warn' { $warn++ }
            'fail' { $fail++ }
            default { $na++ }
        }
    }
    $manual = [ordered]@{}
    if ($Session -and $Session.$Phase -and $Session.$Phase.manual) {
        foreach ($p in $Session.$Phase.manual.PSObject.Properties) { $manual[$p.Name] = [string]$p.Value }
    }
    if ($manual.Count -eq 0) { $manual = Get-DiagManualMap }
    $run = [ordered]@{
        ts      = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
        checks  = @($checks)
        manual  = $manual
        counts  = [ordered]@{ pass = $pass; warn = $warn; fail = $fail; na = $na; total = $checks.Count }
        device  = (Get-DeviceInfo)
    }
    Add-Log ('فحص ' + $(if ($Phase -eq 'before') { 'قبل الصيانة' } else { 'بعد الصيانة' }) + ': ' + $pass + ' سليم، ' + $warn + ' تحذير، ' + $fail + ' عطل، ' + $na + ' مش مقيس') 'ok'
    return $run
}

# ---------------------------------------------------------------- التقرير

function Get-DiagStatusAr {
    param([string]$S)
    switch ($S) {
        'pass' { return 'سليم' }
        'warn' { return 'تحذير' }
        'fail' { return 'عطل' }
        default { return 'مش مقيس' }
    }
}

function Build-DiagReportHtml {
    param($Session, [string]$FileName = 'diag.html')
    $e = { param($v) ConvertTo-HtmlText $v }
    $sb = New-Object System.Text.StringBuilder
    $now = (Get-Date).ToString('yyyy-MM-dd HH:mm')
    [void]$sb.AppendLine('<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8">')
    [void]$sb.AppendLine('<title>تقرير فحص قبل/بعد الصيانة - طبيب الأندرويد</title>')
    [void]$sb.AppendLine('<style>')
    [void]$sb.AppendLine('body{font-family:"Segoe UI",Tahoma,Arial,sans-serif;background:#f5f7f9;color:#16212b;margin:0;padding:24px;line-height:1.7}')
    [void]$sb.AppendLine('.wrap{max-width:1000px;margin:0 auto;background:#fff;border:1px solid #e1e6ea;border-radius:12px;padding:24px 28px}')
    [void]$sb.AppendLine('h1{font-size:21px;margin:0 0 2px}h2{font-size:15px;margin:22px 0 8px;color:#0f766e;border-bottom:2px solid #0f766e;padding-bottom:5px}')
    [void]$sb.AppendLine('.meta{color:#5b6b7c;font-size:12.5px}')
    [void]$sb.AppendLine('table{width:100%;border-collapse:collapse;font-size:12.5px;margin-top:6px}')
    [void]$sb.AppendLine('th,td{border:1px solid #e1e6ea;padding:6px 8px;text-align:right;vertical-align:top}')
    [void]$sb.AppendLine('th{background:#eef2f5;font-weight:600}')
    [void]$sb.AppendLine('.ltr{direction:ltr;unicode-bidi:embed;text-align:left;font-family:Consolas,monospace;font-size:11.5px}')
    [void]$sb.AppendLine('.pill{display:inline-block;padding:1px 9px;border-radius:20px;font-size:11px;font-weight:700}')
    [void]$sb.AppendLine('.p-pass{background:#e6f5ec;color:#116b3f}.p-warn{background:#fdf3d7;color:#8a5a06}.p-fail{background:#fde8e8;color:#a11a1a}.p-na{background:#eceff2;color:#5b6b7c}')
    [void]$sb.AppendLine('.wo{display:flex;flex-wrap:wrap;gap:10px;margin:10px 0 0}')
    [void]$sb.AppendLine('.wo div{flex:1 1 220px;border:1px solid #e1e6ea;border-radius:9px;padding:8px 11px;font-size:12.5px;background:#fafbfc}')
    [void]$sb.AppendLine('.wo b{display:block;font-size:11px;color:#5b6b7c;font-weight:600;margin-bottom:2px}')
    [void]$sb.AppendLine('.sum{display:flex;gap:8px;margin-top:8px;flex-wrap:wrap}')
    [void]$sb.AppendLine('.sum div{border-radius:9px;padding:7px 14px;font-size:12.5px;font-weight:600;background:#f1f4f7}')
    [void]$sb.AppendLine('.note{background:#f8fafb;border:1px dashed #cfd8de;border-radius:9px;padding:10px 12px;font-size:12px;color:#41525f;margin-top:10px}')
    [void]$sb.AppendLine('.foot{margin-top:22px;border-top:1px solid #e1e6ea;padding-top:10px;color:#6b7a88;font-size:11.5px}')
    [void]$sb.AppendLine('@media print{body{background:#fff;padding:0}.wrap{border:0;padding:0}}')
    [void]$sb.AppendLine('</style></head><body><div class="wrap">')

    [void]$sb.AppendLine('<h1>تقرير فحص الجهاز قبل وبعد الصيانة</h1>')
    [void]$sb.AppendLine('<div class="meta">طبيب الأندرويد — الإصدار ' + (& $e $Session.version) + ' — اتولد في ' + $now + '</div>')

    [void]$sb.AppendLine('<div class="wo">')
    [void]$sb.AppendLine('<div><b>رقم أمر الشغل</b>' + (& $e $Session.workOrder) + '</div>')
    [void]$sb.AppendLine('<div><b>العميل</b>' + (& $e $Session.customer) + '</div>')
    [void]$sb.AppendLine('<div><b>رقم التليفون</b>' + (& $e $Session.phone) + '</div>')
    [void]$sb.AppendLine('<div><b>الفني</b>' + (& $e $Session.technician) + '</div>')
    [void]$sb.AppendLine('<div><b>الجهاز</b>' + (& $e ($Session.device.brand + ' ' + $Session.device.model)) + '</div>')
    [void]$sb.AppendLine('<div><b>أندرويد</b>' + (& $e $Session.device.android) + '</div>')
    [void]$sb.AppendLine('<div><b>الشكوى</b>' + (& $e $Session.problem) + '</div>')
    [void]$sb.AppendLine('<div><b>حالة الاستلام</b>' + (& $e $Session.condition) + '</div>')
    [void]$sb.AppendLine('</div>')

    foreach ($phase in @('before', 'after')) {
        $run = $Session.$phase
        $title = 'فحص قبل الصيانة'
        if ($phase -eq 'after') { $title = 'فحص بعد الصيانة' }
        [void]$sb.AppendLine('<h2>' + $title + '</h2>')
        if (-not $run) {
            [void]$sb.AppendLine('<div class="note">' + $title + ' ما اتعملش على الجهاز ده.</div>')
            continue
        }
        [void]$sb.AppendLine('<div class="meta">وقت الفحص: ' + (& $e $run.ts) + '</div>')
        $c = $run.counts
        [void]$sb.AppendLine('<div class="sum">')
        [void]$sb.AppendLine('<div class="pill p-pass">سليم: ' + $c.pass + '</div>')
        [void]$sb.AppendLine('<div class="pill p-warn">تحذير: ' + $c.warn + '</div>')
        [void]$sb.AppendLine('<div class="pill p-fail">عطل: ' + $c.fail + '</div>')
        [void]$sb.AppendLine('<div class="pill p-na">مش مقيس: ' + $c.na + '</div>')
        [void]$sb.AppendLine('</div>')

        [void]$sb.AppendLine('<table><thead><tr><th style="width:110px">القسم</th><th style="width:150px">البند</th><th>القراءة</th><th style="width:80px">الحالة</th><th>ملاحظة</th></tr></thead><tbody>')
        foreach ($ch in @($run.checks)) {
            $cls = 'p-' + $ch.status
            [void]$sb.AppendLine('<tr><td>' + (& $e $ch.section) + '</td><td>' + (& $e $ch.label) + '</td><td>' + (& $e $ch.value) + '</td><td><span class="pill ' + $cls + '">' + (Get-DiagStatusAr $ch.status) + '</span></td><td>' + (& $e $ch.detail) + '</td></tr>')
        }
        [void]$sb.AppendLine('</tbody></table>')

        [void]$sb.AppendLine('<h3 style="font-size:13px;margin:14px 0 4px">الاختبارات اليدوية</h3>')
        [void]$sb.AppendLine('<table><thead><tr><th style="width:170px">الاختبار</th><th style="width:90px">النتيجة</th></tr></thead><tbody>')
        $man = $run.manual
        if ($man) {
            foreach ($d in (Get-DiagManualDefs)) {
                $v = 'na'
                if ($man.PSObject.Properties[$d.id]) { $v = [string]$man.PSObject.Properties[$d.id].Value }
                $label = $d.label
                $vtxt = 'مااتعملش'
                if ($v -eq 'pass') { $vtxt = 'نجح' }
                if ($v -eq 'fail') { $vtxt = 'فشل' }
                $vcls = 'p-na'
                if ($v -eq 'pass') { $vcls = 'p-pass' }
                if ($v -eq 'fail') { $vcls = 'p-fail' }
                [void]$sb.AppendLine('<tr><td>' + (& $e $label) + '</td><td><span class="pill ' + $vcls + '">' + $vtxt + '</span></td></tr>')
            }
        }
        [void]$sb.AppendLine('</tbody></table>')
    }

    # المقارنة
    if ($Session.before -and $Session.after) {
        [void]$sb.AppendLine('<h2>اللي اتغير بين الفحصين</h2>')
        $b = @{}
        foreach ($ch in @($Session.before.checks)) { $b[($ch.section + '|' + $ch.label)] = $ch }
        [void]$sb.AppendLine('<table><thead><tr><th style="width:110px">القسم</th><th style="width:150px">البند</th><th>قبل</th><th>بعد</th></tr></thead><tbody>')
        $any = $false
        foreach ($ch in @($Session.after.checks)) {
            $k = $ch.section + '|' + $ch.label
            if ($b.ContainsKey($k)) {
                $old = $b[$k]
                if ([string]$old.value -ne [string]$ch.value) {
                    $any = $true
                    [void]$sb.AppendLine('<tr><td>' + (& $e $ch.section) + '</td><td>' + (& $e $ch.label) + '</td><td>' + (& $e $old.value) + '</td><td><b>' + (& $e $ch.value) + '</b></td></tr>')
                }
            }
        }
        if (-not $any) { [void]$sb.AppendLine('<tr><td colspan="4">مفيش قراءة اتغيرت بين الفحصين.</td></tr>') }
        [void]$sb.AppendLine('</tbody></table>')
    }

    [void]$sb.AppendLine('<div class="note">إيه اللي التقرير ده مش بيقيسه: اللمس والصوت والمايك والأزرار والاهتزاز والشحن والكاميرات بتتسجل بيد الفني، مش بقراءة آلية. أي بند مكتوب «مش مقيس» معناه إن ADB مقدرش يقراه على الجهاز ده، ومش معناه إنه سليم.</div>')
    [void]$sb.AppendLine('<div class="foot">التقرير ده اتولد من قراءات الجهاز نفسه وقت الفحص، ومحتواه محفوظ في ملف أمر الشغل على الكمبيوتر. طبيب الأندرويد — أداة محلية، مفيش أي بيانات بتطلع منها على الإنترنت.</div>')
    [void]$sb.AppendLine('</div></body></html>')
    return $sb.ToString()
}

function New-DiagReport {
    param($Session)
    if (-not $Session) { return [ordered]@{ ok = $false; error = 'مفيش جلسة فحص.' } }
    $stamp = (Get-Date).ToString('yyyyMMdd-HHmmss')
    $name = 'diag-' + ($Session.workOrder -replace '[^A-Za-z0-9\-]', '') + '-' + $stamp + '.html'
    $html = Build-DiagReportHtml -Session $Session -FileName $name
    $full = Join-Path $script:ReportsDir $name
    [System.IO.File]::WriteAllText($full, $html, (New-Object System.Text.UTF8Encoding($false)))
    $pdf = Convert-ReportToPdf -Name $name
    Add-Log ('اتولد تقرير فحص: ' + $name) 'ok'
    $res = [ordered]@{
        ok       = $true
        file     = $name
        url      = ('/reports/' + $name)
        pdfOk    = [bool]$pdf.ok
        pdfFile  = ''
        pdfUrl   = ''
        pdfError = ''
    }
    if ($pdf.ok) {
        $pdfName = [System.IO.Path]::GetFileNameWithoutExtension($name) + '.pdf'
        $res.pdfFile = $pdfName
        $res.pdfUrl = '/reports/' + $pdfName
    } else {
        $res.pdfError = [string]$pdf.error
    }
    return $res
}
