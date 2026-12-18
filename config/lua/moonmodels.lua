-- Catalog and choices are private to this Moon window. No global Codex config writes.
local rpc=require('moonrpc')
local picker=require('moonpicker')
local M={}
local root,refresh,focus,active
local listed,by_name,default,requests={}, {}, nil,nil
local function notify(s) vim.notify(s,vim.log.levels.INFO) end
function M.setup(opts)
  M.refresh=opts.refresh
  root,refresh,focus,active=opts.root,opts.refresh,opts.focus,opts.active
end
local function catalog(cb)
  if requests then table.insert(requests,cb);return end
  local queue={cb}
  requests=queue
  local all,lookup,recommended,cursors={},{},nil,{}
  local function finish(err)
    if requests~=queue then return end
    requests=nil
    if not err and #all==0 then err='Codex 没有返回可选模型，请检查登录。' end
    if not err then listed,by_name,default=all,lookup,recommended end
    for _,fn in ipairs(queue) do fn(err) end
  end
  local function page(cursor)
    rpc.call('model/list',{limit=50,includeHidden=false,cursor=cursor},function(r,e)
      if requests~=queue then return end
      if not r then return finish(e or '获取模型失败。') end
      for _,v in ipairs(r.data or {}) do
        local id=v.model or v.id
        if not v.hidden and id and not lookup[id] then
          local m={id=id,name=v.displayName or id,levels={},allowed={},default=v.defaultReasoningEffort}
          for _,x in ipairs(v.supportedReasoningEfforts or {}) do
            local level=x.reasoningEffort
            if level and not m.allowed[level] then
              m.allowed[level]=true;table.insert(m.levels,level)
            end
          end
          if not m.allowed[m.default] then m.default=m.levels[1] end
          if v.isDefault then recommended=m end
          table.insert(all,m)
          lookup[id]=m;lookup[v.id or id]=m
        end
      end
      if r.nextCursor and r.nextCursor~='' then
        if cursors[r.nextCursor] then return finish('Codex 模型列表分页异常。') end
        cursors[r.nextCursor]=true;return page(r.nextCursor)
      end
      finish()
    end)
  end
  vim.defer_fn(function() finish('读取模型列表超时，请重试。') end,15000)
  rpc.start(root,function(err)
    if requests~=queue then return end
    if err then finish(err) else page() end
  end)
end
local function usable(c,m,effort)
  return m and m.allowed[effort] and not (c.is_side and effort=='persistent')
end
local function normal(c,m)
  if not m then return end
  if usable(c,m,m.default) then return m.default end
  for _,k in ipairs(m.levels) do if usable(c,m,k) then return k end end
end
-- Do not override native Codex settings unless an override or a reset was requested.
-- model and effort stick to a Codex thread, so reset must also send an explicit pair.
function M.target(c)
  local main=c.session.main
  if c.choice then return c.choice,c.effort end
  if not c.is_side then
    if main.reset_target then return main.reset_target.id,normal(main,main.reset_target) end
    return main.model,main.actual_effort
  end
  local id,e=M.target(main)
  if not id and c.follow_reset and default then id=default.id end
  if e=='persistent' or (not e and c.follow_reset) then e=normal(c,by_name[id]) end
  return id,e
end
function M.options(c)
  local main=c.session.main
  local id,e=M.target(c)
  if not c.is_side and not c.choice and not c.reset_target then return {} end
  if c.is_side and not c.choice and not c.follow_reset and not main.choice and not main.reset_target
    and not c.id and main.actual_effort~='persistent' then return {} end
  return {model=id,effort=e}
end
function M.caption(c)
  local id,e=M.target(c)
  if not id then return c.is_side and '跟随主栏' or '选择模型' end
  return id..(e and ' · '..e or '')
end
local function update(c,m,effort)
  if m and effort and not usable(c,m,effort) then
    return notify('此栏不支持 '..effort..'，用 /model 查看选项。')
  end
  if m and #m.levels>0 and not normal(c,m) then return notify('此模型不支持临时侧聊。') end
  if not m and not c.is_side and c.id and not default and c.choice then
    return notify('没有找到默认模型，请用 /model 选择。')
  end
  c.choice=m and m.id or nil
  c.effort=m and (effort or normal(c,m)) or nil
  c.reset_target=(not m and not c.is_side) and default or nil
  c.follow_reset=(not m and c.is_side) or nil
  refresh()
  notify((not c.is_side and '主对话' or '侧聊')..' · 下一条  '..M.caption(c))
end
local level_names={none='关闭',minimal='最少',low='低',medium='中',high='高',xhigh='更高',max='最高',ultra='超高',persistent='持续'}
local function choose(c)
  local main=c.session.main
  local id,e=M.target(c)
  local function done() if not active or active(c) then focus(c) end end
  local function effort(m)
    local items,at={},1
    for _,k in ipairs(m.levels) do
      if usable(c,m,k) then
        local active=k==(id==m.id and e or normal(c,m))
        local note=(level_names[k] or '')..(k==normal(c,m) and ' · 默认' or '')
        items[#items+1]={label=k,note=note,active=active,value=k}
        if active then at=#items end
      end
    end
    if #items<2 then update(c,m,normal(c,m));return done() end
    picker.open({title=m.name..'  /  推理强度',items=items,start=at,
      footer='← 返回    ↵ 确定    Esc 取消',back=function() choose(c) end,cancel=done,
      select=function(it) update(c,m,it.value);done() end})
  end
  local items={{label=not c.is_side and '恢复默认模型' or '跟随主对话',note=not c.is_side and (default and default.id or '') or (M.target(main) or '自动'),active=not c.choice}}
  local at=1
  for _,m in ipairs(listed) do
    if #m.levels==0 or normal(c,m) then
      local active=m.id==c.choice
      items[#items+1]={label=m.name,note=active and (e or '当前') or (m==default and '推荐' or ''),active=active,model=m}
      if active then at=#items end
    end
  end
  picker.open({title=(not c.is_side and 'Codex 主对话' or '侧聊')..'  /  选择模型',
    items=items,start=at,cancel=done,select=function(it)
      if it.model then effort(it.model) else update(c);done() end
    end})
end
function M.command(c,args)
  args=vim.trim(args or '')
  local id,e=args:match('^(%S+)%s*(%S*)$')
  if args~='' and not id then return notify('用法  /model 模型ID [推理强度]') end
  if e=='' then e=nil end
  local origin=vim.api.nvim_get_current_win()
  c.loading=true;refresh()
  catalog(function(err)
    c.loading=false;refresh()
    if err then return notify(err) end
    if not id then
      if (active and not active(c)) or vim.api.nvim_get_current_win()~=origin then return notify('已读取模型列表，点栏顶的模型名打开。') end
      return choose(c)
    elseif id=='default' and not e then return update(c) end
    local m=by_name[id]
    if not m then return notify('找不到这个模型，输入 /model 查看列表。') end
    update(c,m,e)
  end)
end
return M
