-- Run in WezTerm's own Lua runtime. Use an in-memory clipboard and isolated window doubles.
local w = require 'wezterm'
local root = w.config_dir .. '/../app'
assert(type(w.background_child_process)=='function' and #w.read_dir(root)>0)
local function run(host)
  local hooks, storage, vars = {}, {}, {}
  local modifiers,sleeps='',0
  local shown, sent, clipboard, flags, alert, spawn, foreground, background
  local fake = {
    config_dir=root, GLOBAL=storage, home_dir='C:\\home',
    config_builder=function() return {} end,
    sleep_ms=function(ms)
      assert(ms==40)
      sleeps=sleeps+1
      if modifiers=='CTRL' then modifiers='' end
    end,
    action_callback=function(fn) return fn end,
    read_dir=function(dir)
      if dir:match('%.sessions$') then return {'C:\\profiles\\2.dir','/test/42.dir','/test/0.dir','/test/3.dir.tmp'} end
      return {'C:\\profiles\\piw-demo.box','/test/piw-beta.box','/test/piw-bad name.box','/test/piw-beta.box.ready'}
    end,
    background_child_process=function(args) background=args end,
    on=function(name,fn) hooks[name]=fn end,
    action=setmetatable({}, {__index=function(_,name)
      return function(spec)
        if name=='InputSelector' then
          local native={}
          for k,v in pairs(spec) do native[k]=v end
          native.action=w.action_callback(spec.action)
          assert(w.action.InputSelector(native))
        end
        return {name=name,spec=spec}
      end
    end}),
    run_child_process=function(args)
      if args[1]=='C:/tools/zoxide.exe' then
        assert(args[2]=='query' and args[3]=='-l')
        return true,'C:\\Work Space\\a & b\r\n/untrusted\r\n\\\\server\\share\r\nD:\\client\r\n'
      end
      flags=args
      return true, w.json_encode({text=clipboard})
    end
  }
  setmetatable(fake,{__index=w})
  local env = setmetatable({
    require=function(name) assert(name=='wezterm'); return fake end,
    io={open=function(path)
      if path:match('/shell%.json$') then
        return {read=function() return '{"zoxide":{"exe":"C:/tools/zoxide.exe"}}' end,close=function() end}
      end
      if path:match('beta%.box%.ready$') then return {read=function() return 'ready' end,close=function() end} end
      if path:match('beta%.box$') then return {read=function() return 'piw-beta-0123456789ab' end,close=function() end} end
    end},
    os={time=os.time,getenv=function(key)
      if key=='PIW_MODE' then return host and 'host' or 'sandbox' end
      if key=='PIW_PROFILE' then return 'demo' end
      return os.getenv(key)
    end},
  },{__index=_G})
  env.dofile=function(file)
    local mod=assert(loadfile(file,'t',env))()
    if file:match('/layout%.lua$') then
      mod.install=function() end
      mod.save=function() end
    end
    return mod
  end
  local cfg=assert(loadfile(root..'/wezterm.lua','t',env))()
  assert(cfg.color_scheme=='nightfox' and cfg.font_size==19 and cfg.window_padding.left==6)
  local function key(k,mods)
    for _,v in ipairs(cfg.keys) do if v.key==k and v.mods==mods then return v.action end end
  end
  local name,bar,redraws,cols = '',nil,0,120
  local pane
  local tab={
    get_title=function() return name end,
    activate=function() foreground=true end,
    set_title=function(_,n) name=n end,
    get_size=function() return {cols=cols} end,
    panes=function() return {pane} end,
  }
  local opened={tab}
  local win={
    keyboard_modifiers=function() return modifiers end,
    get_config_overrides=function() return storage.overrides end,
    set_config_overrides=function(_,value) storage.overrides=value end,
    active_tab=function() return tab end,
    active_pane=function() return pane end,
    set_right_status=function(_,s) bar=s; redraws=redraws+1 end,
    perform_action=function(_,a) shown=a end,
    toast_notification=function(_,_,text) alert=text end,
    is_focused=function() return false end,
    mux_window=function() return {window_id=function() return 4 end,tabs=function() return opened end,spawn_tab=function(_,s)
      spawn=s
      return {activate=function() end,set_title=function(_,n) name=n end}
    end} end,
  }
  pane={
    activate=function() foreground=true end,
    tab=function() return tab end,
    pane_id=function() return 8 end,
    get_user_vars=function() return vars end,
    send_paste=function(_,s) sent=s end,
  }
  vars.PIW_KIND=host and 'host' or 'shell'
  vars.PIW_DIR=host and 'C:\\work\\a & b' or '/work/a & b'
  vars.PIW_PID='37'
  vars.PIW_STATE='busy'
  key('t','CTRL|SHIFT')(win,pane)
  assert(spawn.set_environment_variables[host and 'PIW_HOST_DIR' or 'PIW_GUEST_DIR']==vars.PIW_DIR)
  assert(not table.concat(spawn.args,' '):find(vars.PIW_DIR,1,true))
  key('o','CTRL|SHIFT')(win,pane)
  assert(shown.name=='InputSelector' and shown.spec.choices[1].id=='beta')
  local ids={}
  for _,choice in ipairs(shown.spec.choices) do ids[choice.id]=true end
  assert(ids['@recent'] and ids['@layouts'] and ids['@tabs'])
  assert(key('b','CTRL|ALT') and key('f','CTRL|ALT') and key('l','CTRL|ALT'))
  local select_project=shown.spec.action
  key('b','CTRL|ALT')(win,pane)
  assert(shown.name=='InputSelector' and #shown.spec.choices==1)
  shown.spec.action(win,pane,'1')
  assert(foreground)
  foreground=false
  key('f','CTRL|ALT')(win,pane)
  assert(#shown.spec.choices==2 and shown.spec.choices[2].label=='D:\\client')
  shown.spec.action(win,pane,'1')
  assert(spawn.set_environment_variables.PIW_HOST_DIR=='C:\\Work Space\\a & b')
  assert(spawn.set_environment_variables.PIW_MODE=='host')
  select_project(win,pane,'beta')
  assert(not background and spawn.set_environment_variables.PIW_PROFILE=='beta')
  assert(spawn.args[#spawn.args-3]=='attach' and spawn.args[#spawn.args-2]=='beta')
  select_project(win,pane,'@host')
  assert(spawn.set_environment_variables.PIW_MODE=='host')
  select_project(win,pane,'+')
  assert(shown.name=='PromptInputLine')
  local create=shown.spec.action
  create(win,pane,'../oops')
  assert(alert:find('hyphens'))
  create(win,pane,'  Reports  ')
  assert(spawn.args[#spawn.args]=='reports' and spawn.args[#spawn.args-1]=='setup')
  name=''
  if host then
    assert(not key('n','CTRL|ALT') and not key('p','CTRL|ALT'))
    key('e','CTRL|ALT')(win,pane)
    assert(background and table.concat(background,' '):find('local-editor.ps1',1,true))
    assert(not table.concat(background,' '):find('a & b',1,true))
    background=nil
    local click=hooks['open-uri']
    assert(click(win,pane,[[piw-local:src\main.ts:42:7]])==false and background[#background]=='42:7')
    background=nil
    assert(click(win,pane,'https://example.org/src/main.ts:7')==nil and not background)
    assert(click(win,pane,'piw-file:/work/main.ts:9')==false and not background)
    assert(click(win,pane,'file:///C:/Work%20Space/src/check.ts#L2')==false and background[#background]=='2:1')
    background=nil
    assert(click(win,pane,[[piw-local:\\server\share\file.txt]])==false and not background)
  else
    local edit=assert(key('e','CTRL|ALT'))
    local palette=false
    for _,item in ipairs(hooks['augment-command-palette']()) do
      if item.action==edit and item.brief:find('VS Code') then palette=true end
    end
    assert(palette)
    local current='piw-beta-0123456789ab'
    for _,kind in ipairs({'picker','setup'}) do
      storage.piw_target_8={kind=kind}
      edit(win,pane)
      assert(not background and alert:find('Focus'))
    end
    storage.piw_target_8={kind='attach',profile='demo'}
    edit(win,pane)
    assert(not background and alert:find('unavailable'))
    storage.piw_target_8={kind='attach',profile='beta',box='piw-beta-ffffffffffff'}
    edit(win,pane)
    assert(not background and alert:find('unavailable'))
    local originalDir = vars.PIW_DIR
    storage.piw_target_8={kind='attach',profile='beta',box=current}
    local click=hooks['open-uri']
    vars.PIW_DIR='/work/demo'
    assert(click(win,pane,'piw-local:C:/file.ts:1')==false and not background)
    modifiers='CTRL'
    assert(click(win,pane,'piw-file:src/main.ts:42:7')==false and sleeps==1)
    assert(background and background[#background]=='42:7')
    sleeps,background=0,nil
    modifiers='CTRL|ALT'
    edit(win,pane)
    assert(sleeps==8 and background,'A held modifier must not prevent opening the editor')
    modifiers,background=nil,nil
    edit(win,pane)
    assert(background,'A modifier query failure must not prevent opening the editor')
    modifiers,background='',nil
    local function check_link(uri,file,pos)
      background=nil
      assert(click(win,pane,uri)==false)
      local args=table.concat(background,' ')
      local hex=file:gsub('.',function(b) return string.format('%02x',b:byte()) end)
      assert(args:find('code beta -EditorBox '..current,1,true))
      assert(args:find('-EditorFileHex '..hex,1,true),args)
      if pos then assert(args:find('-EditorPosition '..pos,1,true),args)
      else assert(not args:find('EditorPosition')) end
    end
    check_link('piw-file:src/main.ts:42:7','/work/demo/src/main.ts','42:7')
    assert(bar:find('Opening in VS Code',1,true) and bar:find('main.ts:42:7',1,true))
    local before = redraws
    hooks['update-status'](win)
    assert(redraws==before)
    storage.piw_editor_4.until_time=os.time()-1
    hooks['update-status'](win)
    assert(not storage.piw_editor_4 and not bar:find('Opening in VS Code',1,true))
    check_link('piw-file:../main.ts:42','/work/main.ts','42:1')
    check_link('piw-file:/work/a.cs(9, 2)','/work/a.cs','9:2')
    check_link('piw-file:./README.md#L12','/work/demo/README.md','12:1')
    check_link('piw-file:`src/a b.ts`:3','/work/demo/src/a b.ts','3:1')
    check_link('piw-file:main.ts','/work/demo/main.ts')
    check_link('file:///work/My%20App/%CF%80.ts#L6C4','/work/My App/π.ts','6:4')
    check_link('src/a%20b.ts#L42-L48','/work/demo/src/a b.ts','42:1')
    check_link('main.ts:42:7','/work/demo/main.ts','42:7')
    check_link('/work/other/test.ts:3','/work/other/test.ts','3:1')
    storage.piw_editor_4=nil
    redraws=0
    background=nil
    -- A browser URL can contain the exact same text as a file link. Leave
    -- the original URI with WezTerm and never start the project launcher.
    for _,uri in ipairs({
        'https://example.com/#src/check.ts:42:7',
        'https://example.com/src/main.ts:7',
        'https://example.com/view?file=src/main.ts&line=42',
        'https://github.com/org/repo/blob/main/src/main.ts#L42',
        'http://localhost:5173/src/main.ts:42:7',
        'mailto:person@example.com'}) do
      assert(click(win,pane,uri)==nil and not background,uri)
    end
    for _,bad in ipairs({'piw-file:../../../test','piw-file:a.ts:0','piw-file:C:\\tmp\\f.ts:1',
        'piw-file:x.ts\nmore','file://server/path','piw-file://another/path'}) do
      assert(click(win,pane,bad)==false and not background)
    end
    storage.piw_target_8={kind='host'}
    assert(click(win,pane,'piw-file:src/main.ts:42')==false and not background)
    assert(click(win,pane,'file:///C:/src/file.ts')==false and not background)
    storage.piw_target_8={kind='attach',profile='beta',box=current}
    for _,bad in ipairs({'', 'C:/windows', 'relative', '/a\nnew', '/'..string.rep('x',4096)}) do
      vars.PIW_DIR=bad
      edit(win,pane)
      assert(not background and alert:find('directory'))
    end
    vars.PIW_DIR='/work/a b/#π%&'
    for _,kind in ipairs({'attach','shell'}) do
      storage.piw_target_8={kind=kind,profile='beta',box=current}
      vars.PIW_PROFILE='demo'
      edit(win,pane)
      assert(background[#background-6]==root..'/launcher.ps1')
      assert(table.concat(background,' ',#background-5)=='code beta -EditorBox '..current..
        ' -EditorDirHex 2f776f726b2f6120622f23cf802526')
      assert(not table.concat(background,' '):find(vars.PIW_DIR,1,true))
      background=nil
    end
    vars.PIW_DIR=originalDir
    storage.piw_target_8=nil
    vars.PIW_BOX=nil
    key('n','CTRL|ALT')(win,pane)
    assert(spawn.args[#spawn.args]=='new' and spawn.set_environment_variables.PIW_GUEST_DIR==vars.PIW_DIR)
    vars.PIW_KIND='attach'
    vars.PIW_SESSION='2'
    key('t','CTRL|SHIFT')(win,pane)
    assert(spawn.args[#spawn.args]=='new')
    spawn=nil
    hooks['new-tab-button-click'](win,pane,'Left')
    assert(spawn.args[#spawn.args]=='new')
    key('p','CTRL|ALT')(win,pane)
    local select_session=shown.spec.action
    assert(shown.name=='InputSelector' and #shown.spec.choices==5 and shown.spec.choices[2].label:find('open'))
    spawn=nil
    select_session(win,pane,'2')
    assert(foreground and not spawn)
    select_session(win,pane,'42')
    assert(spawn.args[#spawn.args]=='42' and spawn.args[#spawn.args-1]=='-PiSession')
    select_session(win,pane,'review')
    assert(spawn.args[#spawn.args]=='review')
    select_session(win,pane,'+')
    assert(spawn.args[#spawn.args]=='new')
    vars.PIW_KIND='shell'
  end
  local function title(progress,width)
    local current={tab_index=2,tab_title=name,is_active=true,active_pane={user_vars=vars,progress=progress}}
    local parts=hooks['format-tab-title'](current,{current},nil,nil,false,width or 32)
    assert(type(w.format(parts))=='string')
    local plain=''
    for _,p in ipairs(parts) do plain=plain..(p.Text or '') end
    assert(w.column_width(plain)<=(width or 32))
    return plain
  end
  vars.PIW_APP='git'
  assert(title():find(host and '3 Win · git · a & b running' or '3 demo · git · a & b running',1,true))
  assert(title({Percentage=64}):find('64%',1,true))
  assert(title({Error=0}):find('error',1,true))
  local rename=key('r','CTRL|ALT').spec.action
  rename(win,pane,'  Build API  ')
  assert(name=='Build API' and title():find(name,1,true))
  rename(win,pane,nil)
  assert(name=='Build API')
  rename(win,pane,'工具工具工具工具工具工具工具工具工具工具')
  assert(title({Percentage=33},15):find('33%',1,true))
  rename(win,pane,'')
  assert(name=='' and title():find('git',1,true))
  assert(key('9','CTRL|SHIFT').spec==8)
  vars.PIW_MODEL='jev:gpt-6.2-sol'
  vars.PIW_GUEST='root'
  if not host then vars.PIW_KIND='attach' end
  local refresh=hooks['update-status']
  refresh(win)
  refresh(win)
  assert(redraws==1)
  -- A closing tab may disappear after the tab list was read.
  opened[2]={panes=function() error('tab id 7 not found in mux') end}
  refresh(win)
  assert(redraws==1)
  opened[2]={panes=function() error('unexpected pane failure') end}
  local ok,err=pcall(refresh,win)
  assert(not ok and tostring(err):find('unexpected pane failure',1,true))
  opened[2]=nil
  if not host then
    local native={}
    assert(#storage.overrides.hyperlink_rules>#w.default_hyperlink_rules())
    for _,b in ipairs(storage.overrides.mouse_bindings) do
      if b.mods=='CTRL' then
        for event,m in pairs(b.event) do
          if m.button=='Left' then
            local id=(b.mouse_reporting and 'pi' or 'normal')..m.streak..event
            assert(not native[id],id)
            native[id]=b.action().name
          end
        end
      end
      if b.mouse_reporting and b.mods=='NONE' then
        for event,m in pairs(b.event) do native[m.button..m.streak..event]=b.action end
      end
    end
    for _,mode in ipairs({'pi','normal'}) do
      for streak=1,3 do
        local id=mode..streak
        assert(native[id..'Down']=='Nop' and native[id..'Drag']=='Nop')
        assert(native[id..'Up']==(streak==1 and 'OpenLinkAtMouseCursor' or 'Nop'))
      end
    end
    assert(native.Left1Down.spec=='Cell' and native.Left1Drag.name=='ExtendSelectionToMouseCursor')
    assert(native.Left1Up.name=='CompleteSelection' and native.Left1Up.spec=='Clipboard')
    assert(native.Left2Down.spec=='Word' and native.Left3Down.spec=='Line')
    assert(native.Right1Down.name=='PasteFrom' and native.Right1Down.spec=='Clipboard')
  end
  if host then
    assert(bar:find('WINDOWS') and not bar:find('ROOT') and not bar:find('Jev'))
  else
    assert(bar:find('SANDBOX') and bar:find('demo') and bar:find('ROOT') and bar:find('Jev → gpt-6.2-sol',1,true))
    cols=80
    for n=2,9 do
      opened[n]=tab
      refresh(win)
      local clean=bar:gsub('\27%[[%d;:]*m','')
      assert(clean:find('Jev → gpt-6.2-sol',1,true))
      assert(w.column_width(clean)+storage.piw_tab_limit*n+4<=cols)
      assert(w.column_width(title())<=storage.piw_tab_limit)
    end
    opened={tab}
    cols=120
    vars.PIW_MODEL='manual:my/model'
    refresh(win)
    assert(redraws==10 and bar:find('Manual · my/model',1,true) and not bar:find('Jev'))
    vars.PIW_MODEL='failed'
    refresh(win)
    assert(bar:find('Jev failed') and not bar:find('my/model'))
    vars.PIW_AGENTS='2'
    refresh(win)
    assert(bar:find('2 agents') and bar:find('demo'))
    vars.PIW_AGENTS='1'
    refresh(win)
    assert(bar:find('1 agent') and not bar:find('1 agents'))
    vars.PIW_AGENTS='0'
    refresh(win)
    assert(not bar:find('agent'))
    vars.PIW_MODEL='routing'
    refresh(win)
    assert(bar:find('Jev …',1,true))
    vars.PIW_GUEST=nil
    refresh(win)
    assert(bar:find('START') and not bar:find('ROOT'))
    vars.PIW_MODEL='jev:bad\27[0m'
    refresh(win)
    assert(not bar:find('bad'))
    vars.PIW_BRANCH='TASK piw/pi-4'
    refresh(win)
    assert(bar:find('TASK piw/pi-4',1,true))
    vars.PIW_BRANCH='bad\27[0m'
    refresh(win)
    assert(not bar:find('bad'))
    vars.PIW_BRANCH=nil
    vars.PIW_MODEL='jev:active'
    opened[2]={panes=function() return {{get_user_vars=function()
      return {PIW_KIND='attach',PIW_MODEL='jev:other',PIW_SESSION='3'}
    end}} end}
    refresh(win)
    assert(bar:find('active') and not bar:find('other'))
    vars.PIW_KIND='shell'
    opened[3]=opened[2]
    opened[2]={panes=function() return {{get_user_vars=function()
      return {PIW_KIND='attach',PIW_MODEL='jev:first',PIW_SESSION='1'}
    end}} end}
    refresh(win)
    assert(not bar:find('Jev'))
    opened={tab}
    vars.PIW_KIND='shell'
  end
  cols=62
  refresh(win)
  assert(not storage.overrides or not storage.overrides.mouse_bindings)
  assert(bar:find(host and 'WINDOWS' or 'SBX'))
  local paste=key('v','CTRL')
  clipboard='alpha'
  paste(win,pane)
  assert(sent=='alpha' and flags[#flags]=='-TextOnly')
  clipboard='beta\r\ngamma'
  paste(win,pane)
  assert(shown.name=='Confirmation' and sent=='alpha')
  shown.spec.cancel(win,pane)
  assert(not storage.piw_paste_8)
  paste(win,pane)
  clipboard='changed'
  shown.spec.action(win,pane)
  assert(sent=='beta\ngamma' and not storage.piw_paste_8)
  clipboard='\27[201~'
  paste(win,pane)
  assert(alert:find('blocked') and sent=='beta\ngamma')
  if not host then
    storage.piw_target_8={kind='shell',profile='beta',box='piw-beta-999999999999'}
    key('v','CTRL|ALT')(win,pane)
    assert(alert:find('current sandbox') and flags[#flags]=='-TextOnly')
    storage.piw_target_8.box='piw-beta-0123456789ab'
  end
  key('v','CTRL|ALT')(win,pane)
  assert((flags[#flags]=='-TextOnly')==host)
  if not host then
    assert(flags[#flags-1]=='-ExpectedBox' and flags[#flags]=='piw-beta-0123456789ab')
    storage.piw_target_8=nil
    vars.PIW_KIND='attach'
    paste(win,pane)
    assert(shown.name=='PasteFrom' and shown.spec=='Clipboard')
  end
  local state=hooks['user-var-changed']
  local confirm=hooks['mux-is-process-stateful']
  state(win,pane,'PIW_STATE','busy')
  assert(confirm({pid=37}) and confirm({pid=99}))
  storage.started8=os.time()-11
  state(win,pane,'PIW_STATE','failed')
  assert(alert:find('Failed') and not confirm({pid=37}))
  state(win,pane,'PIW_STATE','waiting')
  assert(confirm({pid=37}) and alert:find('Waiting'))
end
run(true)
run(false)
local files=dofile(root..'/file-links.lua')
local function wrap(text)
  return files.join_wrapped('piw-file:/app/docs/provide',{get_lines_as_text=function()return text end})
end
assert(wrap('  /app/docs/provide\n  rs.md:42:7  ')=='piw-file:/app/docs/providers.md:42:7')
assert(wrap('  /app/docs/provide\nnext sentence')=='piw-file:/app/docs/provide')
assert(wrap('/app/docs/provide\nrs.md\n/app/docs/provide\nrs.js')=='piw-file:/app/docs/provide')
dofile(w.config_dir..'/recovery.lua')
return {keys={{key='F10',mods='CTRL',action=w.action.EmitEvent('piw-tests-passed')}}}
