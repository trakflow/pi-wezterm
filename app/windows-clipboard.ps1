#Requires -Version 5.1
param([Parameter(Mandatory=$true)][string]$ImageDestination)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

if ([Windows.Forms.Clipboard]::ContainsFileDropList()) {
    $files = @([Windows.Forms.Clipboard]::GetFileDropList() | ForEach-Object { [string]$_ })
    @{ kind = 'files'; files = $files } | ConvertTo-Json -Compress
} elseif ([Windows.Forms.Clipboard]::ContainsImage()) {
    $image = [Windows.Forms.Clipboard]::GetImage()
    try { $image.Save($ImageDestination, [Drawing.Imaging.ImageFormat]::Png) }
    finally { $image.Dispose() }
    @{ kind = 'image'; files = @($ImageDestination) } | ConvertTo-Json -Compress
} elseif ([Windows.Forms.Clipboard]::ContainsText()) {
    @{ kind = 'text'; text = [Windows.Forms.Clipboard]::GetText([Windows.Forms.TextDataFormat]::UnicodeText) } | ConvertTo-Json -Compress
} else {
    @{ kind = 'text'; text = '' } | ConvertTo-Json -Compress
}
