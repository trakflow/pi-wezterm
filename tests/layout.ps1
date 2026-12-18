#Requires -Version 5.1
param([switch]$MixedOnly)
# Run in a Windows desktop session. Each terminal is a short-lived isolated fixture.
$ErrorActionPreference = 'Stop'
$source = Split-Path -Parent $PSScriptRoot
. "$source\app\windows.ps1"
$terminal = Get-PiwTerminal
$work = Join-Path ([IO.Path]::GetTempPath()) ('piw-layout-' + [guid]::NewGuid().ToString('N'))
$dir = "$work\app"
$env:PIW_MODE = 'sandbox'
$env:PIW_LAUNCH = $null
$env:PIW_PROFILE = 'demo'
$env:PIW_FRESH = '0'
$env:PIW_PWSH = (Get-Content "$Root\shell.json" -Raw -Encoding UTF8 | ConvertFrom-Json).pwsh
$env:STARSHIP_CACHE = $work
$env:_ZO_DATA_DIR = $work
New-Item -ItemType Directory -Path "$work\layouts" -Force | Out-Null
Copy-Item -LiteralPath "$source\app" -Destination $dir -Recurse
Rename-Item -LiteralPath "$dir\wezterm.lua" -NewName 'real.lua'
Set-Content -LiteralPath "$dir\launcher.ps1" -Value @'
param($Role,$ProfileName,$PiSession='1',$EditorBox,$EditorDirHex,$EditorFileHex,$EditorPosition)
if ($Role -eq 'code') {
    if ($EditorFileHex) {
        Add-Content -LiteralPath "$PSScriptRoot\file.log" -Value "$ProfileName $EditorBox $EditorFileHex $EditorPosition"
        return
    }
    Add-Content -LiteralPath "$PSScriptRoot\editor.log" -Value "$ProfileName $EditorBox $EditorDirHex"
    return
}
if ($ProfileName -notin 'demo','other' -or $Role -notin 'shell','attach') { throw 'Unexpected launcher arguments' }
function Write-Mark($key,$value) {
    $b64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($value))
    [Console]::Write("$([char]27)]1337;SetUserVar=$key=$b64$([char]7)")
}
Write-Mark PIW_PID $PID
Write-Mark PIW_PROFILE 'untrusted'
Write-Mark PIW_KIND $Role
if ($Role -eq 'attach') { Write-Mark PIW_SESSION $PiSession }
Write-Mark PIW_DIR $(if ($ProfileName -eq 'other') { '/work/a b/#%' } elseif ($Role -eq 'attach') { '/work' } else { $env:PIW_GUEST_DIR })
Write-Mark PIW_GUEST root
if ($Role -eq 'attach') { Write-Mark PIW_MODEL 'jev:vendor/model-42' }
Write-Mark PIW_STATE idle
Start-Sleep -Seconds 5
'@
Set-Content -LiteralPath "$dir\wezterm.lua" -Value @'
local w = require 'wezterm'
local cfg = dofile(w.config_dir .. '/real.lua')
local function log(msg)
  local f=assert(io.open(w.config_dir..'/test.log','a'))
  f:write(msg..'\n')
  f:close()
end
local started = os.time()
w.on('update-status',function(win,pane)
  local ok,err = pcall(function()
    local tabs=win:mux_window():tabs_with_info()
    local vars=pane:get_user_vars()
    local cache=w.GLOBAL['piw_bar_'..win:mux_window():window_id()]
    if os.getenv('PIW_LAUNCH')=='host' then
      if vars.PIW_STATE=='idle' and not w.GLOBAL.sent then
        w.GLOBAL.sent=true
        for _,binding in ipairs(cfg.keys) do
          if binding.key=='RightArrow' and binding.mods:find('ALT') and not binding.mods:find('SHIFT') then
            win:perform_action(binding.action,pane)
            return
          end
        end
      elseif #tabs[1].tab:panes()==2 and vars.PIW_STATE=='idle' then
        for _,p in ipairs(tabs[1].tab:panes()) do
          if p:get_user_vars().PIW_DIR~=os.getenv('PIW_HOST_DIR') then return end
        end
        log('cold split correct')
        win:perform_action(w.action.CloseCurrentTab{confirm=false},pane)
      end
      return
    end
    if os.getenv('PIW_LAUNCH')=='windows' then
      if not w.GLOBAL.checked then
        local count=0
        for _,t in ipairs(tabs) do
          for _,p in ipairs(t.tab:panes()) do
            if p:get_user_vars().PIW_KIND~='host' or not p:get_user_vars().PIW_DIR then return end
            count=count+1
          end
        end
        if count~=3 or #tabs~=2 then return end
        w.GLOBAL.checked=true
        log('resumed Windows only')
      end
      win:perform_action(w.action.CloseCurrentTab{confirm=false},pane)
      return
    end
    if os.getenv('PIW_MODE') == 'tabs' and #tabs == 3 and cache and cache:find('other|',1,true) then
      log('mixed projects restored')
      if vars.PIW_PROFILE == 'untrusted' and vars.PIW_DIR and not w.GLOBAL.test_editor then
        for _,binding in ipairs(cfg.keys) do
          if binding.key == 'e' and binding.mods:find('ALT') and binding.mods:find('CTRL') then
            w.GLOBAL.test_editor=true
            win:perform_action(binding.action,pane)
          end
        end
      end
      local rules=win:effective_config().hyperlink_rules
      if vars.PIW_DIR and rules and #rules>#w.default_hyperlink_rules() and not w.GLOBAL.test_file then
        w.GLOBAL.test_file=true
        w.emit('open-uri',win,pane,'piw-file:src/app.ts:42:7')
      end
      local mouse=win:effective_config().mouse_bindings or {}
      for _,binding in ipairs(mouse) do
        if binding.mouse_reporting and binding.event.Up and binding.event.Up.button == 'Left'
          and binding.event.Up.streak == 1 and binding.action.CompleteSelection == 'Clipboard' then
          log('native clipboard binding active')
        end
      end
    end
    if os.getenv('PIW_MODE') == 'tabs' and #tabs==1 and vars.PIW_KIND=='host' then
      win:perform_action(w.action.CloseCurrentPane{confirm=false},pane)
    end
    if os.getenv('PIW_MODE') == 'tabs' and cache and cache:find('other|Jev',1,true)
       and cache:find('vendor/model-42',1,true) then log('model visible for active Pi') end
    if #tabs == 2 and tabs[1].tab:get_title() == 'API & docs' then log('name restored') end
    if os.getenv('PIW_MODE') == 'host' then
      if os.time() - started > 11 then
        log('timed out')
        win:perform_action(w.action.CloseCurrentPane{confirm=false},pane)
        return
      end
      local p=pane:get_progress()
      if type(p)=='table' and p.Percentage==64 then log('progress 64') end
      if vars.PIW_STATE=='busy' and vars.PIW_APP=='Write-Progress' then log('program visible') end
      if vars.PIW_STATE == 'idle' and vars.PIW_DIR and not w.GLOBAL.sent then
        w.GLOBAL.sent=true
        pane:send_text("Write-Progress -Activity Demo -PercentComplete 64; Start-Sleep -Seconds 2; Write-Progress -Activity Demo -Completed; Write-Output 'piw-test-output'\r")
      elseif vars.PIW_STATE == 'ok' and not w.GLOBAL.ran then
        w.GLOBAL.ran=true
        for _,z in ipairs(pane:get_semantic_zones('Output')) do
          if pane:get_text_from_semantic_zone(z):find('piw%-test%-output') then log('output confirmed') end
        end
        log('prompts='..#pane:get_semantic_zones('Prompt'))
        pane:send_text("cmd.exe /d /c exit 3\r")
      elseif vars.PIW_STATE == 'failed' and not w.GLOBAL.exiting then
        w.GLOBAL.exiting=true
        log('failure detected')
        win:perform_action(w.action.CloseCurrentTab{confirm=true},pane)
      end
    end
    log(#tabs..' tabs | '..#tabs[1].tab:panes()..' panes | '..w.json_encode(vars)..' | '..tostring(w.GLOBAL.piw_last_save_error))
    if vars.PIW_KIND and vars.PIW_DIR and not w.GLOBAL.checked then
      log('active='..win:active_pane():pane_id()..' confirm='..tostring(w.GLOBAL['confirm'..vars.PIW_PID]))
      w.GLOBAL.checked=true
    end
  end)
  if not ok then log(tostring(err)) end
end)
cfg.status_update_interval=350
return cfg
'@
function Start-Fixture {
    $cfg = "$dir\wezterm.lua"
    $argsText = '--config-file "' + $cfg + '" start --always-new-process --class PiWezTerm-sandbox-demo'
    $proc = Start-Process -FilePath $terminal -ArgumentList $argsText -WorkingDirectory $dir -WindowStyle Hidden -PassThru -RedirectStandardError "$work\errors.txt"
    if ($env:PIW_MODE -eq 'sandbox') {
        . "$dir\quick.ps1"
        $found = $false
        # Cold GUI startup can outlast a fixed 2.5s polling window under load.
        # Check for the requested class while the short-lived fixture is alive.
        $timer = [Diagnostics.Stopwatch]::StartNew()
        while (!$found -and !$proc.HasExited -and $timer.Elapsed.TotalSeconds -lt 12) {
            Start-Sleep -Milliseconds 250
            $found = Show-PiwWindow -Class 'PiWezTerm-sandbox-demo'
        }
        if (!$found -or (Show-PiwWindow -Class 'PiWezTerm-sandbox-wrong')) { throw "Window detection failed. See $work" }
    }
    if (!$proc.WaitForExit(14000)) { throw "Timed out. See $work" }
    if ($proc.ExitCode -gt 0) { throw "Fixture failed $($proc.ExitCode). See $work" }
}
Write-Output "Testing in $work"
if (!$MixedOnly) {
$path = "$work\layouts\sandbox-demo.json"
$leaf = '/work/a & b/$(literal)/' + [char]0x03c0
$state = @{version=1;id='sandbox-demo';active=1;tabs=@(
    @{name='API & docs';direction='Right';fraction=0.4;first=@{kind='attach';dir='/work';focused=$false};second=@{kind='shell';dir=$leaf;focused=$true}},
    @{kind='attach';dir='/work';session='42';focused=$true}
)}
Write-PiwFile $path '{invalid'
Write-PiwFile "$path.previous" ($state | ConvertTo-Json -Depth 10)
Start-Fixture
$saved = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
$trace = Get-Content "$dir\test.log" -Raw
# The active pane is Bash with two different Pi sessions. Its model label
# deliberately disappears once both session markers arrive.
if ($saved.tabs[0].name -cne 'API & docs' -or $trace -notmatch 'name restored' -or
    (Get-Content $path -Raw) -match 'vendor/model-42|PIW_MODEL') { throw "Name/model integration failed. See $work" }
if ($saved.tabs.Count -ne 2 -or $saved.active -ne 1 -or $saved.tabs[0].direction -ne 'Right' -or
    $saved.tabs[0].second.dir -cne $leaf -or !$saved.tabs[0].second.focused -or
    $saved.tabs[0].first.kind -cne 'attach' -or $saved.tabs[0].first.session -cne '1' -or
    $saved.tabs[1].session -cne '42' -or $saved.tabs[1].dir -ne '/work') {
    throw "Restore or save failed. See $work"
}
Write-Output 'OK WezTerm recovered fallback, tab order, names, split, focus, literal Unicode paths and Pi role. Model received separately'
Write-Output 'OK quick terminal matched only the requested profile'
$env:PIW_MODE = 'host'
$hostPath = "$work\layouts\windows.json"
$folder = Join-Path $work 'a & b [literal]'
New-Item -ItemType Directory -Path $folder | Out-Null
$hostLayout = @{version=1;id='windows';active=1;tabs=@(@{kind='host';dir=$folder;focused=$true})}
Write-PiwFile $hostPath ($hostLayout | ConvertTo-Json -Depth 5)
Add-Content -LiteralPath "$dir\host-shell.ps1" -Value 'Set-PSReadLineOption -HistorySaveStyle SaveNothing'
Start-Fixture
$log = Get-Content "$dir\test.log" -Raw
if ($log -notmatch 'output confirmed' -or $log -notmatch 'failure detected' -or $log -match 'timed out' -or
    $log -notmatch 'progress 64' -or $log -notmatch 'program visible' -or
    $log -notmatch 'prompts=[1-9]' -or $log -notmatch 'confirm=false' -or
    (Get-Content $hostPath -Encoding UTF8 -Raw | ConvertFrom-Json).tabs[0].dir -ne $folder) {
    throw "PowerShell semantic integration failed. See $work"
}
Write-Output 'OK real PowerShell restored a literal directory, reported active program and 64% progress, marked prompts, output and failure'
} else {
    $folder = Join-Path $work 'mixed shell'
    [void][IO.Directory]::CreateDirectory($folder)
    Add-Content -LiteralPath "$dir\host-shell.ps1" -Value 'Set-PSReadLineOption -HistorySaveStyle SaveNothing'
}
$env:PIW_MODE = 'tabs'
$env:PIW_LAUNCH = 'restore'
$env:PIW_LOGON_PROFILES = 'demo,other'
[void][IO.Directory]::CreateDirectory("$work\profiles")
[void][IO.Directory]::CreateDirectory("$work\requests")
foreach ($project in 'demo','other','skip') {
    Write-PiwFile "$work\profiles\piw-$project.box" "piw-$project-0123456789ab"
    Write-PiwFile "$work\profiles\piw-$project.box.ready" 'ready'
}
$path = "$work\layouts\workspace.json"
$state = @{version=2;id='workspace';active=2;tabs=@(
    @{kind='attach';profile='demo';box='piw-demo-0123456789ab';dir='/work';session='1';focused=$true},
    @{kind='attach';profile='other';box='piw-other-0123456789ab';dir='/work';session='1';focused=$true},
    @{kind='host';dir=$folder;focused=$true},
    @{kind='attach';profile='skip';box='piw-skip-0123456789ab';session='1'},
    @{kind='attach';profile='demo';box='piw-demo-999999999999';session='2'}
)}
Write-PiwFile $path ($state | ConvertTo-Json -Depth 10)
Start-Fixture
$saved = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
$trace = Get-Content "$dir\test.log" -Raw
if ($trace -notmatch 'mixed projects restored' -or $trace -notmatch 'model visible for active Pi' -or
    $trace -notmatch 'native clipboard binding active' -or $saved.tabs.Count -ne 3 -or
    $saved.tabs[0].profile -ne 'demo' -or $saved.tabs[1].profile -ne 'other' -or
    $saved.tabs[2].dir -ne $folder -or $saved.active -ne 2) { throw "Mixed restore failed. See $work" }
Write-Output 'OK mixed window restored Windows and two Pi 1 tabs, skipped stale and opted-out projects, ignored spoofed profile'
foreach ($project in 'demo','other') {
    $perProject = [IO.File]::ReadAllText("$work\layouts\sandbox-$project.json") | ConvertFrom-Json
    if ($perProject.tabs.Count -ne 1 -or $perProject.tabs[0].profile -ne $project) { throw "Missing project snapshot for $project." }
}
Write-Output 'OK independent per-project snapshots'
if ([IO.File]::ReadAllText("$dir\editor.log").Trim() -cne 'other piw-other-0123456789ab 2f776f726b2f6120622f2325') {
    throw "Editor shortcut did not use the active sandbox. See $work"
}
Write-Output 'OK Ctrl+Alt+E launched the editor for the active project and directory'
if ([IO.File]::ReadAllText("$dir\file.log").Trim() -cne 'other piw-other-0123456789ab 2f776f726b2f6120622f23252f7372632f6170702e7473 42:7') {
    throw "Wrong project, file or position in the native open-uri event. See $work"
}
Write-Output 'OK native Pi file hyperlink rules and open-uri event resolved a relative file, line and column'
$env:PIW_HOST_DIR=$work
$env:PIW_LAUNCH='host'
$prior = @{version=2;id='workspace';active=3;tabs=@(
    @{name='Build';kind='host';dir=$folder;focused=$true},
    @{kind='attach';profile='demo';box='piw-demo-0123456789ab';dir='/work';session='1';focused=$true},
    @{name='Tests';direction='Right';fraction=0.5;first=@{kind='host';dir=$work;focused=$false};second=@{kind='host';dir=$folder;focused=$true}}
)}
Write-PiwFile $path ($prior | ConvertTo-Json -Depth 10)
Start-Fixture
$fresh = [IO.File]::ReadAllText($path) | ConvertFrom-Json
if ($fresh.tabs[0].direction -ne 'Right' -or $fresh.tabs[1].profile -ne 'demo' -or
    !(Test-Path -LiteralPath "$work\layouts\windows-resume.json")) { throw "Fresh tab overwrote Windows recovery. See $work" }
$env:PIW_LAUNCH='windows'
Start-Fixture
$resumed = [IO.File]::ReadAllText($path) | ConvertFrom-Json
if ($resumed.tabs.Count -ne 3 -or $resumed.active -ne 2 -or $resumed.tabs[0].name -ne 'Build' -or
    $resumed.tabs[1].name -ne 'Tests' -or $resumed.tabs[1].second.dir -ne $folder -or !$resumed.tabs[1].second.focused -or
    $resumed.tabs[2].profile -ne 'demo' -or (Test-Path -LiteralPath "$work\layouts\windows-resume.json") -or
    [IO.File]::ReadAllText("$dir\test.log") -notmatch 'resumed Windows only') { throw "Windows resume failed. See $work" }
Write-Output 'OK cold host launch and split kept both Windows tabs, names, focus and paths. Resume deferred Pi.'
if ([IO.Path]::GetFullPath($work).StartsWith([IO.Path]::GetTempPath() + 'piw-layout-')) {
    Remove-Item -LiteralPath $work -Recurse -Force
}
