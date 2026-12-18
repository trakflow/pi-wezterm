# Windows OpenSSH starts a fresh, non-TTY sbx exec for each connection.
# No project directory is mounted or copied to the host.
function Add-PiwSshInclude([string]$Path, [string]$Folder) {
    $pattern = $Folder.Replace('\','/') + '/piw-*.box.ssh-config'
    $line = 'Include "' + $pattern + '"'
    $current = ''
    if ([IO.File]::Exists($Path)) {
        if ((Get-Item -LiteralPath $Path -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw "Your SSH config is a link. Add this line at the top of its target, then retry. $line"
        }
        $current = [IO.File]::ReadAllText($Path, [Text.UTF8Encoding]::new($false,$true))
        if ($current.StartsWith($line + [char]10) -or $current.StartsWith($line + [Environment]::NewLine)) { return }
    }
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Path))
    Write-PiwFile $Path ($line + [Environment]::NewLine + $current)
}

function Set-PiwEditorHost([string]$Box,[string]$PublicHost,[string]$ProfilePath,[string]$Program) {
    # Only the single public key from the guest may cross into the SSH configuration.
    if ($Box -cnotmatch '\Apiw-[a-z][a-z0-9-]{0,35}-[0-9a-f]{12}\z' -or
        $PublicHost -cnotmatch '\Assh-ed25519 AAAA[A-Za-z0-9+/]{64}\z') { throw 'Invalid sandbox name or host key.' }
    $known = "$ProfilePath.known_hosts".Replace('\','/')
    $id = "$ProfilePath.ed25519".Replace('\','/')
    $bin = $Program.Replace('\','/')
    $entry = "$Box $PublicHost"
    if ([IO.File]::Exists($known)) {
        if ([IO.File]::ReadAllText($known).TrimEnd() -cne $entry) {
            throw "The SSH host key for $Box has changed. Verify the sandbox before replacing $known."
        }
    } else { Write-PiwFile $known ($entry + [char]10) }
    $config = @"
Host $Box
    HostName $Box
    User root
    BatchMode yes
    IdentitiesOnly yes
    IdentityFile "$id"
    UserKnownHostsFile "$known"
    StrictHostKeyChecking yes
    ForwardAgent no
    ProxyCommand "$bin" --cloud=false exec --no-progress -i --user root $Box bash /opt/piw/editor/connect.sh connect
"@
    Write-PiwFile "$ProfilePath.ssh-config" ($config + [char]10)
}

function ConvertFrom-PiwPathHex([string]$Hex) {
    if ($Hex -cnotmatch '\A(?:[a-fA-F0-9]{2}){1,4096}\z') { throw 'Invalid editor path encoding.' }
    $bytes = [byte[]]::new($Hex.Length / 2)
    for ($i=0; $i -lt $bytes.Length; $i++) { $bytes[$i] = [Convert]::ToByte($Hex.Substring($i*2,2),16) }
    [Text.UTF8Encoding]::new($false,$true).GetString($bytes)
}

function Resolve-PiwLocalTarget([string]$Hex,[switch]$FileTarget) {
    $raw = ConvertFrom-PiwPathHex $Hex
    if ($raw -notmatch '\A[a-z]:[\\/][^\x00-\x1f\x7f:"<>|*?]*\z') { throw 'Expected a local Windows drive path.' }
    $target = [IO.Path]::GetFullPath($raw)
    if ($FileTarget -and ![IO.File]::Exists($target)) { throw 'File unavailable. Check the path relative to your PowerShell folder.' }
    if (!$FileTarget -and ![IO.Directory]::Exists($target)) { throw 'PowerShell directory unavailable.' }
    return $target
}

function Get-PiwLocalArguments([string]$Target,[switch]$FileTarget,[string]$Position) {
    if (!$FileTarget) { return "--folder-uri=$([Uri]::new($Target).AbsoluteUri)" }
    if ($Position) { '--goto'; $Target += ":$Position" }
    '"' + $Target + '"'
}

function Get-PiwEditorUri([string]$Box, [string]$DirHex) {
    $dir = '/work'
    if ($DirHex) {
        $dir = ConvertFrom-PiwPathHex $DirHex
    }
    if ($dir -cnotmatch '\A/[^\x00-\x1f\x7f]*\z' -or $dir -match '/\.{1,2}(/|$)' -or $dir.StartsWith('//')) {
        throw 'Expected an absolute sandbox directory.'
    }
    $path = [Uri]::EscapeDataString($dir).Replace('%2F','/')
    return "vscode-remote://ssh-remote+$Box$path"
}

function Get-PiwCodeArguments([string]$Folder, [string]$File, [string]$Position) {
    # Chromium on Windows may drop standalone URI arguments. Keep each
    # encoded URI attached to its switch, as the VS Code CLI does.
    '--new-window'
    "--folder-uri=$Folder"
    if ($File) {
        if ($Position) { '--goto'; $File += ":$Position" }
        "--file-uri=$File"
    }
}

function Get-PiwCodeExecutable([string]$CommandPath) {
    [IO.Path]::GetFullPath((Join-Path (Split-Path -Parent $CommandPath) '..\Code.exe'))
}

function Grant-PiwEditorForeground {
    # A guest CLI request reaches an already-running Code process over SSH.
    # It cannot inherit the Windows foreground right from the terminal.
    # Pass that right only to this session's installed VS Code. Code still
    # chooses the window from the remote CLI socket, never from a title.
    try {
        $command = Get-Command code.cmd -CommandType Application -ErrorAction Stop | Select-Object -First 1
        $exe = Get-PiwCodeExecutable $command.Source
        $session = [Diagnostics.Process]::GetCurrentProcess().SessionId
        $main = @(Get-Process -Name Code -ErrorAction SilentlyContinue | Where-Object {
            $_.SessionId -eq $session -and $_.MainWindowHandle -ne [IntPtr]::Zero -and $_.Path -eq $exe
        })
        if ($main.Count -ne 1) { return }
        if (!('PiWezTerm.PiwEditorFocus' -as [type])) {
            Add-Type -Name PiwEditorFocus -Namespace PiWezTerm -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("user32.dll")]
public static extern bool AllowSetForegroundWindow(int processId);
'@
        }
        $allowed = [PiWezTerm.PiwEditorFocus]::AllowSetForegroundWindow($main[0].Id)
        Write-Verbose "VS Code foreground permission: $allowed"
    } catch {
        # Focus is best effort. A failed grant must never open another window.
        Write-Verbose 'VS Code foreground permission unavailable.'
    }
}

function Open-PiwEditor([string]$Box, [string]$DirHex, [string]$FileHex, [string]$Position) {
    $uri = Get-PiwEditorUri $Box $DirHex
    $request = @($uri)
    $file = $null
    if ($FileHex) {
        $file = Get-PiwEditorUri $Box $FileHex
        $request += $file
        if ($Position) { $request += $Position }
    }
    $app = Initialize-PiwGuestFiles $Box 'code'
    if ($EditorBox) { Grant-PiwEditorForeground }
    $target = @(Invoke-LocalSandbox exec --no-progress --user root $Box bash "$app/session.sh" editor 1 @request)
    if ($target.Count -ne 1) { throw 'Unexpected response from the sandbox editor.' }
    switch -CaseSensitive ($target[0]) {
        'missing' { throw 'This directory is unavailable. Change to an existing directory and try again.' }
        'missing-file' { throw 'That file does not exist in this sandbox. Relative links use the Pi session directory.' }
        'reused'  { Write-Host "Opened in the existing $Name window."; return }
        'new'     { break }
        default   { throw 'Could not determine whether the sandbox editor is connected.' }
    }
    $code = Get-Command code.cmd -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (!$code) { throw 'Install Microsoft VS Code for Windows with Add to PATH enabled, then reopen PowerShell.' }
    $ssh = "$env:WINDIR\System32\OpenSSH\ssh.exe"
    $keygen = "$env:WINDIR\System32\OpenSSH\ssh-keygen.exe"
    if (![IO.File]::Exists($ssh) -or ![IO.File]::Exists($keygen)) { throw 'Install the Windows OpenSSH Client optional feature first.' }
    $ext = 'ms-vscode-remote.remote-ssh'
    $extensions = @(& $code.Source --list-extensions)
    if ($LASTEXITCODE) { throw 'Cannot check installed VS Code extensions.' }
    if ($extensions -notcontains $ext) {
        & $code.Source --install-extension $ext
        if ($LASTEXITCODE) { throw 'Could not install Microsoft Remote - SSH in VS Code.' }
    }
    $key = "$Record.ed25519"
    if (![IO.File]::Exists($key)) {
        $arguments = '-q -t ed25519 -N "" -C ' + $Box + ' -f "' + $key + '"'
        $p = Start-Process -WindowStyle Hidden -FilePath $keygen -ArgumentList $arguments -PassThru -Wait
        if ($p.ExitCode) { throw 'Could not create a project-specific editor key.' }
    }
    $public = & $keygen -y -P '""' -f $key
    if ($LASTEXITCODE -or $public -cnotmatch '\Assh-ed25519 (AAAA[A-Za-z0-9+/]{64})(?: .*)?\z') { throw 'Invalid project editor key.' }
    $clientKey = $Matches[1]
    Write-Host "Preparing live access to $Name. First use installs the guest SSH tools."
    $result = @(Invoke-LocalSandbox exec --no-progress --user root $Box bash "$app/editor.sh" setup $clientKey)
    if ($result.Count -ne 1) { throw 'Unexpected response from guest editor setup.' }
    Set-PiwEditorHost $Box $result[0] $Record $Sbx
    Add-PiwSshInclude "$HOME\.ssh\config" $Profiles
    # Fail closed if an existing SSH configuration redirects this alias.
    $actual = @(& $ssh -G $Box)
    $expected = (Get-Content -LiteralPath "$Record.ssh-config" | Where-Object { $_ -match '^\s*ProxyCommand ' }).Trim()
    if ($LASTEXITCODE -or $actual -notcontains $expected -or $actual -notcontains "hostname $Box") {
        throw 'Windows OpenSSH did not load the expected local sandbox proxy. Check your SSH config.'
    }
    & $ssh -T -o ConnectTimeout=15 $Box 'true'
    if ($LASTEXITCODE) { throw "Could not connect to $Box over the local sandbox connection." }
    Write-Host "Opening $Name. Choose Linux if VS Code asks for the remote platform."
    Write-Host 'Review any workspace trust prompt in VS Code. The first server download can take several minutes.'
    # Avoid cmd.exe expanding percent-escapes in the URI. Never pass a global
    # --reuse-window here, as it can replace an unrelated Windows project.
    $exe = Get-PiwCodeExecutable $code.Source
    if (![IO.File]::Exists($exe)) { throw 'Cannot locate Code.exe beside the VS Code launcher.' }
    Start-Process -FilePath $exe -ArgumentList @(Get-PiwCodeArguments $uri $file $Position)
}
