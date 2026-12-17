#Requires -Version 5.1
<#
  وحدة النسخ الاحتياطي والاستعادة - طبيب الأندرويد
  اللي بينفع بالكابل فعلاً: سحب APK للتطبيقات وإعادة تثبيتها، وتصدير جهات الاتصال
  والرسائل وسجل المكالمات لو النظام سمح لـ ADB يقراهم.
  اللي مش بينفع من غير root: استعادة الرسائل وسجل المكالمات، وبيانات التطبيقات.
  الوحدة بتقول ده صريح في الشاشة والتقرير، ومش بتدّعي إنها عملت حاجة ما اتعملتش.
#>

$script:BackupRoot = Join-Path $script:DataDir 'backups'

if (-not (Test-Path -LiteralPath $script:BackupRoot)) { [void](New-Item -ItemType Directory -Path $script:BackupRoot -Force) }

function Get-BackupDeviceDir {
    $info = Get-DeviceInfo
    $name = 'device'
    if ($info.model) { $name = ([string]$info.model) -replace '[^A-Za-z0-9\-_]', '_' }
    $dir = Join-Path $script:BackupRoot $name
    if (-not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
    return $dir
}

function Get-NextBackupNumber {
    $dir = Get-BackupDeviceDir
    $n = 0
    foreach ($f in @(Get-ChildItem -LiteralPath $dir -Filter 'manifest-*.json' -ErrorAction SilentlyContinue)) {
        if ($f.Name -match 'manifest-(\d+)\.json') {
            $v = [int]$Matches[1]
            if ($v -gt $n) { $n = $v }
        }
    }
    return ($n + 1)
}

# بيقرا مخرج content query بالترتيب المعروف للحقول، عشان القيم اللي فيها فاصلة ما تبوّش السطر.
function ConvertFrom-ContentQuery {
    param([string]$Text, [string[]]$Keys)
    $rows = @()
    if (-not $Text) { return $rows }
    foreach ($line in ($Text -split "`r?`n")) {
        if ($line -notmatch '^Row:\s*\d+\s+(.*)$') { continue }
        $rest = $Matches[1]
        $row = [ordered]@{}
        for ($i = 0; $i -lt $Keys.Count; $i++) {
            $k = $Keys[$i]
            $start = $rest.IndexOf(($k + '='))
            if ($start -lt 0) { continue }
            $tail = $rest.Substring($start + $k.Length + 1)
            $cut = -1
            for ($j = $i + 1; $j -lt $Keys.Count; $j++) {
                $m = [regex]::Match($tail, ',\s' + [regex]::Escape($Keys[$j]) + '=')
                if ($m.Success -and ($cut -lt 0 -or $m.Index -lt $cut)) { $cut = $m.Index }
            }
            if ($cut -ge 0) { $row[$k] = $tail.Substring(0, $cut) } else { $row[$k] = $tail }
        }
        if ($row.Count -gt 0) { $rows += $row }
    }
    return $rows
}

function Test-ContentDenied {
    param([string]$Text)
    if (-not $Text) { return $false }
    if ($Text -match 'SecurityException' -or $Text -match 'Permission Denial' -or $Text -match 'requires android\.permission') { return $true }
    return $false
}

function Get-BackupApps {
    param([string]$Dir)
    $apkDir = Join-Path $Dir 'apks'
    if (-not (Test-Path -LiteralPath $apkDir)) { [void](New-Item -ItemType Directory -Path $apkDir -Force) }
    $r = Invoke-AdbShell -Command 'pm list packages -3' -TimeoutSec 40
    $pkgs = @()
    if ($r.ok -and $r.out) {
        foreach ($l in ($r.out -split "`r?`n")) {
            if ($l -match '^package:(.+)$') { $pkgs += $Matches[1].Trim() }
        }
    }
    if (-not $pkgs.Count) {
        return [ordered]@{ ok = $false; count = 0; note = 'مفيش تطبيقات مستخدم مقروءة من الجهاز.'; files = @() }
    }
    $serial = Get-SelectedSerial
    $files = @()
    $fail = @()
    foreach ($p in $pkgs) {
        $pr = Invoke-AdbShell -Command ('pm path ' + $p) -TimeoutSec 20
        if (-not $pr.ok -or -not $pr.out) { $fail += $p; continue }
        $base = ''
        foreach ($l in ($pr.out -split "`r?`n")) {
            if ($l -match '^package:(.+)$') {
                $ap = $Matches[1].Trim()
                if ($ap -match 'base\.apk$') { $base = $ap; break }
                if (-not $base) { $base = $ap }
            }
        }
        if (-not $base) { $fail += $p; continue }
        $dest = Join-Path $apkDir ($p + '.apk')
        $pull = Invoke-Adb -Arguments @('-s', $serial, 'pull', $base, $dest) -TimeoutSec 300
        if ($pull.ok -and (Test-Path -LiteralPath $dest)) { $files += ($p + '.apk') } else { $fail += $p }
    }
    $note = ($files.Count.ToString() + ' تطبيق اتسحب APK بتاعهم.')
    if ($fail.Count -gt 0) { $note += ' ' + $fail.Count + ' تطبيق مقدرتش أسحبهم (حزم نظام أو محمية).' }
    return [ordered]@{ ok = ($files.Count -gt 0); count = $files.Count; note = $note; files = @($files); failed = @($fail) }
}

function Get-BackupContacts {
    param([string]$Dir)
    $r = Invoke-AdbShell -Command 'content query --uri content://com.android.contacts/data --projection contact_id:display_name:mimetype:data1' -TimeoutSec 60
    if (Test-ContentDenied ([string]$r.err + [string]$r.out)) {
        return [ordered]@{ ok = $false; count = 0; note = 'أندرويد رفض يقرا جهات الاتصال لـ ADB (محتاج صلاحية READ_CONTACTS). الطريق الشغال: من تطبيق جهات الاتصال على الموبايل اعمل تصدير لملف VCF، وبعدها اسحبه من تبويب «وضع الديسكتوب» أو من تبويب الملفات.'; files = @() }
    }
    if (-not $r.ok) {
        return [ordered]@{ ok = $false; count = 0; note = ('مقدرتش أقرا جهات الاتصال: ' + ([string]$r.err).Trim()); files = @() }
    }
    $rows = ConvertFrom-ContentQuery -Text $r.out -Keys @('contact_id','display_name','mimetype','data1')
    if (-not $rows.Count) {
        return [ordered]@{ ok = $true; count = 0; note = 'مفيش جهات اتصال على الجهاز (أو النظام مرجّعش صفوف).'; files = @() }
    }
    $byId = [ordered]@{}
    foreach ($row in $rows) {
        $id = [string]$row['contact_id']
        if (-not $id) { continue }
        if (-not $byId.Contains($id)) {
            $byId[$id] = [ordered]@{ name = [string]$row['display_name']; phones = @(); emails = @() }
        }
        $mt = [string]$row['mimetype']
        $d1 = [string]$row['data1']
        if (-not $d1) { continue }
        if ($mt -match 'phone_v2') { $byId[$id].phones += $d1 }
        elseif ($mt -match 'email_v1') { $byId[$id].emails += $d1 }
    }
    $sb = New-Object System.Text.StringBuilder
    $count = 0
    foreach ($k in $byId.Keys) {
        $c = $byId[$k]
        $name = [string]$c.name
        if (-not $name) { $name = 'بدون اسم' }
        [void]$sb.AppendLine('BEGIN:VCARD')
        [void]$sb.AppendLine('VERSION:3.0')
        [void]$sb.AppendLine('FN:' + $name)
        foreach ($ph in $c.phones) { [void]$sb.AppendLine('TEL;TYPE=CELL:' + $ph) }
        foreach ($em in $c.emails) { [void]$sb.AppendLine('EMAIL:' + $em) }
        [void]$sb.AppendLine('END:VCARD')
        $count++
    }
    $path = Join-Path $Dir 'contacts.vcf'
    [System.IO.File]::WriteAllText($path, $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))
    return [ordered]@{ ok = $true; count = $count; note = ($count.ToString() + ' جهة اتصال اتصدّرت لملف VCF.'); files = @('contacts.vcf') }
}

function Get-BackupSms {
    param([string]$Dir)
    $r = Invoke-AdbShell -Command 'content query --uri content://sms --projection _id:address:date:type:body' -TimeoutSec 90
    if (Test-ContentDenied ([string]$r.err + [string]$r.out)) {
        return [ordered]@{ ok = $false; count = 0; note = 'أندرويد رفض يقرا الرسائل لـ ADB (محتاج صلاحية READ_SMS). القراءة العادية مش ممكنة من الكمبيوتر من غير ما تطبيق يبقى هو تطبيق الرسائل الافتراضي.'; files = @() }
    }
    if (-not $r.ok) { return [ordered]@{ ok = $false; count = 0; note = ('مقدرتش أقرا الرسائل: ' + ([string]$r.err).Trim()); files = @() } }
    $rows = ConvertFrom-ContentQuery -Text $r.out -Keys @('_id','address','date','type','body')
    $out = @()
    foreach ($row in $rows) {
        $out += [ordered]@{
            id      = [string]$row['_id']
            address = [string]$row['address']
            date    = [string]$row['date']
            type    = [string]$row['type']
            body    = [string]$row['body']
        }
    }
    $path = Join-Path $Dir 'sms.json'
    [System.IO.File]::WriteAllText($path, ($out | ConvertTo-Json -Depth 5), (New-Object System.Text.UTF8Encoding($false)))
    return [ordered]@{ ok = $true; count = $out.Count; note = ($out.Count.ToString() + ' رسالة اتصدّرت. الاستعادة مش ممكنة من غير root أو إن الأداة تبقى تطبيق الرسائل الافتراضي.'); files = @('sms.json') }
}

function Get-BackupCalls {
    param([string]$Dir)
    $r = Invoke-AdbShell -Command 'content query --uri content://call_log/calls --projection _id:number:date:duration:type' -TimeoutSec 60
    if (Test-ContentDenied ([string]$r.err + [string]$r.out)) {
        return [ordered]@{ ok = $false; count = 0; note = 'أندرويد رفض يقرا سجل المكالمات لـ ADB (محتاج صلاحية READ_CALL_LOG).'; files = @() }
    }
    if (-not $r.ok) { return [ordered]@{ ok = $false; count = 0; note = ('مقدرتش أقرا سجل المكالمات: ' + ([string]$r.err).Trim()); files = @() } }
    $rows = ConvertFrom-ContentQuery -Text $r.out -Keys @('_id','number','date','duration','type')
    $out = @()
    foreach ($row in $rows) {
        $out += [ordered]@{
            id       = [string]$row['_id']
            number   = [string]$row['number']
            date     = [string]$row['date']
            duration = [string]$row['duration']
            type     = [string]$row['type']
        }
    }
    $path = Join-Path $Dir 'call-log.json'
    [System.IO.File]::WriteAllText($path, ($out | ConvertTo-Json -Depth 5), (New-Object System.Text.UTF8Encoding($false)))
    return [ordered]@{ ok = $true; count = $out.Count; note = ($out.Count.ToString() + ' مكالمة اتصدّرت. الاستعادة مش ممكنة من غير root.'); files = @('call-log.json') }
}

function Invoke-BackupRun {
    param($Items = @('apps','contacts','sms','calls'))
    $serial = Get-SelectedSerial
    if (-not $serial) { return [ordered]@{ ok = $false; error = 'مفيش جهاز موصول.' } }
    $info = Get-DeviceInfo
    $num = Get-NextBackupNumber
    $devDir = Get-BackupDeviceDir
    $stamp = (Get-Date).ToString('yyyyMMdd-HHmmss')
    $label = $stamp + '-' + $num.ToString('0000')
    $dir = Join-Path $devDir ('backup-' + $label)
    if (-not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }

    $results = [ordered]@{}
    foreach ($it in @($Items)) {
        switch ($it) {
            'apps'     { $results['apps'] = Get-BackupApps -Dir $dir }
            'contacts' { $results['contacts'] = Get-BackupContacts -Dir $dir }
            'sms'      { $results['sms'] = Get-BackupSms -Dir $dir }
            'calls'    { $results['calls'] = Get-BackupCalls -Dir $dir }
        }
    }

    $manifest = [ordered]@{
        number  = $num
        label   = $label
        ts      = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
        device  = [ordered]@{ model = [string]$info.model; brand = [string]$info.brand; android = [string]$info.android }
        items   = @($Items)
        results = $results
        version = $script:Version
        limits  = 'APK بتترجع تتثبت. جهات الاتصال بتتصدّر VCF. الرسائل وسجل المكالمات بيتصدّروا للقراءة بس، والاستعادة محتاجة root أو تطبيق يكون هو الافتراضي. بيانات التطبيقات مش بتنسخ من غير root.'
    }
    $mpath = Join-Path $devDir ('manifest-' + $num.ToString('0000') + '.json')

    # زيب واحد فيه كل حاجة
    $zipName = 'AndroidDoctor-Backup-' + $label + '.zip'
    $zipPath = Join-Path $devDir $zipName
    try {
        if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }
        [System.IO.File]::WriteAllText((Join-Path $dir 'manifest.json'), ($manifest | ConvertTo-Json -Depth 10), (New-Object System.Text.UTF8Encoding($false)))
        Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
        [System.IO.Compression.ZipFile]::CreateFromDirectory($dir, $zipPath)
        $manifest | Add-Member -NotePropertyName zip -NotePropertyValue $zipName -Force
        [System.IO.File]::WriteAllText($mpath, ($manifest | ConvertTo-Json -Depth 10), (New-Object System.Text.UTF8Encoding($false)))
    } catch {
        return [ordered]@{ ok = $false; error = ('مقدرتش أجمّع ملف النسخة: ' + $_.Exception.Message); results = $results }
    }

    $okN = 0
    foreach ($k in $results.Keys) { if ($results[$k].ok) { $okN++ } }
    Add-Log ('نسخة احتياطية رقم ' + $num.ToString('0000') + ': ' + $okN + ' من ' + $results.Count + ' عنصر') 'ok'
    return [ordered]@{
        ok       = $true
        number   = $num
        label    = $label
        zip      = $zipName
        url      = ('/backups/' + $zipName)
        results  = $results
        manifest = $manifest
    }
}

function Get-BackupList {
    $devDir = Get-BackupDeviceDir
    $list = @()
    foreach ($f in @(Get-ChildItem -LiteralPath $devDir -Filter 'manifest-*.json' -ErrorAction SilentlyContinue | Sort-Object Name -Descending)) {
        try {
            $m = [System.IO.File]::ReadAllText($f.FullName, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
            $zipPath = ''
            if ($m.PSObject.Properties['zip'] -and $m.zip) { $zipPath = Join-Path $devDir ([string]$m.zip) }
            $size = 0
            if ($zipPath -and (Test-Path -LiteralPath $zipPath)) { $size = (Get-Item -LiteralPath $zipPath).Length }
            $list += [ordered]@{
                number   = $m.number
                label    = $m.label
                ts       = $m.ts
                device   = $m.device
                items    = @($m.items)
                zip      = [string]$m.zip
                size     = $size
                sizeText = (Format-DeskSize $size)
                url      = ('/backups/' + [string]$m.zip)
                exists   = [bool]($zipPath -and (Test-Path -LiteralPath $zipPath))
            }
        } catch { }
    }
    return $list
}

function Get-BackupManifestByNumber {
    param([int]$Number)
    $devDir = Get-BackupDeviceDir
    $p = Join-Path $devDir ('manifest-' + $Number.ToString('0000') + '.json')
    if (-not (Test-Path -LiteralPath $p)) { return $null }
    try { return ([System.IO.File]::ReadAllText($p, [System.Text.Encoding]::UTF8) | ConvertFrom-Json) } catch { return $null }
}

function Invoke-BackupRestore {
    param([int]$Number = 0, $Items = @('apps'))
    $m = Get-BackupManifestByNumber -Number $Number
    if (-not $m) { return [ordered]@{ ok = $false; error = 'النسخة دي مش موجودة.' } }
    $devDir = Get-BackupDeviceDir
    $serial = Get-SelectedSerial
    if (-not $serial) { return [ordered]@{ ok = $false; error = 'مفيش جهاز موصول.' } }
    $dir = Join-Path $devDir ('backup-' + [string]$m.label)
    $out = [ordered]@{}
    foreach ($it in @($Items)) {
        switch ($it) {
            'apps' {
                $apkDir = Join-Path $dir 'apks'
                $okN = 0; $badN = 0; $badList = @()
                if (Test-Path -LiteralPath $apkDir) {
                    foreach ($f in @(Get-ChildItem -LiteralPath $apkDir -Filter '*.apk' -ErrorAction SilentlyContinue)) {
                        $r = Invoke-Adb -Arguments @('-s', $serial, 'install', '-r', $f.FullName) -TimeoutSec 600
                        if ($r.ok -and ([string]$r.out -match 'Success')) { $okN++ }
                        else { $badN++; if ($badList.Count -lt 6) { $badList += [System.IO.Path]::GetFileNameWithoutExtension($f.Name) } }
                    }
                }
                $note = ($okN.ToString() + ' تطبيق اترجع تثبيت.')
                if ($badN -gt 0) {
                    $extra = ''
                    if ($badList.Count -gt 0) { $extra = ' (' + ($badList -join '، ') + ')' }
                    $note += ' ' + $badN + ' فشلوا' + $extra + '.'
                }
                $out['apps'] = [ordered]@{ ok = ($okN -gt 0); count = $okN; failed = $badN; note = $note }
            }
            'contacts' {
                $vcf = Join-Path $dir 'contacts.vcf'
                if (-not (Test-Path -LiteralPath $vcf)) { $out['contacts'] = [ordered]@{ ok = $false; count = 0; note = 'مفيش ملف VCF في النسخة دي.' }; break }
                $remoteDir = '/sdcard/AndroidDoctor-Restore'
                $null = Invoke-AdbShell -Command ('mkdir -p ' + $remoteDir) -TimeoutSec 20
                $push = Invoke-Adb -Arguments @('-s', $serial, 'push', $vcf, ($remoteDir + '/contacts.vcf')) -TimeoutSec 300
                if (-not $push.ok) { $out['contacts'] = [ordered]@{ ok = $false; count = 0; note = 'مقدرتش أرفع ملف جهات الاتصال للجهاز.' }; break }
                $out['contacts'] = [ordered]@{
                    ok = $true; count = 0; needsPhone = $true
                    note = ('الملف اترفع على الجهاز في ' + $remoteDir + '/contacts.vcf. افتح تطبيق جهات الاتصال > استيراد > استيراد من ملف .vcf. الأداة مش بتقدر تكتب في جهات الاتصال مباشرة لأن أندرويد بيمنع ده على ADB.')
                }
            }
            'sms' {
                $out['sms'] = [ordered]@{
                    ok = $false; count = 0; needsPhone = $true
                    note = 'استعادة الرسائل من الكمبيوتر مش ممكنة على أندرويد من غير root: الكتابة في قاعدة الرسائل محتاجة إن التطبيق يبقى هو تطبيق الرسائل الافتراضي. ملف sms.json موجود في النسخة، وتقدر تستخدمه مع تطبيق نسخ واستعادة بياخد صلاحية الرسائل. لازم تتقال للعميل قبل ما تشتغل.'
                }
            }
            'calls' {
                $out['calls'] = [ordered]@{
                    ok = $false; count = 0; needsPhone = $true
                    note = 'استعادة سجل المكالمات كمان محتاجة root أو صلاحية WRITE_CALL_LOG لتطبيق. ملف call-log.json اتصدّر وممكن يترجع بتطبيق متخصص.'
                }
            }
        }
    }
    $okN = 0
    foreach ($k in $out.Keys) { if ($out[$k].ok) { $okN++ } }
    Add-Log ('استعادة من نسخة رقم ' + $Number.ToString('0000') + ': ' + $okN + ' من ' + $out.Count + ' عنصر') 'ok'
    return [ordered]@{ ok = $true; number = $Number; results = $out }
}

# استيراد نسخة من ملف zip على الكمبيوتر
function Invoke-BackupImport {
    param([string]$ZipPath)
    if (-not $ZipPath -or -not (Test-Path -LiteralPath $ZipPath)) { return [ordered]@{ ok = $false; error = 'الملف مش موجود على الكمبيوتر.' } }
    if ($ZipPath -notmatch '\.zip$') { return [ordered]@{ ok = $false; error = 'الملف لازم يكون zip من نسخ طبيب الأندرويد.' } }
    $devDir = Get-BackupDeviceDir
    $num = Get-NextBackupNumber
    $label = 'imported-' + (Get-Date).ToString('yyyyMMdd-HHmmss') + '-' + $num.ToString('0000')
    $dir = Join-Path $devDir ('backup-' + $label)
    try {
        Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
        [System.IO.Compression.ZipFile]::ExtractToDirectory($ZipPath, $dir)
    } catch {
        return [ordered]@{ ok = $false; error = ('مقدرتش أفك ضغط النسخة: ' + $_.Exception.Message) }
    }
    $mp = Join-Path $dir 'manifest.json'
    if (-not (Test-Path -LiteralPath $mp)) {
        try { Remove-Item -LiteralPath $dir -Recurse -Force } catch { }
        return [ordered]@{ ok = $false; error = 'الملف ده مش نسخة من طبيب الأندرويد (مفيش manifest.json جواه).' }
    }
    $m = $null
    try { $m = ([System.IO.File]::ReadAllText($mp, [System.Text.Encoding]::UTF8) | ConvertFrom-Json) } catch { }
    if (-not $m) { return [ordered]@{ ok = $false; error = 'ملف البيانات جوه النسخة مش مقروء.' } }
    $m | Add-Member -NotePropertyName number -NotePropertyValue $num -Force
    $m | Add-Member -NotePropertyName label -NotePropertyValue $label -Force
    $m | Add-Member -NotePropertyName importedFrom -NotePropertyValue ([System.IO.Path]::GetFileName($ZipPath)) -Force
    $zipName = 'AndroidDoctor-Backup-' + $label + '.zip'
    $zipOut = Join-Path $devDir $zipName
    try {
        if (Test-Path -LiteralPath $zipOut) { Remove-Item -LiteralPath $zipOut -Force }
        [System.IO.Compression.ZipFile]::CreateFromDirectory($dir, $zipOut)
        $m | Add-Member -NotePropertyName zip -NotePropertyValue $zipName -Force
    } catch { }
    [System.IO.File]::WriteAllText($mp, ($m | ConvertTo-Json -Depth 10), (New-Object System.Text.UTF8Encoding($false)))
    [System.IO.File]::WriteAllText((Join-Path $devDir ('manifest-' + $num.ToString('0000') + '.json')), ($m | ConvertTo-Json -Depth 10), (New-Object System.Text.UTF8Encoding($false)))
    Add-Log ('اتستوردت نسخة من الكمبيوتر: ' + [System.IO.Path]::GetFileName($ZipPath)) 'ok'
    return [ordered]@{ ok = $true; number = $num; label = $label; manifest = $m }
}

# بيلاقي ملف نسخة بالاسم جوه فولدر النسخ (لتحميل الزيب من المتصفح)
function Find-BackupFile {
    param([string]$Name)
    if (-not $Name) { return '' }
    if ($Name -notmatch '^AndroidDoctor-Backup-[A-Za-z0-9\-_]+\.zip$') { return '' }
    foreach ($d in @(Get-ChildItem -LiteralPath $script:BackupRoot -Directory -ErrorAction SilentlyContinue)) {
        $p = Join-Path $d.FullName $Name
        if (Test-Path -LiteralPath $p) { return $p }
    }
    return ''
}
