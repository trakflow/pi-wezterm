-- Loaded only by a dedicated Pi WezTerm process.
local wezterm = require 'wezterm'
local config = wezterm.config_builder()
local windows_ps = (os.getenv('SystemRoot') or 'C:\\Windows') .. '\\System32\\WindowsPowerShell\\v1.0\\powershell.exe'
local function module(name) return dofile(wezterm.config_dir .. '/' .. name .. '.lua') end
local layout = module('layout')
module('appearance')(config)
local nav = module('navigation')
nav.apply(config)
layout.terminal_only=nav.terminal
local init = (wezterm.config_dir .. '/host-shell.ps1'):gsub("'", "''")
local host_prog = { os.getenv('PIW_PWSH') or 'pwsh.exe', '-NoLogo', '-NoProfile', '-NoExit',
  '-ExecutionPolicy', 'RemoteSigned', '-Command', ". '" .. init .. "'" }

local function command(leaf)
  local dir = layout.valid_dir(leaf.dir,leaf.kind)
  if leaf.kind == 'host' then
    return {args=host_prog, cwd=wezterm.home_dir,
      set_environment_variables={PIW_MODE='host',PIW_HOST_DIR=dir or wezterm.home_dir,PIW_PROFILE='',PIW_PROMPT=nav.prompt(leaf.prompt)}}
  end
  local mode = leaf.kind == 'picker' and 'welcome' or leaf.kind
  local args = { windows_ps, '-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass',
    '-File', wezterm.config_dir .. '/launcher.ps1', mode }
  if mode ~= 'welcome' then
    assert(mode == 'attach' or mode == 'shell' or mode == 'setup')
    table.insert(args,assert(layout.project(leaf.profile or os.getenv('PIW_PROFILE'))))
  end
  if mode == 'attach' and leaf.session then
    table.insert(args,'-PiSession')
    table.insert(args,(leaf.session == 'new' or leaf.session == 'review') and leaf.session or assert(layout.valid_session(leaf.session)))
  end
  return {args=args,cwd=wezterm.config_dir,set_environment_variables={
    PIW_MODE='sandbox',PIW_PROFILE=leaf.profile or '',PIW_PROJECT_SETUP=mode=='setup' and '1' or '0',
    PIW_GUEST_DIR=dir or '/work'}}
end
config.default_prog = command({kind='picker'}).args
layout.install(command)
module('keys')(config, layout, command, windows_ps, nav)
module('status')(layout)
return config
