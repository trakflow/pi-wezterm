#Requires -Version 5.1
$ErrorActionPreference = 'Stop'
$source = Split-Path -Parent $PSScriptRoot
. "$source\app\windows.ps1"
function Test-PiwToolVersion {
    $file = Join-Path ([IO.Path]::GetTempPath()) ('piw version ' + [guid]::NewGuid().ToString('N') + '.cmd')
    try {
        $body = @('@echo off', 'echo example 1.2.3', 'for /L %%n in (1,1,500) do echo extra line %%n')
        Set-Content -LiteralPath $file -Encoding Ascii -Value ($body + 'exit /b 0')
        $version = @(Get-PiwToolVersion $file)
        if ($version.Count -ne 1 -or $version[0] -cne 'example 1.2.3') { throw 'Expected only the version line.' }
        Set-Content -LiteralPath $file -Encoding Ascii -Value ($body + 'exit /b 17')
        try { Get-PiwToolVersion $file; throw 'Accepted a failed tool.' }
        catch { if ($_.Exception.Message -notmatch 'exit 17\)') { throw } }
        Set-Content -LiteralPath $file -Encoding Ascii -Value '@exit /b 0'
        try { Get-PiwToolVersion $file; throw 'Accepted empty output.' }
        catch { if ($_.Exception.Message -notmatch 'Version check failed') { throw } }
    } finally { Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue }
}
Test-PiwToolVersion
Write-Output 'OK native tool version checks wait for exit and reject errors and empty output'
$cli = Find-SandboxCli
if (!$cli) { throw 'Install Docker Sandboxes first.' }
$terminal = Get-PiwTerminal
if (!(Test-PiwBindings $terminal "$source\app\wezterm.lua")) { throw 'Invalid WezTerm shortcuts.' }
$testBindings = @(& $terminal --config-file "$PSScriptRoot\terminal.lua" show-keys --lua)
if ($LASTEXITCODE -or !($testBindings -match 'piw-tests-passed')) { throw 'Terminal behavior tests failed.' }
Write-Output 'OK project picker, independent Pi tabs, resume, paste, rename, progress, model status, alerts and close'
$oldMode = $env:PIW_MODE
try {
    $env:PIW_MODE = 'host'
    $keys = @(& $terminal --config-file "$source\app\wezterm.lua" show-keys --lua)
    if ($LASTEXITCODE -or ($keys -cmatch "key = 'S'" -match "mods = 'CTRL'" -match 'EmitEvent') -or
        !($keys -cmatch "key = 'v'" -match "mods = '(CTRL\|ALT|ALT\|CTRL)'" -match 'EmitEvent')) {
        throw 'Expected guarded host paste and no guest shell shortcut.'
    }
    if (!(Test-PiwBindings $terminal "$source\app\wezterm.lua")) { throw 'Installer failed from a host window.' }
} finally { $env:PIW_MODE = $oldMode }
$fonts = & $terminal --config-file "$source\app\wezterm.lua" ls-fonts --text 'Pi'
if ($LASTEXITCODE -or !($fonts -match 'JetBrains Mono')) { throw 'Font check failed.' }
foreach ($file in (Get-ChildItem "$source\app","$source\install.ps1" -File -Filter '*.ps1')) {
    $errors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($file.FullName,[ref]$null,[ref]$errors)
    if ($errors) { throw $errors[0] }
}
Write-Output 'OK native WezTerm, fonts, keyboard and PowerShell syntax'
function Test-PiwSetupEncoding {
    # Exercise the same native UTF-8 bytes that sbx emits for the middle dot,
    # checkmark, em dash and ellipsis, including PowerShell 5.1's OEM default.
    $original = [Console]::OutputEncoding
    $Sbx = 'Write-PiwNativeFixture'
    function Write-PiwNativeFixture {
        $body = '$b=[byte[]](194,183,32,226,156,147,32,226,128,148,32,226,128,166); [Console]::OpenStandardOutput().Write($b,0,$b.Length)'
        & $WindowsPowerShell -NoProfile -EncodedCommand ([Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($body)))
    }
    try {
        [Console]::OutputEncoding = [Text.Encoding]::GetEncoding(437)
        $decoded = (Invoke-LocalSandbox create | Out-String).Trim()
        $expected = ([char[]](183,10003,8212,8230)) -join ' '
        if ($decoded -cne $expected -or [Console]::OutputEncoding.CodePage -ne 437) {
            throw 'Piped UTF-8 output was corrupted or the host code page was not restored.'
        }
    } finally { [Console]::OutputEncoding = $original }
    Write-Output 'OK UTF-8 sandbox setup output and restoration of the original console encoding'
}
Test-PiwSetupEncoding
$shellConfig = Get-Content -LiteralPath "$Root\shell.json" -Encoding UTF8 -Raw | ConvertFrom-Json
& $shellConfig.pwsh -NoLogo -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\host.ps1"
if ($LASTEXITCODE) { throw 'PowerShell 7 host tests failed.' }
& $shellConfig.pwsh -NoLogo -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\host.ps1" -PromptOff
if ($LASTEXITCODE) { throw 'PowerShell prompt opt-out failed.' }
$original = $env:LOCALAPPDATA
$work = Join-Path ([IO.Path]::GetTempPath()) ("piw test " + [guid]::NewGuid().ToString('N'))
$env:LOCALAPPDATA = $work
try {
    $rootDir = "$work\PiWezTerm"
    New-Item -Path "$rootDir\profiles" -ItemType Directory -Force | Out-Null
    . "$source\app\editor.ps1"
    $cfg = "$work\ssh\config"
    $profilePath = "$rootDir\profiles\piw-editor.box"
    $alias = 'piw-editor-123456789abc'
    $baseUri = "vscode-remote://ssh-remote+$alias"
    if ((Get-PiwEditorUri $alias) -cne "$baseUri/work" -or
        (Get-PiwEditorUri $alias '2f776f726b2f6120622f23cf802526') -cne "$baseUri/work/a%20b/%23%CF%80%25%26" -or
        (Get-PiwEditorUri $alias '2f776f726b2d726566756e6473') -cne "$baseUri/work-refunds") { throw 'Guest URI encoding failed.' }
    foreach ($bad in '0','2f00','2fff','2f2f61','612f62','2f2e2e2f78','2f0d') {
        $rejected = $false
        try { Get-PiwEditorUri $alias $bad } catch { $rejected = $true }
        if (!$rejected) { throw "Accepted bad editor path $bad" }
    }
    Write-Output 'OK editor URI encoding, worktrees, root default and path rejection'
    $fileUri = "$baseUri/work/a%20b.ts"
    if (((Get-PiwCodeArguments "$baseUri/work" $fileUri '42:7') -join ' ') -cne
         "--new-window --folder-uri=$baseUri/work --goto --file-uri=${fileUri}:42:7" -or
        ((Get-PiwCodeArguments "$baseUri/work") -join ' ') -cne "--new-window --folder-uri=$baseUri/work") {
        throw 'Expected URI flags joined for the Windows VS Code executable.'
    }
    Write-Output 'OK new VS Code window opens the project folder and file at line and column'
    & {
        $calls = [Collections.Generic.List[string]]::new()
        function Initialize-PiwGuestFiles { '/opt/piw/app-test' }
        function Grant-PiwEditorForeground { $calls.Add('focus') }
        function Invoke-LocalSandbox {
            $calls.Add('open')
            if ($args[-1] -ne '42:7') { throw 'Lost editor position.' }
            'reused'
        }
        function Start-Process { throw 'A connected editor must not launch another window.' }
        $EditorBox = $alias
        Open-PiwEditor $alias '2f776f726b' '2f776f726b2f782e7473' '42:7'
        $EditorBox = $null
        Open-PiwEditor $alias '2f776f726b' '2f776f726b2f782e7473' '42:7'
        if (($calls -join ',') -cne 'focus,open,open') { throw 'Unexpected foreground handoff.' }
    }
    Write-Output 'OK terminal click requests focus before remote reuse and a direct CLI request skips the handoff'
    $pub = 'ssh-ed25519 AAAA' + ('A' * 64)
    $program = 'C:\Program Files\DockerSandboxes\sbx.exe'
    Set-PiwEditorHost $alias $pub $profilePath $program
    $oldConfig = "Host unrelated`n    User custom`n"
    [void][IO.Directory]::CreateDirectory("$work\ssh")
    Write-PiwFile $cfg $oldConfig
    Add-PiwSshInclude $cfg "$rootDir\profiles"
    Add-PiwSshInclude $cfg "$rootDir\profiles"
    $combined = [IO.File]::ReadAllText($cfg)
    if (!$combined.EndsWith($oldConfig) -or ([regex]::Matches($combined, 'Include ')).Count -ne 1) {
        throw 'SSH config was overwritten or duplicated.'
    }
    foreach ($invalid in @($pub.Replace('A','B'), "$pub`nHost unwanted")) {
        $rejected = $false
        try { Set-PiwEditorHost $alias $invalid $profilePath $program } catch { $rejected = $true }
        if (!$rejected) { throw 'Invalid SSH host key accepted.' }
    }
    $changed = $pub.Substring(0,$pub.Length-1) + 'B'
    try { Set-PiwEditorHost $alias $changed $profilePath $program; throw 'Host key changed silently.' }
    catch { if ($_.Exception.Message -notmatch 'host key for .* has changed') { throw } }
    if ([IO.File]::ReadAllText("$profilePath.known_hosts").Trim() -cne "$alias $pub") { throw 'Lost original host key.' }
    if (Test-Path -LiteralPath "$env:WINDIR\System32\OpenSSH\ssh.exe") {
        $sshArgs = @(& "$env:WINDIR\System32\OpenSSH\ssh.exe" -F $cfg -G $alias)
        if ($LASTEXITCODE -or $sshArgs -notcontains 'user root' -or
            !($sshArgs -like "proxycommand *sbx.exe*--cloud=false exec --no-progress -i --user root $alias bash /opt/piw/editor/connect.sh connect") -or
            !($sshArgs -match '^stricthostkeychecking (true|yes)$')) { throw 'OpenSSH did not resolve the sandbox configuration.' }
    }
    Write-Output 'OK SSH proxy with spaces, include idempotency, unrelated config and pinned host key'
    $example = Join-Path $work 'SHA [test].bin'
    [IO.File]::WriteAllBytes($example, [byte[]](97,98,99))
    if ((Get-PiwFileSha256 $example) -cne 'BA7816BF8F01CFEA414140DE5DAE2223B00361A396177A9CB410FF61F20015AD') {
        throw 'SHA-256 failed for the literal test path.'
    }
    [IO.File]::Delete($example)
    Write-Output 'OK SHA-256 in Windows PowerShell with a literal path'
    Copy-Item -LiteralPath "$source\app","$source\guest" -Destination $rootDir -Recurse
    Copy-Item -LiteralPath "$source\VERSION" -Destination $rootDir
    Copy-Item -LiteralPath "$original\PiWezTerm\shell.json" -Destination $rootDir
    $entry = "$rootDir\app\launcher.ps1"
    $expectedVersion = [IO.File]::ReadAllText("$source\VERSION").Trim()
    $versionOutput = @(& $WindowsPowerShell -NoProfile -ExecutionPolicy Bypass -File $entry version)
    if ($LASTEXITCODE -or $versionOutput.Count -ne 1 -or $versionOutput[0] -cne "Pi WezTerm v$expectedVersion") {
        throw 'Expected the launcher release version, independent of the installed terminal and project state.'
    }
    Write-Output 'OK launcher version in an empty installation'
    $trace = "$work\calls.txt"
    $testLink = "$work\fake.lnk"
    Set-Content "$work\sbx.ps1" @'
$global:LASTEXITCODE = 0
Add-Content -LiteralPath $trace -Value ($args -join ' ')
if ($args[0] -ne '--cloud=false') { throw 'Unscoped sbx call.' }
if ($args -contains 'prepare' -and ($args -like '*/worktrees.py')) {
    $dir = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($args[-1]))
    $mode = if ($args[-2] -eq 'review') { 'review' } else { 'shared' }
    if ($dir -eq '/work/example' -and $args[-2] -eq 'auto') {
        $dir = "/piw-trees/pi-$($args[-3])"
        $mode = 'task'
    }
    @{ dir=$dir; mode=$mode } | ConvertTo-Json -Compress
}
if ($args[1] -eq 'run' -and $refuse) { $global:LASTEXITCODE = 125 }
if ($args[1] -eq 'run' -and (Test-Path "$work\starting")) { Remove-Item -LiteralPath "$work\starting"; $global:LASTEXITCODE = 125 }
if ($args -contains 'test' -and !(Test-Path "$work\tools-ready")) { $global:LASTEXITCODE = 1 }
if ($args[1] -eq 'exec' -and ($args -like '*/install-shell.sh')) { Set-Content "$work\tools-ready" 'done' }
'@
    Add-Content -LiteralPath "$rootDir\app\windows.ps1" -Value @'

function Find-SandboxCli { return "$work\sbx.ps1" }
function Test-PiwHypervisor { return $true }
function Get-PiwTerminal { return "$work\dummy.exe" }
function Start-Sleep { Add-Content -LiteralPath $trace -Value 'waiting' }
function Start-Process { Add-Content -LiteralPath $trace -Value "window $env:PIW_MODE $env:PIW_LAUNCH $env:PIW_PROFILE" }
function New-Object {
    if ($args[1] -ne 'WScript.Shell') { throw "Unexpected instantiation $args" }
    $mock = [pscustomobject]@{ TargetPath='';Arguments='';WorkingDirectory='';Description='' }
    $mock | Add-Member ScriptMethod CreateShortcut { return $this }
    $mock | Add-Member ScriptMethod Save { $this.Arguments | Set-Content $testLink }
    $mock | Add-Member ScriptMethod Popup { Add-Content -LiteralPath $trace -Value ('editor error ' + $args[0]) }
    return $mock
}
'@
    # A fixture marker prevents any prompt or actual secret operation.
    $record = "$rootDir\profiles\piw-demo.box"
    Set-Content "$record.key-set" 'test'
    $refuse = $false
    & $entry host
    if ((Get-Content $trace) -ne 'window tabs host ') { throw 'Host mode should not touch sbx.' }
    & $entry
    if ((Get-Content $trace -Tail 1) -ne 'window tabs picker ' -or (Test-Path "$rootDir\profiles\piw-main.box")) {
        throw 'Bare launch should open the picker without creating main.'
    }
    $failed = $false
    try { & $entry purge } catch { $failed = $_.Exception.Message -like '*explicitly*' }
    if (!$failed) { throw 'Purge accepted an implicit name.' }
    & $entry setup demo
    $box = [IO.File]::ReadAllText($record)
    if ($box -cnotmatch '^piw-demo-[a-f0-9]{12}$') { throw 'Bad sandbox identity.' }
    Set-Content -LiteralPath "$rootDir\app\editor.ps1" -Value @'
function Open-PiwEditor($Box,$DirHex,$FileHex,$Position) {
    Add-Content -LiteralPath $trace -Value ("editor opened $Box $DirHex $FileHex $Position".Trim())
}
'@
    & $entry code demo -EditorBox $box -EditorDirHex '2f612062'
    if ((Get-Content $trace -Tail 1) -cne "editor opened $box 2f612062") { throw 'Editor opened the wrong project or path.' }
    & $entry code demo -EditorBox $box -EditorDirHex '2f612062' -EditorFileHex '2f6120622f782e7473' -EditorPosition '12:6'
    if ((Get-Content $trace -Tail 1) -cne "editor opened $box 2f612062 2f6120622f782e7473 12:6") {
        throw 'File link failed the launcher handoff.'
    }
    $stale = $false
    try { & $entry code demo -EditorBox 'piw-demo-ffffffffffff' }
    catch { $stale = $_.Exception.Message -like '*sandbox changed*' }
    if (!$stale -or !(Get-Content $trace | Where-Object { $_ -like 'editor error *' })) {
        throw 'A stale editor request should stop and report the failure.'
    }
    Write-Output 'OK shortcut opened the expected sandbox and rejected a replaced project'
    if ((Get-Content $testLink) -notlike "*$entry*open demo -AtLogon*") { throw 'Logon must use this launcher and profile.' }
    & $entry setup demo
    & $entry open demo
    & $entry fresh demo
    if ($env:PIW_FRESH -ne '1') { throw 'Fresh window did not skip restore.' }
    & $entry open demo
    if ($env:PIW_FRESH -ne '0') { throw 'Nested launch inherited fresh mode.' }
    $env:WEZTERM_PANE = $null
    & $entry attach demo
    $env:PIW_MODE = 'sandbox'
    $env:WEZTERM_PANE = '20'
    $env:PIW_GUEST_DIR = '/work/A & B/$(example)'
    $output = [Console]::Out
    $marks = [IO.StringWriter]::new()
    try {
        [Console]::SetOut($marks)
        & $entry shell demo
    } finally {
        [Console]::SetOut($output)
        $env:WEZTERM_PANE = $null
    }
    if ($marks.ToString() -notmatch 'PIW_KIND=c2hlbGw=') { throw 'Missing shell marker.' }
    $calls = @(Get-Content -LiteralPath $trace)
    $create = @($calls -match ' create ')
    if ($create.Count -ne 1 -or $create[0] -cne "--cloud=false create --name $box --skills off --static-mcp none shell") {
        throw "Expected exactly one mountless sandbox. Got $create"
    }
    if (@($calls -match "run --detach --name $box$").Count -ne 3) { throw 'Expected detached start, reconnect and shell.' }
    if (!($calls -match "exec -it --env PIW_WORK_MODE=shared --user root --env HOME=/root --env TERM=xterm-256color --env RADIUS_API_KEY=piw-proxy-$box $box .*bash /opt/piw/app-[A-F0-9]{64}/session.sh attach")) {
        throw "Root session not started in sandbox. $calls"
    }
    if (@($calls -match '^window tabs project demo$').Count -ne 5) { throw 'Unbound window.' }
    $encoded = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($env:PIW_GUEST_DIR))
    if (!($calls -like "*--env PIW_DIR_B64=$encoded *") -or $calls -like '*/work/A & B/*') { throw 'Incorrect directory handoff.' }
    if (@($calls -match ' cp .*\.tar\.gz .*:/opt/piw/shell-').Count -ne 3 -or
        @($calls -match ' exec .* bash .*install-shell\.sh ').Count -ne 1 -or
        !($calls -match ' exec -it --env PIW_SHELL_MARKS=1 .*--user root .*session.sh shell$')) { throw 'Incorrect shell deployment.' }
    if ($calls -match ' --rm | --mount | --clone | --cloud=true | --privileged | RADIUS_API_KEY=(?!piw-proxy-piw-)') { throw 'Unexpected host exposure.' }
    & $entry attach demo -PiSession new
    & $entry attach demo -PiSession new
    $env:PIW_GUEST_DIR = '/work/new-location'
    & $entry attach demo -PiSession 2
    $calls = @(Get-Content -LiteralPath $trace)
    if (@($calls -match "PIW_DIR_B64=$([regex]::Escape($encoded)) .*session.sh attach 2$").Count -ne 2 -or
        @($calls -match 'session.sh attach 3$').Count -ne 1 -or
        @($calls -match ' create ').Count -ne 1) { throw 'Independent session IDs or directory recall failed.' }
    & $entry activity demo -PiSession 2
    if (!((Get-Content -LiteralPath $trace) -match 'exec --no-progress --user root .*python3 -B /opt/piw/app-[A-F0-9]{64}/activity.py 2$')) {
        throw 'Session activity did not select the right guest history.'
    }
    $failed = $false
    $env:PIW_GUEST_DIR = '/work/example'
    & $entry attach demo -PiSession new
    if ([IO.File]::ReadAllText("$record.sessions\4.dir") -cne '/piw-trees/pi-4' -or
        (Get-Content $trace -Tail 1) -notlike '*PIW_WORK_MODE=task *session.sh attach 4') { throw 'Task folder handoff failed.' }
    & $entry attach demo -PiSession review
    if ([IO.File]::ReadAllText("$record.sessions\5.dir") -cne '/work/example' -or
        (Get-Content $trace -Tail 1) -notlike '*PIW_WORK_MODE=review *session.sh attach 5') { throw 'Review handoff failed.' }
    try { & $entry attach demo -PiSession '../bad' } catch { $failed = $true }
    if (!$failed) { throw 'Invalid Pi session accepted.' }
    function Read-Host { return '1' }
    & $entry pick
    if ((Get-Content $trace -Tail 1) -ne 'window tabs project demo') { throw 'CLI project picker did not open saved project.' }
    Write-Output 'OK project picker, independent session allocation, saved working directory and session ID validation'
    & $entry open demo -AtLogon
    Set-Content "$work\starting" 'busy'
    & $entry attach demo
    if (@(Get-Content $trace | Where-Object { $_ -eq 'waiting' }).Count -ne 1) { throw 'Missing sign-in retry.' }
    & $entry open demo
    $refuse = $true
    $failed = $false
    try { & $entry update demo } catch { $failed = $true }
    if (!$failed -or @(Get-Content $trace -Tail 1)[0] -notmatch 'run --detach') { throw 'Failed reconnect should stop immediately.' }
    $failed = $false
    try { & $entry open '../oops' } catch { $failed = $true }
    if (!$failed) { throw 'Path traversal accepted.' }
    Write-Output 'OK mountless setup, repeated setup, sign-in target, root attach, failed reconnect and name validation (mock CLI)'

    # Exercise the actual Windows user DPAPI round trip. Replace only the input,
    # online key verification and Docker secret sink in this disposable copy.
    $refuse = $false
    $probe = @{ prompts=0; value=[guid]::NewGuid().ToString('N'); reject=$false; fail=''; bound=@{} }
    # A developer may have a real masked prompt open under the same Windows user.
    $helper = "$rootDir\app\radius.ps1"
    $fixtureLock = 'PiWezTerm-KeyTest-' + [guid]::NewGuid().ToString('N')
    [IO.File]::WriteAllText($helper, [IO.File]::ReadAllText($helper).Replace('PiWezTerm-RadiusKey',$fixtureLock))
    Add-Content -LiteralPath $helper -Value @'

function ConvertTo-SecureString { throw 'Security module unavailable in this fixture.' }
function ConvertFrom-SecureString { throw 'Security module unavailable in this fixture.' }
function Read-Host {
    param($Prompt,[switch]$AsSecureString)
    if (!$AsSecureString) { throw 'A hidden prompt is required.' }
    $probe.prompts++
    return [Net.NetworkCredential]::new('test',$probe.value).SecurePassword
}
function Confirm-PiwRadiusKey($Secure) {
    if ($probe.reject) { throw 'Invalid fixture key.' }
}
function Set-PiwProxyKey($Box,$Secure) {
    if ($Box -eq $probe.fail) { throw 'Simulated proxy failure.' }
    $probe.bound[$Box] = [Net.NetworkCredential]::new('test',$Secure).Password
}
'@
    $cache = "$rootDir\radius.dpapi"
    $main = 'piw-main-112233445566'
    Write-PiwFile "$rootDir\profiles\piw-main.box" $main
    Write-PiwFile "$rootDir\profiles\piw-main.box.key-set" 'shared'
    & $entry key
    $firstValue = $probe.value
    $cipher = [IO.File]::ReadAllText($cache)
    if ($cipher -cnotmatch '\A[0-9a-f]+\z' -or $cipher.Contains($firstValue) -or
        $probe.bound[$main] -cne $firstValue -or $probe.bound.ContainsKey($box)) {
        throw 'Shared key did not migrate main securely or replaced another existing project.'
    }
    & $entry setup second
    $second = [IO.File]::ReadAllText("$rootDir\profiles\piw-second.box")
    if ($probe.prompts -ne 1 -or $probe.bound[$second] -cne $firstValue) { throw 'New project did not reuse the key.' }
    $probe.value = [guid]::NewGuid().ToString('N')
    & $entry key second
    $personal = $probe.value
    $probe.value = [guid]::NewGuid().ToString('N')
    $probe.reject = $true
    $failed = $false
    try { & $entry key } catch { $failed = $true }
    if (!$failed -or $cipher -cne [IO.File]::ReadAllText($cache) -or $probe.bound[$main] -cne $firstValue) {
        throw 'Bad key replaced a working key.'
    }
    $probe.reject = $false
    & $entry key
    if ($probe.bound[$main] -cne $probe.value -or $probe.bound[$second] -cne $personal) { throw 'Private override lost on rotation.' }
    & $entry key second -UseShared
    if ($probe.bound[$second] -cne $probe.value -or $probe.prompts -ne 4) { throw 'Relink prompted or used the wrong key.' }
    $probe.fail = $second
    $probe.value = [guid]::NewGuid().ToString('N')
    $failed = $false
    try { & $entry key } catch { $failed = $_.Exception.Message.Contains('second') }
    if (!$failed -or $probe.bound[$main] -cne $probe.value) { throw 'Partial rotation not reported.' }
    $probe.fail = ''
    & $entry key -UseShared
    if ($probe.bound[$second] -cne $probe.value -or $probe.prompts -ne 5) { throw 'Retry failed or prompted.' }
    Write-PiwFile $cache 'unreadable'
    $failed = $false
    try { & $entry key second -UseShared } catch { $failed = $_.Exception.Message.Contains('Cannot unlock') }
    if (!$failed -or $probe.prompts -ne 5) { throw 'Corrupt cache silently ignored.' }
    [IO.File]::Delete($cache)
    & $entry setup personal -PrivateKey
    if ((Test-Path -LiteralPath $cache) -or $probe.prompts -ne 6) { throw 'Private setup created a shared key.' }
    & $entry setup freshone
    & $entry setup freshtwo
    if ($probe.prompts -ne 7 -or !(Test-Path -LiteralPath $cache) -or
        $probe.bound[[IO.File]::ReadAllText("$rootDir\profiles\piw-freshtwo.box")] -cne $probe.value) {
        throw 'First setup must prompt only once across two new projects.'
    }
    Write-Output 'OK Windows DPAPI without Security cmdlets, reuse, private override, rejection, rotation and recovery'

    # Test both optional prompts and the generated Docker scope without using the user's credentials.
    Add-Content -LiteralPath $helper -Value @'
function Set-PiwProxyKey($Box,$Secure,$Service='radius') {
    $probe.bound[$Service] = $Box
    if ([Net.NetworkCredential]::new('test',$Secure).Password -cne $probe.value) { throw 'Wrong credential.' }
}
'@
    & $entry agents second
    $calls = @(Get-Content $trace)
    if (!($calls -like "*tintin.mjs *:/opt/piw/app-*/tintin.mjs") -or
        !($calls -like "*$second bash */session.sh agents*")) { throw 'Tintin staging or repair failed.' }
    Write-Output 'OK Tintin staged and configured on the named project'
    & $entry mcp second
    if ($probe.prompts -ne 7) { throw 'Default MCP setup prompted.' }
    & $entry mcp second -GitHub -Brave
    if ($probe.prompts -ne 9 -or $probe.bound.github -ne $second -or $probe.bound.brave -ne $second) {
        throw 'MCP credential was not bound to the requested profile.'
    }
    $calls = @(Get-Content $trace)
    foreach ($service in 'github','brave') {
        if (!($calls -like "*session.sh mcp-check 1 $second $service") -or
            !($calls -like "*session.sh mcp-enable 1 $second $service")) { throw "Missing $service activation." }
    }
    if ($calls -match $probe.value -or !($calls -like "*session.sh setup 1 $second") -or
        !($calls -like "*--sandbox $second api.githubcopilot.com:443") -or
        !($calls -like "*--sandbox $second api.search.brave.com:443") -or
        !($calls -like "*--sandbox $second *learn.microsoft.com:443") -or
        !($calls -like "*mcp.mjs *:/opt/piw/app-*/mcp.mjs")) { throw 'MCP scope, staging or secret isolation failed.' }
    Write-Output 'OK MCP presets, per-project hidden prompts, scoped network rules and no token in command arguments'
    # Simulate the setup tab holding its mutex while a second runspace requests Pi.
    $waiting = "$rootDir\profiles\piw-waiting.box"
    Write-PiwFile $waiting 'piw-waiting-0123456789ab'
    $gate = [Threading.Mutex]::new($true,'Local\PiWezTerm-Setup-waiting')
    $worker = [PowerShell]::Create()
    $locked = $true
    try {
        [void]$worker.AddScript({
            param($work,$trace,$entry)
            $ErrorActionPreference = 'Stop'
            & $entry attach waiting -PiSession new
        }).AddArgument($work).AddArgument($trace).AddArgument($entry)
        $pending = $worker.BeginInvoke()
        $deadline = [DateTime]::UtcNow.AddSeconds(10)
        while (!$pending.IsCompleted -and !$worker.Streams.Information.Count -and [DateTime]::UtcNow -lt $deadline) {
            Start-Sleep -Milliseconds 50
        }
        if ($pending.IsCompleted -or !$worker.Streams.Information.Count -or (Test-Path "$waiting.sessions")) {
            throw 'Second tab did not wait for first setup before allocating a session.'
        }
        Write-PiwFile "$waiting.ready" 'ready'
        $gate.ReleaseMutex()
        $locked = $false
        if (!$pending.AsyncWaitHandle.WaitOne(10000)) { throw 'Second tab did not continue after setup.' }
        [void]$worker.EndInvoke($pending)
        if ($worker.HadErrors -or !(Test-Path "$waiting.sessions\2.dir") -or (Get-Content $trace -Tail 1) -notlike '*session.sh attach 2') {
            throw "Second tab failed after setup. $($worker.Streams.Error)"
        }
        Write-Output 'OK a second tab waits for setup before allocating its Pi session'
    } finally {
        if ($locked) { $gate.ReleaseMutex() }
        $gate.Dispose()
        $worker.Dispose()
    }
    # Use an encrypted fixture, never the actual user cache. Simulate a new project
    # started by the selector in a tab that must become the attached Pi process.
    Copy-Item -LiteralPath $cache -Destination "$rootDir\brave.dpapi"
    $env:PIW_MODE = 'sandbox'
    $env:PIW_PROJECT_SETUP = '1'
    $env:WEZTERM_PANE = '25'
    $before = @(Get-Content $trace | Where-Object { $_ -match '^window ' }).Count
    $output = [Console]::Out
    $marks = [IO.StringWriter]::new()
    try {
        [Console]::SetOut($marks)
        & $entry setup inline
    } finally { [Console]::SetOut($output); $marks.Dispose() }
    $created = [IO.File]::ReadAllText("$rootDir\profiles\piw-inline.box")
    $calls = @(Get-Content $trace)
    if (!($calls -like "*policy allow network --sandbox $created builds.dotnet.microsoft.com:443,api.nuget.org:443") -or
        !(Test-Path "$rootDir\profiles\piw-inline.box.dotnet")) { throw 'Missing project-scoped SDK and NuGet access.' }
    if ($probe.prompts -ne 9 -or $probe.bound.brave -ne $created -or
        !(Test-Path "$rootDir\profiles\piw-inline.box.brave") -or
        @($calls -match '^window ').Count -ne $before -or
        $calls[-1] -notlike "*$created bash */session.sh attach 1") { throw 'Inline setup prompted, missed Brave or opened a window.' }
    Write-Output 'OK picker setup reused both protected keys and attached in the same tab'
    $probe.reject = $true
    try { & $entry setup customer -PrivateKey -NoOpen; throw 'Accepted invalid key' }
    catch { if (!$_.Exception.Message.Contains('Invalid fixture key')) { throw } }
    $probe.reject = $false
    $prompts = $probe.prompts
    & $entry setup customer -NoOpen
    if ($probe.prompts -ne $prompts+1 -or [IO.File]::ReadAllText("$rootDir\profiles\piw-customer.box.key-set") -cne 'private') {
        throw 'Interrupted private setup silently switched to shared credentials.'
    }
    try { & $entry setup inline -NoOpen -PrivateKey; throw 'Ignored -PrivateKey' }
    catch { if (!$_.Exception.Message.Contains('piw key inline')) { throw } }
    Write-Output 'OK interrupted private setup, explicit shared-key conflict, headless setup'
    & {
        $Root = $rootDir
        $sample = 'C:\Users\Ren'+[char]0xe9+'\WezTerm.exe'
        function Test-PiwTerminal([string]$Path) { return $Path -ceq $sample }
        Write-PiwFile "$Root\terminal.json" (@{path=$sample}|ConvertTo-Json)
        if ((Get-PiwTerminal) -cne $sample) { throw 'Lost Unicode in terminal path.' }
    }
    Write-Output 'OK UTF-8 terminal record with non-ASCII Windows username'
    & {
        . "$source\app\github.ps1"
        $Name = 'demo'
        $target = 'piw-demo-123456789abc'
        $commands = [Collections.Generic.List[string]]::new()
        $info = @{account='demo-user'; reply='demo'; linked=$false}
        function Read-Host { $info.reply }
        function Get-PiwBox { $target }
        function Get-PiwGitHubCli { 'Invoke-MockGitHub' }
        function Invoke-MockGitHub {
            if (($args -join ' ') -cne 'api user --hostname github.com --jq .login') { throw 'Unexpected GitHub call.' }
            $global:LASTEXITCODE = 0
            'demo-user'
        }
        function Invoke-LocalSandbox {
            $commands.Add($args -join ' ')
            if ($args[1] -eq 'ls' -and $info.linked) { 'github' }
            if ($args[0] -eq 'exec' -and $args -contains 'api') { $info.account }
        }
        Invoke-PiwGitHub $target connect
        if ($commands -cnotcontains "secret set github --sandbox $target --command gh auth token --hostname github.com --user demo-user" -or
            !($commands -like "*$target gh auth setup-git --hostname github.com")) { throw 'Wrong GitHub account or scope.' }
        $commands.Clear()
        $info.account='wrong'
        try { Invoke-PiwGitHub $target connect; throw 'Accepted wrong GitHub account' }
        catch { if ($_ -notmatch 'new binding was removed') { throw } }
        if ($commands[-1] -cne "secret rm github --sandbox $target --force") { throw 'Did not roll back the binding.' }
        $commands.Clear()
        $info.reply='cancel'
        Invoke-PiwGitHub $target connect
        if ($commands.Count -ne 1) { throw 'Cancellation created a binding.' }
        $info.linked=$true
        Invoke-PiwGitHub $target disconnect
        if ($commands[-1] -cne "secret rm github --sandbox $target") { throw 'Unscoped disconnect.' }
    }
    Write-Output 'OK GitHub account pinning, verification, cancellation and scoped rollback (mock)'
} finally {
    $env:LOCALAPPDATA = $original
    if ([IO.Directory]::Exists($work) -and [IO.Path]::GetFullPath($work).StartsWith([IO.Path]::GetTempPath() + 'piw test ')) {
        Remove-Item -LiteralPath $work -Recurse -Force
    }
}
