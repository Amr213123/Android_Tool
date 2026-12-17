#Requires -Version 5.1
# مساعد صغير: بيفتح نافذة اختيار ملف ويندوز ويرجع المسار.
param(
    [string]$OutFile = '',
    [string]$Filter = 'APK files (*.apk)|*.apk|All files (*.*)|*.*',
    [string]$Mode = 'file',
    [string]$Title = 'Choose a file'
)
Add-Type -AssemblyName System.Windows.Forms | Out-Null
if ($Mode -eq 'files') {
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = $Title
    $dlg.Filter = $Filter
    $dlg.CheckFileExists = $true
    $dlg.Multiselect = $true
    $res = $dlg.ShowDialog()
    if ($res -eq [System.Windows.Forms.DialogResult]::OK -and $OutFile) {
        [System.IO.File]::WriteAllText($OutFile, ($dlg.FileNames -join "`n"), (New-Object System.Text.UTF8Encoding($false)))
    }
} elseif ($Mode -eq 'folder') {
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = $Title
    $dlg.ShowNewFolderButton = $false
    $res = $dlg.ShowDialog()
    if ($res -eq [System.Windows.Forms.DialogResult]::OK -and $OutFile) {
        [System.IO.File]::WriteAllText($OutFile, $dlg.SelectedPath, (New-Object System.Text.UTF8Encoding($false)))
    }
} else {
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = $Title
    $dlg.Filter = $Filter
    $dlg.CheckFileExists = $true
    $dlg.Multiselect = $false
    $res = $dlg.ShowDialog()
    if ($res -eq [System.Windows.Forms.DialogResult]::OK -and $OutFile) {
        [System.IO.File]::WriteAllText($OutFile, $dlg.FileName, (New-Object System.Text.UTF8Encoding($false)))
    }
}
