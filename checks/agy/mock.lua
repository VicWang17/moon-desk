-- Run via checks/run.sh so every child process has a temporary home.
local cwd=vim.fn.getcwd()
local dir=vim.fn.tempname()
vim.fn.mkdir(dir..'/moon-test/bin','p',448)
vim.env.XDG_CONFIG_HOME=dir;vim.env.NVIM_APPNAME='moon-test'
local mock=cwd..'/checks/agy/mock.py'
local exe=vim.fn.stdpath('config')..'/bin/agy'
assert(exe==dir..'/moon-test/bin/agy',exe)
assert(vim.uv.fs_symlink(mock,exe))
assert(vim.fn.executable(exe)==1 and vim.uv.fs_realpath(exe)==vim.uv.fs_realpath(mock))
local home=dir..'/home'
local project=dir..'/project'
local state=home..'/.gemini/antigravity-cli'
vim.fn.mkdir(state..'/conversations','p',448)
vim.fn.mkdir(project,'p',448)
vim.uv.os_homedir=function() return home end
local jobstart,executable=vim.fn.jobstart,vim.fn.executable
local seatbelt='/usr/bin/sandbox-exec'
local has_seatbelt=executable(seatbelt)==1
-- On other systems, test how the command is composed. The jobstart stub
-- below launches only our Python peer. Only macOS runs the real probes.
if not has_seatbelt then
  vim.fn.executable=function(path)
    if path==seatbelt then return 1 end
    return executable(path)
  end
end
local launches={}
local sandbox
vim.fn.jobstart=function(cmd,opts)
  local level
  if cmd[1]==seatbelt then
    level='readonly'
    assert(cmd[8]=='-p' and cmd[9]:find('deny default'))
    assert(cmd[10]==vim.uv.fs_realpath(mock))
    sandbox=vim.list_slice(cmd,1,9)
    -- The Python mock is not permitted by the production sandbox. Only the
    -- protocol mock runs outside Seatbelt. Test the real profile separately.
    cmd=vim.list_slice(cmd,10)
    assert(cmd[#cmd]=='--cli_log_file=/dev/null')
  else
    level=cmd[#cmd]=='--sandbox' and 'default' or 'full'
    if level=='full' then assert(cmd[#cmd]=='--dangerously-skip-permissions') end
  end
  assert(cmd[1]==vim.uv.fs_realpath(mock))
  launches[level]=(launches[level] or 0)+1
  return jobstart(cmd,opts)
end
vim.opt.rtp:prepend(cwd..'/config')
local A=require('moonagy')
local function new()
  local s={engine='agy',root=project}
  s.main={session=s,messages={},index={}}
  s.side={session=s,messages={},index={},is_side=true}
  return s
end
local s=new()
local c,d=s.main,s.side
local function log(ch,k,t,id,delta)
  if k=='error' and not t:find('重叠') then print('Error',t) end
  assert(not t:find('hidden',1,true),'private context rendered')
  local m=id and ch.index[id]
  if m then m.text=delta and m.text..t or t else
    m={kind=k,text=t}
    ch.messages[#ch.messages+1]=m
    if id then ch.index[id]=m end
  end
end
local function wait(fn) assert(vim.wait(5000,fn,15),'timeout') end
local asked=0
local noop=function() end
vim.fn.confirm=function() return 1 end
A.setup({root=dir,refresh=noop,paint=noop,log=log,focus=noop,active=function() return true end,channels=function() return {c,d} end,ask=function(_,_,f) asked=asked+1;f() end})
wait(function() return A.label(c)~=nil end)
assert(A.label(c)=='5h 68% · 7d 5%',A.label(c))
assert(A.label({model='claude-test'})=='5h 68% · 7d 46%')
A.command(c,'gemini-2 low')
wait(function() return not c.busy end)
assert(c.model=='gemini-2' and c.actual_effort=='low',A.caption(c))
A.start(c,'wait')
wait(function() return #c.messages>=2 end)
A.start(d,'side check')
wait(function() return not d.busy end)
assert(c.busy and asked==0 and d.ag_mode=='plan' and d.id~=c.id)
assert(d.messages[#d.messages].text=='streaming' and d.diff:find('new'))
A.stop(c)
wait(function() return not c.busy end)
assert(c.messages[#c.messages].text=='已停止')
vim.fn.writefile({'abc'},dir..'/test.png','b')
A.start(c,'image',{dir..'/test.png'})
wait(function() return not c.busy end)
assert(asked==1 and c.messages[#c.messages].text=='streaming')
assert(not launches.full and launches.readonly==1)
local id,sideid,side_server,history=c.id,d.id,d.ag_server,c.messages
for _,level in ipairs({'readonly','full','default'}) do
  local old=s.permission or 'default'
  s.permission=level
  A.permission_changed(c,old,level)
  A.permission_changed(d,old,level)
  assert(not c.id and c.resume_id==id and c.messages==history)
  if level=='full' then assert(not launches.full) end
  A.resume(c,c.resume_id)
  wait(function() return not c.busy end)
  assert(c.id==id and c.model=='gemini-2' and c.actual_effort=='low',c.last_error)
  assert(c.messages==history and c.ag_server.level==level)
  assert(d.id==sideid and d.ag_server==side_server and d.ag_mode=='plan')
  if level=='readonly' then
    A.start(c,'image',{dir..'/test.png'})
    wait(function() return not c.busy end)
    assert(asked==1 and c.messages[#c.messages].text=='streaming')
  end
end
assert(launches.full==1)
local peer=new()
peer.engine='codex';peer.main.id='codex-only';peer.permission='full'
local review={session=peer,is_side=true,is_review=true,engine='agy',messages={},index={}}
A.start(review,'independent review',{},'review')
wait(function() return not review.busy end)
assert(not review.last_error and review.ag_mode=='plan' and review.ag_server.level=='readonly')
assert(asked==1 and review.messages[#review.messages].text=='streaming' and peer.main.id=='codex-only')
A.reset(review)
local list
A.history(project,function(t,e) assert(not e,e);list=t end)
wait(function() return list end)
assert(#list==1 and list[1].id=='loaded')
A.resume(c,'loaded')
wait(function() return not c.busy end)
assert(c.messages[1].text=='history' and c.messages[2].text=='latest' and c.id=='loaded')
A.reset(c)
assert(not c.id and not d.id)
c.resume_id='handoff'
c.display_inputs={[vim.fn.sha256('hidden context')]='Original question',[vim.fn.sha256('second hidden')]='Follow up'}
A.start(c,'actual hidden payload',{},'Display only')
wait(function() return not c.busy end)
assert(c.last=='Display only' and #c.messages==5,vim.inspect(c.messages))
assert(c.messages[1].text=='Original question' and c.messages[2].text=='ready')
assert(c.messages[3].text=='Follow up' and c.messages[4].text=='Display only' and c.messages[5].text=='confirmed')
A.reset(c)
vim.wait(200)
local overlap=new()
overlap.root=home;overlap.permission='readonly'
A.command(overlap.main,'')
assert(not overlap.main.busy and (overlap.main.last_error or ''):find('重叠'))
assert(sandbox and sandbox[3]:match('^AGY='))
print('PASS Gemini · offline ACP, quota, side chat, permissions, restore')
if not has_seatbelt then
  vim.fn.delete(dir,'rf')
  print('SKIP macOS Seatbelt probes · sandbox-exec unavailable')
  return
end
sandbox[3]='AGY=/bin/bash'
-- The shell used as a test probe is substituted for the CLI only in this
-- disposable fixture. Any other executable remains blocked by the profile.
local function probe(script)
  local cmd=vim.list_extend(vim.deepcopy(sandbox),{'/bin/bash','--noprofile','--norc','-c',script,'sh',project,state,home})
  return vim.system(cmd,{text=true,clear_env=true}):wait().code
end
assert(probe([[printf yes >"$2/conversations/test"]])==0,'CLI session storage denied')
assert(probe([[printf no >"$1/write"]])~=0,'project writable')
assert(probe([[printf no >"$3/write"]])~=0,'home writable')
assert(probe([[printf no >"$2/settings.json"]])~=0,'CLI settings writable')
assert(vim.uv.fs_symlink(project,state..'/conversations/symlink'))
assert(probe([[printf no >"$2/conversations/symlink/write"]])~=0,'symlink escape')
assert(probe([[/bin/echo outside]])~=0,'unexpected child command allowed')
assert(not vim.uv.fs_stat(project..'/write') and not vim.uv.fs_stat(home..'/write'))
vim.fn.delete(dir,'rf')
print('PASS macOS Seatbelt write restrictions')
