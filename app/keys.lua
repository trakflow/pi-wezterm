local wezterm = require 'wezterm'
local act, G = wezterm.action, wezterm.GLOBAL
return function(config, layout, command, windows_ps, nav)
  local projects
  local function spawn(window, pane, kind, direction, session, profile, dir, prompt)
    local vars = layout.vars(pane)
    if not profile and vars.PIW_KIND == 'picker' and kind ~= 'host' then
      window:perform_action(projects,pane)
      return
    end
    if not profile and vars.PIW_KIND == 'host' then
      if kind == 'attach' or (kind == 'shell' and not direction) then window:perform_action(projects,pane); return end
      kind = 'host'
    end
    kind = kind or (vars.PIW_KIND == 'shell' and 'shell' or 'attach')
    local leaf = {kind=kind, dir=dir or (not profile and vars.PIW_DIR or nil), session=session or 'new', prompt=prompt}
    if kind ~= 'host' then leaf.profile = profile or vars.PIW_PROFILE end
    local spec = command(leaf)
    if direction then
      spec.direction, spec.size = direction, 0.5
      local child = pane:split(spec)
      layout.bind(child,leaf)
      child:activate()
    else
      local tab,child = window:mux_window():spawn_tab(spec)
      layout.bind(child,leaf)
      tab:activate()
      if vars.PIW_KIND == 'picker' then layout.dismiss(pane) end
      return tab
    end
  end
  local function open(kind, direction)
    return wezterm.action_callback(function(window,pane) spawn(window,pane,kind,direction) end)
  end
  wezterm.on('new-tab-button-click',function(window,pane,button)
    if button == 'Left' then spawn(window,pane); return false end
  end)

  -- Keep native bracketed paste in the Pi editor. Shell confirmation sends the exact
  -- captured text, even if another application replaces the clipboard meanwhile.
  local function pending(pane) return 'piw_paste_'..pane:pane_id() end
  local confirm_paste = act.Confirmation {
    message='Paste multiple lines into this shell? They may execute commands.',
    action=wezterm.action_callback(function(_,pane)
      local text = G[pending(pane)]
      G[pending(pane)] = false
      if type(text) == 'string' then pane:send_paste(text) end
    end),
    cancel=wezterm.action_callback(function(_,pane) G[pending(pane)] = false end),
  }
  local function paste(rich)
    return wezterm.action_callback(function(window,pane)
      local vars = layout.vars(pane)
      local editor = vars.PIW_KIND == 'attach'
      local profile = vars.PIW_PROFILE or 'windows'
      local host_shell = not vars.PIW_PROFILE
      if editor and not rich then
        window:perform_action(act.PasteFrom('Clipboard'),pane)
        return
      end
      local args = {windows_ps,'-NoProfile','-STA','-ExecutionPolicy','Bypass',
                    '-File',wezterm.config_dir..'/paste.ps1',profile}
      if host_shell or not rich then
        table.insert(args,'-TextOnly')
      else
        local box = layout.box(profile)
        if not box or vars.PIW_BOX ~= box then
          window:toast_notification('Pi WezTerm','File paste needs a current sandbox. Reopen this project.',nil,4000)
          return
        end
        table.insert(args,'-ExpectedBox')
        table.insert(args,box)
      end
      local ok,output = wezterm.run_child_process(args)
      local parsed,result = pcall(wezterm.json_parse,output)
      if not ok or not parsed or type(result) ~= 'table' or type(result.text) ~= 'string' then
        window:toast_notification('Pi WezTerm','Cannot read this clipboard selection.',nil,4000)
        return
      end
      local text = result.text:gsub('\r\n','\n'):gsub('\r','\n')
      if text:find('[%z\1-\8\11-\31\127]') then
        window:toast_notification('Pi WezTerm','Paste blocked. Text contains control characters.',nil,4000)
      elseif not editor and text:find('\n') then
        G[pending(pane)] = text
        window:perform_action(confirm_paste,pane)
      elseif #text > 0 then pane:send_paste(text) end
    end)
  end
  local safe_paste = paste(false)
  local copy_output = wezterm.action_callback(function(window,pane)
    local zones = pane:get_semantic_zones('Output')
    for i=#zones,1,-1 do
      local text = pane:get_text_from_semantic_zone(zones[i])
      if text:find('%S') then
        window:copy_to_clipboard(text)
        window:toast_notification('Pi WezTerm','Command output copied.',nil,2000)
        return
      end
    end
    window:toast_notification('Pi WezTerm','No marked shell output in scrollback.',nil,3000)
  end)

  local sessions, remember
  projects, sessions, remember = dofile(wezterm.config_dir..'/pickers.lua')(layout,spawn,nav)
  local links = dofile(wezterm.config_dir..'/file-links.lua')
  local function hex_path(path)
    return (path:gsub('.',function(byte) return string.format('%02x',byte:byte()) end))
  end
  -- A Ctrl release after spawning the launcher can take away its right to
  -- bring Code forward. Keep the launch in the original open-uri event.
  local function wait_for_release(window)
    for _=1,8 do
      if not window:keyboard_modifiers():find('CTRL',1,true) then break end
      wezterm.sleep_ms(40)
    end
  end
  local function open_editor(window,pane,uri)
    local v = layout.vars(pane)
    if v.PIW_KIND=='host' then
      local dir=layout.valid_dir(v.PIW_DIR,'host')
      if not dir then
        window:toast_notification('Pi WezTerm','Use a Windows drive folder at the PowerShell prompt.',nil,4000)
        return
      end
      local target,position=dir,nil
      if uri then target,position=links.local_target(uri,dir) end
      if not target then
        window:toast_notification('Pi WezTerm','Invalid Windows file link.',nil,3000)
        return
      end
      local args={windows_ps,'-NoLogo','-NoProfile','-NonInteractive','-WindowStyle','Hidden',
        '-ExecutionPolicy','Bypass','-File',wezterm.config_dir..'/local-editor.ps1','-TargetHex',hex_path(target)}
      if uri then table.insert(args,'-FileTarget') end
      if position then table.insert(args,'-Position'); table.insert(args,position) end
      pcall(wait_for_release,window)
      wezterm.background_child_process(args)
      return
    end
    if v.PIW_KIND ~= 'attach' and v.PIW_KIND ~= 'shell' then
      window:toast_notification('Pi WezTerm','Focus a Pi or sandbox shell pane first. Ctrl+Shift+O opens projects.',nil,4000)
      return
    end
    -- A purged project can be recreated with the same name and a different sandbox.
    local box = layout.box(v.PIW_PROFILE)
    if not box or (v.PIW_BOX and v.PIW_BOX ~= box) then
      window:toast_notification('Pi WezTerm','Project unavailable. Reopen it with Ctrl+Shift+O.',nil,4000)
      return
    end
    -- Keep a guest path opaque across the Windows command line, including
    -- quotes, spaces, non-ASCII bytes and PowerShell metacharacters.
    local dir = layout.valid_dir(v.PIW_DIR,v.PIW_KIND)
    if not dir then
      window:toast_notification('Pi WezTerm','Waiting for the current sandbox directory. Try again at the prompt.',nil,4000)
      return
    end
    local args={windows_ps,'-NoLogo','-NoProfile','-NonInteractive',
      '-WindowStyle','Hidden','-ExecutionPolicy','Bypass','-File',wezterm.config_dir..'/launcher.ps1',
      'code',v.PIW_PROFILE,'-EditorBox',box,'-EditorDirHex',hex_path(dir)}
    if uri then
      local file,position=links.resolve(links.join_wrapped(uri,pane),dir)
      if not file then
        window:toast_notification('Pi WezTerm','Invalid sandbox file link.',nil,3000)
        return
      end
      table.insert(args,'-EditorFileHex')
      table.insert(args,hex_path(file))
      if position then
        table.insert(args,'-EditorPosition')
        table.insert(args,position)
      end
      layout.editor_notice(window,pane,file,position)
    end
    -- SSH setup and the first VS Code download must not block terminal input.
    pcall(wait_for_release,window)
    wezterm.background_child_process(args)
    if not uri then window:toast_notification('Pi WezTerm','Opening '..v.PIW_PROFILE..' in VS Code…',nil,2500) end
  end
  local edit_project = wezterm.action_callback(function(window,pane) open_editor(window,pane) end)
  wezterm.on('open-uri',function(window,pane,uri)
    local kind=layout.vars(pane).PIW_KIND
    if uri:match('^piw%-local:') or (kind=='host' and uri:match('^file://')) then
      if kind=='host' then open_editor(window,pane,uri) end
      return false
    end
    local custom=uri:sub(1,9)=='piw-file:'
    if not links.is_file(uri) then return end
    if kind~='attach' then
      if custom then return false end
      return
    end
    open_editor(window,pane,uri)
    return false
  end)
  local rename = act.PromptInputLine {
    description='Tab name  ·  Enter a blank name to restore the automatic title',
    action=wezterm.action_callback(function(window,pane,line)
      if line == nil then return end
      local tab = pane:tab() or window:active_tab()
      local title = layout.clean_name(line)
      tab:set_title(title)
      for _,child in ipairs(tab:panes()) do
        local v = layout.vars(child)
        if v.PIW_KIND == 'attach' then remember(v.PIW_PROFILE,v.PIW_SESSION or '1',title) end
      end
      layout.save(window)
    end),
  }

  local new_tab, shell, pi = open(), open('shell'), open('attach')
  local right, bottom = open('shell','Right'), open('shell','Bottom')
  config.keys = {
    {key='o', mods='CTRL|SHIFT', action=projects},
    {key='r', mods='CTRL|ALT', action=rename},
    {key='9', mods='CTRL|SHIFT', action=act.ActivateTab(8)},
    {key='(', mods='CTRL|SHIFT', action=act.ActivateTab(8)},
    {key='(', mods='CTRL', action=act.ActivateTab(8)},
    {key='t', mods='CTRL|SHIFT', action=new_tab},
    {key='n', mods='CTRL|SHIFT', action=open('host')},
    {key='t', mods='SUPER', action=new_tab},
    {key='RightArrow', mods='CTRL|ALT', action=right},
    {key='DownArrow', mods='CTRL|ALT', action=bottom},
    {key='5', mods='CTRL|ALT|SHIFT', action=right},
    {key="'", mods='CTRL|ALT|SHIFT', action=bottom},
    {key='%', mods='CTRL|ALT|SHIFT', action=right},
    {key='"', mods='CTRL|ALT|SHIFT', action=bottom},
    {key='%', mods='CTRL|ALT', action=right},
    {key='"', mods='CTRL|ALT', action=bottom},
    {key='PageUp', mods='CTRL|ALT', action=act.ScrollToPrompt(-1)},
    {key='PageDown', mods='CTRL|ALT', action=act.ScrollToPrompt(1)},
    {key='c', mods='CTRL|ALT', action=copy_output},
    {key='Space', mods='CTRL|ALT', action=act.ActivateCommandPalette},
    {key='v', mods='CTRL|ALT', action=paste(true)},
    {key='v', mods='CTRL', action=safe_paste},
    {key='v', mods='CTRL|SHIFT', action=safe_paste},
    {key='v', mods='SUPER', action=safe_paste},
    {key='Paste', mods='NONE', action=safe_paste},
    {key='Insert', mods='SHIFT', action=safe_paste},
    {key='Enter', mods='ALT', action=act.DisableDefaultAssignment},
    {key='F11', mods='NONE', action=act.ToggleFullScreen},
    {key='-', mods='CTRL', action=act.DisableDefaultAssignment},
    {key='p', mods='CTRL|SHIFT', action=act.DisableDefaultAssignment},
  }
  table.insert(config.keys,{key='h',mods='CTRL|ALT',action=open('host')})
  table.insert(config.keys,{key='e',mods='CTRL|ALT',action=edit_project})
  table.insert(config.keys,{key='w',mods='CTRL|SHIFT',action=act.CloseCurrentTab{confirm=true}})
  table.insert(config.keys,{key='Tab',mods='CTRL',action=act.ActivateTabRelative(1)})
  table.insert(config.keys,{key='Tab',mods='CTRL|SHIFT',action=act.ActivateTabRelative(-1)})
  nav.install(config,layout,spawn)
  if not nav.terminal and os.getenv('PIW_MODE') ~= 'host' then
    table.insert(config.keys,{key='s',mods='CTRL|SHIFT',action=shell})
    table.insert(config.keys,{key='p',mods='CTRL|ALT',action=sessions})
    table.insert(config.keys,{key='n',mods='CTRL|ALT',action=pi})
  end
  wezterm.on('augment-command-palette',function()
    local items = {
      {brief='Choose a project or Windows folder',action=projects},
      {brief='Open current directory in VS Code',action=edit_project},
      {brief='Switch open tab',action=nav.tabs},
      {brief='Resume Windows tabs',action=nav.windows},
      {brief='Save or open a named layout',action=nav.layouts},
      {brief='Rename tab or clear its name',action=rename},
      {brief='New tab in this directory',action=new_tab},
      {brief='Split shell to the right',action=right},
      {brief='Split shell below',action=bottom},
      {brief='Copy last command output',action=copy_output},
    }
    table.insert(items,{brief='New Windows PowerShell tab',action=open('host')})
    if nav.recent_enabled then table.insert(items,{brief='Recent Windows folders',action=nav.recent}) end
    if not nav.terminal and os.getenv('PIW_MODE') ~= 'host' then
      table.insert(items,{brief='Open sandbox shell',action=shell})
      table.insert(items,{brief='New independent Pi session',action=pi})
      table.insert(items,{brief='Switch or resume a Pi session',action=sessions})
    end
    return items
  end)

  -- Keep Kitty keyboard mode disabled for Windows. Shift bypasses mouse reporting in TUIs.
  local bindings = {
    {event={Up={streak=1,button='Left'}},mods='NONE',action=act.CompleteSelection('Clipboard')},
    {event={Down={streak=3,button='Left'}},mods='NONE',action=act.SelectTextAtMouseCursor('SemanticZone')},
    {event={Up={streak=3,button='Left'}},mods='NONE',action=act.CompleteSelection('Clipboard')},
    {event={Down={streak=1,button='Right'}},mods='NONE',action=safe_paste},
    {event={Down={streak=1,button='Right'}},mods='SHIFT',action=safe_paste},
    {event={Up={streak=1,button='Left'}},mods='CTRL',action=act.OpenLinkAtMouseCursor},
    {event={Up={streak=1,button='Left'}},mods='CTRL|SHIFT',action=act.OpenLinkAtMouseCursor},
  }
  config.mouse_bindings = bindings

  -- Fullscreen Pi captures mouse events and tries to copy inside Linux. Keep
  -- selection and paste on Windows, leaving wheel events with the transcript.
  -- The override only applies while a Pi pane has focus, so editors started
  -- from a shell keep their normal mouse bindings.
  local pi_mouse = {}
  for _,binding in ipairs(bindings) do table.insert(pi_mouse,binding) end
  for streak,unit in ipairs({'Cell','Word','Line'}) do
    for event,action in pairs({
      Down=act.SelectTextAtMouseCursor(unit),
      Drag=act.ExtendSelectionToMouseCursor(unit),
      Up=act.CompleteSelection('Clipboard'),
    }) do
      table.insert(pi_mouse,{event={[event]={streak=streak,button='Left'}},
        mods='NONE',mouse_reporting=true,action=action})
    end
  end
  table.insert(pi_mouse,{event={Down={streak=1,button='Right'}},mods='NONE',
    mouse_reporting=true,action=act.PasteFrom('Clipboard')})
  -- Swallow the entire Ctrl gesture. Forwarding Down without its matching
  -- Up leaves Pi tracking a selection even after the link has opened.
  for _,reporting in ipairs({false,true}) do
    for streak=1,3 do
      for _,event in ipairs({'Down','Drag','Up'}) do
        -- The ordinary Ctrl+release is already in bindings above.
        if reporting or event~='Up' or streak~=1 then
          table.insert(pi_mouse,{event={[event]={streak=streak,button='Left'}},mods='CTRL',
            mouse_reporting=reporting,action=event=='Up' and streak==1 and act.OpenLinkAtMouseCursor or act.Nop})
        end
      end
    end
  end
  local mouse_version = 'ctrl-link-v2:'..links.rules[#links.rules].regex
  function layout.sync_mouse(window,kind)
    local id = 'piw_mouse_'..window:mux_window():window_id()
    -- Reapply the window override when a reload changes the path rules.
    local active = kind == 'attach' and mouse_version or kind=='host' and 'windows-links-v1' or false
    if (G[id] or false) == active then return end
    local overrides = window:get_config_overrides() or {}
    overrides.mouse_bindings = kind=='attach' and pi_mouse or nil
    overrides.hyperlink_rules = kind=='attach' and links.rules or kind=='host' and links.windows or nil
    G[id] = active
    window:set_config_overrides(overrides)
  end
end
