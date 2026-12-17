#Requires -Version 5.1
param([Parameter(Mandatory=$true)][string]$Name,[switch]$TextOnly,[string]$ExpectedBox)
. "$PSScriptRoot\windows.ps1"
[Console]::OutputEncoding = New-Object Text.UTF8Encoding($false)
if ($TextOnly) {
    Add-Type -AssemblyName System.Windows.Forms
    @{ text = [Windows.Forms.Clipboard]::GetText() } | ConvertTo-Json -Compress
    return
}
$Sbx = Find-SandboxCli
$box = Get-PiwBox $Name
if (!$ExpectedBox -or $box -cne $ExpectedBox) { throw 'Paste target has changed. Reopen the project.' }
$imagePath = Join-Path ([IO.Path]::GetTempPath()) ('piw-' + [guid]::NewGuid().ToString('N') + '.png')
try {
    $clip = & "$PSScriptRoot\windows-clipboard.ps1" -ImageDestination $imagePath | ConvertFrom-Json
    if ($clip.kind -eq 'text') {
        $text = $clip.text
    } else {
        if (!$Sbx -or !$clip.files.Count) { throw 'Missing sandbox or selection.' }
        $items = foreach ($path in $clip.files) {
            $entry = Get-Item -LiteralPath $path -Force
            if ($entry.PSIsContainer -or ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Choose regular files only.' }
            $entry
        }
        $paths = foreach ($entry in $items) {
            if ((Get-PiwBox $Name) -cne $ExpectedBox) { throw 'Project changed during paste.' }
            $file = $entry.Name -replace '[^a-zA-Z0-9_.-]','_'
            $target = '/root/piw-inbox/' + [guid]::NewGuid().ToString('N') + '-' + $file.Substring([Math]::Max(0,$file.Length-160))
            Invoke-LocalSandbox cp $entry.FullName ($box + ':' + $target) | Out-Null
            $target
        }
        $text = $paths -join ' '
    }
    @{ text = $text } | ConvertTo-Json -Compress
} finally {
    if (Test-Path -LiteralPath $imagePath -PathType Leaf) { Remove-Item -LiteralPath $imagePath }
}
