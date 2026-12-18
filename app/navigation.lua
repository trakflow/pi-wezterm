-- Read only user-owned data. Never execute commands stored in a layout or preference.
local w=require 'wezterm'
local act=w.action
local function read(name)
  local f=io.open(w.config_dir..'/../'..name,'rb')
  if not f then return end
  local text=f:read(65536)
  f:close()
  return text
end
local function json(name)
  local ok,data=pcall(w.json_parse,read(name) or '')
  if ok and type(data)=='table' then return data end
  return {}
end
local prefs=json('preferences.json')
local M={terminal=read('installation.txt')=='terminal',recent_enabled=prefs.Recent~='off'}
local function number(value,lo,hi,default)
  if type(value)=='number' and value%1==0 and value>=lo and value<=hi then return value end
  return default
end
function M.apply(config)
  config.font_size=number(prefs.FontSize,8,48,19)
  config.window_background_opacity=number(prefs.Opacity,50,100,95)/100
  local pad=number(prefs.Padding,0,40,6)
  config.window_padding={left=pad,right=pad,top=pad,bottom=pad}
end
function M.prompt(value)
  if prefs.Prompt=='on' or prefs.Prompt=='off' then return prefs.Prompt end
  if value=='off' or value=='on' then return value end
end

local function notify(win,text)
  win:toast_notification('Pi WezTerm',text,nil,4000)
end
local function select_item(win,pane,title,items,fn)
  win:perform_action(act.InputSelector{
    title=title,choices=items,fuzzy=true,fuzzy_description=title,
    action=w.action_callback(function(window,p,id)
      if id then fn(window,p,id) end
    end),
  },pane)
end
function M.install(config,layout,spawn)
  M.tabs=w.action_callback(function(window,pane)
    local choices,targets={},{}
    for i,tab in ipairs(window:mux_window():tabs()) do
      local label=layout.clean_name(tab:get_title())
      local dirs={}
      for _,p in ipairs(tab:panes()) do
        local v=layout.vars(p)
        local kind=({host='Windows',attach='Pi '..(layout.valid_session(v.PIW_SESSION) or '1'),shell='Bash',setup='Setup'})[v.PIW_KIND] or 'Picker'
        local project=v.PIW_PROFILE and v.PIW_PROFILE..'  ' or ''
        local dir=(v.PIW_DIR or ''):gsub('%c',' ')
        table.insert(dirs,project..kind..'  '..dir)
      end
      targets[tostring(i)]=tab
      table.insert(choices,{id=tostring(i),label=i..'  '..label..'  '..table.concat(dirs,'   /   ')})
    end
    select_item(window,pane,'Switch open tab',choices,function(win,_,id)
      if not pcall(function() targets[id]:activate() end) then notify(win,'That tab has closed.') end
    end)
  end)
  M.recent=w.action_callback(function(window,pane)
    if not M.recent_enabled then notify(window,'Recent folders are hidden in preferences.'); return end
    local z=json('shell.json').zoxide
    if type(z)~='table' or type(z.exe)~='string' then notify(window,'Run piw doctor -HostOnly to check zoxide.'); return end
    local ok,output=w.run_child_process{z.exe,'query','-l'}
    local items,dirs={},{}
    for dir in (ok and output or ''):gmatch('[^\r\n]+') do
      if layout.valid_dir(dir,'host') then
        table.insert(dirs,dir)
        table.insert(items,{id=tostring(#dirs),label=dir})
        if #dirs>=80 then break end
      end
    end
    if #items==0 then notify(window,'Visit a Windows directory in PowerShell first.'); return end
    select_item(window,pane,'Recent Windows folders',items,function(win,p,id)
      local dir=dirs[tonumber(id)]
      if dir then spawn(win,p,'host',nil,nil,nil,dir) end
    end)
  end)
  M.windows=w.action_callback(function(win,p)
    if layout.restore_windows(win:mux_window()) then
      if layout.vars(p).PIW_KIND=='picker' then layout.dismiss(p) end
    else notify(win,'No previous Windows tabs to resume.') end
  end)
  local save=act.PromptInputLine{
    description='Layout name · letters, digits and hyphens',
    action=w.action_callback(function(win,p,name)
      if not name then return end
      local _,msg=layout.save_named(win,name)
      if msg=='exists' then
        win:perform_action(act.Confirmation{
          message='Replace the saved layout '..name..'?',
          action=w.action_callback(function(window)
            local _,message=layout.save_named(window,name,true)
            notify(window,message)
          end),
        },p)
      else notify(win,msg) end
    end),
  }
  M.layouts=w.action_callback(function(win,p)
    local choices={}
    if layout.vars(p).PIW_KIND~='picker' then table.insert(choices,{id='+',label='+  Save current window'}) end
    if layout.has_windows() then table.insert(choices,{id='@windows',label='Resume Windows tabs'}) end
    local names=layout.names()
    for _,name in ipairs(names) do table.insert(choices,{id=name,label=name}) end
    if #names>0 then table.insert(choices,{id='-',label='Remove a saved layout…'}) end
    if #choices==0 then notify(win,'Save a layout from a PowerShell or project tab first.'); return end
    select_item(win,p,'Saved layouts',choices,function(window,pane,id)
      if id=='+' then window:perform_action(save,pane); return end
      if id=='@windows' then window:perform_action(M.windows,pane); return end
      if id=='-' then
        local remove={}
        for _,name in ipairs(names) do table.insert(remove,{id=name,label=name}) end
        select_item(window,pane,'Remove layout',remove,function(parent,child,name)
          parent:perform_action(act.Confirmation{
            message='Remove the saved layout '..name..'? Open tabs and projects stay intact.',
            action=w.action_callback(function(owner)
              notify(owner,layout.forget_named(name) and 'Layout removed.' or 'Could not remove layout.')
            end),
          },child)
        end)
        return
      end
      local ok,msg=layout.open_named(window:mux_window(),id)
      if not ok then notify(window,msg)
      elseif layout.vars(pane).PIW_KIND=='picker' then layout.dismiss(pane) end
    end)
  end)
  local keys={prefs.TabsKey or 'b',prefs.FoldersKey or 'f',prefs.LayoutsKey or 'l'}
  local used={}
  for _,key in ipairs(keys) do
    if type(key)~='string' or not key:match('^[bfgljkyu]$') or used[key] then keys={'b','f','l'}; break end
    used[key]=true
  end
  local actions={M.tabs,M.recent,M.layouts}
  local bindings=config.keys
  for i,key in ipairs(keys) do table.insert(bindings,{key=key,mods='CTRL|ALT',action=actions[i]}) end
  config.keys=bindings
end
return M
