-- Context is per channel. Keep account limits, lifetime usage and window
-- occupancy separate. Codex alone decides when to compact automatically.
local picker=require('moonpicker')
local M={}
local function number(n)
  if type(n)=='number' and n>=0 and n<math.huge and n==math.floor(n) then return n end
end
local function fmt(n)
  if not number(n) then return '—' end
  local rev=string.format('%.0f',n):reverse():gsub('(%d%d%d)','%1,')
  return (rev:reverse():gsub('^,',''))
end
local function percent(n,total)
  if not n or not total or total==0 then return end
  if n==0 then return '0%' end
  if n*100<total then return '<1%' end
  if n>=total then return '100%' end
  return math.min(99,math.floor(100*n/total+0.5))..'%'
end
function M.snapshot(c)
  local u=type(c.usage)=='table' and c.usage or {}
  local last=type(u.last)=='table' and u.last or {}
  local total=type(u.total)=='table' and u.total or {}
  local x={size=number(u.modelContextWindow),total=number(total.totalTokens),busy=c.compacting}
  if x.size==0 then x.size=nil end
  if c.usage_stale then return x end
  x.used=number(u.contextTokens) or number(last.totalTokens)
  if x.used and x.size then
    x.remaining=math.max(0,x.size-x.used)
    x.pct=percent(x.used,x.size)
    x.fraction=x.used/x.size
  end
  x.input=number(last.inputTokens)
  x.output=number(last.outputTokens)
  x.cached=number(last.cachedInputTokens)
  if x.input and x.cached and x.cached<=x.input then x.hit=percent(x.cached,x.input) end
  return x
end
function M.label(c,short)
  local x=M.snapshot(c)
  if x.busy then
    local how=x.busy=='manual' and '手动' or '自动'
    return short and '◐ 压缩' or how..'压缩中','MoonGoldBar'
  end
  local n=x.fraction
  local mark=not n and '○' or n>=.95 and '●' or n>=.75 and '◕' or n>=.5 and '◑' or n>=.25 and '◔' or '○'
  local color=not n and 'MoonDimBar' or n>=.95 and 'MoonStop' or n>=.80 and 'MoonGoldBar' or 'MoonDimBar'
  local value=x.pct or (c.usage_stale and not short and '待更新' or '—')
  return (short and '' or '上下文 ')..mark..(not short and x.pct and ' 已用 ' or ' ')..value,color
end
local outcomes={completed='已完成',failed='失败',interrupted='已停止',unconfirmed='未确认完成'}
local function codex(c) return (c.engine or c.session.engine)=='codex' end
local function action(H,c)
  if not codex(c) or c.is_side then return end
  if not (c.id or c.resume_id) then return '尚无会话' end
  local s=c.session
  if c.compacting then return '压缩中' end
  if H.busy(s) or H.pending(s) or s.reviewing or c.loading or c.building then return '请等待本轮结束' end
  if s.outbox and #s.outbox>0 then return '先处理队列' end
  return '可用',true
end
function M.open(H,c)
  if not H.current(c) then return end
  local x=M.snapshot(c)
  local rows={}
  local function add(label,note,group)
    rows[#rows+1]={label=label,note=note,group=group}
  end
  local used=x.pct and '已用约 '..x.pct or x.used and '已用量' or c.usage_stale and '压缩后等待更新' or '等待上报'
  add(used..' · tokens',fmt(x.used)..' / '..fmt(x.size),'MoonAssistant')
  if x.remaining then add('估算剩余',fmt(x.remaining)) end
  if x.input then add('最近一次输入',fmt(x.input)) end
  if x.hit then add('其中从缓存读取',fmt(x.cached)..' · '..x.hit) end
  if x.output then add('最近一次输出',fmt(x.output)) end
  if x.total then add('本会话累计 · tokens',fmt(x.total)) end
  if codex(c) then
    add('自动压缩',x.busy=='auto' and '正在压缩' or 'Codex 原生策略','MoonSky')
    local r=c.compaction
    if x.busy=='manual' then add('手动压缩','正在压缩','MoonSky')
    elseif not x.busy and r then
      add('上次'..(r.kind=='manual' and '手动' or '自动')..'压缩',outcomes[r.status] or '状态未知')
      if r.status=='completed' and (r.before or r.after) then add('压缩前后 · tokens',fmt(r.before)..' → '..fmt(r.after)) end
    end
    local why,can=action(H,c)
    if can then
      rows[#rows+1]={label='提前压缩当前上下文',note='/compact',group='MoonReady',compact=true}
    elseif why then add('提前压缩',why) end
  else add('上下文管理','由 Antigravity 处理') end
  local id=c.id or c.resume_id
  local function done() if H.current(c) then H.ui.focus(c) end end
  picker.open({title=H.name(c.session.engine)..(c.is_side and ' · 侧聊' or '')..' · 上下文',
    items=rows,width=74,footer='最近上报值    ↵ 选择    Esc 返回',cancel=done,select=function(row)
      if not row.compact then return done() end
      local _,ok=action(H,c)
      if not H.current(c) or id~=(c.id or c.resume_id) or not ok then
        done();return vim.notify('当前会话或任务状态已变化，未发起压缩。')
      end
      done()
      require('mooncodex').command(H,c,'compact','')
    end})
end
return M
