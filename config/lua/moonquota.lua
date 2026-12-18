-- An account snapshot is not a token balance. Use only server-reported windows;
-- never infer a reset, a paid credit balance or how many questions are left.
local rpc=require('moonrpc')
local Q={}
local root,redraw,waiting,updated,last_error
local buckets,primary,allowed={},'codex',nil
local function duration(minutes)
  if not minutes or minutes<=0 then return '窗口' end
  if minutes%1440==0 then return (minutes/1440)..'d' end
  if minutes%60==0 then return (minutes/60)..'h' end
  return minutes..'m'
end
local function expired(w)
  return w.resetsAt and w.resetsAt<=os.time()
end
local function remaining(w)
  if not w or type(w.usedPercent)~='number' or expired(w) then return end
  return ('%g%%'):format(math.max(0,math.min(100,100-w.usedPercent)))
end
local function changed()
  if redraw then redraw() end
end
local function snapshot(r)
  buckets={}
  local first=r.rateLimits or {}
  primary=first.limitId or 'codex'
  if next(first) then buckets[primary]=first end
  for k,v in pairs(r.rateLimitsByLimitId or {}) do
    if type(v)=='table' then buckets[k]=v end
  end
  if buckets.codex then primary='codex' end
  allowed=r.ordinaryUsageAllowed
  updated=os.time()
end
function Q.waiting() return waiting~=nil end
function Q.label()
  if last_error then return nil end
  local bucket=buckets[primary] or {}
  local parts={}
  for _,k in ipairs({'primary','secondary'}) do
    local w=bucket[k]
    local left=remaining(w)
    if left then parts[#parts+1]=duration(w.windowDurationMins)..' '..left end
  end
  if #parts>0 then
    if allowed==false or bucket.spendControlReached then parts[#parts+1]='受限' end
    return table.concat(parts,' · ')
  end
end
function Q.items()
  local items={}
  local function add(label,note)
    items[#items+1]={label=label,note=note}
  end
  if last_error then
    add('Codex 额度','暂未获取，请重试')
    if not updated then return items end
  end
  if allowed==false then add('常规额度','当前受限') end
  local function append(id)
    local b=buckets[id]
    if not b then return end
    local name=b.limitName or (id=='codex' and 'Codex' or id)
    if b.spendControlReached then add(name,'已达支出上限') end
    for _,k in ipairs({'primary','secondary'}) do
      local w=b[k]
      if w then
        local d=duration(w.windowDurationMins)
        local left=remaining(w)
        if left then
          add(name..' · '..d..(last_error and ' 上次剩余' or ' 剩余'),left)
          if w.resetsAt then add('  '..d..' 重置 · 本地时间',os.date('%m-%d %H:%M',w.resetsAt)) end
        elseif expired(w) then add(name..' · '..d,'等待刷新') end
      end
    end
    if id==primary and b.credits and b.credits.hasCredits and b.credits.balance then
      add('可用点数',tostring(b.credits.balance))
    end
  end
  append(primary)
  for _,id in ipairs(vim.fn.sort(vim.tbl_keys(buckets))) do
    if id~=primary then append(id) end
  end
  if #items==0 then add('Codex 额度',waiting and '读取中…' or '服务未返回额度') end
  if updated then add('更新于',os.date('%H:%M:%S',updated)) end
  return items
end
function Q.refresh(cb)
  if waiting then
    if cb then table.insert(waiting,cb) end
    return
  end
  local queue=cb and {cb} or {}
  waiting=queue
  local function finish(r,err)
    if waiting~=queue then return end
    waiting=nil
    last_error=not r and (err or 'Codex 未返回额度') or nil
    if r then snapshot(r) end
    changed()
    for _,fn in ipairs(queue) do fn(last_error) end
  end
  vim.defer_fn(function() finish(nil,'额度读取超时') end,12000)
  rpc.start(root,function(err)
    if waiting~=queue then return end
    if err then return finish(nil,err) end
    rpc.call('account/rateLimits/read',{excludeResetCreditDetails=true},finish)
  end)
end
function Q.event(method,p)
  if method=='account/rateLimits/updated' and p.rateLimits then
    local b=p.rateLimits
    local key=b.limitId or primary
    buckets[key]=vim.tbl_deep_extend('force',buckets[key] or {},b)
    updated,last_error=os.time(),nil
    changed()
  elseif method=='account/updated' and not p.reason then
    buckets,updated,allowed,last_error={},nil,nil,nil
    changed()
    if not waiting then Q.refresh() end
  end
end
function Q.setup(opt)
  root,redraw=opt.root,opt.refresh
  local group=vim.api.nvim_create_augroup('MoonQuota',{clear=true})
  vim.api.nvim_create_autocmd('FocusGained',{group=group,callback=function()
    if not updated or os.time()-updated>=90 then Q.refresh() end
  end})
  local timer=vim.uv.new_timer()
  timer:start(300000,300000,vim.schedule_wrap(function()
    if not updated or os.time()-updated>=240 then Q.refresh() end
  end))
  vim.api.nvim_create_autocmd('VimLeavePre',{group=group,once=true,callback=function()
    timer:stop();timer:close()
  end})
  vim.schedule(function() Q.refresh() end)
end
return Q
