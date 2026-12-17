#Requires -Version 5.1
<#
  فحص الآيفون — قراءة فقط.
  بيشوف ويندوز شايف إيه من أجهزة آبل موصولة، وبيعد صور وفيديو فولدر DCIM.
  مفيش أي كتابة على الآيفون: ويندوز بيعرض الآيفون للقراءة بس (PTP)،
  والكتابة جواه محتاجة تطبيق بيدعم File Sharing من آبل.
#>
[CmdletBinding()]
param(
    [string]$OutPath = '',
    [int]$MaxItems = 4000
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }

$result = [ordered]@{
    ok      = $true
    devices = @()
    error   = ''
    note    = ''
}

function Save-Result {
    param($Obj)
    if (-not $OutPath) { return }
    try {
        $json = $Obj | ConvertTo-Json -Depth 8 -Compress
        [System.IO.File]::WriteAllText($OutPath, $json, (New-Object System.Text.UTF8Encoding($false)))
    } catch { }
}

function Get-ChildItems {
    param($Folder)
    $items = @()
    try { $items = @($Folder.Items()) } catch { $items = @() }
    return $items
}

try {
    $shell = New-Object -ComObject Shell.Application
    $pc = $shell.Namespace(17)
    if (-not $pc) {
        $result.ok = $false
        $result.error = 'ويندوز مارجّعش قائمة الأجهزة.'
        Save-Result $result
        exit 0
    }

    foreach ($item in (Get-ChildItems $pc)) {
        $name = ''
        try { $name = [string]$item.Name } catch { }
        if (-not $name) { continue }

        $isApple = $name -match 'iPhone|iPad|Apple|آيفون'
        $entry = [ordered]@{
            name = $name; apple = $isApple
            folders = @(); dcim = $false
            photos = 0; videos = 0; other = 0
            error = ''
        }

        if ($isApple) {
            try {
                $root = $item.GetFolder
                $level1 = Get-ChildItems $root
                foreach ($l1 in $level1) {
                    try { $entry.folders += [string]$l1.Name } catch { }
                    $inner = $null
                    try { $inner = $l1.GetFolder } catch { $inner = $null }
                    if (-not $inner) { continue }
                    $dcim = $null
                    foreach ($l2 in (Get-ChildItems $inner)) {
                        $n2 = ''
                        try { $n2 = [string]$l2.Name } catch { }
                        if ($n2 -eq 'DCIM') { $dcim = $l2; break }
                    }
                    if (-not $dcim) { continue }
                    $entry.dcim = $true
                    $dcimFolder = $null
                    try { $dcimFolder = $dcim.GetFolder } catch { $dcimFolder = $null }
                    if (-not $dcimFolder) { continue }
                    $seen = 0
                    foreach ($album in (Get-ChildItems $dcimFolder)) {
                        $af = $null
                        try { $af = $album.GetFolder } catch { $af = $null }
                        if (-not $af) { continue }
                        foreach ($f in (Get-ChildItems $af)) {
                            $seen++
                            if ($seen -gt $MaxItems) { break }
                            $fn = ''
                            try { $fn = [string]$f.Name } catch { }
                            $ext = [System.IO.Path]::GetExtension($fn).ToLower()
                            if ($ext -in @('.jpg', '.jpeg', '.png', '.heic', '.heif', '.gif', '.dng', '.bmp', '.tif', '.tiff')) { $entry.photos++ }
                            elseif ($ext -in @('.mov', '.mp4', '.m4v', '.avi')) { $entry.videos++ }
                            else { $entry.other++ }
                        }
                        if ($seen -gt $MaxItems) { break }
                    }
                }
            } catch {
                $entry.error = $_.Exception.Message
            }
        }
        $result.devices += $entry
    }
} catch {
    $result.ok = $false
    $result.error = $_.Exception.Message
}

if (-not $result.error) {
    $apple = @($result.devices | Where-Object { $_.apple })
    if ($apple.Count -eq 0) {
        $result.note = 'مفيش آيفون أو آيباد ظاهر في ويندوز. فك قفل الجهاز ووافق على «Trust» وبعدها جرّب تاني.'
    } elseif (-not (@($apple | Where-Object { $_.dcim }).Count)) {
        $result.note = 'الآيفون ظاهر بس فولدر DCIM مش مقروء. فك القفل ووافق على Trust، ولو الصور على iCloud لازم تنزّلها الأول.'
    }
}

Save-Result $result
exit 0
