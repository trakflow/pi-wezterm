-- These links carry a guest path only. The clicked pane supplies its own
-- project binding and directory, even when terminal output contains a URI.
local w = require 'wezterm'
local M = {rules=w.default_hyperlink_rules()}
local location = [[(?::[0-9]+(?::[0-9]+)?|#L[0-9]+(?:C[0-9]+|-L?[0-9]+)?|\([0-9]+(?:,\s*[0-9]+)?\))]]
M.windows=w.default_hyperlink_rules()
local function windows_rule(path)
  table.insert(M.windows,{
    regex=[=[(?:^|[\s(\[<{"'=│┃])(]=]..path..location..[[?)(?![\w/\\])]],
    format='piw-local:$1',highlight=1,
  })
end
windows_rule([=[["'](?:[A-Za-z]:[\\/])?[^"'<>:\r\n|]+\.[\w+-]+]=]..location..[=[?["']]=])
windows_rule([=[(?:[A-Za-z]:[\\/])?(?:[\w@.+$~%-]+[\\/])*[\w@.+$~%-]+\.[\w+-]+]=])
local function rule(path)
  table.insert(M.rules,{
    regex=[=[(?:^|[\s(\[<{"'`=│┃])(]=]..path..location..[[?)(?![\w/])]],
    format='piw-file:$1',highlight=1,
  })
end
-- Match quoted paths as a whole before trying individual words.
rule([=[["'`][^"'`\r\n:<>|]+\.[\w+-]+]=]..location..[=[?["'`]]=])
rule([=[(?:(?:/?(?:[\w@.+$~%-]+/)+|/)[\w@.+$~%-]*[\w+~-]|[\w.+$%-]*\.[\w+-]+|Dockerfile|Makefile|Justfile|Gemfile)]=])

local function unquote(s)
  local quote=s:sub(1,1)
  if (quote=='"' or quote=="'" or quote=='`') and s:sub(-1)==quote then return s:sub(2,-2) end
  return s
end

local function split_location(s)
  for _,pattern in ipairs({
    '^(.-):(%d+):(%d+)$','^(.-):(%d+)$','^(.-)#L(%d+)C(%d+)$','^(.-)#L(%d+)$',
    '^(.-)#L(%d+)%-L?%d+$',
    '^(.-)%((%d+),%s*(%d+)%)$','^(.-)%((%d+)%)$',
  }) do
    local path,line,col=s:match(pattern)
    if path then return unquote(path),line,col or '1' end
  end
  return s
end

function M.local_target(uri,dir)
  local path=uri:match('^piw%-local:(.*)$')
  if not path then
    path=uri:match('^file:///([a-zA-Z]:/.*)$') or uri:match('^file://localhost/([a-zA-Z]:/.*)$')
    if not path then return end
    path=path:gsub('%%(%x%x)',function(pair) return string.char(tonumber(pair,16)) end)
  end
  local file,line,col=split_location(unquote(path))
  if line and (#line>9 or #col>9 or tonumber(line)<1 or tonumber(col)<1) then return end
  if file=='' or file:find('[%c"<>|*?]') or file:match('^[/\\]') then return end
  if not file:match('^%a:[/\\]') then file=dir..'\\'..file end
  if file:sub(3):find(':',1,true) or #file>4096 then return end
  return file,line and (tonumber(line)..':'..tonumber(col)) or nil
end

-- Pi may emit an explicit OSC 8 hyperlink for a Markdown destination.
-- Keep web links, email and other application URI schemes with WezTerm.
function M.is_file(uri)
  if uri:match('^piw%-file:') or uri:match('^file://') then return true end
  if uri:match('^%a[%w+.-]*:') and not uri:match('^[%w+.-]+%.[%w+-]+:%d') then return false end
  if uri:sub(1,2)=='//' or uri:sub(1,1)=='#' then return false end
  return uri:find('/',1,true)~=nil or uri:match('%.[%w+-]+')~=nil
end

-- A hard wrap in Pi's TUI can leave an extensionless link on the first
-- physical row. Only join a unique continuation ending in a file extension.
-- Never look outside the visible pane or rewrite explicit OSC 8 links.
function M.join_wrapped(uri,pane)
  local head=uri:match('^piw%-file:([%w@_./+~%-]+)$')
  if not head or not head:find('/',1,true) or head:match('[^/]*%.[^/]+$')
    or not pane.get_lines_as_text then return uri end
  local ok,screen=pcall(pane.get_lines_as_text,pane)
  if not ok or type(screen)~='string' then return uri end
  local last,match
  for line in (screen..'\n'):gmatch('([^\n]*)\n') do
    if last and last:sub(-#head)==head then
      local rest=line:match('^%s*([%w_+%-]*%.[%w_+%-]+:%d+:%d+)') or
                 line:match('^%s*([%w_+%-]*%.[%w_+%-]+:%d+)') or
                 line:match('^%s*([%w_+%-]*%.[%w_+%-]+)')
      if not rest or match then return uri end
      match=rest
    end
    last=line:gsub('%s+$','')
  end
  return match and uri..match or uri
end

function M.resolve(uri,dir)
  local path = uri:match('^piw%-file:(.*)$')
  if not path then
    if uri:match('^file://') then
      path = uri:match('^file://(/.*)$') or uri:match('^file://localhost(/.*)$')
    elseif M.is_file(uri) then path=uri end
    if not path then return end
    path = path:gsub('%%(%x%x)',function(pair) return string.char(tonumber(pair,16)) end)
  end
  local file,line,col = split_location(unquote(path))
  if file=='' or file:find('[%c:\\]') or file:sub(1,2)=='//' then return end
  if line and (#line>9 or #col>9 or tonumber(line)<1 or tonumber(col)<1) then return end
  if file:sub(1,2)=='~/' then file='/root'..file:sub(2) end
  if file:sub(1,1)~='/' then file=dir..'/'..file end
  local parts={}
  for part in file:gmatch('[^/]+') do
    if part=='..' then
      if #parts==0 then return end
      table.remove(parts)
    elseif part~='.' then table.insert(parts,part) end
  end
  local absolute='/'..table.concat(parts,'/')
  if #parts==0 or #absolute>4096 then return end
  return absolute,line and (tonumber(line)..':'..tonumber(col)) or nil
end

return M
