-- A private stdio connection. Never listen on a TCP port or share the desktop daemon.
local M = {}
local job, ready, seq, pending, starting = nil, false, 0, {}, {}
local function send(obj)
  if not job then return false end
  local ok,n=pcall(vim.fn.chansend,job,vim.json.encode(obj)..'\n')
  return ok and n>0
end
local function receive(line)
  local ok, x = pcall(vim.json.decode, line, {luanil={object=true}})
  if not ok or type(x) ~= 'table' then return end
  if x.method and x.id ~= nil then
    local source,responded = job,false
    local function reply(result, err)
      if source ~= job or responded then return end
      responded=true
      send({id=x.id, result=result, error=err})
    end
    return M.on_request(x.method, x.params or {}, reply, x.id)
  elseif x.method then
    M.on_event(x.method, x.params or {})
  elseif x.id ~= nil then
    local cb=pending[x.id]
    pending[x.id]=nil
    if cb then cb(x.result, x.error and x.error.message) end
  end
end
function M.call(method, params, cb)
  seq=seq+1
  local id=seq
  pending[id]=cb
  if not send({method=method, params=params, id=id}) then
    pending[id]=nil
    if cb then cb(nil, 'Codex 连接已关闭，请重新发送。') end
  end
end
local function finish(err)
  local waiters=starting
  starting={}
  for _,cb in ipairs(waiters) do
    local ok,e=pcall(cb,err)
    if not ok then vim.notify('Moon RPC  '..tostring(e),vim.log.levels.ERROR) end
  end
end
function M.start(root, cb)
  if ready then return cb() end
  starting[#starting+1]=cb
  if job then return end
  local exe=vim.fn.exepath('codex')
  if exe=='' then return finish('没有找到 codex，请检查 PATH。') end
  local partial=''
  local ok,handle=pcall(vim.fn.jobstart,{exe,'app-server','--stdio'}, {
    cwd=root, on_stdout=function(id, data)
      if id~=job or not data then return end
      data[1]=partial .. data[1]
      partial=table.remove(data)
      for _,line in ipairs(data) do
        local ok,err=pcall(receive,line)
        if not ok then vim.notify('Moon RPC  '..tostring(err),vim.log.levels.ERROR) end
      end
    end,
    on_exit=function(id,code)
      if id~=job then return end
      ready,job=false,nil
      local msg='Codex 进程已退出 ('..code..')。检查 codex login status 或用 /resume 重连。'
      local missing=pending
      pending={}
      for _,fn in pairs(missing) do pcall(fn,nil,msg) end
      finish(msg)
      M.on_exit(msg)
    end,
  })
  if not ok or handle<1 then return finish('无法启动 '..exe) end
  job=handle
  vim.defer_fn(function()
    if ready or job~=handle then return end
    M.close();finish('Codex 初始化超时，请重试。')
  end,30000)
  M.call('initialize',{clientInfo={name='moon_ide',title='Moon Desk',version='0.3.0'},capabilities={experimentalApi=true}},function(result,err)
    if not result then M.close();return finish(err or 'Codex 初始化失败') end
    send({method='initialized'})
    ready=true
    finish()
  end)
end
function M.close()
  if job then pcall(vim.fn.chanclose,job,'stdin') end
  job=nil; ready=false; pending={}
end
return M
