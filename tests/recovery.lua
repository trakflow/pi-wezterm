local w = require 'wezterm'
local root = w.config_dir .. '/../app'
local function test(launch, initial, expected)
  local envs={PIW_MODE='tabs',PIW_HOST_DIR='C:/tmp',PIW_LAUNCH=launch,PIW_PROFILE='demo',PIW_LOGON_PROFILES='demo,other'}
  local hooks,opened,files={}, {}, {}
  local now,delay,after_close=os.time()
  local id1='piw-demo-0123456789ab'
  local id2='piw-other-0123456789ab'
  files['piw-demo.box']=id1
  files['piw-other.box']=id2
  files['piw-demo.box.ready']='ready'
  files['piw-other.box.ready']='ready'
  files['2.dir']='/piw-trees/pi-2'
  files['3.dir']='/work'
  local shell={kind='shell',profile='demo',box=id1,dir='/work'}
  local piA={kind='attach',profile='demo',box=id1,dir='/work',session='2'}
  local piB={kind='attach',profile='other',box=id2,dir='/work',session='3'}
  local host={kind='host',dir='C:/tmp'}
  local missing={kind='attach',profile='demo',box=id1,dir='/work',session='77'}
  local tabs=({shell={shell},both={piA,piB,host},windows={host},stale={missing,host,piB},
    prior={{kind='host',dir='C:/first',name='Build'},piA,{kind='host',dir='C:/second',name='Tests'}}})[initial]
  if tabs then files['workspace.json']=w.json_encode({id='workspace',version=2,active=1,tabs=tabs}) end
  local function tail(s) return s:match('[^/]+$') end
  local fake=setmetatable({
    config_dir=root,GLOBAL={},mux={},
    time={call_after=function(seconds,callback) delay,after_close=seconds,callback end},
    action_callback=function(f) return f end,
    action=setmetatable({}, {__index=function() return function(opts) return opts end end}),
    on=function(h,f) hooks[h]=f end,
    read_dir=function()return {'/fake/piw-demo.box','/fake/piw-other.box'} end,
  },{__index=w})
  local env=setmetatable({
    require=function() return fake end,
    os={time=function()return now end,getenv=function(n)return envs[n]end,
        remove=function(s) files[tail(s)]=nil; return true end,
        rename=function(s,t) files[tail(t)]=files[tail(s)]; files[tail(s)]=nil; return true end},
    io={open=function(path,mode)
      local k=tail(path)
      if mode=='rb' and not files[k] then return nil end
      return {read=function()return files[k]end,write=function(_,data)files[k]=data;return true end,close=function()return true end}
    end},
  },{__index=_G})
  local layout=assert(loadfile(root..'/layout.lua','t',env))()
  local ts={}
  local win={window_id=function()return 1 end,tabs=function()return ts end,
    tabs_with_info=function() local a={} for i,t in ipairs(ts) do a[i]={tab=t,is_active=i==1} end return a end}
  win.mux_window=function()return win end
  local function add(spec)
    local id=#opened+1
    opened[id]=spec.kind..'-'..(spec.profile or 'none')
    local p={pane_id=function()return id end,activate=function()end,get_user_vars=function()return {PIW_KIND=spec.kind,PIW_DIR=spec.dir,PIW_SESSION=spec.session}end}
    local t={panes=function()return {p}end,activate=function()end,get_title=function(self)return self.name or ''end,
       set_title=function(self,n)self.name=n end,
       panes_with_info=function()return {{pane=p,left=0,top=0,width=80,height=24,is_active=true}} end}
    ts[id]=t
    return t,p,win
  end
  win.spawn_tab=function(_,spec)return add(spec)end
  fake.mux.spawn_window=add
  layout.install(function(leaf)return leaf end)
  hooks['gui-startup'](nil)
  local function save()
    layout.save(win)
    return #w.json_parse(files['workspace.json']).tabs
  end

  if initial=='stale' then
    assert(#opened==2 and opened[1]=='host-none' and opened[2]=='attach-other',
      'automatic restore opened a Pi tab without its session record')
    files['named-build.json']=w.json_encode({id='workspace',version=2,active=2,tabs={host,missing}})
    local function unavailable()
      assert(not layout.open_named(win,'build') and #opened==2,'opened part of an unavailable layout')
    end
    unavailable()
    files['77.dir']=''
    unavailable()
    files['77.dir']='relative'
    unavailable()
    files['77.dir']='/work'
    files['77.archived']='archived'
    unavailable()
    files['77.archived']=nil
    assert(layout.open_named(win,'build'),'could not reopen a repaired layout')
  elseif launch=='all' then
    assert(save()==3 and not layout.has_windows())
    table.remove(ts,3)
    assert(save()==3,'overwrote layout during shutdown grace period')
    assert(delay and delay>=2 and after_close,'missing delayed save for an idle window')
    now=now+delay
    after_close()
    assert(#w.json_parse(files['workspace.json']).tabs==2,'closed tab persisted while idle')
    assert(layout.restore_windows(win),'last Windows tab lost while Pi stayed open')
    assert(not layout.restore_windows(win),'duplicated the recovered tab')
  elseif initial=='prior' then
    save()
    ts[1]:set_title('Fresh')
    save()
    ts[1]:set_title('Today')
    save()
    assert(layout.restore_windows(win),'previous Windows layout missing')
    assert(#opened==3 and ts[2].name=='Build' and ts[3].name=='Tests')
    assert(ts[3]:panes()[1]:get_user_vars().PIW_DIR=='C:/second')
    assert(not layout.restore_windows(win),'duplicated the old tabs')
    save()
    assert(not layout.save_named(win,'../escape'))
    assert(layout.save_named(win,'Morning'))
    assert(not layout.save_named(win,'morning'),'silently replaced a layout')
    assert(not files['named-morning.json']:find('piw-demo'),'included a deferred project')
    assert(layout.open_named(win,'morning'))
    assert(ts[4].name=='Today' and ts[6].name=='Tests')
    assert(not layout.open_named(win,'morning'),'duplicated an opened layout')
    assert(layout.forget_named('morning') and not files['named-morning.json'])
    assert(not layout.forget_named('../workspace') and files['workspace.json'])
  elseif initial=='shell' then
    local selector
    win.perform_action=function(_,a)selector=a end
    local picker=assert(loadfile(root..'/pickers.lua','t',env))()(layout,function(_,_,kind) add{kind=kind,profile='demo',dir='/work'} end)
    local p=ts[1]:panes()[1]
    picker(win,p)
    selector.action(win,p,'demo')
    assert(#opened==2,'project picker duplicated a shell')
  elseif initial=='both' then
    assert(save()==3,'partial launch lost unrelated tabs')
    assert(layout.restore(win,'other'),'project no longer recoverable')
    assert(ts[#ts]:panes()[1]:get_user_vars().PIW_SESSION=='3')
    assert(layout.save_named(win,'pair'))
    assert(not layout.open_named(win,'pair'),'took over an attached Pi session')
    files['named-gone.json']=w.json_encode({id='workspace',version=2,active=1,tabs={host,piA}})
    files['piw-demo.box']='piw-demo-aaaaaaaaaaaa'
    assert(not layout.open_named(win,'gone'),'reopened a replaced sandbox')
    assert(layout.save_named(win,'pair',true)==(launch=='host'),'unexpected replacement result')
  end
  assert(table.concat(opened,',')==expected,launch..' '..initial..': '..table.concat(opened,','))
end
test('restore','windows','host-none,attach-demo,attach-other')
test('restore','none','attach-demo,attach-other')
test('project','shell','shell-demo,attach-demo')
test('project','both','attach-demo,attach-other')
test('host','both','host-none,attach-other')
test('host','prior','host-none,host-none,host-none,host-none,host-none,host-none')
test('all','both','attach-demo,attach-other,host-none,host-none')
test('all','stale','host-none,attach-other,host-none,attach-demo')
