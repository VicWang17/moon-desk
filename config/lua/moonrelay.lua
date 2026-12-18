-- Each handoff starts a fresh native thread, while the user keeps one Moon conversation.
-- The cached part of a relay contains only visible turns. Never cache the assembled
-- prompt, Git data, approval bodies or tool output in the Moon index.
local a,fn,uv=vim.api,vim.fn,vim.uv
local perm=require('moonpermissions')
local R={}
local dir=fn.stdpath('state')..'/relays'
local current
local function valid(w) return w and a.nvim_win_is_valid(w) end
local function blank(b)
  return not b or not a.nvim_buf_is_valid(b) or (a.nvim_buf_line_count(b)==1 and a.nvim_buf_get_lines(b,0,1,false)[1]=='')
end
local function remove(path)
  if path and #path==64 and path:match('^%x+$') then uv.fs_unlink(dir..'/'..path..'.json') end
end
function R.previewing(s)
  return current and current.c.session==s
end
-- A stale or damaged index must never delete a different chat's relay.
function R.forget(s)
  if not s.link then return true end
  if type(s.link)~='string' or #s.link~=64 or not s.link:match('^%x+$') then return false end
  local path=dir..'/'..s.link..'.json'
  local st,_,code=uv.fs_lstat(path)
  if not st then return code=='ENOENT' end
  local parent=uv.fs_lstat(dir)
  if not parent or parent.type~='directory' or st.type~='file' or st.uid~=uv.getuid() then return false end
  local ok,x=pcall(function() return vim.json.decode(table.concat(fn.readfile(path,'b'),'\n')) end)
  if not ok or type(x)~='table' or x.key~=s.key then return false end
  return uv.fs_unlink(path)
end
local function write(s,input)
  local data=vim.json.encode({key=s.key,root=s.root,engine=s.engine,history=s.earlier,
    display=s.main.display_inputs,version=1})
  local hash=fn.sha256(s.key..input..tostring(uv.hrtime()))
  local file=dir..'/'..hash..'.json'
  uv.fs_mkdir(dir,448)
  local st=uv.fs_lstat(dir)
  if not st or st.type~='directory' or st.uid~=uv.getuid() or bit.band(st.mode,63)~=0 then return end
  local fd=uv.fs_open(file,'wx',384)
  if not fd then return end
  local n=uv.fs_write(fd,data,0)
  local ok=n==#data and uv.fs_fsync(fd)
  uv.fs_close(fd)
  if not ok then remove(hash);return end
  s.link=hash;s.loaded_relay=true
  return true
end
function R.restore(s)
  local id=s.link
  if not id or s.loaded_relay then return end
  if type(id)~='string' or #id~=64 or not id:match('^%x+$') then return end
  local path=dir..'/'..id..'.json'
  local ok,data=pcall(function()
    local st=uv.fs_lstat(path)
    assert(st and st.type=='file' and st.uid==uv.getuid() and bit.band(st.mode,63)==0)
    local x=vim.json.decode(table.concat(fn.readfile(path,'b'),'\n'))
    assert(x.version==1 and x.root==s.root and x.engine==s.engine and x.key==s.key and type(x.display)=='table')
    assert(type(x.history)=='table')
    for _,m in ipairs(x.history) do
      assert(type(m.text)=='string' and (m.kind=='user' or m.kind=='answer' or m.kind=='relay'))
    end
    return x
  end)
  if not ok then
    vim.notify('未读到本机接力记录，只加载当前引擎的原生会话。')
    return
  end
  s.main.display_inputs=data.display;s.earlier=data.history;s.loaded_relay=true
end
function R.transcript(c)
  if c.is_side or not c.session.earlier then return c.messages end
  local out=vim.list_slice(c.session.earlier)
  vim.list_extend(out,c.messages)
  return out
end
local function snapshot(c)
  local items=R.transcript(c)
  local r={}
  for i=math.max(1,#items-179),#items do
    local m=items[i]
    if m.kind=='user' or m.kind=='answer' or m.kind=='relay' then
      r[#r+1]={kind=m.kind,engine=m.engine or c.session.engine,text=m.text}
    end
  end
  return r
end
function R.discard(H,s)
  for _,c in ipairs({s.main,s.side}) do
    require('moonextras').clear(c)
    if c.id then H.backend(c).reset(c) end
    for _,b in ipairs({c.buf,c.input}) do
      if b and a.nvim_buf_is_valid(b) and #fn.win_findbuf(b)==0 then pcall(a.nvim_buf_delete,b,{force=true}) end
    end
  end
  if s.patch and a.nvim_buf_is_valid(s.patch) and #fn.win_findbuf(s.patch)==0 then pcall(a.nvim_buf_delete,s.patch,{force=true}) end
end
function R.changed(H,c)
  local s=c.session
  if c.is_side or not s.previous then return end
  local prev=s.previous
  if c.id then
    s.previous=nil
    H.save(s)
    vim.schedule(function() R.discard(H,prev) end)
    return
  end
  if c.busy or not c.last_error or s.returning then return end
  s.returning=true
  vim.schedule(function()
    if s.previous~=prev then return end
    s.previous=nil
    for i,v in ipairs(H.all) do if v==s then H.all[i]=prev;break end end
    if H.active==s then H.enter(prev) else prev.unread=true end
    remove(s.link);R.discard(H,s)
    H.ui.log(prev.main,'error','转发未完成，已保留原对话与草稿。\n'..tostring(c.last_error))
  end)
end
function R.committed(s)
  -- Do not clear the prior record until the new index entry is durable.
  if s.old_link and s.old_link~=s.link then remove(s.old_link);s.old_link=nil end
end
function R.dispatch(H,create,c,x)
  local prev=c.session
  if prev~=H.active or H.busy(prev) or H.pending(prev) or prev.permission~=x.permission
    or prev.engine~=x.source or a.nvim_buf_get_changedtick(c.input)~=x.tick then
    return vim.notify('对话或权限已变化，请重新预览后发送。')
  end
  local s=create(prev.root,x.target,{key=prev.key,title=prev.title,pinned=prev.pinned,named=prev.named})
  s.saved=prev.saved
  s.buffer_key=s.key..'/'..tostring(uv.hrtime())
  s.earlier=x.messages
  s.earlier[#s.earlier+1]={kind='relay',engine=x.target,text=H.name(prev.engine)..'  →  '..H.name(x.target)}
  s.main.display_inputs={[fn.sha256(x.input)]=x.question}
  if not write(s,x.input) then
    table.remove(H.all,1);return vim.notify('无法保存本机接力记录，未发送。')
  end
  for i,v in ipairs(H.all) do if v==prev then table.remove(H.all,i);break end end
  s.previous=prev;s.old_link=prev.link;s.editor=prev.editor
  if prev.panel=='code' then s.panel='code' end
  if not s.named then s.title=H.trim(x.question:match('[^\n]+') or x.question,46);s.named=true end
  H.enter(s)
  if s~=H.active or s.permission~=x.permission or not perm.guard(H,s.main) then
    s.main.last_error='项目权限或路径已变化。';R.changed(H,s.main);return
  end
  H.ui.focus(s.main)
  H.backend(s.main).start(s.main,x.input,{},x.question)
  H.changed(s.main);H.save(s)
end
local function close()
  local x=current;current=nil
  if not x then return end
  if valid(x.win) then a.nvim_win_close(x.win,true) end
  if x.H.current(x.c) then x.H.ui.focus(x.c) end
  return x
end
function R.cancel() close() end
function R.confirm()
  local x=current
  if not x or not valid(x.win) or a.nvim_get_current_win()~=x.win then return end
  x.input=table.concat(a.nvim_buf_get_lines(x.buf,0,-1,false),'\n')
  local marker='\n\nUSER\n'
  local at=x.input:find(marker,1,true)
  if at then
    local edited=x.input:sub(at+#marker)
    if not edited:find('%S') then return vim.notify('请保留本次问题。') end
    x.question=edited
  elseif x.input~=x.original then
    return vim.notify('请保留单独一行的 USER 和下方的新问题。')
  end
  if vim.trim(x.input)=='' then return vim.notify('转发内容为空。') end
  close()
  local H=x.H
  if H.busy(x.c.session) or H.pending(x.c.session) or not H.current(x.c) or H.active.permission~=x.permission or x.tick~=a.nvim_buf_get_changedtick(x.c.input)
    or not perm.guard(H,x.c) then return vim.notify('对话或权限已变化，未转发。') end
  H.start(x.c,x.input,{},x)
end
local function preview(x,prompt,meta)
  local H=x.H
  x.original=prompt
  local b=a.nvim_create_buf(false,true);x.buf=b
  local bo=vim.bo[b]
  bo.bufhidden='wipe';bo.swapfile=false;bo.undofile=false;bo.undolevels=-1
  bo.filetype='moonpreview';bo.modeline=false;bo.modifiable=true
  a.nvim_buf_set_lines(b,0,-1,false,vim.split(prompt,'\n',{plain=true}))
  local w=math.max(20,math.min(vim.o.columns-6,98))
  local h=math.max(5,math.min(vim.o.lines-7,28))
  local counts=('  %d 条消息 · %d 次提交'):format(meta.messages or 0,meta.commits or 0)
  local warnings=(meta.truncated and ' · 已截短' or '')..(meta.redacted and ' · 已遮盖敏感值' or '')
  local title=' '..H.name(x.source)..'  →  '..H.name(x.target)..'   /   '..perm.label(x.c.session)..' '
  local footer=' i 编辑    Esc 取消    回车发送给 '..H.name(x.target)..' '
  vim.cmd.stopinsert()
  local win=a.nvim_open_win(b,true,{relative='editor',style='minimal',width=w,height=h,row=math.max(1,math.floor((vim.o.lines-h-4)/2)),
    col=math.max(0,math.floor((vim.o.columns-w-2)/2)),border='rounded',title={{H.trim(title,w-4),perm.color(x.c.session)}},
    footer={{H.trim(footer,w-4),'MoonTip'}},footer_pos='right',zindex=90})
  x.win=win;current=x
  local wo=vim.wo[win]
  wo.wrap=true;wo.linebreak=true;wo.scrolloff=2;wo.cursorline=false
  wo.winhighlight='Normal:MoonInput,NormalFloat:MoonInput,FloatBorder:MoonAuthor'
  wo.winbar='%#MoonDimBar#'..H.trim(counts..warnings,math.max(0,w-29))..'%=%@v:lua.MoonRelayCancel@ 取消  %T%#MoonGoldBar#%@v:lua.MoonRelaySend@ 发送给 '..H.name(x.target)..'  %T'
  local function map(k,cb) vim.keymap.set('n',k,cb,{buffer=b,nowait=true,silent=true}) end
  map('<Esc>',R.cancel);map('q',R.cancel);map('<C-c>',R.cancel);map('<CR>',R.confirm)
  for _,key in ipairs({'<F10>','<C-e>','<C-s>','<C-k>','<C-g>','<C-b>','<C-p>','<F6>','<F7>'}) do
    vim.keymap.set({'n','i'},key,'<Nop>',{buffer=b,silent=true})
  end
  a.nvim_create_autocmd('WinLeave',{buffer=b,once=true,callback=function()
    vim.schedule(function()
      if current==x then current=nil;if valid(win) then a.nvim_win_close(win,true) end end
    end)
  end})
end
_G.MoonRelayCancel=function() vim.schedule(R.cancel) end
_G.MoonRelaySend=function() vim.schedule(R.confirm) end
function R.request(H,c,cmd,question)
  local s=c.session
  if c.is_side then return vim.notify('请在主对话中转发，侧聊不会带入主对话。') end
  local target=cmd=='codex' and 'codex' or 'agy'
  if target==s.engine then return vim.notify('当前已经是 '..H.name(target)..'，直接提问即可。未发送。') end
  if vim.trim(question or '')=='' then return vim.notify('请在 /'..cmd..' 后面写下要交给 '..H.name(target)..' 的问题。') end
  if c.building or current then return vim.notify('正在准备转发预览。') end
  if H.busy(s) or H.pending(s) or c.loading or s.side.loading or s.reviewing then
    return vim.notify('请等待当前任务结束或先停止任务，再转发。')
  end
  if not blank(s.side.input) or require('moonextras').label(s.side) then return vim.notify('侧聊有未发送的草稿或附件，请先处理后再接力。') end
  if require('moonextras').label(c) then return vim.notify('接力只转发文字。请先用 /attachments 移除附件。') end
  if not perm.guard(H,c) then return end
  local x={H=H,c=c,source=s.engine,target=target,permission=s.permission,tick=a.nvim_buf_get_changedtick(c.input),
    root=s.root,question=question,messages=snapshot(c)}
  c.building=true
  require('moonhandoff').build({source=x.source,target=target,root=x.root,question=question,messages=x.messages},function(prompt,meta)
    c.building=nil
    if not prompt then return vim.notify('无法生成转发预览，未发送。') end
    if not H.current(c) or not valid(c.prompt) or x.tick~=a.nvim_buf_get_changedtick(c.input) or s.engine~=x.source
      or s.permission~=x.permission or H.busy(s) or H.pending(s) or vim.bo.filetype=='moonpicker' then
      return vim.notify('对话已变化，原草稿保留，请重新预览。')
    end
    preview(x,prompt,meta or {})
  end)
end
return R
