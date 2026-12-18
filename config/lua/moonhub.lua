-- One UI, many independent backend threads. The on-disk index stores titles and IDs only.
local a=vim.api
local H={all={},panels={},dirty=false}
local picker=require('moonpicker')
local permissions=require('moonpermissions')
local relay=require('moonrelay')
local queue=require('moonqueue')
local engines={codex=require('moonagent'),agy=require('moonagy')}
local function now() local sec,usec=vim.uv.gettimeofday();return sec*1000+math.floor(usec/1000) end
local store=vim.fn.stdpath('state')..'/chats'
local seq=0
function H.trim(str,w)
  local s=tostring(str or ''):gsub('%c',' ')
  if vim.fn.strdisplaywidth(s)<=w then return s end
  local n=math.max(0,w-1)
  s=vim.fn.strcharpart(s,0,n)
  while #s>0 and vim.fn.strdisplaywidth(s)>w-1 do s=vim.fn.strcharpart(s,0,vim.fn.strchars(s)-1) end
  return s..'…'
end
function H.icon(e)
  if vim.env.MOON_GLYPHS=='1' then return vim.fn.nr2char(e=='agy' and 0xea91 or e=='moon' and 0xea92 or 0xea90) end
  return e=='agy' and '✦' or e=='moon' and '☾' or '▣'
end
function H.name(e) return e=='agy' and 'Gemini' or 'Codex' end
function H.backend(c) return engines[c.engine or c.session.engine] end
function H.current(c)
  return c and c.session==H.active and not c.session.deleted and
    (not c.is_side or c.session.panel==(c.is_review and 'review' or 'side'))
end
function H.release(s)
  if s.review then require('moonreview').release(s) end
end
function H.invalidate_reviews(root,file)
  for _,s in ipairs(H.all) do
    if (root and s.root==root) or (file and vim.fs.relpath(s.root,file)) then
      s.review_revision=(s.review_revision or 0)+1
      if s.review and not s.review.stale then
        s.review.stale=true;require('moonreview').render(s.review)
      end
    end
  end
end
function H.can_relay(s)
  if queue.count(s)>0 then
    vim.notify('还有消息在排队，请先用 /queue 处理。')
    return false
  end
  if s.review and (s.review.busy or next(s.review.selected)) then
    vim.notify('请先结束审查并处理已选意见。用 /review show 返回。')
    return false
  end
  return not s.deleted
end
function H.channels()
  local r={}
  for _,s in ipairs(H.all) do
    if not s.archived or s.main.id then r[#r+1]=s.main;r[#r+1]=s.side end
  end
  return r
end
local function create(root,engine,x)
  seq=seq+1
  x=x or {}
  local s={root=vim.uv.fs_realpath(root) or root,engine=engine,key=x.key or string.format('%d-%s-%d',vim.fn.getpid(),tostring(vim.uv.hrtime()):gsub('%D',''),seq),
    link=x.link,pinned=x.pinned,archived=x.archived,title=x.title or '新会话',time=x.time or now(),named=x.named,pending={},unread=false}
  s.branch=type(x.branch)=='string' and x.branch or nil
  for _,k in ipairs({'main','side'}) do
    s[k]={messages={},index={},session=s,is_side=k=='side',resume_id=(k=='main' and x.id or nil)}
  end
  table.insert(H.all,1,s)
  return s
end
local function encode(s,id)
  local row={key=s.key,link=s.link,root=s.root,engine=s.engine,time=s.time,title=s.title,named=s.named,id=id,pinned=s.pinned,archived=s.archived}
  row.branch=s.branch
  return vim.json.encode(row)
end
local function still_present(s)
  -- Never recreate an index that was removed in a different Moon window.
  return not s.deleted and (not s.saved or vim.uv.fs_lstat(store..'/'..s.key..'.json')~=nil)
end
function H.save(s)
  if s.deleted or s.relay_pending then return end
  local id=s.main.id or s.main.resume_id
  if not id then return end
  local data=encode(s,id)
  local path=store..'/'..s.key..'.json'
  if data~=s.saved then
    if not still_present(s) then return end
    local tmp=path..'.'..vim.fn.getpid()
    if vim.fn.writefile({data},tmp)==0 and vim.uv.fs_rename(tmp,path) then s.saved=data;relay.committed(s) end
  end
end
function H.sorted(archive)
  local list={}
  for _,s in ipairs(H.all) do if (not not s.archived)==(not not archive) then list[#list+1]=s end end
  table.sort(list,function(l,r)
    if (not not l.pinned)~=(not not r.pinned) then return not not l.pinned end
    return l.time>r.time
  end)
  return list
end
function H.busy(s)
  return s.main.busy or s.main.loading or s.side.busy or s.main.steering or s.relay_pending~=nil or
    (s.review and s.review.busy) or false
end
function H.pending(s) return #s.pending>0 end
function H.status(s)
  if H.pending(s) then return '◆','MoonWarn' end
  if H.busy(s) then return ({'◐','◓','◑','◒'})[H.tick%4+1],'MoonSky' end
  if queue.count(s)>0 then return '≡','MoonGoldBar' end
  if s.unread then return '●','MoonReady' end
  if s.main.last_error or s.side.last_error then return '!','MoonWarn' end
  return s.pinned and '★' or ' ','MoonTip'
end
function H.notify(s,kind)
  if vim.env.MOON_QUIET or vim.fn.executable('/usr/bin/osascript')~=1 then return end
  if H.active~=s or not H.focused then
    local title='Moon · '..H.name(s.engine)
    vim.system({'/usr/bin/osascript','-e','display notification "'..kind..'" with title "'..title..'"'},{},function() end)
  end
end
function H.ask(c,label,fn)
  local s=c.session
  table.insert(s.pending,{fn=fn,c=c,label=label})
  H.notify(s,'有一项操作需要确认')
  H.ui.refresh()
  if H.current(c) and (vim.fn.mode()=='n' or (vim.fn.mode()=='i' and vim.api.nvim_get_current_buf()==c.input)) and vim.bo.filetype~='moonpicker' then
    vim.schedule(function() if H.current(c) then H.review(s) end end)
  end
end
function H.review(s)
  if s~=H.active or s.reviewing or not H.pending(s) then return end
  local item=table.remove(s.pending,1)
  s.reviewing=true
  vim.cmd.stopinsert()
  if item.c.is_side and s.panel~='side' then H.ui.panel('side') end
  H.ui.refresh()
  vim.schedule(function()
    if H.active~=s and item.c.busy then table.insert(s.pending,1,item)
    elseif item.c.busy then
      local ok,err=pcall(item.fn)
      if not ok then vim.notify(tostring(err),vim.log.levels.ERROR) end
    end
    s.reviewing=nil;H.ui.refresh()
  end)
end
function H.changed(c)
  local s=c.session
  if s.deleted then return end
  relay.changed(H,c)
  if s.relay_pending then H.ui.refresh();return end
  if not c.is_side and c.id and c.id~=c.resume_id then c.resume_id=c.id;H.save(s) end
  if c.was_busy and not c.busy then
    for i=#s.pending,1,-1 do if s.pending[i].c==c then table.remove(s.pending,i) end end
    if not c.restoring then
      if not H.current(c) then s.unread=true end
      H.notify(s,c.last_error and '任务遇到了问题' or '任务已完成')
      H.pulse=true
    end
    if not c.restoring then queue.completed(H,c) end
    c.restoring=nil
    H.save(s)
  end
  c.was_busy=c.busy
  if s.permission_deferred and not H.busy(s) and not H.pending(s) then
    vim.schedule(function() if not H.busy(s) then permissions.sync(H,s) end end)
  end
  H.ui.refresh()
end
local function branch(s)
  if vim.fn.executable('git')~=1 then return end
  local version=(s.git_query or 0)+1
  s.git_query=version
  vim.system({'git','-C',s.root,'symbolic-ref','-q','--short','HEAD'},{text=true},vim.schedule_wrap(function(res)
    if s.deleted or s.git_query~=version or res.code~=0 then return end
    local name=vim.trim(res.stdout or '')
    if name~='' and name~=s.branch then s.branch=name;H.save(s);H.ui.refresh() end
  end))
end
function H.enter(s)
  if not s or s.deleted or s.archived or not vim.uv.fs_stat(s.root) then return vim.notify('项目目录不可用') end
  permissions.sync(H,s)
  queue.schedule(H,s)
  relay.restore(s)
  if not s.branch then branch(s) end
  if H.active==s then
    s.unread=false;H.ui.refresh()
    if H.pending(s) then H.review(s) else H.ui.focus(s.main) end
    return
  end
  local previous=H.active
  H.active=s;s.unread=false
  H.ui.switch(s,previous)
  if s.main.resume_id and not s.main.id and not s.main.busy then
    s.main.restoring=true;H.backend(s.main).resume(s.main,s.main.resume_id)
  end
  H.ui.refresh()
  if H.pending(s) then H.review(s) end
end
function H.new(engine,root,replace)
  root=root or H.active.root
  local function start(e)
    local s=H.active
    if replace and s and not s.link and root==s.root and not H.busy(s) and not s.main.id and not s.main.resume_id
      and not s.side.id and #s.main.messages==0 and #s.side.messages==0 and not s.main.loading and not s.side.loading then
      s.main.choice=nil;s.main.effort=nil;s.side.choice=nil;s.side.effort=nil
      s.engine=e;permissions.sync(H,s);s.time=now();H.ui.resize();H.ui.focus(s.main);return
    end
    H.enter(create(root,e))
  end
  if engines[engine] then return start(engine) end
  picker.open({title='新会话 · '..vim.fs.basename(root),items={
    {label=H.icon('codex')..'  Codex',note='OpenAI',id='codex'},
    {label=H.icon('agy')..'  Gemini',note='Antigravity',id='agy'},
  },select=function(x) start(x.id) end})
end
function H.import(root,engine,id,title,on_create)
  for _,s in ipairs(H.all) do
    if s.engine==engine and (s.main.id==id or s.main.resume_id==id) then
      s.archived=false;H.save(s);return H.enter(s)
    end
  end
  local s=create(root,engine,{id=id,title=title,named=true})
  if on_create and on_create(s)==false then table.remove(H.all,1);return end
  H.save(s);H.enter(s)
end
function H.history(engine)
  local root=H.active.root
  engines[engine].history(root,function(rows,err)
    if err or not rows or #rows==0 then return vim.notify(err or '这个项目还没有可恢复的历史会话。') end
    local choices={}
    for _,r in ipairs(rows) do
      if r.id then
        local title=(r.name and r.name~='' and r.name) or (r.preview and r.preview~='' and r.preview) or r.id
        table.insert(choices,{label=H.trim(title,55),id=r.id,note=H.name(engine)})
      end
    end
    picker.open({title='项目历史 · '..H.name(engine),width=69,items=choices,select=function(t) H.import(root,engine,t.id,t.label) end})
  end)
end
function H.search(text,archive)
  local function filter(term)
    if not term then return end
    local choices={}
    local needle=vim.fn.tolower(term)
    local function matches(text) return vim.fn.tolower(text):find(needle,1,true) end
    local function body(s)
      for _,m in ipairs(relay.transcript(s.main)) do
        if (m.kind=='user' or m.kind=='answer') and type(m.text)=='string' and matches(m.text) then return true end
      end
    end
    for _,s in ipairs(H.sorted(archive)) do
      if needle=='' or matches(table.concat({s.title,s.root,H.name(s.engine),s.branch or ''},' ')) or body(s) then
        local note=vim.fs.basename(s.root)..(s.branch and ' · '..s.branch or '')
        table.insert(choices,{label=H.icon(s.engine)..'  '..s.title,note=note,s=s,active=s==H.active})
      end
    end
    if #choices==0 then return vim.notify(archive and '还没有归档会话' or '未找到会话') end
    picker.open({title=archive and '已归档会话' or '切换会话',items=choices,width=66,
      footer=archive and '↵ 恢复    D 删除    Esc 取消' or '↵ 切换    D 删除    Esc 取消',
      delete=function(x) H.delete(x.s) end,select=function(x)
      if archive then x.s.archived=false;H.save(x.s) end
      H.enter(x.s)
    end})
  end
  if text~=nil then filter(text) else vim.ui.input({prompt='项目、分支、标题或已载入正文 › '},filter) end
end
function H.rename(s,title)
  local function set(name)
    if not name or vim.trim(name)=='' then return end
    s.title=H.trim(vim.trim(name),60);s.named=true;H.save(s);H.ui.refresh()
  end
  if title and title~='' then return set(title) end
  vim.ui.input({prompt='会话名称 › ',default=s.title},set)
end
function H.pin(s) s.pinned=not s.pinned;H.save(s);H.ui.refresh() end
function H.archive(s)
  if queue.count(s)>0 then return vim.notify('请先用 /queue 处理待发送消息。') end
  if H.busy(s) or H.pending(s) then return vim.notify('请先处理完成或停止这段会话。') end
  s.archived=true;H.save(s)
  if s==H.active then H.enter(H.sorted()[1] or create(s.root,s.engine)) end
  H.ui.refresh()
end
local function can_delete(s)
  if s.deleted or not vim.tbl_contains(H.all,s) then return false end
  if queue.count(s)>0 then vim.notify('请先用 /queue 处理待发送消息。');return false end
  if H.busy(s) or H.pending(s) or s.reviewing or s.main.loading or s.side.loading
    or s.main.building or s.previous or s.old_link or relay.previewing(s) then
    vim.notify('会话仍在处理任务、审批或接力，请结束后再删除。')
    return false
  end
  return true
end
local function delete_files(s)
  if not tostring(s.key):match('^[%d%-]+$') then return nil,'会话编号无效。' end
  local uv=vim.uv
  local path=store..'/'..s.key..'.json'
  local st,_,code=uv.fs_lstat(path)
  if not st then
    if code~='ENOENT' then return nil,'无法检查本地会话。' end
    -- New drafts have no index. Another window may also have removed the row.
    if not relay.forget(s) then return nil,'无法清理本地接力记录。' end
    return true
  end
  local parent=uv.fs_lstat(store)
  if not parent or parent.type~='directory' or st.type~='file' or st.uid~=uv.getuid() then
    return nil,'本地会话文件异常。'
  end
  local ok,same=pcall(function()
    local disk=vim.json.decode(table.concat(vim.fn.readfile(path),''))
    return vim.deep_equal(disk,vim.json.decode(s.saved))
  end)
  if not ok or not same then return nil,'会话记录已变化，请重新打开 Moon Desk 后再试。' end
  -- Set the index aside until the relay is removed. Restore it on failure.
  local pending=path..'.deleting.'..vim.fn.getpid()
  if not uv.fs_rename(path,pending) then return nil,'无法移除本地会话索引。' end
  if not relay.forget(s) then
    if not uv.fs_rename(pending,path) then return nil,'索引恢复失败，请检查 '..pending end
    return nil,'无法清理接力记录，已保留会话。'
  end
  if not uv.fs_unlink(pending) then
    vim.notify('会话已移除，仍需清理临时索引 '..pending,vim.log.levels.WARN)
  end
  return true
end
function H.delete(s)
  if not can_delete(s) then return end
  local function refocus()
    local buf=a.nvim_get_current_buf()
    for _,c in ipairs({H.active.main,H.active.side}) do
      if buf==c.input then H.ui.focus(c);return end
    end
  end
  picker.open({title='从 Moon 删除「'..s.title..'」？',width=66,
    footer='仅删除本地记录和草稿，保留原始会话和项目文件',
    items={{label='取消',note='Esc'},{label='确认删除会话',note='无法撤销',group='MoonWarn',confirm=true}},
    cancel=refocus,select=function(choice)
      if not choice.confirm then return refocus() end
      if not can_delete(s) then return end
      local next_chat
      if s==H.active then
        for _,v in ipairs(H.sorted()) do
          if v~=s and v.root==s.root then next_chat=v;break end
        end
        if vim.fn.isdirectory(s.root)~=1 then
          return vim.notify('请先切换到可用的项目，再删除这段会话。')
        end
      end
      local ok,err=delete_files(s)
      if not ok then return vim.notify(err,vim.log.levels.WARN) end
      s.deleted=true
      for i,v in ipairs(H.all) do if v==s then table.remove(H.all,i);break end end
      if s==H.active then H.enter(next_chat or create(s.root,s.engine)) else refocus() end
      relay.discard(H,s)
      H.ui.refresh()
    end})
end
function H.options(s)
  picker.open({title=s.title,items={
    {label='项目权限',action=function() if H.active~=s then H.enter(s) end;permissions.menu(H,s.main) end},
    {label='重命名',action=H.rename},
    {label=s.pinned and '取消置顶' or '置顶',action=H.pin},
    {label='在 Moon 中归档',action=H.archive},
    {label='恢复归档',action=function() H.search('',true) end},
    {label='加载此项目的 Codex 历史',action=function() H.history('codex') end},
    {label='加载此项目的 Gemini 历史',action=function() H.history('agy') end},
    {label='新建 Git 工作树',action=function() H.worktree(s) end},
    {label='删除会话',note='仅限 Moon 本地',group='MoonWarn',action=H.delete}
  },select=function(t) t.action(s) end})
end
function H.worktree(s)
  return require('moonworktree').open(H,s)
end
function H.setup(root,ui)
  H.ui=ui;H.tick=0;H.focused=true
  vim.fn.mkdir(store,'p',448)
  for name,t in vim.fs.dir(store) do
    if t=='file' and name:match('^[%d%-]+%.json$') then
      local ok,x=pcall(function() return vim.json.decode(table.concat(vim.fn.readfile(store..'/'..name),'')) end)
      if ok and type(x)=='table' and x.key and x.key..'.json'==name and engines[x.engine] and type(x.root)=='string' and type(x.title)=='string' and type(x.id)=='string' then
        local s=create(x.root,x.engine,x);s.saved=encode(s,x.id)
      end
    end
  end
  local opts={root=root,log=ui.log,paint=ui.paint,refresh=ui.refresh,channels=H.channels,active=H.current,focus=ui.focus,ask=H.ask}
  engines.codex.setup(opts); engines.agy.setup(opts)
  a.nvim_create_autocmd({'FocusLost','FocusGained'},{callback=function(e)
    H.focused=e.event=='FocusGained'
    if H.focused and H.active then permissions.sync(H,H.active);queue.schedule(H,H.active) end
  end})
  H.enter(create(root,'codex'))
end
function H.start(c,q,images,handoff)
  local s=c.session
  local function send()
    if not still_present(s) then
      c.send_after=nil
      return vim.notify('本地会话已移除或无法读取，请新建会话。已保留草稿。')
    end
    if not permissions.guard(H,c) then c.send_after=nil;return end
    if handoff then return relay.dispatch(H,create,c,handoff) end
    if c.send_after then c.send_after() end
    if not c.is_side then branch(s) end
    if not c.is_side and not s.named then
      local title=q:gsub('^%s+',''):match('[^\n]+') or '图片提问'
      s.title=H.trim(title,46);s.named=true
    end
    s.time=now()
    c.stopped=false
    if not c.is_side then H.invalidate_reviews(s.root) end
    H.backend(c).start(c,q,images)
    H.changed(c);H.save(s)
  end
  if not c.is_side then
    for _,other in ipairs(H.all) do
      if other~=s and other.root==s.root and other.main.busy then
        return picker.open({title='同一目录中有任务正在运行',items={
          {label='返回草稿',note='暂不发送'},
          {label='同时在这个目录运行',note='可能同时写文件',go=true},
          {label='新建独立 Git 工作树',note='保留原草稿',tree=true}},
          select=function(x)
            if x.go then send()
            elseif x.tree then H.worktree(s) end
          end})
      end
    end
  end
  send()
end
return H
