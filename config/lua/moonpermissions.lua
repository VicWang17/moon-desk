-- Permission choices live outside repositories and chat transcripts.
-- Never grant an old full-access choice to a new directory at the same path.
local uv,fn=vim.uv,vim.fn
local P={}
local dir=fn.stdpath('state')..'/permissions'
local names={readonly='只读',default='默认',full='完全访问'}
local colors={readonly='MoonBlueBar',default='MoonSoftBar',full='MoonStop'}
local aliases={['read-only']='readonly',['只读']='readonly',['默认']='default',['完全访问']='full',['full-access']='full'}
local function fingerprint(root)
  if uv.fs_realpath(root)~=root then return nil end
  local st=uv.fs_stat(root)
  if not st or st.type~='directory' then return nil end
  local birth=st.birthtime or {}
  return table.concat({tostring(st.dev),tostring(st.ino),tostring(birth.sec or 0),tostring(birth.nsec or 0)},'/')
end
local function location(root)
  return dir..'/'..fn.sha256(root)..'.json'
end
local function directory(create)
  local st,_,code=uv.fs_lstat(dir)
  if not st and code=='ENOENT' then
    if not create then return false end
    uv.fs_mkdir(dir,448)
    st=uv.fs_lstat(dir)
  end
  if not st or st.type~='directory' or st.uid~=uv.getuid() or bit.band(st.mode,63)~=0 then
    return nil,'权限目录不可用，已阻止自动授权。'
  end
  return true
end
function P.read(root)
  local fingerprint_now=fingerprint(root)
  if not fingerprint_now then return 'readonly','项目目录已变化，请重新打开项目。' end
  local exists,problem=directory(false)
  if not exists then
    if problem then return 'readonly',problem end
    return 'default'
  end
  local path=location(root)
  local stat,_,code=uv.fs_lstat(path)
  if not stat and code=='ENOENT' then return 'default' end
  if not stat or stat.type~='file' or stat.uid~=uv.getuid() or bit.band(stat.mode,63)~=0 or stat.size>32768 then
    return 'readonly','项目权限记录异常，请重新选择权限。'
  end
  local ok,value=pcall(function()
    return vim.json.decode(table.concat(fn.readfile(path,'b'),'\n'))
  end)
  if not ok or type(value)~='table' or value.schema~=1 or value.root~=root or not names[value.mode] then
    return 'readonly','无法读取项目权限，请重新选择权限。'
  end
  if value.identity~=fingerprint_now then return 'readonly','同名目录已更换，请重新选择权限。' end
  return value.mode
end
local function save(root,mode,identity)
  if not identity or fingerprint(root)~=identity then return nil,'项目路径已改变，未保存权限。' end
  local safe,err=directory(true)
  if not safe then return nil,err end
  local json=vim.json.encode({schema=1,root=root,identity=identity,mode=mode})
  local path=location(root)
  local tmp=path..'.'..fn.getpid()..'.'..tostring(uv.hrtime())
  local fd=uv.fs_open(tmp,'wx',384)
  if not fd then return nil,'无法创建权限文件，原设置未变。' end
  local n=uv.fs_write(fd,json,0)
  local flushed=n==#json and uv.fs_fsync(fd)
  uv.fs_close(fd)
  if not flushed or not uv.fs_rename(tmp,path) then
    uv.fs_unlink(tmp);return nil,'无法保存项目权限，原设置未变。'
  end
  return true
end
function P.label(s)
  return names[s.permission] or '只读'
end
function P.color(s)
  return s.permission_error and 'MoonStop' or colors[s.permission] or 'MoonBlueBar'
end
local function occupied(H,s)
  return H.busy(s) or s.main.loading or s.side.loading or s.reviewing or H.pending(s)
end
local function apply(H,s,mode,problem)
  local old=s.permission
  if old==mode and problem==s.permission_error then s.permission_deferred=nil;return end
  if occupied(H,s) then s.permission_deferred=true;return end
  s.permission_deferred=nil
  s.permission,s.permission_error=mode,problem
  if old and old~=mode then
    local cb=H.backend(s.main).permission_changed
    if cb then cb(s.main,old,mode) end
  end
  H.ui.refresh()
end
function P.sync(H,s)
  local mode,problem=P.read(s.root)
  apply(H,s,mode,problem)
  return mode,problem
end
function P.guard(H,c)
  local s=c.session
  local before=s.permission
  local mode,problem=P.sync(H,s)
  if problem and not fingerprint(s.root) then vim.notify(problem);return false end
  if before~=mode or s.permission~=mode then
    vim.notify('项目权限已变化，请检查权限后重新发送。草稿已保留。')
    return false
  end
  return true
end
local function blocked(H,root)
  for _,other in ipairs(H.all) do
    if other.root==root and occupied(H,other) then
      vim.notify('此项目还有任务或审批，请处理完再切换权限。')
      return true
    end
  end
  return false
end
function P.choose(H,s,mode,finish)
  finish=finish or function() end
  if not s or s~=H.active or not names[mode] then return end
  local root=s.root
  local identity=fingerprint(root)
  if not identity then vim.notify('项目目录已变化，请重新打开。');return finish() end
  local current,problem=P.sync(H,s)
  if current==mode and not problem and mode==s.permission then return finish() end
  if blocked(H,root) then return finish() end
  local function commit()
    if s~=H.active or s.root~=root or blocked(H,root) then return finish() end
    local latest,issue=P.read(root)
    if latest~=current or issue~=problem then
      P.sync(H,s);vim.notify('其他窗口已更新权限，请重新选择。');return finish()
    end
    local ok,err=save(root,mode,identity)
    if not ok then vim.notify(err,vim.log.levels.WARN);return finish() end
    for _,other in ipairs(H.all) do
      if other.root==root then apply(H,other,mode,nil) end
    end
    vim.notify('已保存 · '..vim.fs.basename(s.root)..'  /  '..P.label(s))
    H.ui.refresh()
    finish()
  end
  if mode~='full' then return commit() end
  local title='为这个项目开启完全访问？'
  local details={
    'Codex 和 Gemini 主对话都将记住此权限。',
    '允许读写项目外文件、运行命令和访问网络，',
    '执行前无需逐次确认。仅对可信项目开启。'
  }
  if #vim.api.nvim_list_uis()==0 or vim.o.columns<52 or vim.o.lines<17 then
    local text=title..'\n\n'..fn.strtrans(root)..'\n\n'..table.concat(details,'\n')
    if fn.confirm(text,'&No  取消\n&Yes  开启完全访问',1,'Warning')==2 then return commit() end
    return finish()
  end
  local width=math.min(vim.o.columns-6,70)
  local items=P.path_rows(root,width-9)
  for _,line in ipairs(details) do
    vim.list_extend(items,P.path_rows(line,width-9))
  end
  items[#items+1]={label='取消',note='保持当前权限',group='MoonLight'}
  items[#items+1]={label='确认开启完全访问',group='MoonWarn',accept=true}
  require('moonpicker').open({title=title,width=width,items=items,start=#items-1,
    cancel=finish,footer='↑↓ 选择    ↵ 确定    Esc 取消',select=function(it)
      if it.accept then commit() else finish() end
    end})
end
function P.path_rows(root,width)
  local lines={}
  local path=fn.strtrans(root)
  while #path>0 do
    local n=math.min(width,fn.strchars(path))
    while n>1 and fn.strdisplaywidth(fn.strcharpart(path,0,n))>width do n=n-1 end
    local part=fn.strcharpart(path,0,n)
    lines[#lines+1]={label=part,disabled=true,group='MoonTip'}
    path=path:sub(#part+1)
  end
  return lines
end
function P.menu(H,c,arg)
  if not c or H.active~=c.session then return end
  local s=c.session
  local function done() if H.current(c) then H.ui.focus(c) end end
  if c.is_side then
    vim.notify('侧聊始终受限。请在主对话中设置项目权限。')
    return
  end
  local mode=vim.trim(arg or ''):lower()
  mode=aliases[mode] or mode
  if mode~='' then
    if not names[mode] then return vim.notify('使用 /permissions 打开菜单，或选择 readonly、default、full。') end
    return P.choose(H,s,mode,done)
  end
  P.sync(H,s)
  local items={}
  local start=1
  for i,v in ipairs({
    {'readonly','只读','查看、分析，不写项目'},
    {'default','默认','工作区可写，按需审批'},
    {'full','完全访问','允许项目外操作，免审批'},
  }) do
    local active=s.permission==v[1]
    if active then start=i end
    items[i]={label=v[2],note=v[3],mode=v[1],active=active,group=v[1]=='full' and 'MoonWarn' or active and 'MoonAssistant' or 'MoonText'}
  end
  local width=math.max(20,math.min(vim.o.columns-6,74))
  if s.permission_error then items[#items+1]={label=s.permission_error,disabled=true,group='MoonWarn'} end
  vim.list_extend(items,P.path_rows(s.root,width-9))
  require('moonpicker').open({title='项目权限  /  '..vim.fs.basename(s.root),width=width,start=start,
    items=items,footer='↑↓ 选择    ↵ 保存到此项目    Esc 取消',cancel=done,select=function(it)
      P.choose(H,s,it.mode,done)
    end})
end
return P
