-- Only geometry, explicit tab names, roles, Pi session numbers and paths.
local w = require 'wezterm'
local M = {}
local mode = os.getenv('PIW_MODE')
local mixed, host = mode == 'tabs', mode == 'host'
local profile = os.getenv('PIW_PROFILE')
local layouts = w.config_dir .. '/../layouts/'
local profiles = w.config_dir .. '/../profiles/'
local G = w.GLOBAL

function M.project(name)
  return type(name)=='string' and #name <= 36 and name:match('^[a-z][a-z0-9%-]*$')
end
if not M.project(profile) then profile = nil end
local id = mixed and 'workspace' or host and 'windows' or 'sandbox-'..(profile or 'demo')
local path = layouts .. id .. '.json'
local function box(name)
  if not M.project(name) then return end
  local record = profiles..'piw-'..name..'.box'
  local ready = io.open(record..'.ready','rb')
  if not ready then return end
  ready:close()
  local f = io.open(record,'rb')
  if not f then return end
  local value = f:read(128)
  f:close()
  if value and value:sub(1,-13) == 'piw-'..name..'-' and value:sub(-12):match('^[0-9a-f]+$') then return value end
end
M.box = box

-- Closing the active pane after switching tabs can kill the new session.
-- Only the waiting launcher for this window consumes this one-shot signal.
function M.dismiss(pane)
  local token = os.getenv('PIW_WELCOME_TOKEN') or ''
  if #token ~= 32 or not token:match('^[a-f0-9]+$') then return end
  local binding = G['piw_target_'..pane:pane_id()]
  if not binding or binding.kind ~= 'picker' then return end
  local f = io.open(w.config_dir..'/../requests/'..token..'.dismiss','wb')
  if f then f:close() end
end

-- The launcher binds the project to the mux pane. Never trust terminal output
-- to select a Windows process or a different project's file transfer target.
function M.bind(pane, leaf)
  if not pane or not mixed then return end
  G['piw_target_'..pane:pane_id()] = {kind=leaf.kind,profile=leaf.profile,box=leaf.box or box(leaf.profile)}
end
function M.vars(pane, formatted)
  local v = formatted and (pane.user_vars or {}) or pane:get_user_vars()
  local pid = formatted and pane.pane_id or not formatted and pane.pane_id and pane:pane_id()
  local binding = pid and G['piw_target_'..pid]
  if binding then
    v.PIW_PROFILE = binding.profile
    v.PIW_BOX = binding.box
    if binding.kind ~= 'setup' or v.PIW_KIND ~= 'attach' then v.PIW_KIND = binding.kind end
  elseif mixed then
    v.PIW_PROFILE, v.PIW_KIND = nil, 'picker'
  elseif not host then v.PIW_PROFILE = profile end
  return v
end

function M.clean_name(name)
  if type(name) ~= 'string' then return '' end
  name = name:gsub('%c',' '):gsub('\194[\128-\159]',''):gsub('\226\128[\170-\174]','')
             :gsub('\226\129[\166-\169]',''):match('^%s*(.-)%s*$')
  local short = w.truncate_right(name,48)
  if #short > 256 then return '' end
  return short
end

function M.valid_dir(dir,kind)
  if type(dir) ~= 'string' or #dir > 4096 or dir:find('%c') then return nil end
  if kind == 'host' or (not kind and host) then
    if dir:match('^%a:[/\\]') then return dir end
  elseif dir:sub(1, 1) == '/' then return dir end
end

function M.valid_session(value)
  return type(value) == 'string' and #value <= 8 and value:match('^[1-9]%d*$') or nil
end

-- Reconstruct the nested splits from the rectangles reported by the mux.
-- A split boundary spans its entire parent and never crosses a pane.
local function tree(items)
  if #items == 1 then return items[1].leaf end
  for _, axis in ipairs({{'left','width','Right'}, {'top','height','Bottom'}}) do
    local pos, size = axis[1], axis[2]
    table.sort(items, function(a,b) return a[pos] < b[pos] end)
    local low, high = items[1][pos], 0
    local edge, cut = low
    for i, item in ipairs(items) do
      if item[pos] > edge and not cut then cut = i end
      edge = math.max(edge, item[pos] + item[size])
      high = math.max(high, edge)
    end
    if cut then
      local a, b = {}, {}
      for i, v in ipairs(items) do table.insert(i < cut and a or b, v) end
      return {direction=axis[3], fraction=(high-items[cut][pos])/(high-low),
              first=tree(a), second=tree(b)}
    end
  end
  error('Pane geometry is temporarily unavailable')
end
M.tree = tree

local function valid(s, expected)
  expected = expected or id
  local workspace = expected == 'workspace'
  if type(s) ~= 'table' or s.version ~= (workspace and 2 or 1) or s.id ~= expected or type(s.tabs) ~= 'table'
    or #s.tabs == 0 or #s.tabs > 64 then return false end
  local count, target = 0, nil
  local function check(n, depth)
    if depth > 32 or type(n) ~= 'table' then return false end
    if n.direction then
      return (n.direction == 'Right' or n.direction == 'Bottom') and
        type(n.fraction) == 'number' and n.fraction > 0 and n.fraction < 1 and
        check(n.first,depth+1) and check(n.second,depth+1)
    end
    count = count + 1
    if count > 128 or (n.dir and not M.valid_dir(n.dir,n.kind)) then return false end
    if workspace then
      local key = n.kind == 'host' and '@host' or n.profile
      if target and target ~= key then return false end
      target = key
      if n.kind == 'host' then return n.profile == nil and n.session == nil end
      if not M.project(n.profile) or type(n.box) ~= 'string' then return false end
    elseif expected == 'windows' then return n.kind == 'host' and n.session == nil end
    if n.kind == 'shell' then return n.session == nil end
    -- Older layouts have no session field and point to the original Pi.
    return n.kind == 'attach' and (n.session == nil or M.valid_session(n.session) ~= nil)
  end
  for _, t in ipairs(s.tabs) do
    target = nil
    if not check(t,0) or (t.name ~= nil and t.name ~= M.clean_name(t.name)) then return false end
  end
  return type(s.active) == 'number' and s.tabs[s.active] ~= nil
end
M.valid = valid

local function read(filename,expected)
  local f = io.open(filename, 'rb')
  if not f then return end
  local data = f:read(1024 * 1024+1)
  f:close()
  if not data or #data>1024*1024 then return end
  local ok, result = pcall(w.json_parse, data or '')
  if ok and valid(result,expected) then return result end
end

local function first(node)
  while node.direction do node = node.first end
  return node
end

local function has_pi(n)
  if n.direction then return has_pi(n.first) or has_pi(n.second) end
  return n.kind == 'attach'
end

local function available(n)
  if n.direction then return available(n.first) and available(n.second) end
  if M.terminal_only then return n.kind=='host' end
  if n.kind == 'host' then return true end
  if box(n.profile) ~= n.box then return false end
  -- Resolve-PiwSession always starts Pi 1 at /work. Other sessions require
  -- their own saved directory, which may have changed since the snapshot.
  if n.kind == 'attach' and n.session and n.session ~= '1' then
    local record=profiles..'piw-'..n.profile..'.box.sessions/'..n.session
    local marker=io.open(record..'.archived','rb')
    if marker then marker:close(); return false end
    local f=io.open(record..'.dir','rb')
    if not f then return false end
    local dir=f:read(4097)
    f:close()
    return M.valid_dir(dir,'attach') ~= nil
  end
  return true
end

local function project_path(name) return layouts..'sandbox-'..name..'.json' end

local function snapshot(target, text)
  assert(#text<=1024*1024,'Layout is too large')
  local tmp, prev = target .. '.tmp', target .. '.previous'
  local file = assert(io.open(tmp,'wb'))
  local written = file:write(text)
  local closed = file:close()
  assert(written and closed, 'Could not write layout')
  if read(target) then
    os.remove(prev)
    assert(os.rename(target,prev))
  else
    os.remove(target)
  end
  assert(os.rename(tmp,target))
end

-- Keep the previous Windows group separate from a fresh "open here" tab.
-- A split or directory change in the new tab must not rotate the old group away.
local held = layouts..'windows-resume.json'
local latest = layouts..'windows-last.json'
local function windows_only(state)
  local result={version=2,id='workspace',tabs={},active=1}
  if state then
    for i,node in ipairs(state.tabs) do
      if first(node).kind=='host' then
        table.insert(result.tabs,node)
        if i==state.active then result.active=#result.tabs end
      end
    end
  end
  if #result.tabs>0 then return result end
end

local function saved_windows()
  if not mixed or G.piw_windows_open then return end
  return windows_only(read(held)) or windows_only(read(path) or read(path..'.previous'))
      or windows_only(read(latest) or read(latest..'.previous'))
end

function M.has_windows() return saved_windows()~=nil end

-- Keep a project recoverable after the user closes its last tab. A narrow
-- launch (host or one named project) must not discard the rest of the window.
local function save_projects(state)
  local groups = {}
  for i,node in ipairs(state.tabs) do
    local key = first(node).profile or '@host'
    local group = groups[key] or {version=2,id='workspace',tabs={},active=1}
    groups[key] = group
    table.insert(group.tabs,node)
    if i == state.active then group.active = #group.tabs end
  end
  -- The last Windows tab can close while a sandbox keeps the mux alive.
  if not groups['@host'] then G.piw_windows_open=false end
  for name,group in pairs(groups) do
    if name == '@host' then
      if G.piw_keep_windows and not G.piw_windows_open then
        if not windows_only(read(held)) then snapshot(held,G.piw_keep_windows) end
        G.piw_keep_windows=false
      elseif not windows_only(read(held)) then
        G.piw_windows_open=true
      end
      local text=w.json_encode(group)
      if G.piw_host_saved~=text then snapshot(latest,text); G.piw_host_saved=text end
    else
      local text = w.json_encode(group)
      if G['piw_saved_'..name] ~= text then
        snapshot(project_path(name),text)
        G['piw_saved_'..name] = text
      end
    end
  end
  if G.piw_deferred then
    local keep = {}
    for _,node in ipairs(w.json_parse(G.piw_deferred)) do
      if not groups[first(node).profile or '@host'] and available(node) then
        table.insert(keep,node)
        table.insert(state.tabs,node)
      end
    end
    G.piw_deferred = #keep>0 and w.json_encode(keep) or false
  end
end

local function save(window)
  if G.piw_restoring or G.piw_skip_save then return end
  local mux = window:mux_window()
  if G.piw_owner and G.piw_owner ~= mux:window_id() then return end
  local state = {version=mixed and 2 or 1, id=id, tabs={}, active=1}
  local count = 0
  for _, tab in ipairs(mux:tabs_with_info()) do
    local panes = tab.tab:panes_with_info()
    if #panes == 0 then return end
    local items = {}
    for _, p in ipairs(panes) do
      local v = M.vars(p.pane)
      -- Do not overwrite a known-good layout while children are still starting.
      local dir=v.PIW_DIR
      if v.PIW_KIND=='host' and dir=='' then dir=w.home_dir end
      if not v.PIW_KIND or not M.valid_dir(dir,v.PIW_KIND) then return end
      local leaf = {kind=v.PIW_KIND, dir=dir, focused=p.is_active}
      if mixed and leaf.kind ~= 'host' then
        leaf.profile, leaf.box = v.PIW_PROFILE, v.PIW_BOX or box(v.PIW_PROFILE)
        if not leaf.box or leaf.box ~= box(leaf.profile) then return end
        if not v.PIW_BOX then M.bind(p.pane,leaf) end
      end
      if leaf.kind == 'attach' then leaf.session = v.PIW_SESSION or '1' end
      count = count + 1
      table.insert(items,{left=p.left,top=p.top,width=p.width,height=p.height,leaf=leaf})
    end
    local node = tree(items)
    local name = M.clean_name(tab.tab:get_title())
    if name ~= '' then node.name = name end
    table.insert(state.tabs,node)
    if tab.is_active then state.active = #state.tabs end
  end
  if not valid(state) then return end
  -- On shutdown the mux removes children one by one. Save an intentional pane
  -- close only once the smaller layout has remained open for two seconds.
  if count < (G.piw_count or 0) then
    if G.piw_smaller ~= count then
      local changed = os.time()
      G.piw_smaller, G.piw_changed = count, changed
      -- An idle background window may not get another status refresh.
      -- Re-read the live window, never save a captured shutdown snapshot.
      w.time.call_after(2,function()
        if G.piw_smaller ~= count or G.piw_changed ~= changed then return end
        local ok,live = pcall(window.mux_window,window)
        if ok and live then M.save(window) end
      end)
      return
    end
    if os.time() - G.piw_changed < 2 then return end
  end
  G.piw_count, G.piw_smaller = count, 0
  local text = w.json_encode(state)
  if text == G.piw_saved then return text end
  if mixed then save_projects(state) end
  assert(valid(state),'Too many tabs to save this workspace')
  snapshot(path,w.json_encode(state))
  G.piw_saved = text
  return text
end

local function named(label)
  local key=type(label)=='string' and label:lower()
  if M.project(key) then return layouts..'named-'..key..'.json',key end
end

function M.names()
  local names={}
  local ok,paths=pcall(w.read_dir,layouts)
  for _,file in ipairs(ok and paths or {}) do
    local name=file:match('[/\\]named%-([a-z][a-z0-9%-]*)%.json$')
    if M.project(name) then table.insert(names,name) end
  end
  table.sort(names)
  return names
end
function M.forget_named(label)
  local file,key=named(label)
  if not file then return false end
  os.remove(file..'.previous')
  G['piw_named_'..key]=false
  return os.remove(file)
end

function M.save_named(window,label,replace)
  local file,key=named(label)
  if not mixed or not file then return false,'Use 1–36 letters, digits or hyphens, starting with a letter.' end
  if not replace and read(file) then return false,'exists' end
  local ok,text=pcall(save,window)
  if not ok or not text then return false,'Wait for each prompt before saving this window.' end
  if not pcall(snapshot,file,text) then return false,'Could not write the layout.' end
  G['piw_named_'..key]=false
  return true,'Saved layout '..key
end

function M.save(window)
  local ok, err = pcall(save,window)
  if not ok and G.piw_last_save_error ~= tostring(err) then
    G.piw_last_save_error = tostring(err)
    w.log_error(err)
    window:toast_notification('Pi WezTerm','Could not save the tab layout. The last snapshot is retained.',nil,5000)
  end
end

local function restore(state, command, win)
  local selected
  local function split(pane,node)
    if not node.direction then return node.focused and pane or nil end
    local spec = command(first(node.second))
    spec.direction, spec.size = node.direction, node.fraction
    local other = pane:split(spec)
    M.bind(other,first(node.second))
    local a, b = split(pane,node.first), split(other,node.second)
    return a or b
  end
  for index, node in ipairs(state.tabs) do
    local spec = command(first(node))
    local tab, pane
    if not win then
      tab, pane, win = w.mux.spawn_window(spec)
      G.piw_owner = win:window_id()
    else
      tab, pane = win:spawn_tab(spec)
    end
    M.bind(pane,first(node))
    if node.name then tab:set_title(node.name) end
    local focused = split(pane,node)
    if focused then focused:activate() end
    if index == state.active then selected = tab end
  end
  selected:activate()
end

local function state_for(name,logon)
  local state = read(path) or read(path..'.previous')
  if not mixed then return state end
  local filtered,allowed,order,seen = {tabs={},active=1},{},{},{}
  if logon then
    for p in (os.getenv('PIW_LOGON_PROFILES') or ''):gmatch('[^,]+') do
      if M.project(p) and not allowed[p] then table.insert(order,p); allowed[p]=true end
    end
    table.sort(order)
  end
  local function include(node,active)
    table.insert(filtered.tabs,node)
    if active then filtered.active = #filtered.tabs end
    if has_pi(node) then seen[first(node).profile]=true end
  end
  if state then
    for i,node in ipairs(state.tabs) do
      local key = first(node).profile
      if (not name or key==name) and (not logon or not key or allowed[key]) and available(node) then
        include(node,i==state.active)
      end
    end
  end
  local function recover(p)
    if seen[p] or M.terminal_only then return end
    local identity=box(p)
    if not identity then return end
    local file=project_path(p)
    local saved=read(file) or read(file..'.previous')
    local present=false
    for _,node in ipairs(filtered.tabs) do if first(node).profile==p then present=true end end
    if saved and not present then
      for i,node in ipairs(saved.tabs) do
        if first(node).profile==p and available(node) then include(node,name and i==saved.active) end
      end
    end
    if not seen[p] then
      include({kind='attach',profile=p,box=identity,session='1',dir='/work'},name~=nil)
    end
  end
  if name then recover(name) end
  for _,p in ipairs(order) do recover(p) end
  if #filtered.tabs > 0 then return filtered end
end
function M.has_saved() return state_for() ~= nil end
function M.install(command)
  local function apply(state,win)
    if not state then return false end
    G.piw_restoring = true
    local ok, err = pcall(restore,state,command,win)
    G.piw_restoring = false
    if not ok then
      G.piw_skip_save = true
      w.log_error('Restore incomplete. Keeping previous layout: '..tostring(err))
    end
    return ok
  end
  function M.restore(win,name,logon)
    local state=state_for(name,logon)
    if not apply(state,win) then return false end
    if mixed and windows_only(state) then
      G.piw_keep_windows=false
      G.piw_windows_open=not windows_only(read(held))
    end
    return true
  end
  function M.restore_windows(win)
    if not apply(saved_windows(),win) then return false end
    G.piw_windows_open=true
    G.piw_keep_windows=false
    os.remove(held)
    return true
  end
  function M.open_named(win,label)
    local file,key=named(label)
    if not mixed or not file then return false,'Invalid layout name.' end
    local state=read(file) or read(file..'.previous')
    if not state then return false,'Layout unavailable.' end
    local attached,live={},{}
    local function session_key(profile,number) return profile..':'..(number or '1') end
    for _,tab in ipairs(win:tabs()) do
      for _,pane in ipairs(tab:panes()) do
        local v=M.vars(pane)
        live[tostring(pane:pane_id())]=true
        if v.PIW_PROFILE and v.PIW_KIND=='attach' then
          attached[session_key(v.PIW_PROFILE,v.PIW_SESSION)]=true
        end
      end
    end
    for _,pid in ipairs(G['piw_named_'..key] or {}) do
      if live[pid] then return false,'This layout is already open.' end
    end
    local function conflict(n)
      if n.direction then return conflict(n.first) or conflict(n.second) end
      if n.kind=='attach' then
        local session=session_key(n.profile,n.session)
        if attached[session] then return true end
        attached[session]=true
      end
    end
    for _,node in ipairs(state.tabs) do
      if not available(node) then return false,'A saved sandbox or session is unavailable.' end
      if conflict(node) then return false,'A Pi session in this layout is already open.' end
    end
    if #win:tabs()+#state.tabs>64 then return false,'Too many tabs to open this layout.' end
    if not apply(state,win) then return false,'Incomplete restore.' end
    local added={}
    for _,tab in ipairs(win:tabs()) do
      for _,pane in ipairs(tab:panes()) do
        local pid=tostring(pane:pane_id())
        if not live[pid] then table.insert(added,pid) end
      end
    end
    G['piw_named_'..key]=added
    return true
  end
  w.on('gui-startup', function(cmd)
    if cmd and cmd.args and #cmd.args > 0 then return end
    local action = os.getenv('PIW_LAUNCH')
    if mixed and action ~= 'restore' and action ~= 'all' then
      local previous = state_for()
      G.piw_deferred = previous and w.json_encode(previous.tabs) or false
      local prior=saved_windows()
      G.piw_keep_windows=prior and w.json_encode(prior) or false
      if action=='windows' then
        if M.restore_windows(nil) then return end
        action='host'
      end
    end
    if os.getenv('PIW_FRESH') ~= '1' and (not mixed or action == 'restore' or action == 'project' or action=='all') then
      if M.restore(nil,action == 'project' and profile or nil,action == 'restore') then return end
    end
    if not mixed then return end
    local leaf = {kind='picker'}
    if action == 'host' then leaf = {kind='host',dir=os.getenv('PIW_HOST_DIR')}
    elseif action == 'project' and box(profile) then leaf = {kind='attach',profile=profile,session='1'}
    else G.piw_show_picker = true end
    local _, pane, win = w.mux.spawn_window(command(leaf))
    M.bind(pane,leaf)
    G.piw_owner = win:window_id()
  end)
  w.on('update-status',function(window)
    if not G.piw_owner then G.piw_owner = window:mux_window():window_id() end
    if G.piw_skip_save and not G.piw_warned then
      G.piw_warned = true
      window:toast_notification('Pi WezTerm','Incomplete restore. Layout preserved. Reopen with -Fresh to reset.',nil,6000)
    end
    M.save(window)
  end)
  w.on('window-focus-changed',function(window) M.save(window) end)
end
return M
