#Requires -Version 5.1
$ErrorActionPreference = 'Stop'
if ($env:OS -ne 'Windows_NT') { throw 'Pi WezTerm requires Windows.' }
$Root = Join-Path $env:LOCALAPPDATA 'PiWezTerm'
$Profiles = Join-Path $Root 'profiles'
$WindowsPowerShell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

function Get-PiwVersion {
    $value = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\VERSION')).Trim()
    if ($value -cnotmatch '^\d+\.\d+\.\d+$') { throw 'Invalid Pi WezTerm VERSION file.' }
    return "Pi WezTerm v$value"
}

function Get-PiwToolVersion([string]$Path) {
    # Select-Object -First can stop a native process early in Windows PowerShell 5.1.
    # Let it exit before reading the first line or checking its actual exit code.
    $lines = @(& $Path --version)
    if ($LASTEXITCODE -ne 0 -or !$lines.Count -or [string]::IsNullOrWhiteSpace($lines[0])) {
        throw "Version check failed for $Path (exit $LASTEXITCODE)."
    }
    return $lines[0]
}

function Get-PiwFileSha256([string]$Path) {
    # Windows PowerShell 5.1 can lack the Get-FileHash module function at launch.
    $stream = [IO.File]::OpenRead($Path)
    try {
        $sha = [Security.Cryptography.SHA256]::Create()
        try { return [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '') }
        finally { $sha.Dispose() }
    } finally { $stream.Dispose() }
}

function Write-PiwFile([string]$Path, [string]$Text) {
    $tmp = "$Path.$([guid]::NewGuid().ToString('N')).tmp"
    [IO.File]::WriteAllText($tmp, $Text, [Text.UTF8Encoding]::new($false))
    if ([IO.File]::Exists($Path)) {
        [IO.File]::Replace($tmp, $Path, "$tmp.previous")
        [IO.File]::Delete("$tmp.previous")
    } else {
        [IO.File]::Move($tmp, $Path)
    }
}

function Find-SandboxCli {
    $candidates = @("$env:LOCALAPPDATA\DockerSandboxes\bin\sbx.exe", "$env:ProgramFiles\DockerSandboxes\bin\sbx.exe")
    $cmd = Get-Command sbx.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { $candidates += $cmd.Source }
    foreach ($path in $candidates) {
        if (Test-Path -LiteralPath $path -PathType Leaf) { return $path }
    }
}

function Test-PiwHypervisor {
    $feature = Get-CimInstance Win32_OptionalFeature -Filter "Name='HypervisorPlatform'" -ErrorAction SilentlyContinue
    return ($feature.InstallState -eq 1)
}

function Test-PiwTerminal([string]$Path) {
    if (!$Path -or !(Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    $folder = Split-Path -Parent $Path
    foreach ($file in 'wezterm-gui.exe','conpty.dll','OpenConsole.exe') {
        if (!(Test-Path -LiteralPath (Join-Path $folder $file) -PathType Leaf)) { return $false }
    }
    $version = (& $Path --version | Out-String).Trim()
    return ($LASTEXITCODE -eq 0 -and $version -match '\b(\d{8})-' -and [int]$Matches[1] -ge 20261010)
}

function Test-PiwBindings([string]$Path, [string]$Config, [switch]$HostOnly) {
    # The December 2026 nightly prints mods before key. Earlier builds print key first.
    $mode = $env:PIW_MODE
    try {
        $env:PIW_MODE = 'sandbox'
        $lines = @(& $Path --config-file $Config show-keys --lua)
    } finally { $env:PIW_MODE = $mode }
    if ($LASTEXITCODE -ne 0) { return $false }
    foreach ($triple in @(
        @('v','CTRL','EmitEvent'),
        @('Insert','SHIFT','EmitEvent'),
        @('T','CTRL','EmitEvent'),
        @('O','CTRL','EmitEvent'),
        @('S','CTRL','EmitEvent'),
        @('n','(CTRL\|ALT|ALT\|CTRL)','EmitEvent'),
        @('p','(CTRL\|ALT|ALT\|CTRL)','EmitEvent'),
        @('e','(CTRL\|ALT|ALT\|CTRL)','EmitEvent'),
        @('r','(CTRL\|ALT|ALT\|CTRL)','PromptInputLine'),
        @('9','(CTRL\|SHIFT|SHIFT\|CTRL)','ActivateTab\(8\)'),
        @('PageUp','(CTRL\|ALT|ALT\|CTRL)','ScrollToPrompt'),
        @('v','(CTRL\|ALT|ALT\|CTRL)','EmitEvent'),
        @('F11','NONE','ToggleFullScreen')
    )) {
        if ($HostOnly -and $triple[0] -cin 'S','n','p') { continue }
        $binding = $lines -cmatch "key = '$($triple[0])'" -cmatch "mods = '$($triple[1])'" -cmatch $triple[2]
        if (!$binding) { return $false }
    }
    return $true
}

function Get-PiwTerminal {
    $record = Join-Path $Root 'terminal.json'
    if (Test-Path -LiteralPath $record) {
        $path = (Get-Content -Raw -Encoding UTF8 -LiteralPath $record | ConvertFrom-Json).path
        if (Test-PiwTerminal $path) { return $path }
    }
    throw 'Compatible WezTerm not found. Rerun install.ps1 to repair it.'
}

function Get-PiwBox([string]$ProfileName) {
    if ($ProfileName -cnotmatch '^[a-z][a-z0-9-]{0,35}$') { throw 'Use a lowercase profile name, e.g. demo.' }
    $record = Join-Path $Profiles "piw-$ProfileName.box"
    if (!(Test-Path -LiteralPath $record)) { throw "No such profile. Run piw setup $ProfileName first." }
    $name = [IO.File]::ReadAllText($record)
    if ($name -cnotmatch "^piw-$ProfileName-[0-9a-f]{12}$") { throw "Invalid profile file $record. No sandbox was changed." }
    return $name
}

function Invoke-LocalSandbox {
    # PowerShell 5.1 decodes piped native output using the console code page.
    # Only create goes through Out-Host. Leave the interactive Pi TTY alone.
    $originalEncoding = $null
    try {
        if ($args[0] -eq 'create' -and [Console]::OutputEncoding.CodePage -ne 65001) {
            $originalEncoding = [Console]::OutputEncoding
            [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
        }
        & $Sbx --cloud=false @args
        if ($LASTEXITCODE -ne 0) { throw "Local sbx $($args[0]) failed (exit $LASTEXITCODE). No host fallback." }
    } finally {
        if ($originalEncoding) { [Console]::OutputEncoding = $originalEncoding }
    }
}
