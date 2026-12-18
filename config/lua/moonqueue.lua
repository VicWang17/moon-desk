-- Pending messages belong to the current window. A restart must never submit them.
local Q={}
local picker=require('moonpicker')
local permissions=require('moonpermissions')
local extra=require('moonextras')
local a,fn=vim.api,vim.fn

local function draft(c)
  return c.input and a.nvim_buf_is_valid(c.input) and table.concat(a.nvim_buf_get_lines(c.input,0,-1,false),'\n') or ''
end
local function clear(c)
  a.nvim_buf_set_lines(c.input,0,-1,false,{''})
end
local function classify(text)
  if text:sub(1,1)~='/' then return 'message' end
  if text:match('^/gemini%s+%S') or text:match('^/codex%s+%S') then return 'relay' end
  if text:match('^/review%s+gemini%s') or text=='/review gemini' then return 'review' end
end
local function bind(s,item)
  item.mode=s.permission
  item.engine=s.engine
  item.plan=s.main.plan
  item.native=s.main.id or s.main.resume_id
  item.model=s.engine=='agy' and s.main.model or s.main.choice
  item.effort=s.engine=='agy' and s.main.actual_effort or s.main.effort
end
local function changed(s,item)
  local now={}
  bind(s,now)
  return now.mode~=item.mode or now.engine~=item.engine or now.model~=item.model or now.effort~=item.effort or
    now.plan~=item.plan or (item.native and now.native~=item.native)
end
local function pause(H,s,reason)
  s.paused=reason
  H.ui.refresh()
  if H.active==s then vim.notify(reason..' · /queue 查看') end
end
function Q.count(s) return #(s.outbox or {}) end
local function valid(H,c)
  return H.active==c.session and c==c.session.main and not c.session.deleted
end
local function allowed(H,c)
  if not valid(H,c) then vim.notify('请在当前主对话使用队列。');return false end
  if extra.label(c) then vim.notify('队列和中途补充仅支持纯文字，请先处理附件。');return false end
  for name in pairs(c._skills or {}) do
    if draft(c):find('$'..name,1,true) then vim.notify('附带技能的请求请等待本轮完成后单独发送。');return false end
  end
  return true
end

function Q.enqueue(H,c,text)
  if not allowed(H,c) then return end
  local s=c.session
  local kind=classify(text)
  if not kind or text=='' then return vim.notify('可排队普通消息、/review gemini 或带问题的接力命令。') end
  if s.relay_pending or c.building or c.loading or c.restoring then return vim.notify('请等待会话加载或接力完成。') end
  if kind=='relay' and ((s.engine=='codex' and text:match('^/codex%s')) or
      (s.engine=='agy' and text:match('^/gemini%s'))) then return vim.notify('当前已经是这个模型。') end
  s.outbox=s.outbox or {}
  local n=#s.outbox
  if n>=20 then return vim.notify('队列已有 20 条，请先处理。') end
  if n>0 and s.outbox[n].kind~='message' then return vim.notify('审查或接力需要最后确认，请先处理队尾请求。') end
  local item={text=text,kind=kind}
  bind(s,item)
  table.insert(s.outbox,item)
  clear(c)
  H.ui.focus(c);H.ui.refresh()
  if not H.busy(s) then Q.schedule(H,s) end
end
function Q.steer(H,c,text)
  if not allowed(H,c) then return end
  if not c.busy or c.session.engine~='codex' or not c.turn or c.restoring or c.steering or c.compacting or c._operation then
    return vim.notify('仅可在 Codex 正在执行的轮次中补充文字。支持 /queue 排队。')
  end
  if not text:find('%S') then return vim.notify('使用 /steer 补充要求') end
  if not permissions.guard(H,c) then return end
  local tick=a.nvim_buf_get_changedtick(c.input)
  c.steering=true
  H.backend(c).steer(c,text,function(err)
    c.steering=nil
    if err and Q.count(c.session)>0 then pause(H,c.session,'补充指令失败，已暂停队列') end
    Q.schedule(H,c.session)
    if err then return vim.notify('未能确认补充指令。'..tostring(err)) end
    if a.nvim_buf_is_valid(c.input) and tick==a.nvim_buf_get_changedtick(c.input) then clear(c) end
    if valid(H,c) then H.ui.focus(c) end
  end)
end
function Q.follow(H,c,text)
  if not allowed(H,c) then return end
  local s=c.session
  if s.relay_pending or c.loading or c.restoring or c.steering then return vim.notify('上一条指令尚未处理完成，草稿已保留。') end
  if text:sub(1,1)=='/' then return Q.enqueue(H,c,text) end
  local items={{label='排到下一轮',note='按顺序发送',action=Q.enqueue}}
  if s.engine=='codex' and c.turn and not c.compacting and not c._operation then
    table.insert(items,{label='立即补充到本轮',note='/steer',action=Q.steer})
  end
  table.insert(items,{label='留在草稿',note='Esc'})
  local before=draft(c)
  picker.open({title='任务运行中',items=items,cancel=function() H.ui.focus(c) end,select=function(x)
    if not valid(H,c) or draft(c)~=before then return end
    if x.action then x.action(H,c,text) else H.ui.focus(c) end
  end})
end

local function deliver(H,s)
  local c=s.main
  if not H.focused or s~=H.active or s.deleted or s.archived or s.paused or Q.count(s)==0 or
      H.busy(s) or H.pending(s) or s.reviewing or c.loading or c.building or c.steering then return end
  local item=s.outbox[1]
  local mode,problem=permissions.read(s.root)
  if problem or mode~=item.mode or changed(s,item) then
    return pause(H,s,'权限、模型或会话已变化，请重新确认')
  end
  for _,other in ipairs(H.all) do
    if other~=s and other.root==s.root and other.main.busy then return pause(H,s,'同一项目还有任务运行中') end
  end
  if item.kind~='message' then
    if draft(c)~='' or extra.label(c) or fn.bufnr()~=c.input or vim.bo.filetype~='mooninput' then
      return pause(H,s,'接力或审查已就绪，请先处理当前草稿或面板')
    end
    table.remove(s.outbox,1)
    H.ui.put(c,item.text)
    H.ui.submit(c) -- prepares the editable preview, never sends directly
  else
    if c.send_after then return pause(H,s,'另有请求待发送') end
    local function submitted()
      c.send_after=nil;c.last=item.text
      table.remove(s.outbox,1)
    end
    c.send_after=submitted
    H.start(c,item.text,{})
    if c.send_after==submitted then c.send_after=nil end
    if s.outbox[1]==item then return pause(H,s,'未能发送，消息仍在队列里') end
  end
  H.ui.refresh()
end
function Q.schedule(H,s)
  if Q.count(s)==0 or s.draining or s.paused then return end
  s.draining=true
  vim.defer_fn(function() s.draining=nil;deliver(H,s) end,120)
end
function Q.completed(H,c)
  local s=c.session
  if Q.count(s)==0 then return end
  if c.stopped or c.last_error then return pause(H,s,'任务中止，已暂停队列') end
  Q.schedule(H,s)
end
function Q.menu(H,s)
  if Q.count(s)==0 then return vim.notify('队列为空。任务中按回车可排队，或用 /queue 消息。') end
  local c=s.main
  s.paused=s.paused or '手动暂停'
  H.ui.refresh()
  local function focus() H.ui.focus(c) end
  local function menu() Q.menu(H,s) end
  local rows={{label='继续按顺序发送',note=permissions.label(s),group='MoonReady'}}
  for i,x in ipairs(s.outbox) do table.insert(rows,{label=i..'  '..H.trim(x.text,66),note=({review='审查',relay='接力'})[x.kind],idx=i}) end
  picker.open({title='队列已暂停 · '..s.paused,width=74,items=rows,footer='↵ 管理消息    Esc 保持暂停',cancel=focus,select=function(row)
    if not valid(H,c) then return end
    if not row.idx then
      if not permissions.guard(H,c) then return end
      local function resume()
        if not valid(H,c) or not permissions.guard(H,c) then return end
        for _,x in ipairs(s.outbox) do bind(s,x) end
        s.paused=nil;focus();H.ui.refresh();Q.schedule(H,s)
      end
      for _,x in ipairs(s.outbox) do
        if changed(s,x) then
          return picker.open({title='按当前权限和模型重新排队？',items={{label='取消'},{label='确认 · '..permissions.label(s),yes=true}},
            select=function(v) if v.yes then resume() else menu() end end,cancel=menu})
        end
      end
      return resume()
    end
    local i=row.idx
    local item=s.outbox[i]
    local options={{label='移回草稿编辑',edit=true},{label='移到队首',first=true},{label='删除此条',group='MoonWarn',delete=true}}
    picker.open({title=H.trim(item.text,62),width=68,items=options,back=menu,cancel=menu,select=function(x)
      if not valid(H,c) or s.outbox[i]~=item then return end
      if x.edit and (draft(c)~='' or extra.label(c)) then return vim.notify('请先处理当前草稿，队列仍暂停。') end
      if x.first and item.kind~='message' then return vim.notify('审查和接力必须放在最后。') end
      table.remove(s.outbox,i)
      if x.first then table.insert(s.outbox,1,item) end
      if #s.outbox==0 then s.paused=nil end
      H.ui.refresh()
      if x.edit then return H.ui.put(c,item.text) end
      if #s.outbox>0 then menu() else focus() end
    end})
  end})
end
return Q
