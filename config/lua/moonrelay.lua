-- One Moon conversation owns its current native ID and one inactive return ticket.
-- The cached part of a relay contains only visible turns. Never cache the assembled
-- prompt, Git data, approval bodies or tool output in the Moon index.
local a,fn,uv=vim.api,vim.fn,vim.uv
local perm=require('moonpermissions')
local handoff=require('moonhandoff')
local continuity=require('mooncontinuity')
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
    display=s.main.display_inputs,anchor=s.main.relay_anchor,return_to=s.return_to,version=2})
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
    assert((x.version==1 or x.version==2) and x.root==s.root and x.engine==s.engine and x.key==s.key and type(x.display)=='table')
    assert(type(x.history)=='table')
    if x.anchor then assert(type(x.anchor)=='string' and type(x.display[x.anchor])=='string') end
    for hash,question in pairs(x.display) do
      assert(type(hash)=='string' and #hash==64 and type(question)=='string')
    end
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
  s.main.relay_anchor=data.anchor;s.return_to=data.return_to
end
-- A permanent fork may include a relay prompt. Copy its display aliases only.
-- Native bindings and the parent's later turns must never leak into the fork.
function R.inherit(parent,child)
  if not child or child==parent or child.link or child.root~=parent.root then return false end
  local display=parent.main.display_inputs
  if not display or not next(display) then return true end
  child.main.display_inputs=vim.deepcopy(display);child.earlier={}
  if not write(child,'fork') then
    vim.notify('未能保存接力显示记录，已取消在本机打开分叉。')
    return false
  end
  return true
end
-- During native replay, Moon already owns the timeline up to the last handoff.
-- Only an exact SHA match may move the boundary. Ignore lookalike user text.
function R.replay(c,raw)
  if c.relay_anchor and c.relay_anchor==fn.sha256(raw) then
    c.messages,c.index={},{}
    c.diff,c.ag_diff=nil,nil
  end
end
function R.transcript(c,tail)
  if c.is_side or not c.session.earlier then return c.messages end
  if c.session.relay_loading or (c.restoring and c.busy and c.relay_anchor) then return c.session.earlier end
  -- Rendering only needs the visible suffix. Handoffs and search still see all turns.
  if tail and #c.messages>=tail then return c.messages end
  local history=c.session.earlier
  local out=vim.list_slice(history,tail and math.max(1,#history+#c.messages-tail+1) or 1)
  vim.list_extend(out,c.messages)
  return out
end
local function snapshot(c)
  local all,seq={},0
  for _,m in ipairs(R.transcript(c)) do
    if m.kind=='user' or m.kind=='answer' or m.kind=='relay' then
      seq=math.max(seq+1,tonumber(m.seq) or 0)
      all[#all+1]={kind=m.kind,engine=m.engine or c.session.engine,text=m.text,seq=seq}
    end
  end
  return all
end
-- Bound the local cache separately from the model's byte budget. Keep the
-- initial instruction and explicit constraints even beyond the visible tail.
local function retained(messages)
  local important,out={},{}
  local first
  for i,m in ipairs(messages) do
    if m.kind=='user' then
      first=first or i
      if handoff.important(m.text) then important[#important+1]=i end
    end
  end
  local keep={}
  if important[1] then keep[important[1]]=true end
  for i=math.max(1,#important-11),#important do keep[important[i]]=true end
  -- A short choice can depend on an earlier options list, including after a
  -- restart when the visible tail no longer contains the preceding answer.
  for i,m in ipairs(messages) do
    if keep[i] and #m.text<=300 and messages[i-1] and messages[i-1].kind=='answer' then
      keep[i-1]=true
    end
  end
  for i,m in ipairs(messages) do
    if i==first or keep[i] or i>#messages-180 then
      out[#out+1]={kind=m.kind,engine=m.engine,seq=m.seq,text=handoff.redact(m.text)}
    end
  end
  return out
end
function R.discard(H,s)
  if H.release then H.release(s) end
  for _,c in ipairs({s.main,s.side}) do
    require('moonextras').clear(c)
    if c.id then H.backend(c).reset(c) end
    for _,b in ipairs({c.buf,c.input}) do
      if b and a.nvim_buf_is_valid(b) and #fn.win_findbuf(b)==0 then pcall(a.nvim_buf_delete,b,{force=true}) end
    end
  end
  if s.patch and a.nvim_buf_is_valid(s.patch) and #fn.win_findbuf(s.patch)==0 then pcall(a.nvim_buf_delete,s.patch,{force=true}) end
end
-- The old chat index remains authoritative until the receiving backend
-- acknowledges the turn. Never retry an ambiguous send behind the user's back.
local function rollback(H,s,reason)
  local prev=s.previous
  if not prev or s.returning then return end
  s.returning=true
  vim.schedule(function()
    if s.previous~=prev then return end
    s.main.relay_accepted=nil
    s.previous=nil
    for i,v in ipairs(H.all) do if v==s then H.all[i]=prev;break end end
    if H.active==s then H.enter(prev) else prev.unread=true end
    remove(s.link);R.discard(H,s)
    local cmd=s.engine=='codex' and '/codex' or '/gemini'
    H.ui.log(prev.main,'error',('转发未确认，已保留原对话和草稿。请核实后重试，或用 %s --new 问题 重新预览。\n%s')
      :format(cmd,handoff.redact(tostring(reason))))
  end)
end
function R.changed(H,c)
  local s=c.session
  if not c.is_side and s.previous and not c.busy and (c.last_error or c.stopped) then
    rollback(H,s,c.last_error or '已停止')
  end
end
function R.committed(s)
  -- Do not clear the prior record until the new index entry is durable.
  if s.old_link and s.old_link~=s.link then remove(s.old_link);s.old_link=nil end
end
function R.dispatch(H,create,c,x)
  local prev=c.session
  if H.can_relay and not H.can_relay(prev) then return end
  local extras=require('moonextras')
  if not blank(prev.side.input) or extras.label(prev.side) or extras.label(c) or prev.side.loading then
    return vim.notify('侧聊或附件有变化，已保留草稿，请先处理后再接力。')
  end
  if prev~=H.active or H.busy(prev) or H.pending(prev) or prev.permission~=x.permission
    or prev.engine~=x.source or a.nvim_buf_get_changedtick(c.input)~=x.tick or not continuity.current(prev)
    or not x.project or x.project~=continuity.project(prev,x.target) then
    return vim.notify('对话或权限已变化，请重新预览后发送。')
  end
  local s=create(prev.root,x.target,{key=prev.key,title=prev.title,pinned=prev.pinned,named=prev.named})
  s.saved=prev.saved
  s.buffer_key=s.key..'/'..tostring(uv.hrtime())
  s.earlier=retained(x.messages)
  s.return_to=continuity.ticket(c,x.messages)
  if s.return_to and x.account then s.return_to.account=x.account end
  local last=x.messages[#x.messages]
  s.earlier[#s.earlier+1]={kind='relay',seq=(last and last.seq or 0)+1,engine=x.target,
    text=H.name(prev.engine)..'  →  '..H.name(x.target)..(x.ticket and ' · 续接' or '')}
  local target=s.main
  target.display_inputs=vim.deepcopy(c.display_inputs or {})
  target.relay_anchor=fn.sha256(x.input)
  target.display_inputs[target.relay_anchor]=x.question
  if not write(s,x.input) then
    table.remove(H.all,1);return vim.notify('无法保存本机接力记录，未发送。')
  end
  for i,v in ipairs(H.all) do if v==prev then table.remove(H.all,i);break end end
  s.previous=prev;s.old_link=prev.link;s.editor=prev.editor
  s.diff_notes=vim.deepcopy(prev.diff_notes)
  if prev.panel=='code' then s.panel='code' end
  if not s.named then s.title=H.trim(x.question:match('[^\n]+') or x.question,46);s.named=true end
  H.enter(s)
  s.relay_pending=true
  local function ready()
    return s.previous==prev and not s.returning and H.active==s and not H.pending(s)
      and s.permission==x.permission and perm.guard(H,target) and continuity.current(prev)
      and x.project==continuity.project(s,x.target)
  end
  if not ready() then return rollback(H,s,'项目权限或路径已变化。') end
  H.ui.focus(target)
  local backend=H.backend(target)
  local function send()
    target.relay_accepted=function()
      if s.returning or s.previous~=prev or not target.id then return end
      target.relay_accepted=nil
      s.relay_pending,s.previous=nil,nil
      target.resume_id=target.id
      target.was_busy=target.busy
      H.save(s)
      vim.schedule(function() R.discard(H,prev) end)
    end
    backend.start(target,x.input,{},x.question)
    H.changed(target)
  end
  if not x.ticket then return send() end
  s.relay_loading=true
  backend.resume(target,x.ticket.id,function(err)
    if err or target.busy or not ready() or not continuity.matches(s,x.ticket) then
      return rollback(H,s,err or '会话身份、最近消息或权限未通过核验。未向该会话发送新问题。')
    end
    local function resume(account)
      if not ready() or not continuity.matches(s,x.ticket) or x.ticket.account~=account then
        return rollback(H,s,'无法确认接力账号或原会话。')
      end
      -- Historical turns just replayed are already in the global timeline.
      target.messages,target.index={},{}
      target.diff,target.ag_diff=nil,nil
      s.relay_loading=nil
      send()
    end
    if x.ticket.account then continuity.codex_account(s,resume) else resume() end
  end)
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
  if x.input~=x.original then
    local clean=handoff.redact(x.input)
    if clean~=x.input then
      a.nvim_buf_set_lines(x.buf,0,-1,false,vim.split(clean,'\n',{plain=true}))
      return vim.notify('已遮盖编辑时增加的疑似敏感值，请核对后再次发送。')
    end
  end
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
  if H.can_relay and not H.can_relay(x.c.session) then return end
  if H.busy(x.c.session) or H.pending(x.c.session) or not H.current(x.c) or H.active.permission~=x.permission or x.tick~=a.nvim_buf_get_changedtick(x.c.input)
    or not perm.guard(H,x.c) then return vim.notify('对话或权限已变化，未转发。') end
  H.start(x.c,x.input,{},x)
end
local function preview(x,prompt,meta,compose)
  local H=x.H
  x.original=prompt
  local b=a.nvim_create_buf(false,true);x.buf=b
  local bo=vim.bo[b]
  bo.bufhidden='wipe';bo.swapfile=false;bo.undofile=false;bo.undolevels=-1
  bo.filetype='moonpreview';bo.modeline=false;bo.modifiable=true
  a.nvim_buf_set_lines(b,0,-1,false,vim.split(prompt,'\n',{plain=true}))
  local w=math.max(20,math.min(vim.o.columns-6,98))
  local h=math.max(5,math.min(vim.o.lines-7,28))
  local title=' '..H.name(x.source)..'  →  '..H.name(x.target)..'   /   '..perm.label(x.c.session)..' '
  local footer=' W 切换篇幅   i 编辑   Esc 取消   回车发送给 '..H.name(x.target)..(x.ticket and '    N 另开会话' or '')..' '
  vim.cmd.stopinsert()
  local win=a.nvim_open_win(b,true,{relative='editor',style='minimal',width=w,height=h,row=math.max(1,math.floor((vim.o.lines-h-4)/2)),
    col=math.max(0,math.floor((vim.o.columns-w-2)/2)),border='rounded',title={{H.trim(title,w-4),perm.color(x.c.session)}},
    footer={{H.trim(footer,w-4),'MoonTip'}},footer_pos='right',zindex=90})
  x.win=win;current=x
  local wo=vim.wo[win]
  wo.wrap=true;wo.linebreak=true;wo.scrolloff=2;wo.cursorline=false
  wo.winhighlight='Normal:MoonInput,NormalFloat:MoonInput,FloatBorder:MoonAuthor'
  require('moonpreview').attach(H,win,b,w,prompt,meta,compose,x.ticket and ' · 续接' or ' · 新会话',
    '%=%@v:lua.MoonRelayCancel@ 取消  %T%#MoonGoldBar#%@v:lua.MoonRelaySend@ 发送给 '..H.name(x.target)..'  %T',
    function(body) x.original=body end)
  local function map(k,cb) vim.keymap.set('n',k,cb,{buffer=b,nowait=true,silent=true}) end
  if x.ticket then
    map('N',function()
      if table.concat(a.nvim_buf_get_lines(b,0,-1,false),'\n')~=x.original then
        return vim.notify('当前预览已编辑。请取消后用 --new 重新预览，避免丢失修改。')
      end
      close()
      R.request(H,x.c,x.target=='agy' and 'gemini' or 'codex','--new '..x.question)
    end)
  end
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
  if H.can_relay and not H.can_relay(s) then return end
  local fresh=question=='--new' or (question or ''):match('^%-%-new%s')
  if fresh then question=question:sub(6):gsub('^%s+','') end
  if vim.trim(question or '')=='' then return vim.notify('请在 /'..cmd..' 后面写下要交给 '..H.name(target)..' 的问题。') end
  if c.building or current then return vim.notify('正在准备转发预览。') end
  if H.busy(s) or H.pending(s) or c.loading or s.side.loading or s.reviewing then
    return vim.notify('请等待当前任务结束或先停止任务，再转发。')
  end
  if not blank(s.side.input) or require('moonextras').label(s.side) then return vim.notify('侧聊有未发送的草稿或附件，请先处理后再接力。') end
  if require('moonextras').label(c) then return vim.notify('接力只转发文字。请先用 /attachments 移除附件。') end
  if not perm.guard(H,c) then return end
  local x={H=H,c=c,source=s.engine,target=target,permission=s.permission,tick=a.nvim_buf_get_changedtick(c.input),
    root=s.root,project=continuity.project(s,target),question=handoff.redact(question),messages=snapshot(c)}
  local delta
  if not fresh then x.ticket,delta=continuity.delta(s,target,x.messages) end
  c.building=true
  local function show(prompt,meta,compose)
    c.building=nil
    if not prompt then return vim.notify('无法生成转发预览，未发送。') end
    if not H.current(c) or not valid(c.prompt) or x.tick~=a.nvim_buf_get_changedtick(c.input) or s.engine~=x.source
      or s.permission~=x.permission or H.busy(s) or H.pending(s) or vim.bo.filetype=='moonpicker' then
      return vim.notify('对话已变化，原草稿保留，请重新预览。')
    end
    preview(x,prompt,meta,compose)
  end
  local function build(account)
    x.account=account
    handoff.build({source=x.source,target=target,root=x.root,question=x.question,redacted=x.question~=question,
      messages=delta or x.messages,delta=delta~=nil,tools=c.messages,goal=c.goal},show)
  end
  if s.engine=='codex' and c.id then continuity.codex_account(s,build) else build() end
end
return R
