-- Codex-native commands. All state stays on the selected channel.
local rpc=require('moonrpc')
local picker=require('moonpicker')
local permissions=require('moonpermissions')
local a=vim.api
local M={}
local function codex() return require('moonagent') end
local function clean(text) return vim.trim(tostring(text or ''):gsub('%c',' ')) end
local function current(H,c)
  return H.current(c) and not c.session.deleted and (c.engine or c.session.engine)=='codex'
end
local function focus(H,c) if current(H,c) then H.ui.focus(c) end end
local function fetch(H,c,method,params,cb)
  local s=c.session
  rpc.start(s.root,function(err)
    if err then return vim.notify(err) end
    if not current(H,c) then return end
    rpc.call(method,params,function(r,e)
      if not current(H,c) then return end
      if not r then return vim.notify('Codex · '..method..'  '..(e or '当前客户端不支持此项操作。')) end
      cb(r)
    end)
  end)
end
local function picker_for(H,c,title,items,select,footer)
  if not current(H,c) then return end
  if #items==0 then return vim.notify(title..' · 暂无内容') end
  picker.open({title=title,width=76,items=items,footer=footer,
    cancel=function() focus(H,c) end,
    select=function(row) if current(H,c) then select(row) end end})
end

-- Explicit skill selection is a local, single-send attachment. If the visible
-- mention is removed, never attach its path. Do not infer skills from history.
function M.decorate(c,params,q)
  local selected=c._skills
  c._skills=nil
  if selected and not c.is_side and not c.relay_accepted then
    local added={}
    for name in q:gmatch('%$([%w_.:%-]+)') do
      if selected[name] and not added[name] then
        table.insert(params.input,{type='skill',name=name,path=selected[name]})
        added[name]=true
      end
    end
  end
  if c.plan~=nil and not c.is_side then
    local model=params.model or c.model
    if not model then return 'Codex 没有提供模型名称，无法设置计划模式。请先用 /model 选择模型。' end
    params.collaborationMode={mode=c.plan and 'plan' or 'default',
      settings={model=model,reasoning_effort=params.effort or c.actual_effort or vim.NIL,developer_instructions=vim.NIL}}
  end
end
function M.skills(H,c,prefix)
  if not current(H,c) or c.is_side then return vim.notify('请在 Codex 主对话中选择技能。') end
  local b=c.input
  local tick=a.nvim_buf_get_changedtick(b)
  local draft=table.concat(a.nvim_buf_get_lines(b,0,-1,false),'\n')
  local function untouched()
    return a.nvim_buf_is_valid(b) and c.input==b and a.nvim_buf_get_changedtick(b)==tick
  end
  fetch(H,c,'skills/list',{cwds={c.session.root}},function(r)
    if not untouched() then return end
    local rows={}
    for _,entry in ipairs(r.data or {}) do
      if entry.cwd==c.session.root or vim.uv.fs_realpath(entry.cwd or '')==c.session.root then
        for _,v in ipairs(entry.skills or {}) do
          if v.enabled and v.path and v.name and vim.startswith(v.name:lower(),(prefix or ''):lower()) then
            local detail=(v.interface or {}).shortDescription or v.shortDescription or v.description or v.scope
            rows[#rows+1]={label='$'..v.name,skill=v,note=vim.fn.strcharpart(detail or '',0,100)}
          end
        end
      end
    end
    table.sort(rows,function(x,y) return x.label<y.label end)
    picker_for(H,c,'Codex 技能',rows,function(row)
      if not untouched() then return vim.notify('输入已改变，请重新选择技能。') end
      local base=draft:gsub('%$[%w_%.:%-]*$','')
      if base~='' and not base:find('%s$') then base=base..' ' end
      c._skills=c._skills or {}
      c._skills[row.skill.name]=row.skill.path
      H.ui.put(c,base..row.label..' ')
    end,'↵ 添加到草稿    Esc 取消')
  end)
end
local function mcp(H,c)
  local rows,seen={},{}
  local status={connected='已连接',notStarted='未启动',starting='启动中',authenticationRequired='需登录',
    failed='连接失败',cancelled='已取消',disabled='停用'}
  local function page(cursor)
    fetch(H,c,'mcpServerStatus/list',{threadId=c.id,cursor=cursor,limit=80},function(r)
      for _,v in ipairs(r.data or {}) do
        local tools=vim.tbl_keys(v.tools or {})
        table.sort(tools)
        local state=status[v.runtimeStatus] or v.runtimeStatus or v.authStatus or '未知'
        local note=state..' · '..(v.toolsError and '工具不可用' or #tools..' 工具')
        rows[#rows+1]={label=v.name,note=note,tools=tools}
      end
      local next_cursor=r.nextCursor
      if next_cursor and next_cursor~='' then
        if seen[next_cursor] then return vim.notify('MCP 服务列表分页异常。') end
        seen[next_cursor]=true;return page(next_cursor)
      end
      picker_for(H,c,'MCP 服务',rows,function(row)
        local list={}
        for _,name in ipairs(row.tools) do list[#list+1]={label=name} end
        picker_for(H,c,row.label..' · 工具',list,function() focus(H,c) end)
      end,'↵ 查看工具    Esc 关闭')
    end)
  end
  page()
end

local function plan(H,c,args)
  if c.busy or c.loading then return vim.notify('请等待本轮结束再切换计划模式。') end
  local prompt=args~='on' and args~='off' and args or ''
  if vim.startswith(prompt,'/') then return vim.notify('请在 /plan 后填写计划内容，不要嵌套其他命令。') end
  local requested=args=='on' or (args=='' and not c.plan) or prompt~=''
  local mode=requested and 'plan' or 'default'
  local b=c.input
  local tick=a.nvim_buf_get_changedtick(b)
  local function untouched()
    return c.input==b and a.nvim_buf_is_valid(b) and a.nvim_buf_get_changedtick(b)==tick
  end
  -- While capability discovery is pending a second Return must not silently
  -- send plain text outside plan mode. Leave the command intact on errors.
  local send=prompt~='' and a.nvim_buf_get_lines(b,0,-1,false)[1]=='' and a.nvim_buf_line_count(b)==1
  if send then
    H.ui.put(c,'/plan '..prompt)
    tick=a.nvim_buf_get_changedtick(b)
  end
  fetch(H,c,'collaborationMode/list',vim.empty_dict(),function(r)
    if c.busy or not untouched() then return vim.notify('对话已变化，未切换计划模式。') end
    for _,v in ipairs(r.data or {}) do
      if v.mode==mode then
        c.plan=requested
        H.ui.refresh()
        if send then H.ui.put(c,prompt);return H.ui.submit(c) end
        return vim.notify(requested and 'Codex · 下一轮使用计划模式' or 'Codex · 下一轮使用默认模式')
      end
    end
    vim.notify('此版本的 Codex 未提供 '..mode..' 模式。')
  end)
end

local goal_labels={active='进行中',paused='已暂停',blocked='遇到阻碍',usageLimited='额度受限',budgetLimited='达到预算',complete='已完成'}
local function goal_text(g)
  if not g then return '当前没有持续目标。用 /goal 目标内容 设置。' end
  return '目标 · '..(goal_labels[g.status] or g.status or '')..'   '..clean(g.objective)
    ..(g.tokensUsed and ('    '..g.tokensUsed..(g.tokenBudget and '/'..g.tokenBudget or '')..' tokens') or '')
end
local function goal(H,c,args)
  local method,params='get',{threadId=c.id}
  if args=='clear' then method='clear'
  elseif args=='resume' or args=='pause' then method='set';params.status=args=='pause' and 'paused' or 'active'
  elseif args~='' and args~='status' then
    method='set';params.objective=args;params.status='active'
  end
  if method~='get' then params.origin='user' end
  rpc.call('thread/goal/'..method,params,function(r,e)
    if c.id~=params.threadId or c.session.deleted then return end
    if not r then return vim.notify('Codex 目标 · '..(e or '该功能不可用。')) end
    if method=='clear' and not r.cleared then return vim.notify('当前没有可清除的目标。') end
    c.goal=r.goal
    H.ui.log(c,'info',method=='clear' and '已清除目标。' or goal_text(c.goal),'codex:goal')
  end)
end
local labels={pendingInit='准备中',running='执行中',interrupted='中断',completed='完成',errored='失败',shutdown='已关闭',notFound='未找到'}
local function activity(c,id,label,state,message,log)
  if not id then return end
  c.agents=c.agents or {}
  local row=c.agents[id] or {id=id,label='子任务 '..id:sub(-6)}
  row.label=label or row.label
  row.state=state or row.state or 'pendingInit'
  if state=='running' or state=='pendingInit' then row.message=nil end
  row.message=message or row.message
  c.agents[id]=row
  log(c,'tool','子任务 · '..row.label..'  '..(labels[row.state] or row.state)..'   /agents','codex:agent:'..id)
end
function M.item(c,i,done,log)
  if i.type=='collabAgentToolCall' then
    for _,id in ipairs(i.receiverThreadIds or {}) do
      local state=(i.agentsStates or {})[id] or {}
      activity(c,id,nil,state.status,state.message,log)
    end
  elseif i.type=='subAgentActivity' then
    local status=({started='running',interacted='running',interrupted='interrupted',completed='completed'})[i.kind]
    activity(c,i.agentThreadId,i.agentPath,status,nil,log)
  elseif i.type=='enteredReviewMode' then log(c,'info','审查 · '..clean(i.review),i.id)
  elseif done and i.type=='exitedReviewMode' then log(c,'answer',i.review or '审查结束。',i.id)
  elseif done and i.type=='contextCompaction' then log(c,'info','历史记录 · 上下文已压缩。',i.id) end
end
function M.event(c,method,p,log)
  if method=='turn/plan/updated' then
    local lines={}
    for _,row in ipairs(p.plan or {}) do
      local mark=({pending='○',inProgress='◐',completed='✓'})[row.status] or '·'
      lines[#lines+1]=mark..' '..clean(row.step)
    end
    if #lines>0 then log(c,'info',table.concat(lines,'\n'),'codex:plan:'..tostring(p.turnId)) end
  else
    c.goal=p.goal
    log(c,'info',p.goal and goal_text(p.goal) or '已清除目标。','codex:goal')
  end
end
local function agents(H,c)
  local rows={}
  for _,id in ipairs(vim.tbl_keys(c.agents or {})) do
    local x=c.agents[id]
    rows[#rows+1]={label=x.label,note=labels[x.state] or x.state,agent=x}
  end
  table.sort(rows,function(x,y) return x.label<y.label end)
  picker_for(H,c,'Codex 子任务',rows,function(row)
    local x=row.agent
    local function summary(text)
      H.ui.log(c,'info',x.label..' · '..row.note..'\n'..text,'codex:summary:'..x.id)
      focus(H,c)
    end
    if x.message and x.message~='' then return summary(x.message) end
    -- Inspect the latest visible answer without adopting a worker as a primary chat.
    fetch(H,c,'thread/read',{threadId=x.id,includeTurns=true},function(r)
      if not r.thread or r.thread.id~=x.id then return vim.notify('子会话编号不匹配。') end
      local last
      for _,t in ipairs(r.thread.turns or {}) do
        for _,i in ipairs(t.items or {}) do if i.type=='agentMessage' and i.text then last=i.text end end
      end
      summary(last or '暂未返回结果。')
    end)
  end,'↵ 查看最近答复    Esc 关闭')
end

-- Preserve the semantic boundary selected from the backend's completed turns.
-- Never assume the visible transcript matches provider turns after a handoff.
local function fork(H,c,args)
  local id,s=c.id,c.session
  local function spawn(turn)
    if not current(H,c) or id~=c.id or H.busy(s) or c.loading or H.pending(s) or not permissions.guard(H,c) then
      return vim.notify('当前会话或权限已变化，未分叉。')
    end
    c.loading=true;H.ui.refresh()
    codex().fork(c,turn,function(child_id,err)
      c.loading=false;H.ui.refresh()
      if err then return vim.notify(err) end
      if not current(H,c) or c.id~=id or not permissions.guard(H,c) then
        return vim.notify('分叉已完成。可在原项目的 Codex 历史中打开。')
      end
      local title=H.trim('分叉 · '..s.title,46)
      H.import(s.root,'codex',child_id,title,function(child)
        if c.display_inputs then
          local relay=require('moonrelay')
          if not relay.inherit or relay.inherit(s,child)==false then
            vim.notify('接力记录未能安全复制，未打开分叉。')
            return false
          end
        end
      end)
    end)
  end
  if args=='latest' then return spawn(nil) end
  fetch(H,c,'thread/read',{threadId=id,includeTurns=true},function(r)
    if not r.thread or r.thread.id~=id or c.id~=id then return vim.notify('会话编号已变化，未分叉。') end
    local rows={}
    for n,t in ipairs(r.thread.turns or {}) do
      if t.status=='completed' and t.id then
        local label
        for _,i in ipairs(t.items or {}) do
          if i.type=='userMessage' then
            local parts={}
            for _,v in ipairs(i.content or {}) do if v.type=='text' then parts[#parts+1]=v.text end end
            label=codex().displayed(c,table.concat(parts,'\n'))
            if label~='' then break end
          end
        end
        local title=vim.fn.strcharpart(clean(label),0,140)
        rows[#rows+1]={label=title~='' and title or '已完成的回合',note='第 '..n..' 轮',turn=t.id,n=n}
      end
    end
    if args~='' then
      for _,row in ipairs(rows) do
        if args==tostring(row.n) or args==row.turn then return spawn(row.turn) end
      end
      return vim.notify('未找到已完成的轮次。请输入 /fork 选择，或 /fork latest 从末尾分叉。')
    end
    if #rows==0 then return vim.notify('没有可分叉的已完成轮次。') end
    local newest={}
    for i=#rows,1,-1 do newest[#newest+1]=rows[i] end
    picker_for(H,c,'保留至哪一轮？',newest,function(row) spawn(row.turn) end,'↵ 分叉到新会话    同一目录，文件共享')
  end)
end
local function review_target(args)
  if args=='codex' then args='' else args=args:gsub('^codex%s+','') end
  if args=='' or args=='uncommitted' then return {type='uncommittedChanges'} end
  local base=args:match('^base%s+([^%s]+)$')
  local sha=args:match('^commit%s+(%x+)$')
  if base and not base:find('^%-') then return {type='baseBranch',branch=base} end
  if sha and #sha>=7 and #sha<=64 then return {type='commit',sha=sha,title=vim.NIL} end
  if args:match('^%S+')=='base' or args:match('^%S+')=='commit' then return end
  return {type='custom',instructions=args}
end
function M.command(H,c,cmd,args)
  if not current(H,c) or c.is_side then return vim.notify('请在 Codex 主对话使用 /'..cmd..'。') end
  args=vim.trim(args or '')
  if cmd=='agents' then return agents(H,c) end
  if cmd=='skills' then return M.skills(H,c,args:gsub('^%$','')) end
  if cmd=='mcp' then return mcp(H,c) end
  if cmd=='plan' then return plan(H,c,args) end
  if cmd=='compact' and args~='' then return vim.notify('请单独输入 /compact。Codex 不接受附加压缩指令。') end
  local target
  if cmd=='review' then
    target=review_target(args)
    if not target then return vim.notify('用法  /review  ·  /review base 分支  ·  /review commit 提交编号') end
  elseif cmd~='goal' and cmd~='fork' and cmd~='compact' then return end
  local s=c.session
  local allow_busy=cmd=='goal' and c.id and (args=='pause' or args=='clear' or args=='' or args=='status')
  if c.loading or s.reviewing or H.pending(s) or (H.busy(s) and not allow_busy) then
    return vim.notify('会话仍在处理任务或审批，请稍后重试。')
  end
  local need_existing=cmd=='fork' or cmd=='compact' or
    cmd=='goal' and (args=='' or args=='status' or args=='clear' or args=='pause' or args=='resume')
  if need_existing and not (c.id or c.resume_id) then return vim.notify('当前还没有 Codex 会话。') end
  if not permissions.guard(H,c) then return end
  c.loading=true;H.ui.refresh()
  codex().ensure(c,function(err)
    c.loading=false;H.ui.refresh()
    if err then return vim.notify(err) end
    if not current(H,c) or not permissions.guard(H,c) or not c.id or (c.busy and not allow_busy) then
      return vim.notify('对话或权限已变化，请重新执行命令。')
    end
    if cmd=='goal' then return goal(H,c,args) end
    if cmd=='fork' then return fork(H,c,args) end
    if not s.named and cmd=='review' then s.title='代码审查';s.named=true;H.save(s) end
    codex().control(c,cmd=='compact' and 'thread/compact/start' or 'review/start',target)
  end)
end
return M
