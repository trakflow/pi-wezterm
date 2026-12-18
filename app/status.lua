local w = require 'wezterm'
local G = w.GLOBAL
-- Nightfox surfaces and accents. Keep the terminal palette itself unchanged.
local rail, inactive, hover, active = '#131a24', '#212e3f', '#29394f', '#39506b'
local white, blue, amber, green, red = '#e4e4e8', '#86abdc', '#e0c989', '#9ac6a9', '#ee8690'
local left, right = utf8.char(0xe0b2), utf8.char(0xe0b0)
local states = {
  starting={'starting','#dbc074'}, busy={'running','#81b29a'}, working={'working','#81b29a'},
  waiting={'waiting','#dbc074'}, failed={'failed','#e06c75'}, done={'done','#81b29a'},
  idle={'','#cdcecf'}, ok={'','#cdcecf'}, connected={'connected','#719cd6'}
}

local function fit(text, cells)
  if cells < 1 then return '' end
  if w.column_width(text) <= cells then return text end
  return w.truncate_right(text,cells-1)..'…'
end

local function activity(pane, vars)
  local state, p = vars.PIW_STATE, pane.progress
  if state == 'failed' or state == 'waiting' then return states[state][1], states[state][2] end
  if type(p) == 'table' then
    if p.Error then return 'error',red end
    if p.Percentage then return tostring(p.Percentage)..'%',green end
  elseif p == 'Indeterminate' then return '…',green end
  local entry = states[state] or states.starting
  return entry[1],entry[2]
end

-- The Pi extension sends either a routing state or an allowlisted model ID.
local function model_label(value)
  if value == 'auto' then return 'Jev Auto' end
  if value == 'routing' then return 'Jev …' end
  if value == 'failed' then return 'Jev failed' end
  if type(value) ~= 'string' or #value > 167 then return '' end
  local mode,id = value:match('^(%a+):([%w%._/%+:%-]+)$')
  if mode == 'jev' then return 'Jev → '..id end
  if mode == 'manual' then return 'Manual · '..id end
  return ''
end

local function segment(items,bg,fg,text)
  table.insert(items,{Foreground={Color=bg}})
  table.insert(items,{Text=left})
  table.insert(items,{Background={Color=bg}})
  table.insert(items,{Foreground={Color=fg}})
  table.insert(items,{Text=' '..text..' '})
end

return function(layout)
  local function label(vars)
    if vars.PIW_KIND == 'picker' then return 'Projects' end
    local host_shell = vars.PIW_KIND == 'host'
    local dir = layout.valid_dir(vars.PIW_DIR,vars.PIW_KIND) or ''
    local folder = layout.clean_name(dir:match('([^\\/]+)[\\/]*$') or dir)
    if vars.PIW_KIND == 'setup' then return 'Setup' end
    if not host_shell and vars.PIW_KIND ~= 'shell' then
      return 'Pi '..(layout.valid_session(vars.PIW_SESSION) or '1')
    end
    local app = vars.PIW_APP or ''
    if vars.PIW_STATE == 'busy' and #app <= 36 and app:match('^[%w%.%+_%-]+$') then
      return app..(folder ~= '' and ' · '..folder or '')
    end
    if folder == '' then return host_shell and 'PowerShell' or 'Bash' end
    return folder
  end

  w.on('format-tab-title',function(tab,tabs,_,_,hovered,max_width)
    local pane = tab.active_pane
    local vars = layout.vars(pane,true)
    local name = layout.clean_name(tab.tab_title)
    if name == '' then name = label(vars) end
    if vars.PIW_PROFILE then name = vars.PIW_PROFILE..' · '..name
    elseif vars.PIW_KIND == 'host' then name = 'Win · '..name end
    local text,color = activity(pane,vars)
    local index = tostring(tab.tab_index+1)
    local width = math.min(max_width or 32,G.piw_tab_limit or 32)
    local bg = tab.is_active and active or hovered and hover or inactive
    if width < 10 then
      -- Keep the number and a progress or activity indicator in crowded windows.
      local room = width - #index - 1
      local detail = text:match('%%$') and text or text ~= '' and '●' or fit(name,room)
      if w.column_width(detail) > room then detail = room >= 1 and '●' or '' end
      return {
        {Background={Color=bg}}, {Foreground={Color=white}}, {Text=w.truncate_right(index,width)},
        {Foreground={Color=color}}, {Text=detail ~= '' and ' '..detail or ''},
      }
    end
    local body = width - #index - 4
    local suffix = text ~= '' and ' '..text or ''
    if w.column_width(suffix) >= body then
      suffix = text ~= '' and (text:match('%%$') and suffix or ' ●') or ''
    end
    if w.column_width(suffix) > body then suffix = '' end
    local title = fit(name, body-w.column_width(suffix))
    return {
      {Background={Color=bg}}, {Foreground={Color=tab.is_active and white or blue}},
      {Attribute={Intensity=tab.is_active and 'Bold' or 'Normal'}}, {Text=' '..index..' '},
      {Attribute={Intensity='Normal'}}, {Foreground={Color=white}}, {Text=title},
      {Foreground={Color=color}}, {Text=suffix..' '},
      {Background={Color=rail}}, {Foreground={Color=bg}}, {Text=right},
    }
  end)

  local function notify_label(vars)
    return (vars.PIW_PROFILE or 'Windows')..' · '..label(vars)
  end

  local function status(window,pane,vars,state)
    local id = tostring(pane:pane_id())
    if G['state'..id] == state then return end
    G['state'..id] = state
    local busy = state == 'busy' or state == 'working'
    local started = G['started'..id] or 0
    local pid = tonumber(vars.PIW_PID)
    if pid then
      G['confirm'..pid] = busy or state == 'waiting' or state == 'starting' or not states[state]
    end
    if busy then
      if started == 0 then G['started'..id] = os.time() end
      return
    end
    G['started'..id] = 0
    local notify = state == 'waiting' or (started > 0 and
      (vars.PIW_KIND == 'attach' or os.time()-started >= 10) and
      (state == 'failed' or state == 'ok' or state == 'done'))
    if not notify then return end
    if window:is_focused() and window:active_pane():pane_id() == pane:pane_id() then return end
    local text = state == 'waiting' and 'Waiting for input' or state == 'failed' and 'Failed' or 'Finished'
    window:toast_notification('Pi WezTerm',notify_label(vars)..' — '..text,nil,5000)
  end

  -- A hidden Windows launcher can take a moment to contact the remote editor.
  -- Show the requested target immediately, without relying on Windows toasts.
  function layout.editor_notice(window,pane,file,position)
    local id = window:mux_window():window_id()
    local name = layout.clean_name(file:match('[^/]+$'))
    local message = 'Opening in VS Code · '..name..(position and ':'..position or '')
    G['piw_editor_'..id] = {pane=pane:pane_id(),until_time=os.time()+3}
    G['piw_bar_'..id] = false
    local items = {}
    segment(items,active,white,fit(message,math.max(0,window:active_tab():get_size().cols-16)))
    window:set_right_status(w.format(items))
  end

  -- Keep cache entries per window. Tab selection and OSC events can fire much
  -- faster than the refresh interval. No shell commands run in the renderer.
  local function render(window)
    local mux = window:mux_window()
    local tabs = mux:tabs()
    local pane,tab = window:active_pane(),window:active_tab()
    if #tabs == 0 or not pane or not tab then return end
    local current = layout.vars(pane)
    layout.sync_mouse(window,current.PIW_KIND)
    local profile = current.PIW_PROFILE
    local host_shell = not profile
    local model, only, multiple = '', nil, false
    for _,tab in ipairs(tabs) do
      for _,pane in ipairs(tab:panes()) do
        local v = layout.vars(pane)
        if v.PIW_STATE and v.PIW_PID then status(window,pane,v,v.PIW_STATE) end
        if not host_shell and v.PIW_PROFILE == profile and v.PIW_KIND == 'attach' then
          local session = v.PIW_SESSION or '1'
          if only and only ~= session then multiple = true end
          only = session
          model = model_label(v.PIW_MODEL)
        end
      end
    end
    if current.PIW_KIND == 'attach' and not host_shell then
      model = model_label(current.PIW_MODEL)
    elseif multiple or current.PIW_KIND == 'setup' then
      model = ''
    end
    local cols = tab:get_size().cols
    local root = not host_shell and current.PIW_GUEST == 'root'
    local count = current.PIW_KIND == 'attach' and tonumber((current.PIW_AGENTS or ''):match('^%d%d?%d?%d?$')) or 0
    local agents = count > 0 and (count == 1 and '1 agent' or tostring(count)..' agents') or ''
    local cache = 'piw_bar_'..mux:window_id()
    local key = 'piw_editor_'..mux:window_id()
    local notice = G[key]
    if notice then
      if notice.pane == pane:pane_id() and os.time() < notice.until_time then return end
      G[key] = false
    end
    local branch = (current.PIW_KIND == 'attach' or current.PIW_KIND == 'shell') and current.PIW_BRANCH or ''
    if type(branch) ~= 'string' or #branch > 110 or not branch:match('^[%w_./ %-]+$') then branch = '' end
    local signature = table.concat({profile or current.PIW_KIND or '-',model,cols,#tabs,root and 'root' or '-',agents,branch},'|')
    if G[cache] == signature then return end

    local items = {{Background={Color=rail}}}
    if current.PIW_KIND == 'picker' then
      segment(items,active,white,'Ctrl+Shift+O · Projects')
    elseif host_shell then
      if cols >= 60 then segment(items,inactive,white,'PowerShell 7') end
      segment(items,blue,rail,'WINDOWS')
    else
      local compact = cols < 92
      local target = (compact and 'SBX ' or 'SANDBOX · ')..fit(profile,compact and 10 or 20)
      local budget = math.max(0,cols - w.column_width(target) - 18 - #tabs*3)
      if agents ~= '' and budget >= #agents+3 then
        segment(items,inactive,green,agents)
        budget = budget - #agents - 3
      end
      local room = budget - (model ~= '' and math.min(24,w.column_width(model)+3) or 0)
      if branch ~= '' and room >= 10 then
        local tag = fit(branch,math.min(room-3,27))
        segment(items,inactive,branch:match('^REVIEW') and amber or blue,tag)
        budget = budget - w.column_width(tag) - 3
      end
      if model ~= '' then
        if budget >= 8 then segment(items,inactive,model=='Jev failed' and red or white,fit(model,budget)) end
      end
      segment(items,active,white,target)
      segment(items,root and amber or blue,rail,root and 'ROOT' or 'START')
    end
    local cells = 0
    for _,item in ipairs(items) do if item.Text then cells=cells+w.column_width(item.Text) end end
    G.piw_tab_limit = math.max(2,math.min(32,math.floor((cols-cells-5)/#tabs)))
    window:set_right_status(w.format(items))
    G[cache] = signature
  end

  local function refresh(window)
    -- A tab or pane can close between listing it and reading its data.
    -- Leave the cache intact and let the next tick read the new layout.
    local ok,err = pcall(render,window)
    if not ok and not tostring(err):find('id %d+ not found in mux') then error(err,0) end
  end

  w.on('user-var-changed',function(window,pane,key,value)
    if key == 'PIW_STATE' then status(window,pane,layout.vars(pane),value) end
    if key == 'PIW_DIR' then layout.save(window) end
    if key == 'PIW_MODEL' or key == 'PIW_GUEST' or key == 'PIW_AGENTS' or key == 'PIW_BRANCH' then refresh(window) end
  end)
  w.on('update-status',refresh)
  w.on('window-config-reloaded',function(window)
    G['piw_bar_'..window:mux_window():window_id()] = false
  end)
  w.on('mux-is-process-stateful',function(proc)
    return G['confirm'..proc.pid] ~= false
  end)
end
