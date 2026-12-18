#Requires -Version 5.1
[CmdletBinding()]
param([switch]$Plan, [switch]$Offline, [switch]$Upgrade, [switch]$TerminalOnly, [switch]$NoRegistration)
. "$PSScriptRoot\app\windows.ps1"
. "$PSScriptRoot\app\install-shell.ps1"
$ProgressPreference = 'SilentlyContinue'
$launcherVersion = Get-PiwVersion
Write-Output $launcherVersion
if ([Environment]::OSVersion.Version.Build -lt 22000 -or ![Environment]::Is64BitOperatingSystem) {
    throw 'Pi WezTerm needs 64-bit Windows 11.'
}
$App = Join-Path $Root 'app'
$Guest = Join-Path $Root 'guest'
$Tools = Join-Path $Root 'tools'
$modeFile = Join-Path $Root 'installation.txt'
$FeatureGuide = 'In an administrator PowerShell run Enable-WindowsOptionalFeature -Online -FeatureName HypervisorPlatform -All -NoRestart, then restart Windows.'
if ($Plan) {
    Write-Output "Install the user launcher in $App. Preserve personal WezTerm files."
    if (!$NoRegistration) {
        Write-Output 'Add the launcher to user PATH. Create Pi WezTerm Quick (Ctrl+Alt+T) and PowerShell shortcuts.'
    }
    Write-Output 'Save managed tab layouts under the user install folder.'
    if ($TerminalOnly) {
        Write-Output 'Windows terminal only. Verify WezTerm, PowerShell 7, Git and Windows builds of Starship, zoxide and fzf.'
        return
    }
    Write-Output 'Use Docker.sbx, Windows Hypervisor Platform and a verified WezTerm with repaired ConPTY. Pi stays inside the local VM.'
    Write-Output 'Ensure stable PowerShell 7 and Git. Cache verified Windows and guest releases of Starship, zoxide and fzf. Keep user shell profiles unchanged.'
    if (!(Test-PiwHypervisor)) { Write-Warning $FeatureGuide }
    return
}

function Install-SandboxCli {
    $existing = Find-SandboxCli
    if (!$existing -or $Upgrade) {
        if ($Offline -and !$existing) { throw 'Install Docker.sbx before running offline setup.' }
        if (!$Offline) {
            $verb = if ($existing) { 'upgrade' } else { 'install' }
            if (!(Get-Command winget.exe -ErrorAction SilentlyContinue)) { throw 'Install App Installer (WinGet) or Docker Sandboxes, then rerun setup.' }
            & winget.exe $verb --id Docker.sbx --exact --source winget --silent --disable-interactivity --accept-source-agreements
            if ($LASTEXITCODE -ne 0 -and !$existing) { throw "WinGet failed ($LASTEXITCODE). Install Docker.sbx, then rerun setup." }
            if ($LASTEXITCODE -ne 0 -and $existing) { Write-Warning 'No sbx upgrade applied. Checking the existing CLI.' }
        }
    }
    $cli = Find-SandboxCli
    if (!$cli) { throw 'Could not find sbx.exe. Reopen PowerShell and rerun setup.' }
    $version = & $cli version | Out-String
    if ($LASTEXITCODE -ne 0 -or $version -notmatch 'v?(\d+\.\d+\.\d+)' -or [version]$Matches[1] -lt [version]'0.56.0') {
        throw 'Docker Sandboxes 0.56.0 or newer required. Rerun install.ps1 -Upgrade.'
    }
    Write-Output $version.Trim()
}

# Keep complete WezTerm builds side by side so upgrades leave live windows running.
function Install-PiwTerminal {
    $checkHost = $TerminalOnly -or ($PSScriptRoot -eq $Root -and [IO.File]::Exists($modeFile) -and [IO.File]::ReadAllText($modeFile) -eq 'terminal')
    $record = Join-Path $Root 'terminal.json'
    $old = $null
    if (Test-Path -LiteralPath $record) {
        $old = Get-Content -Raw -Encoding UTF8 -LiteralPath $record | ConvertFrom-Json
        if (!(Test-PiwTerminal $old.path)) { $old = $null }
    }
    $path = $old.path
    $digest = $old.digest
    if (!$Offline) {
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
            $release = Invoke-RestMethod -TimeoutSec 30 -Uri 'https://api.github.com/repos/wezterm/wezterm/releases/tags/nightly'
            $asset = @($release.assets | Where-Object name -eq 'WezTerm-windows-nightly.zip')
            $url = 'https://github.com/wezterm/wezterm/releases/download/nightly/WezTerm-windows-nightly.zip'
            if ($asset.Count -ne 1 -or $asset[0].browser_download_url -ne $url -or $asset[0].digest -notmatch '^sha256:([a-f0-9]{64})$') {
                throw 'WezTerm release has no unique, verifiable Windows archive.'
            }
            $expected = $Matches[1]
            if ($digest -ne $expected) {
                $stage = Join-Path $Tools ('wezterm-' + [guid]::NewGuid().ToString('N'))
                New-Item -ItemType Directory -Path $stage | Out-Null
                $zip = Join-Path $stage 'terminal.zip'
                Write-Output 'Downloading and verifying WezTerm...'
                Invoke-WebRequest -UseBasicParsing -TimeoutSec 300 -Uri $url -OutFile $zip
                if ((Get-PiwFileSha256 $zip) -ne $expected) { throw 'WezTerm SHA-256 mismatch.' }
                Expand-Archive -LiteralPath $zip -DestinationPath (Join-Path $stage 'payload')
                Remove-Item -LiteralPath $zip
                $exe = @(Get-ChildItem -LiteralPath $stage -Recurse -File -Filter wezterm.exe)
                if ($exe.Count -ne 1 -or !(Test-PiwTerminal $exe[0].FullName)) { throw 'WezTerm is missing the Windows console repair.' }
                if (!(Test-PiwBindings $exe[0].FullName "$PSScriptRoot\app\wezterm.lua" -HostOnly:$checkHost)) { throw 'New WezTerm build failed input checks. Keeping the previous build.' }
                $path = $exe[0].FullName
                $digest = $expected
            }
        } catch { Write-Warning $_.Exception.Message }
    }
    if (!$path) {
        $candidates = @(Get-Command wezterm.exe -CommandType Application -All -ErrorAction SilentlyContinue | ForEach-Object Source)
        foreach ($candidate in $candidates) {
            if (Test-PiwTerminal $candidate) { $path = $candidate; break }
        }
    }
    if (!$path) { throw 'No compatible WezTerm. Connect to GitHub and rerun installation. The 20240203 build has a Windows input bug.' }
    if (!(Test-PiwBindings $path "$PSScriptRoot\app\wezterm.lua" -HostOnly:$checkHost)) { throw 'WezTerm input verification failed.' }
    Write-PiwFile $record (@{path=$path; digest=$digest} | ConvertTo-Json)
    & $path --version
}

foreach ($dir in $App,$Guest,$Tools,$Profiles,"$Root\layouts") { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
if (!$TerminalOnly) { Install-SandboxCli }
Install-PiwTerminal
Install-PiwShell
# Copy only known application assets. Never package a local credential or project checkout.
foreach ($file in 'windows.ps1','github.ps1','sessions.ps1','backup.ps1','windows-clipboard.ps1','radius.ps1','launcher.ps1','editor.ps1','purge.ps1','piw.cmd','paste.ps1','appearance.lua','layout.lua','status.lua','pickers.lua','file-links.lua','keys.lua','wezterm.lua','quick.ps1','install-shell.ps1','host-shell.ps1','starship-host.toml','preferences.ps1','local-editor.ps1','navigation.lua') {
    $source = Join-Path "$PSScriptRoot\app" $file
    if ($source -ne (Join-Path $App $file)) { Copy-Item -LiteralPath $source -Destination $App -Force }
}
foreach ($file in 'session.sh','mise.sh','instructions.mjs','pi-instructions.md','backup.py','worktrees.py','coordination.py','activity.py','workspace.js','editor.sh','editor.mjs','packages.sh','radius.js','router.js','tintin.mjs','search.js','mcp.mjs','skills.mjs','daily-skills.json','tmux.conf','install-shell.sh','shell.bashrc','starship.toml') {
    $text = [IO.File]::ReadAllText((Join-Path "$PSScriptRoot\guest" $file)).Replace([string][char]13,'')
    Write-PiwFile (Join-Path $Guest $file) $text
}
if ($PSScriptRoot -ne $Root) {
    Copy-Item -LiteralPath "$PSScriptRoot\install.ps1","$PSScriptRoot\VERSION" -Destination $Root -Force
}
Write-PiwFile $modeFile $(if ($TerminalOnly) { 'terminal' } else { 'full' })
function Install-PiwDesktop {
    $userPath = [string][Environment]::GetEnvironmentVariable('Path','User')
    if (($userPath -split ';') -notcontains $App) {
        [Environment]::SetEnvironmentVariable('Path', ($userPath.TrimEnd(';') + ';' + $App).TrimStart(';'), 'User')
    }
    if (($env:Path -split ';') -notcontains $App) { $env:Path += ";$App" }
    Write-Output "Installed $App\piw.cmd"
    . "$App\quick.ps1"
    Install-PiwShortcut $App
}
if (!$NoRegistration) { Install-PiwDesktop }
if ($TerminalOnly) {
    Write-Output 'Windows terminal ready. Use piw host for a new tab or piw resume for saved Windows tabs. Run piw enable-pi to add sandboxes later.'
    return
}
Write-Output 'Run piw host for PowerShell 7 with Starship. Use piw shell NAME for Bash after sandbox setup.'
if (!(Test-PiwHypervisor)) { Write-Warning $FeatureGuide }
Write-Output 'Run piw login, then piw to choose a project. Enter the shared inference-only Radius key once. Use piw key to rotate it.'
