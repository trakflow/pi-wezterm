# A Windows tab launches the local editor without going through cmd or a guest.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('\A(?:[a-fA-F0-9]{2}){1,4096}\z')][string]$TargetHex,
    [switch]$FileTarget,
    [ValidatePattern('\A[1-9][0-9]{0,8}:[1-9][0-9]{0,8}\z')][string]$Position
)
$ErrorActionPreference='Stop'
. "$PSScriptRoot\editor.ps1"
try {
    $target = Resolve-PiwLocalTarget $TargetHex -FileTarget:$FileTarget
    $cmd = Get-Command code.cmd -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (!$cmd) { throw 'Install VS Code for Windows with code.cmd on PATH.' }
    $exe = Get-PiwCodeExecutable $cmd.Source
    if (![IO.File]::Exists($exe)) { throw 'Cannot find Code.exe beside the VS Code launcher.' }
    Grant-PiwEditorForeground
    $arguments = Get-PiwLocalArguments $target -FileTarget:$FileTarget -Position $Position
    Start-Process -FilePath $exe -ArgumentList $arguments
} catch {
    $null = (New-Object -ComObject WScript.Shell).Popup($_.Exception.Message,8,'Pi WezTerm - Windows editor',48)
    exit 1
}
