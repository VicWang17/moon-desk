-- A manual compression owns a turn. Automatic compression is one item inside
-- a normal turn, which can keep producing output after that item finishes.
local M={}

local function tokens(usage)
  local last=type(usage)=='table' and usage.last
  local n=type(last)=='table' and last.totalTokens
  if type(n)=='number' and n>=0 and n<math.huge then return n end
end

function M.reset(c)
  c.usage,c.usage_stale,c.compacting,c.compaction=nil,nil,nil,nil
  c._compact,c._ended_turn=nil,nil
end

function M.begin(c,kind)
  c.compacting=kind
  c._compact={turn=c.turn}
  if not c.usage_stale then c._compact.before=tokens(c.usage) end
end

function M.usage(c,p)
  local usage,turn=p.tokenUsage,p.turnId
  if type(usage)~='table' then return false end
  local current=c.turn or (c.compacting and c._compact.turn) or (not c.busy and c._ended_turn)
  if turn and current and turn~=current then return false end
  if c.busy and not c.turn and turn and turn==c._ended_turn then return false end
  c.usage=usage
  local n=tokens(usage)
  if n then
    local x=c._compact
    if c.compacting and (turn or c.turn) then
      -- The server can publish the fresh usage before item/completed.
      x.turn=turn or c.turn
      x.after=n
    elseif c.usage_stale and x and x.turn and x.turn==(turn or c.turn) and c.compaction then
      -- Usage can race both turn/completed and a late completion marker.
      if c.compaction.status=='completed' then c.compaction.after=n
      elseif c.compaction.status=='unconfirmed' then x.after=n end
    end
    c.usage_stale=nil
  end
  return true
end

local function settle(c,status,log)
  local x=c._compact
  local r={kind=c.compacting,status=status,before=x.before}
  c.compaction,c.compacting=r,nil
  if status=='completed' then
    r.after=x.after
    c.usage_stale=not r.after or nil
    log(c,'info',r.kind=='manual' and '上下文已压缩。' or 'Codex 已自动压缩上下文。',x.label or x.id)
  elseif status=='unconfirmed' then
    if not x.after then c.usage_stale=true end
    x.label=x.id or ('codex:compact:'..tostring(x.turn))
    log(c,'info','本轮已结束，尚未收到压缩完成标记。',x.label)
  end
end

function M.item(c,p,done,log)
  local turn,id=p.turnId or c.turn,p.item and p.item.id
  local x=c._compact
  if c.turn and turn and turn~=c.turn then return end
  if c.compacting then
    if not c.turn and turn and turn==c._ended_turn then return end
    if x.turn and turn and x.turn~=turn then return end
    if x.id and id and x.id~=id then return end
    x.turn,x.id=turn or x.turn,id or x.id
  else
    -- Older peers may send thread/compacted alongside the normal item.
    if x and turn and x.turn==turn and (not id or not x.id or x.id==id) then
      if done and c.compaction and c.compaction.status=='unconfirmed' and c._ended_turn==turn then
        c.compacting=c.compaction.kind
        settle(c,'completed',log)
      end
      return
    end
    if not c.busy or (not c.turn and turn and turn==c._ended_turn) then return end
    M.begin(c,'auto')
    x=c._compact
    x.turn,x.id=turn,id
  end
  if done then
    x.done=true
    if c.compacting=='auto' and not x.error then settle(c,'completed',log) end
  end
end

function M.error(c,p)
  local x=c._compact
  if not c.turn and p.turnId and p.turnId==c._ended_turn then return end
  if c.compacting and (not p.turnId or not (x.turn or c.turn) or p.turnId==(x.turn or c.turn)) then
    x.error=(p.error or {}).message or '压缩上下文失败。'
    x.turn=x.turn or p.turnId
    return x.error
  end
end

function M.finish(c,turn,log)
  c._ended_turn=turn.id or c.turn
  if not c.compacting then
    -- Some clients supply the item only in the complete turn payload.
    -- Its usage boundary is unknowable without an item/started notification.
    if turn.status~='completed' or (c._compact and c._compact.turn==turn.id) then return end
    for _,i in ipairs(turn.items or {}) do
      if i.type=='contextCompaction' then M.begin(c,'auto');c._compact.before=nil;break end
    end
    if not c.compacting then return end
  end
  local x=c._compact
  x.turn=x.turn or c._ended_turn
  for _,i in ipairs(turn.items or {}) do
    if i.type=='contextCompaction' and (not x.id or x.id==i.id) then
      x.done,x.id=true,i.id
    end
  end
  if turn.status=='interrupted' then settle(c,'interrupted',log)
  elseif turn.status=='failed' or x.error then settle(c,'failed',log);return x.error
  elseif turn.status=='completed' and x.done then settle(c,'completed',log)
  else settle(c,'unconfirmed',log) end
end

function M.abort(c)
  if c.compacting then
    c._ended_turn=c.turn or c._compact.turn or c._ended_turn
    settle(c,c._cancel and 'interrupted' or 'failed')
  end
end
return M
