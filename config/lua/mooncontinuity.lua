-- One Moon conversation has two sides. The active native ID is already in
-- the chat index. Keep only the *other* engine's return ticket in the relay.
local fn,uv=vim.fn,vim.uv
local C={}

-- When the connected Codex account exposes an identity, bind its return
-- ticket to a per-chat digest. Never persist account names or refresh tokens.
function C.codex_account(s,done)
  local finished=false
  local function finish(digest)
    if finished then return end
    finished=true;done(digest)
  end
  vim.defer_fn(function() finish() end,3500)
  require('moonrpc').call('account/read',{refreshToken=false},function(r)
    local a=r and r.account
    if type(a)~='table' or a.type~='chatgpt' or type(a.email)~='string' or a.email=='' then return finish() end
    finish(fn.sha256(table.concat({s.key,a.email:lower(),a.workspaceName or ''},'\n')))
  end)
end

-- Reject a same-path replacement directory or a different local CLI profile.
-- No credentials or provider files are inspected.
function C.project(s,engine)
  if uv.fs_realpath(s.root)~=s.root then return end
  local st=uv.fs_stat(s.root)
  if not st or st.type~='directory' then return end
  local birth=st.birthtime or {}
  local config=engine=='codex' and (vim.env.CODEX_HOME or '') or vim.env.GEMINI_CLI_HOME
  return fn.sha256(table.concat({s.key,engine,s.root,uv.getuid(),st.dev,st.ino,
    birth.sec or 0,birth.nsec or 0,uv.os_homedir() or '',vim.env.XDG_CONFIG_HOME or '',config or ''},'\n'))
end

-- Match an actual message replayed by the target, not just a path or a title.
-- An empty, changed or non-replayable history needs an explicit fresh start.
local function last_user(c)
  for i=#c.messages,1,-1 do
    local item=c.messages[i]
    if item.kind=='user' and type(item.text)=='string' and item.text~='' then
      return fn.sha256(item.text)
    end
  end
end

-- A second Moon window may delete a chat or bind it to a different thread
-- while the preview or the receiving provider is still loading.
function C.current(s)
  if s.deleted then return false end
  if not s.saved then return true end
  local path=fn.stdpath('state')..'/chats/'..s.key..'.json'
  local ok,match=pcall(function()
    local st=uv.fs_lstat(path)
    if not st or st.type~='file' or st.uid~=uv.getuid() then return false end
    local row=vim.json.decode(table.concat(fn.readfile(path),''))
    return row.key==s.key and row.root==s.root and row.engine==s.engine
      and row.link==s.link and row.id==(s.main.id or s.main.resume_id)
  end)
  return ok and match
end

function C.ticket(c,history)
  local s=c.session
  local id=c.id or c.resume_id
  if not id or not history[#history] then return end
  local proof=last_user(c)
  local profile=C.project(s,s.engine)
  if not proof or not profile then return end
  return {engine=s.engine,id=id,profile=profile,proof=proof,seen=history[#history].seq}
end

local function valid(ticket,s,engine)
  return type(ticket)=='table' and ticket.engine==engine and type(ticket.id)=='string'
    and ticket.id~='' and type(ticket.seen)=='number' and ticket.seen>0
    and type(ticket.proof)=='string' and type(ticket.profile)=='string'
    and ticket.profile==C.project(s,engine)
end
function C.delta(s,engine,messages)
  local ticket=s.return_to
  if not valid(ticket,s,engine) then return end
  local first
  for i,m in ipairs(messages) do
    if m.seq==ticket.seen then first=i+1;break end
  end
  -- A pruned boundary or a gap cannot safely be described as a full delta.
  if not first or first>#messages then return end
  local delta={}
  for i=first,#messages do
    if messages[i].seq~=messages[i-1].seq+1 then return end
    delta[#delta+1]=messages[i]
  end
  return ticket,delta
end
function C.matches(s,ticket)
  local c=s.main
  if not valid(ticket,s,s.engine) or c.id~=ticket.id or last_user(c)~=ticket.proof then return false end
  if s.engine=='codex' then return c._permission==s.permission end
  return c.ag_server and c.ag_server.level==s.permission and c.ag_mode==(s.permission=='readonly' and 'plan' or 'default')
end
return C
