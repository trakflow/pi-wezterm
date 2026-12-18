#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Position=0)][ValidateSet('open','fresh','quick','pick','setup','login','key','brave','purge','welcome','mcp','agents','skills','skills-status','attach','host','shell','code','update','upgrade','doctor','startup','nostartup','list','help','version','sessions','activity','stop','relocate','archive','unarchive','github','backup','restore','rollback','resume','preferences','explorer','enable-pi')]
    [string]$Command = 'open',
    [Parameter(Position=1)][ValidatePattern('\A[a-z][a-z0-9-]{0,35}\z')][string]$Name = '',
    [Parameter(Position=2)][ValidatePattern('\A[a-z][a-z0-9-]{0,35}\z')][string]$Project,
    [ValidatePattern('\A/[^\x00-\x1f\x7f]{0,4095}\z')][string]$Directory,
    [ValidatePattern('\A(new|review|[1-9][0-9]{0,7})\z')][string]$PiSession = '1',
    [ValidatePattern('\Apiw-[a-z][a-z0-9-]{0,35}-[0-9a-f]{12}\z')][string]$EditorBox,
    [ValidatePattern('\A(?:[a-fA-F0-9]{2}){1,4096}\z')][string]$EditorDirHex,
    [ValidatePattern('\A(?:[a-fA-F0-9]{2}){1,4096}\z')][string]$EditorFileHex,
    [ValidatePattern('\A[1-9][0-9]{0,8}:[1-9][0-9]{0,8}\z')][string]$EditorPosition,
    [string]$BackupFile,
    [switch]$HostOnly,
    [string]$HostPath,
    [ValidateSet('picker','windows','host','all')][string]$Start,
    [ValidateSet('on','off')][string]$Recent,
    [ValidateSet('default','on','off')][string]$Prompt,
    [ValidateRange(8,48)][int]$FontSize,
    [ValidateRange(50,100)][int]$Opacity,
    [ValidateRange(0,40)][int]$Padding,
    [ValidatePattern('^[bfgljkyu]$')][string]$TabsKey,
    [ValidatePattern('^[bfgljkyu]$')][string]$FoldersKey,
    [ValidatePattern('^[bfgljkyu]$')][string]$LayoutsKey,
    [switch]$UseShared,
    [switch]$PrivateKey,
    [switch]$NoOpen,
    [switch]$GitHub,
    [switch]$Brave,
    [switch]$Fresh,
    [switch]$Preview,
    [switch]$AtLogon
)
. "$PSScriptRoot\windows.ps1"
. "$PSScriptRoot\radius.ps1"
. "$PSScriptRoot\quick.ps1"
. "$PSScriptRoot\preferences.ps1"
# Windows PowerShell 5.1 can start in $PSHOME when the inherited path
# contains brackets. piw.cmd records the literal folder before startup.
$callerDir = $env:PIW_CALLER_DIR
$env:PIW_CALLER_DIR = $null
if ($HostOnly -and $Command -ne 'doctor') { throw 'Use piw doctor -HostOnly.' }
if ($Command -in 'resume','host','preferences','enable-pi' -and $Name) { throw "Use piw $Command without a project name." }
if ($PSBoundParameters.ContainsKey('HostPath')) {
    if ($Command -ne 'host' -or $HostPath -notmatch '^[a-z]:[\\/]' -or ![IO.Directory]::Exists($HostPath)) {
        throw 'Use piw host -HostPath with an existing absolute Windows drive path.'
    }
    $HostPath = [IO.Path]::GetFullPath($HostPath)
}
if ($Command -ne 'preferences' -and ($PSBoundParameters.Keys -match '^(Start|Recent|Prompt|FontSize|Opacity|Padding|TabsKey|FoldersKey|LayoutsKey)$')) {
    throw 'Use piw preferences with these options.'
}
if ($PiSession -eq 'review' -and $Command -ne 'attach') { throw 'Review requires attach.' }
if ($EditorBox -and ($Command -ne 'code' -or !$Name)) { throw 'An editor target requires a named project.' }
if ($EditorDirHex -and !$EditorBox) { throw 'An editor directory requires a sandbox target.' }
if ($EditorFileHex -and !$EditorDirHex) { throw 'A file link requires a sandbox directory.' }
if ($EditorPosition -and !$EditorFileHex) { throw 'A line number requires a file link.' }
if ($UseShared -and $Command -ne 'key') { throw 'Use -UseShared with piw key.' }
if ($PrivateKey -and $Command -ne 'setup') { throw 'Use -PrivateKey with piw setup.' }
if ($NoOpen -and ($Command -ne 'setup' -or !$Name)) { throw 'Use piw setup NAME -NoOpen.' }
if (($GitHub -or $Brave) -and $Command -ne 'mcp') { throw 'Use -GitHub or -Brave with piw mcp.' }
if ($Command -eq 'fresh') { $Command = 'open'; $Fresh = $true }
if ($Preview -and $Command -ne 'purge') { throw 'Use -Preview with piw purge NAME.' }
if ($Name) { $Name = $Name.ToLowerInvariant() }
if (($Command -eq 'restore') -ne [bool]$BackupFile) { throw 'Use piw restore NAME -BackupFile ABSOLUTE_PATH.' }
if ($Command -in 'backup','restore','rollback' -and !$Name) { throw "Provide the project name for piw $Command." }
if ($Project -and $Command -ne 'github') { throw 'Unexpected additional project name.' }
if ($Directory -and $Command -ne 'relocate') { throw 'Use -Directory with piw relocate.' }
if ($Command -eq 'version') {
    if ($Name) { throw 'Use piw version without a project name.' }
    Get-PiwVersion
    return
}
if ($Command -eq 'github') {
    $GitHubAction = if ($Name) { $Name } else { 'status' }
    if ($GitHubAction -notin 'login','status','connect','disconnect') { throw 'Use piw github login, status, connect or disconnect.' }
    if ($GitHubAction -eq 'login' -and $Project) { throw 'Use piw github login without a project.' }
    if ($Project) { $Name = $Project.ToLowerInvariant() }
}
if ($Command -eq 'activity' -and $PiSession -in 'new','review') { throw 'Use an existing Pi session number for activity.' }
if ($Command -in 'stop','archive','unarchive','relocate') {
    if (!$Name -or !$PSBoundParameters.ContainsKey('PiSession') -or $PiSession -eq 'new') {
        throw "Specify a project and session number, e.g. piw $Command demo -PiSession 2."
    }
    if ($Command -ne 'stop' -and $PiSession -eq '1') { throw 'Pi 1 is the default session at /work. Choose a numbered session from Pi 2 onwards.' }
    if ($Command -eq 'relocate' -and !$Directory) { throw 'Specify -Directory with an absolute guest path.' }
}
if ((!$Name -and $Command -in 'shell','code','agents','skills','skills-status','attach','update','mcp','startup','nostartup','sessions','activity') -or
    ($Command -eq 'github' -and !$Project -and $GitHubAction -ne 'login')) {
    $available = @(Get-ChildItem -LiteralPath $Profiles -Filter 'piw-*.box' -File |
        Where-Object { $_.BaseName -cmatch '\Apiw-[a-z][a-z0-9-]{0,35}\z' })
    if ($available.Count -ne 1) { throw "Specify a project for piw $Command. Run piw list." }
    $Name = $available[0].BaseName.Substring(4)
}
if ($Command -eq 'preferences') { Set-PiwPreferences $PSBoundParameters; return }
if ($Command -eq 'explorer') { Set-PiwExplorer $Name; return }
if ($Command -eq 'enable-pi') { & "$Root\install.ps1"; return }
$Sbx = if (!$TerminalInstall -and !$HostOnly -and $Command -notin 'host','resume','quick','help','welcome') { Find-SandboxCli }
$Record = Join-Path $Profiles "piw-$Name.box"
$StartupLink = Join-Path ([Environment]::GetFolderPath('Startup')) "Pi WezTerm - $Name.lnk"

function Set-PiwStartup {
    $shell = New-Object -ComObject WScript.Shell
    $link = $shell.CreateShortcut($StartupLink)
    $link.TargetPath = $WindowsPowerShell
    $link.Arguments = '-NoLogo -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $PSCommandPath + '" open ' + $Name + ' -AtLogon'
    $link.WorkingDirectory = $PSScriptRoot
    $link.Description = 'Reconnect Pi WezTerm to the existing local Docker sandbox'
    $link.Save()
    Write-Host "Reconnect enabled at Windows sign-in. Disable with piw nostartup $Name."
}
function Initialize-PiwBox {
    if (!(Test-PiwHypervisor)) {
        throw 'Windows Hypervisor Platform is disabled. In Administrator PowerShell run Enable-WindowsOptionalFeature -Online -FeatureName HypervisorPlatform -All -NoRestart and restart Windows.'
    }
    if (Test-Path -LiteralPath $Record) { return Get-PiwBox $Name }
    $pending = "$Record.pending"
    if (!(Test-Path -LiteralPath $pending)) {
        $id = "piw-$Name-" + [guid]::NewGuid().ToString('N').Substring(0,12)
        [IO.File]::WriteAllText($pending, $id)
    }
    $id = [IO.File]::ReadAllText($pending)
    if ($id -cnotmatch "^piw-$Name-[0-9a-f]{12}$") { throw 'Invalid pending sandbox name.' }
    $existing = @(Invoke-LocalSandbox ls -q)
    if ($existing -cnotcontains $id) {
        # "create" with no workspace argument is mountless. "run shell" would share the host cwd.
        Invoke-LocalSandbox create --name $id --skills off --static-mcp none shell | Out-Host
    }
    [IO.File]::Move($pending, $Record)
    return $id
}

function Get-PiwShell {
    $file = Join-Path $Root 'shell.json'
    if (!(Test-Path -LiteralPath $file)) { throw 'Rerun install.ps1 to install shell tools.' }
    return Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-Json
}

function Start-PiwWindow([string]$Launch) {
    $class = 'PiWezTerm-tabs'
    $action = if ($AtLogon) { 'restore' } elseif ($Name) { 'project' } elseif ($Launch) { $Launch } else { 'picker' }
    $localDir = if ($HostPath) { $HostPath }
        elseif ($callerDir -match '^[a-z]:[\\/]' -and [IO.Directory]::Exists($callerDir)) { $callerDir }
        elseif ($PWD.ProviderPath -match '^[a-z]:[\\/]') { $PWD.ProviderPath }
        else { $HOME }
    $lock = [Threading.Mutex]::new($false, 'Local\PiWezTerm-Window')
    $held = $false
    try {
        try { $held = $lock.WaitOne(20000) } catch [Threading.AbandonedMutexException] { $held = $true }
        if (!$held) { throw 'The terminal is still starting. Try again.' }
        $inbox = Join-Path $Root 'requests'
        [void][IO.Directory]::CreateDirectory($inbox)
        if (Show-PiwWindow -Class $class) {
            if (!$AtLogon) {
                $request = @{ action=$action; profile=$Name; fresh=[bool]$Fresh; time=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds() }
                if ($action -eq 'host') {
                    $request.dir = $localDir
                    if ($env:PIW_PROMPT -in 'off','on') { $request.prompt = $env:PIW_PROMPT }
                }
                Write-PiwFile "$inbox\$([guid]::NewGuid().ToString('N')).json" ($request | ConvertTo-Json -Compress)
            }
            return
        }
        $terminal = Get-PiwTerminal
        $env:PIW_MODE = 'tabs'
        $env:PIW_WELCOME_TOKEN = [guid]::NewGuid().ToString('N')
        $env:PIW_LAUNCH = $action
        $env:PIW_PROFILE = $Name
        $env:PIW_FRESH = [int]$Fresh.IsPresent
        $env:PIW_LOGON_UNTIL = if ($AtLogon) { [DateTime]::UtcNow.AddSeconds(45).Ticks } else { '0' }
        $env:PIW_LOGON_PROFILES = if ($AtLogon) {
            @(Get-ChildItem -LiteralPath ([Environment]::GetFolderPath('Startup')) -Filter 'Pi WezTerm - *.lnk' -File |
                ForEach-Object { if ($_.BaseName -cmatch '\APi WezTerm - ([a-z][a-z0-9-]{0,35})\z') { $Matches[1] } }) -join ','
        } else { '' }
        $env:PIW_HOST_DIR = if ($action -in 'host','windows') { $localDir } else { $HOME }
        $env:PIW_GUEST_DIR = $null
        $env:PIW_PROJECT_SETUP = $null
        $env:PIW_PWSH = (Get-PiwShell).pwsh
        if (!(Test-Path -LiteralPath $env:PIW_PWSH -PathType Leaf)) { throw 'PowerShell 7 is missing. Rerun install.ps1.' }
        $cfg = Join-Path $PSScriptRoot 'wezterm.lua'
        $arguments = '--config-file "' + $cfg + '" start --always-new-process --class ' + $class
        $child = Start-Process -FilePath $terminal -ArgumentList $arguments -WorkingDirectory $PSScriptRoot -WindowStyle Hidden -PassThru
        for ($i=0; $child -and $i -lt 35; $i++) {
            if (Show-PiwWindow -Class $class -CheckOnly) { break }
            Start-Sleep -Milliseconds 200
        }
    } finally {
        if ($held) { $lock.ReleaseMutex() }
        $lock.Dispose()
    }
}

function Install-GuestShell([string]$Box, [string]$AppDir) {
    $settings = Get-PiwShell
    $names = @('starship','zoxide','fzf')
    $hashes = @($names | ForEach-Object { $settings.$_.digest })
    if ($hashes.Count -ne 3 -or ($hashes -cnotmatch '^[a-f0-9]{64}$')) { throw 'Invalid shell tool hashes. Rerun install.ps1.' }
    $target = '/opt/piw/shell-' + (($hashes | ForEach-Object { $_.Substring(0,16) }) -join '')
    & $Sbx --cloud=false exec --user root $Box test /opt/piw/shell -ef $target
    if ($LASTEXITCODE -eq 0) { return }
    if ($LASTEXITCODE -ne 1) { throw 'Could not inspect guest shell tools.' }
    Invoke-LocalSandbox exec --user root $Box mkdir -p $target
    foreach ($tool in $names) {
        $asset = $settings.$tool
        if ((Get-PiwFileSha256 $asset.archive) -ne $asset.digest) { throw "Damaged $tool package. Rerun install.ps1." }
        Invoke-LocalSandbox cp $asset.archive ($Box + ':' + $target + '/' + $tool + '.tar.gz') | Out-Null
    }
    Invoke-LocalSandbox exec --user root $Box bash "$AppDir/install-shell.sh" $target @hashes
}

function Initialize-PiwGuestFiles([string]$Box, [string]$Mode) {
    # Reattach by name only. Never create an empty replacement on any failure.
    for ($attempt = 0; ; $attempt++) {
        try { Invoke-LocalSandbox run --detach --name $Box | Out-Null; break }
        catch {
            if ($attempt -ge 3 -or [DateTime]::UtcNow.Ticks -ge [long]$env:PIW_LOGON_UNTIL) { throw }
            Write-Host 'Waiting for Docker Sandboxes after sign-in...'
            Start-Sleep -Seconds (3 * ($attempt + 1))
        }
    }
    $files = @('session.sh','mise.sh','instructions.mjs','pi-instructions.md','backup.py','worktrees.py','coordination.py','activity.py','workspace.js','editor.sh','editor.mjs','packages.sh','radius.js','router.js','tintin.mjs','search.js','mcp.mjs','skills.mjs','daily-skills.json','tmux.conf','install-shell.sh','shell.bashrc','starship.toml')
    $dir = Join-Path $Root 'guest'
    # Pi's extension loader prefixes cache filenames with the release directory name.
    $manifest = ($files | ForEach-Object { "$_ " + (Get-PiwFileSha256 (Join-Path $dir $_)) }) -join "`n"
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $hash = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($manifest))).Replace('-', '') }
    finally { $sha.Dispose() }
    $dest = "/opt/piw/app-$hash"
    & $Sbx --cloud=false exec --user root $Box test -f "$dest/.complete"
    if ($LASTEXITCODE -eq 1) {
        Invoke-LocalSandbox exec --user root $Box mkdir -p $dest
        foreach ($file in $files) {
            Invoke-LocalSandbox cp (Join-Path $dir $file) ($Box + ':' + $dest + '/' + $file) | Out-Null
        }
        Invoke-LocalSandbox exec --user root $Box touch "$dest/.complete"
    } elseif ($LASTEXITCODE -ne 0) {
        throw 'Cannot check the guest application files.'
    }
    if ($Mode -in 'setup','shell','update') { Install-GuestShell $Box $dest }
    return $dest
}

function Write-PiwMark([string]$Key, [string]$Value) {
    $data = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($Value))
    [Console]::Write("$([char]27)]1337;SetUserVar=$Key=$data$([char]7)")
}

function Get-PiwWorkspace([string]$Box,[string]$App,[string]$Number,[string]$Mode,[string]$Path) {
    $encoded = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($Path))
    $result = Invoke-LocalSandbox exec --no-progress --user root $Box python3 "$App/worktrees.py" prepare $Number $Mode $encoded |
        ConvertFrom-Json
    if ($result.dir -isnot [string] -or $result.dir -cnotmatch '\A/[^\x00-\x1f\x7f]{0,4095}\z' -or
        $result.mode -cnotin 'task','checkout','shared','review') { throw 'Invalid sandbox workspace response.' }
    if ($result.mode -eq 'task' -and $result.dir -cnotmatch '\A/piw-trees/pi-[1-9][0-9]{0,7}(?:/|\z)') {
        throw 'Invalid task path.'
    }
    return $result
}

function Resolve-PiwSession([string]$Box,[string]$App) {
    # Called under the same per-project mutex as guest staging. The first
    # conversation always uses the original tmux name and history directory.
    if ($PiSession -eq '1') {
        $info = Get-PiwWorkspace $Box $App '1' 'resume' '/work'
        return @{ Id = '1'; Dir = '/work'; Mode = $info.mode }
    }
    $folder = "$Record.sessions"
    if ($PiSession -in 'new','review') {
        [void][IO.Directory]::CreateDirectory($folder)
        $last = 1
        foreach ($file in [IO.Directory]::EnumerateFiles($folder, '*.dir')) {
            $stem = [IO.Path]::GetFileNameWithoutExtension($file)
            if ($stem -cmatch '\A[1-9][0-9]{0,7}\z') { $last = [Math]::Max($last, [int]$stem) }
        }
        if ($last -ge 99999999) { throw 'No free Pi session numbers.' }
        $id = [string]($last + 1)
        $dir = $env:PIW_GUEST_DIR
        if (!$dir -or $dir.Length -gt 4096 -or $dir -cnotmatch '\A/[^\x00-\x1f\x7f]*\z') { $dir = '/work' }
        $mode = if ($PiSession -eq 'review') { 'review' } else { 'auto' }
        $info = Get-PiwWorkspace $Box $App $id $mode $dir
        $dir = $info.dir
        Write-PiwFile "$folder\$id.dir" $dir
        if ($info.dirty) { Write-Host 'Starting at the last commit. Uncommitted files remain in the original checkout.' }
    } else {
        $id = $PiSession
        if ([IO.File]::Exists("$folder\$id.archived")) { throw "Run piw unarchive $Name -PiSession $id to resume this session." }
        $dir = [IO.File]::ReadAllText("$folder\$id.dir")
        if ($dir.Length -gt 4096 -or $dir -cnotmatch '\A/[^\x00-\x1f\x7f]*\z') { throw 'Invalid saved Pi directory.' }
        $info = Get-PiwWorkspace $Box $App $id 'resume' $dir
    }
    return @{ Id = $id; Dir = $dir; Mode = $info.mode }
}

function Enable-PiwMcpService([string]$Box, [string]$GuestDir,
    [ValidateSet('github','brave')][string]$Service) {
    $domain = if ($Service -eq 'github') { 'api.githubcopilot.com:443' } else { 'api.search.brave.com:443' }
    $label = if ($Service -eq 'github') { 'GitHub read-only personal access token' } else { 'Brave Search API key' }
    # Check for a conflicting user definition and prepare the optional server before asking for a token.
    Invoke-LocalSandbox exec --user root $Box bash "$GuestDir/session.sh" mcp-check 1 $Box $Service
    $shared = $Service -eq 'brave' -and [IO.File]::Exists($PiwBraveKeyPath)
    if ($shared) {
        $secure = Unprotect-PiwRadiusKey ([IO.File]::ReadAllText($PiwBraveKeyPath))
    } else {
        $secure = Read-Host "$label for $Name (hidden)" -AsSecureString
    }
    try {
        if (!$secure -or $secure.Length -lt 8) { throw 'No valid credential entered. No secrets were changed.' }
        Invoke-LocalSandbox policy allow network --sandbox $Box $domain
        Set-PiwProxyKey -Box $Box -Secure $secure -Service $Service
    } finally {
        if ($secure) { $secure.Dispose() }
    }
    Invoke-LocalSandbox exec --user root $Box bash "$GuestDir/session.sh" mcp-enable 1 $Box $Service
    if ($shared) { Write-PiwFile "$Record.brave" 'shared' }
}

function Start-PiwGuest([string]$Box, [string]$Mode) {
    $managed = $env:WEZTERM_PANE -and $env:PIW_MODE -eq 'sandbox' -and $Mode -in 'shell','attach'
    if ($managed) {
        Write-PiwMark PIW_PROFILE $Name
        Write-PiwMark PIW_PID $PID
        Write-PiwMark PIW_KIND $Mode
        Write-PiwMark PIW_STATE starting
    }
    # Restored panes can start simultaneously. Serialize only preparation, never the TTY.
    $lock = [Threading.Mutex]::new($false, "Local\PiWezTerm-$Box")
    $held = $false
    try {
        try { $held = $lock.WaitOne(300000) } catch [Threading.AbandonedMutexException] { $held = $true }
        if (!$held) { throw 'Another window is still preparing this sandbox.' }
        $dest = Initialize-PiwGuestFiles $Box $Mode | Select-Object -Last 1
        if ($Mode -in 'setup','update' -and !(Test-Path -LiteralPath "$Record.dotnet")) {
            Invoke-LocalSandbox policy allow network --sandbox $Box 'builds.dotnet.microsoft.com:443,api.nuget.org:443'
            Write-PiwFile "$Record.dotnet" 'configured'
        }
        if ($Mode -eq 'attach') { $conversation = Resolve-PiwSession $Box $dest }
    } finally {
        if ($held) { $lock.ReleaseMutex() }
        $lock.Dispose()
    }
    $flags = @()
    if ($Mode -eq 'attach' -or $Mode -eq 'shell') { $flags = @('-it') }
    $sessionArgs = @()
    if ($Mode -in 'mcp','setup') { $sessionArgs = @('1',$Box) }
    if ($Mode -eq 'mcp') {
        if (!(Test-Path -LiteralPath "$Record.learn")) {
            Invoke-LocalSandbox policy allow network --sandbox $Box 'learn.microsoft.com:443'
            Write-PiwFile "$Record.learn" 'configured'
        }
        if ($GitHub) { Enable-PiwMcpService $Box $dest 'github' }
        if ($Brave) { Enable-PiwMcpService $Box $dest 'brave' }
        Write-Host 'Run /reload in each open Pi conversation to pick up the MCP configuration.'
    }
    if ($Mode -eq 'attach') {
        $sessionArgs = @($conversation.Id)
        $flags += @('--env',('PIW_WORK_MODE=' + $conversation.Mode))
        if ($conversation.Id -ne '1') {
            $flags += @('--env',('PIW_DIR_B64=' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($conversation.Dir))))
        }
        if ($managed) {
            Write-PiwMark PIW_SESSION $conversation.Id
            Write-PiwMark PIW_DIR $conversation.Dir
        }
    }
    if ($managed -and $Mode -eq 'shell') {
        $flags += @('--env','PIW_SHELL_MARKS=1')
        $dir = $env:PIW_GUEST_DIR
        if ($dir -and $dir.Length -le 4096 -and $dir.StartsWith('/') -and $dir -notmatch '[\x00-\x1f\x7f]') {
            $flags += @('--env',('PIW_DIR_B64=' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($dir))))
        }
    }
    # Custom secrets added after "create" may not export their placeholder to later exec sessions.
    Invoke-LocalSandbox exec @flags --user root --env HOME=/root --env TERM=xterm-256color --env "RADIUS_API_KEY=piw-proxy-$Box" $Box bash "$dest/session.sh" $Mode @sessionArgs
    if ($Mode -eq 'setup' -and [IO.File]::Exists($PiwBraveKeyPath) -and ![IO.File]::Exists("$Record.brave")) {
        try { Enable-PiwMcpService $Box $dest 'brave' }
        catch { Write-Warning "Brave was not enabled. Retry with piw mcp $Name -Brave. $($_.Exception.Message)" }
    }
}

if ($Command -eq 'welcome') {
    Write-PiwMark PIW_KIND 'picker'
    Write-Host 'Choose a project or Windows PowerShell with Ctrl+Shift+O.'
    Write-Host 'Press Ctrl+Shift+W to close this tab.'
    if ($env:PIW_WELCOME_TOKEN -cnotmatch '\A[a-f0-9]{32}\z') { [void](Read-Host); return }
    $dismiss = Join-Path $Root "requests\$env:PIW_WELCOME_TOKEN.dismiss"
    while (![IO.File]::Exists($dismiss)) { Start-Sleep -Milliseconds 250 }
    Remove-Item -LiteralPath $dismiss
    return
}
if ($Command -eq 'purge') {
    if (!$Name) { throw 'Specify the project explicitly, e.g. piw purge demo -Preview.' }
    . "$PSScriptRoot\purge.ps1"
    Remove-PiwProject
    return
}
if ($Command -eq 'brave') { Save-PiwBraveKey; return }
if ($Command -eq 'help') {
    Write-Output @'
piw                           Use the preferred start action
piw host [-HostPath PATH]     Open PowerShell here or in a Windows drive folder
piw resume                    Resume Windows tabs only
piw doctor -HostOnly          Check the terminal without Docker
piw enable-pi                 Add Pi support to a terminal-only install
piw explorer enable|disable   Add or remove Open in Pi WezTerm
piw preferences               Show persistent settings
piw preferences -Start picker|windows|host|all   Set the startup action
piw preferences -Recent on|off -Prompt default|on|off -FontSize 19 -Opacity 95 -Padding 6
piw preferences -TabsKey b -FoldersKey f -LayoutsKey l   Ctrl+Alt letters (b,f,g,j,k,l,u,y)
piw login                     Sign in to Docker
piw setup [name]              Choose a project, or create NAME with shared keys
piw setup NAME -PrivateKey    Use a separate key when creating a project
piw setup NAME -NoOpen        Prepare a project without launching a window
piw open [name]               Open the project picker or focus NAME in a tab
piw pick                      Choose a project by number or enter a new project name
piw fresh NAME                Start at Pi 1 after closing this project's tabs
piw quick                     Toggle the managed terminal (Ctrl+Alt+T)
piw list                      Show saved profiles and sandbox names
piw backup NAME               Copy /work, managed worktrees and Pi histories to Windows
piw restore NAME -BackupFile PATH    Restore into a fresh project
piw rollback NAME             Return to the previous staged Pi core
piw sessions [name]           Show Pi sessions, folders, modes and claims
piw activity [name] [-PiSession N]    Show recent skill reads, tool calls and Tintin workers
piw attach NAME -PiSession new     New writer, isolated in a Git checkout
piw attach NAME -PiSession review  Inspect the shared checkout
piw stop NAME -PiSession N    Confirm stopping Pi N. Saved history is retained
piw archive NAME -PiSession N Hide a stopped session. Use unarchive to restore it
piw relocate NAME -PiSession N -Directory PATH      Point a stopped session at an available checkout
piw github login              Sign in to GitHub CLI on Windows
piw github status [name]      Check the project's GitHub binding
piw github connect [name]     Link this sandbox to the active Windows GitHub account
piw github disconnect [name]  Remove this sandbox's GitHub binding
piw purge NAME [-Preview]     Show what will be removed. Omit -Preview to confirm
piw brave                     Test and save a shared Brave Search key
piw shell [name]              Root shell in the guest workspace
piw key                       Save or rotate the shared Radius key for Pi projects
piw key NAME                  Give just this project a private Radius key
piw key NAME -UseShared       Switch this project back to the saved key
piw key -UseShared            Retry applying the saved key to linked projects
piw mcp [name]                Add missing MCP presets and check the guest connections
piw mcp [name] -GitHub        Enable read-only GitHub MCP with a hidden token prompt
piw mcp [name] -Brave         Link saved Brave key or enter a project key
piw code [name]               Open /work in VS Code (Ctrl+Alt+E opens the focused pane's directory)
piw agents [name]             Install or repair Tintin for all Pi tabs in this sandbox
piw skills [name]             Refresh Trakflow Daily Skills for all sessions in a sandbox
piw skills-status [name]      Show revision, available updates, integrity and last successful refresh
piw update [name]             Update Pi, extensions and catalogs while Pi is idle
piw upgrade                   Update sbx, WezTerm and the shell tools
piw version                   Show the installed Pi WezTerm release
piw doctor [name]             Check host prerequisites and guest if configured
piw startup|nostartup [name]  Enable or disable reconnect at Windows sign-in
'@
    return
}
if ($Command -eq 'list') {
    Get-ChildItem -LiteralPath $Profiles -File | ForEach-Object {
        if ($_.Name -cmatch '\Apiw-([a-z][a-z0-9-]{0,35})\.box(?:\.pending)?\z') {
            $project = $Matches[1]
            $suffix = if (![IO.File]::Exists("$Profiles\piw-$project.box.ready")) { '  (finish setup)' } else { '' }
            "$project  $([IO.File]::ReadAllText($_.FullName))$suffix"
        }
    }
    return
}
if ($Command -eq 'pick') {
    $names = @(Get-ChildItem -LiteralPath $Profiles -File -ErrorAction SilentlyContinue |
        ForEach-Object { if ($_.Name -cmatch '\Apiw-([a-z][a-z0-9-]{0,35})\.box(?:\.pending)?\z') { $Matches[1] } } |
        Sort-Object -Unique)
    for ($i = 0; $i -lt $names.Count; $i++) { Write-Host ("  {0,2}  {1}" -f ($i+1),$names[$i]) }
    $picked = (Read-Host 'Choose a number or type a project name to open or create it (Enter cancels)').Trim().ToLowerInvariant()
    if (!$picked) { return }
    if ($picked -match '\A[0-9]+\z') {
        if ([long]$picked -lt 1 -or [long]$picked -gt $names.Count) { throw 'Unknown project number.' }
        $picked = $names[[int]$picked - 1]
    }
    if ($picked -cnotmatch '\A[a-z][a-z0-9-]{0,35}\z') { throw 'Use a letter followed by up to 35 letters, numbers or hyphens.' }
    & $PSCommandPath setup $picked
    return
}
if ($Command -eq 'upgrade') { & "$Root\install.ps1" -Upgrade -TerminalOnly:$TerminalInstall; return }
if ($Command -eq 'resume') { Start-PiwWindow 'windows'; return }
if ($Command -eq 'host') { Start-PiwWindow 'host'; return }
if ($Command -eq 'quick') {
    if (Show-PiwWindow -Class 'PiWezTerm-tabs' -Toggle) { return }
}
if ($Command -eq 'quick' -or !$PSBoundParameters.ContainsKey('Command')) {
    $destination = (Get-PiwPreferences).Start
    if ($destination -notin 'host','windows','all','picker') { $destination = 'picker' }
    Start-PiwWindow $destination
    return
}
if (!$Name -and $Command -in 'open','setup') {
    if ($PrivateKey) { throw 'Use piw setup NAME -PrivateKey.' }
    Start-PiwWindow
    return
}
if ($Command -eq 'doctor') {
    Get-PiwVersion
    $terminal = Get-PiwTerminal
    Get-PiwToolVersion $terminal
    if (!(Test-PiwBindings $terminal "$PSScriptRoot\wezterm.lua" -HostOnly:($TerminalInstall -or $HostOnly))) { throw 'WezTerm shortcut checks failed. Rerun the installer.' }
    $shell = Get-PiwShell
    foreach ($tool in $shell.pwsh,$shell.git,$shell.starship.exe,$shell.zoxide.exe,$shell.fzf.exe) { Get-PiwToolVersion $tool }
    if ($HostOnly -or ($TerminalInstall -and !$Name)) {
        if ($Name) { throw 'Use piw doctor -HostOnly without a project name.' }
        Write-Output 'Windows terminal ready. No sandbox checks requested.'
        return
    }
}
if ($TerminalInstall) { throw 'Terminal-only installation. Run piw enable-pi to add sandbox support.' }
if ($Command -eq 'github' -and $GitHubAction -eq 'login') {
    . "$PSScriptRoot\github.ps1"
    Connect-PiwGitHubAccount
    return
}
if (!$Sbx -and $Command -ne 'code') { throw 'Missing Docker Sandboxes. Rerun install.ps1.' }
if ($Command -eq 'login') { Invoke-LocalSandbox login; return }
if ($Command -eq 'key') {
    if ($PSBoundParameters.ContainsKey('Name')) {
        if ($UseShared) { Set-PiwRadiusKey -Mode Link -Project $Name }
        else { Set-PiwRadiusKey -Mode Private -Project $Name }
    } elseif ($UseShared) { Set-PiwRadiusKey -Mode Sync }
    else { Set-PiwRadiusKey -Mode Rotate }
    return
}
if ($Command -eq 'doctor') {
    Invoke-LocalSandbox version
    $ready = Test-PiwHypervisor
    if (!$ready) { Write-Warning 'Windows Hypervisor Platform is disabled. Run install.ps1 -Plan for instructions.' }
    $boxes = @(& $Sbx --cloud=false --no-input ls -q)
    if ($LASTEXITCODE -ne 0) { throw 'Cannot list local sandboxes. Check piw login and Docker Sandboxes availability.' }
    if (!$ready) { throw 'The Windows hypervisor feature is required.' }
    if (!$Name) { Write-Output "Host ready. Use piw to pick a project or piw doctor NAME to check it."; return }
    if (!(Test-Path -LiteralPath $Record)) { throw "Project $Name is missing or incomplete. Check piw list." }
    $box = Get-PiwBox $Name
    if ($boxes -cnotcontains $box) { throw "Missing sandbox $box. No replacement created." }
    Write-Output "Local sandbox $box. Reconnect at sign-in: $(Test-Path -LiteralPath $StartupLink)"
    if (Test-Path -LiteralPath "$Record.key-set") {
        $shared = [IO.File]::ReadAllText("$Record.key-set") -ceq 'shared'
        if ($shared) { Write-Output 'Radius key: shared across linked Pi projects.' }
        else { Write-Output 'Radius key: project only.' }
    }
    Invoke-LocalSandbox exec --user root --env "RADIUS_API_KEY=piw-proxy-$box" $box bash /opt/piw/check.sh doctor
    return
}

function Assert-PiwKeyMode {
    if ($PrivateKey -and [IO.File]::Exists("$Record.key-set") -and
        [IO.File]::ReadAllText("$Record.key-set").Trim() -cne 'private') {
        throw "Project $Name already uses a shared key. Run piw key $Name to give it a private key."
    }
}

function Wait-PiwSetup {
    # A second tab can be opened while the first is downloading Node or Pi.
    # Wait before allocating any conversation ID or starting a second install.
    if ([IO.File]::Exists("$Record.ready")) { Assert-PiwKeyMode; return }
    $gate = [Threading.Mutex]::new($false,"Local\PiWezTerm-Setup-$Name")
    $held = $false
    try {
        try {
            $held = $gate.WaitOne(0)
            if (!$held) {
                Write-Host "Waiting for $Name setup to finish in the first tab..."
                $held = $gate.WaitOne()
            }
        } catch [Threading.AbandonedMutexException] { $held = $true }
        Assert-PiwKeyMode
        if ([IO.File]::Exists("$Record.ready")) { return }
        if ($Command -ne 'setup') { throw "Project $Name is not ready. Run piw setup $Name to finish setup." }
        # Persist the choice before any external call or prompt can fail.
        if ($PrivateKey) { Write-PiwFile "$Record.private-requested" 'private' }
        $box = Initialize-PiwBox
        if (!(Test-Path -LiteralPath "$Record.network")) {
            Invoke-LocalSandbox policy allow network --sandbox $box 'radius.pi.dev,pi.dev,registry.npmjs.org,learn.microsoft.com:443'
            Write-PiwFile "$Record.learn" 'configured'
            Write-PiwFile "$Record.network" 'configured'
        }
        if (!(Test-Path -LiteralPath "$Record.key-set")) {
            if ([IO.File]::Exists("$Record.private-requested")) { Set-PiwRadiusKey -Mode Private -Project $Name }
            else { Set-PiwRadiusKey -Mode Setup -Project $Name }
        }
        if ([IO.File]::Exists("$Record.private-requested")) {
            if ([IO.File]::ReadAllText("$Record.key-set").Trim() -cne 'private') {
                throw "Private key required. Run piw key $Name and retry setup."
            }
            [IO.File]::Delete("$Record.private-requested")
        }
        Start-PiwGuest $box 'setup'
        Write-Host "Checking Pi and the Radius model catalog for $Name..."
        Invoke-LocalSandbox exec --user root --env "RADIUS_API_KEY=piw-proxy-$box" $box bash /opt/piw/check.sh doctor
        Set-PiwStartup
        Write-PiwFile "$Record.ready" 'ready'
    } finally {
        if ($held) { $gate.ReleaseMutex() }
        $gate.Dispose()
    }
}

try {
    $inline = !$NoOpen -and $Command -eq 'setup' -and $env:WEZTERM_PANE -and $env:PIW_PROJECT_SETUP -eq '1'
    if ($inline) {
        $env:PIW_PROJECT_SETUP = $null
        Write-PiwMark PIW_KIND 'setup'
        Write-Host "Setting up the $Name sandbox. The first install can take a few minutes."
    }
    if ($Command -in 'setup','attach','shell','open','agents','skills','skills-status','code','sessions','activity','stop','archive','unarchive','relocate','github','rollback','backup','restore') { Wait-PiwSetup }
    $box = Get-PiwBox $Name
    switch ($Command) {
        { $_ -in 'backup','restore' } {
            . "$PSScriptRoot\backup.ps1"
            $guard = [Threading.Mutex]::new($false,"Local\PiWezTerm-$box")
            $held = $false
            try {
                try { $held = $guard.WaitOne(30000) } catch [Threading.AbandonedMutexException] { $held=$true }
                if (!$held -or (Get-PiwBox $Name) -cne $box) { throw 'Backup target is busy or changed.' }
                $app = Initialize-PiwGuestFiles $box $Command | Select-Object -Last 1
                Invoke-PiwBackup $box $app
            } finally {
                if ($held) { $guard.ReleaseMutex() }
                $guard.Dispose()
            }
        }
        'github' {
            . "$PSScriptRoot\github.ps1"
            Invoke-PiwGitHub $box $GitHubAction
        }
        { $_ -in 'sessions','activity','stop','archive','unarchive','relocate' } {
            . "$PSScriptRoot\sessions.ps1"
            Invoke-PiwSessionCommand $box
        }
        'setup' {
            if ($NoOpen) { return }
            if ($inline) { Start-PiwGuest $box 'attach' } else { Start-PiwWindow }
        }
        'code' {
            if (!$Sbx) { throw 'Missing Docker Sandboxes. Rerun install.ps1.' }
            if ($EditorBox -and $box -cne $EditorBox) { throw 'The sandbox changed. Reopen the project with Ctrl+Shift+O.' }
            . "$PSScriptRoot\editor.ps1"
            Open-PiwEditor $box $EditorDirHex $EditorFileHex $EditorPosition
        }
        'open'       { Start-PiwWindow }
        'startup'    { Set-PiwStartup }
        'nostartup'  { if (Test-Path -LiteralPath $StartupLink) { Remove-Item -LiteralPath $StartupLink } }
        default      { Start-PiwGuest $box $Command }
    }
} catch {
    if ($EditorBox) {
        # The keyboard shortcut has no console to display launcher errors.
        $hint = if ($EditorFileHex) { 'Check the path relative to the Pi session, or Ctrl+click an absolute sandbox path.' }
                else { "Retry with piw code $Name in Windows PowerShell." }
        $message = "Could not open $Name in VS Code.`n`n$($_.Exception.Message)`n`n$hint"
        [void](New-Object -ComObject WScript.Shell).Popup($message,30,'Pi WezTerm',48)
    }
    if ($Command -eq 'attach') {
        # A purged project's PTY goes away while the launcher is waiting
        # on sbx. A dead client must not pin a stale, unsaveable tab open.
        if ($box -and ([IO.File]::Exists("$Profiles\$box.purging") -or ![IO.File]::Exists($Record) -or
            [IO.File]::ReadAllText($Record) -cne $box)) { return }
        Write-Host $_.Exception.Message -ForegroundColor Red
        Write-Host "Check piw doctor $Name. Reconnect with piw open $Name."
        [void](Read-Host 'Press Enter to close')
    }
    throw
}
