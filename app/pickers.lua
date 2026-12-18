-- Only read the local project index when a picker opens. Never poll the VM.
local w = require 'wezterm'
local act = w.action
local profiles = w.config_dir .. '/../profiles'

local function files(folder)
  local ok, paths = pcall(w.read_dir, folder)
  return ok and paths or {}
end

local function project_name(name)
  return type(name) == 'string' and #name <= 36 and name:match('^[a-z][a-z0-9%-]*$')
end

local function read(path)
  local f = io.open(path, 'rb')
  if not f then return end
  local text = f:read(4096)
  f:close()
  return text
end

return function(layout, spawn, nav)
  nav=nav or {}
  local function find(window,profile,id)
    local shell
    for _,tab in ipairs(window:mux_window():tabs()) do
      for _,pane in ipairs(tab:panes()) do
        local v = layout.vars(pane)
        if v.PIW_PROFILE == profile and v.PIW_KIND == 'shell' then shell=true end
        if v.PIW_PROFILE == profile and ((v.PIW_KIND == 'attach' and
           (not id or (v.PIW_SESSION or '1') == id)) or (not id and v.PIW_KIND == 'setup')) then return tab,pane end
      end
    end
    return nil,nil,shell
  end
  local function close_welcome(window,pane)
    if layout.vars(pane).PIW_KIND == 'picker' then layout.dismiss(pane) end
  end
  local function open_project(window,pane,name,fresh,allow_setup)
    if not project_name(name) then
      window:toast_notification('Pi WezTerm','Use a letter first, then letters, digits or hyphens. Maximum 36 characters.',nil,5000)
      return
    end
    local tab,existing,has_shell = find(window,name)
    if existing then
      tab:activate()
      existing:activate()
      close_welcome(window,pane)
      return
    end
    if not read(profiles..'/piw-'..name..'.box.ready') then
      if allow_setup then spawn(window,pane,'setup',nil,nil,name) end
      return
    end
    if not fresh and not has_shell and layout.restore and layout.restore(window:mux_window(),name) then
      close_welcome(window,pane)
      return
    end
    spawn(window,pane,'attach',nil,'1',name)
  end
  local create = act.PromptInputLine {
    description='New project  ·  Name your local sandbox, e.g. storefront',
    action=w.action_callback(function(window,pane,line)
      if line then open_project(window,pane,line:lower():match('^%s*(.-)%s*$'),false,true) end
    end),
  }
  local projects = w.action_callback(function(window,pane)
    local names, choices, seen = {}, {}, {}
    local active = layout.vars(pane)
    if active.PIW_KIND == 'picker' and layout.has_saved() then
      table.insert(choices,{id='@restore',label='Restore last tabs'})
    end
    if layout.has_windows() then table.insert(choices,{id='@windows',label='Resume Windows tabs'}) end
    for _,path in ipairs(nav.terminal and {} or files(profiles)) do
      local name = path:match('[/\\]piw%-([^/\\]+)%.box$') or path:match('[/\\]piw%-([^/\\]+)%.box%.pending$')
      if project_name(name) and not seen[name] then table.insert(names,name); seen[name]=true end
    end
    table.sort(names)
    for _,name in ipairs(names) do
      local note = name == active.PIW_PROFILE and '  ·  current' or find(window,name) and '  ·  open' or
        not read(profiles .. '/piw-' .. name .. '.box.ready') and '  ·  finish setup' or ''
      table.insert(choices,{id=name,label=name..note})
    end
    if not nav.terminal then table.insert(choices,{id='+',label='+  Create project'}) end
    table.insert(choices,{id='@host',label='Windows PowerShell 7'})
    if nav.recent_enabled then table.insert(choices,{id='@recent',label='Recent Windows folders'}) end
    table.insert(choices,{id='@tabs',label='Switch open tab'})
    table.insert(choices,{id='@layouts',label='Saved layouts'})
    window:perform_action(act.InputSelector {
      title='Pi WezTerm', choices=choices, fuzzy=true, fuzzy_description='Find a project or destination',
      action=w.action_callback(function(win,p,id)
        if id == '+' then win:perform_action(create,p)
        elseif id == '@host' then spawn(win,p,'host')
        elseif id == '@windows' then win:perform_action(nav.windows,p)
        elseif id == '@recent' then win:perform_action(nav.recent,p)
        elseif id == '@tabs' then win:perform_action(nav.tabs,p)
        elseif id == '@layouts' then win:perform_action(nav.layouts,p)
        elseif id == '@restore' then
          if layout.restore(win:mux_window()) then close_welcome(win,p) end
        elseif id then open_project(win,p,id,false,true) end
      end),
    },pane)
  end)

  local function dispatch(window)
    local tab = window:mux_window():active_tab()
    local pane = tab and tab:active_pane()
    if not pane then return end
    if w.GLOBAL.piw_show_picker then
      w.GLOBAL.piw_show_picker = false
      window:perform_action(projects,pane)
      return
    end
    for _,file in ipairs(files(w.config_dir..'/../requests')) do
      local token = file:match('[/\\]([0-9a-f]+)%.json$')
      if token and #token == 32 then
        local ok,r = pcall(w.json_parse,read(file) or '')
        if os.remove(file) and ok and type(r) == 'table' and type(r.time)=='number' and math.abs(os.time()-r.time) <= 30 then
          if r.action == 'picker' or r.action=='all' then window:perform_action(projects,pane)
          elseif r.action == 'host' then spawn(window,pane,'host',nil,nil,nil,layout.valid_dir(r.dir,'host'),r.prompt)
          elseif r.action == 'windows' then window:perform_action(nav.windows,pane)
          elseif r.action == 'project' and not nav.terminal then open_project(window,pane,r.profile,r.fresh,false) end
          return
        end
      end
    end
  end
  -- An InputSelector can pause status updates until the overlay exits. Keep
  -- launcher requests independent of that event, including on a cold start.
  if os.getenv('PIW_MODE') == 'tabs' then
    local watching = false
    w.on('window-config-reloaded',function(window)
      if watching then return end
      watching = true
      local function poll()
        local ok,err = pcall(dispatch,window)
        if not ok then w.log_error(tostring(err)) end
        w.time.call_after(0.75,poll)
      end
      w.time.call_after(0.25,poll)
    end)
  end
  local function remember(profile,id,title)
    if not project_name(profile) or not layout.valid_session(id) then return end
    local record = profiles .. '/piw-' .. profile .. '.box'
    local f = io.open(record..'.'..id..'.name','wb')
    if f then f:write(title); f:close() end
  end
  local sessions = w.action_callback(function(window,pane)
    local profile = layout.vars(pane).PIW_PROFILE
    if not project_name(profile) then window:perform_action(projects,pane); return end
    local record = profiles .. '/piw-' .. profile .. '.box'
    local ids, choices = {'1'}, {}
    for _,path in ipairs(files(record..'.sessions')) do
      local id = layout.valid_session(path:match('[/\\](%d+)%.dir$'))
      if id and id ~= '1' and not read(record..'.sessions/'..id..'.archived') then table.insert(ids,id) end
    end
    table.sort(ids,function(a,b) return tonumber(a) < tonumber(b) end)
    local titles = {}
    for _,id in ipairs(ids) do
      local tab = find(window,profile,id)
      local title = layout.clean_name(tab and tab:get_title() or read(record..'.'..id..'.name') or '')
      titles[id] = title
      local name = 'Pi '..id..(title ~= '' and '  ·  '..title or '')
      table.insert(choices,{id=id,label=name..(tab and '  ·  open' or '  ·  resume')})
    end
    table.insert(choices,{id='+',label='+  New Pi session · separate worktree in Git'})
    table.insert(choices,{id='review',label='Review current files · shared checkout, inspection only'})
    window:perform_action(act.InputSelector {
      title='Pi sessions  ·  '..profile, choices=choices, fuzzy=true, fuzzy_description='Find a session',
      action=w.action_callback(function(win,p,id)
        if id == '+' then spawn(win,p,'attach'); return end
        if id == 'review' then spawn(win,p,'attach',nil,'review'); return end
        if not id or not titles[id] then return end
        local tab,existing = find(win,profile,id)
        if existing then tab:activate(); existing:activate(); return end
        local opened = spawn(win,p,'attach',nil,id)
        if titles[id] ~= '' then opened:set_title(titles[id]) end
      end),
    },pane)
  end)
  return projects, sessions, remember
end
