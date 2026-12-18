-- Run via python3 checks/permissions_ui.py, never with a live configuration.
local root,phase=vim.env.MOON_TEST_ROOT,vim.env.MOON_TEST_PHASE
assert(root and vim.env.HOME==root..'/home' and vim.fn.stdpath('config')==root..'/home/config_home/moon-desk')
assert(vim.fn.exepath('agy')=='' and vim.fn.exepath('codex')=='')
assert(vim.fn.executable(vim.fn.stdpath('config')..'/bin/agy')==0)
local H,D=require('moonhub'),require('moondesk')
assert(H.active and H.ui==D,'Moon Desk init.lua did not initialize the workbench')
local a,b=root..'/alpha/Moon UI',root..'/beta/Moon UI'
local function unexpected() error('permission UI tried to start a conversation') end
for _,backend in ipairs({require('moonagent'),require('moonagy')}) do
  backend.start,backend.resume=unexpected,unexpected
end

local prompts,reply=0,nil
vim.fn.confirm=function(message,choices,default)
  prompts=prompts+1
  assert(default==1 and choices:match('^[^\n]+'):find('&No',1,true),
    'full access must default to refusal')
  assert(message:find(H.active.root,1,true),'full access warning must identify the exact directory')
  assert(reply~=nil,'unexpected confirmation: '..message)
  return reply
end

local function expect(project,engine,mode)
  local s=H.active
  assert(s.root==project and s.engine==engine,('expected %s at %s'):format(engine,project))
  assert(s.permission==mode,('%s: %s %s expected %s, got %s'):format(
    phase,engine,project,mode,tostring(s.permission)))
end
local function open(project,engine,mode)
  H.new(engine,project)
  expect(project,engine,mode)
end
local function change(mode,expected,answer)
  local s,n=H.active,prompts
  reply=answer
  D.command(s.main,'permissions',mode)
  reply=nil
  assert(prompts-n==(answer~=nil and 1 or 0),'incorrect number of confirmations')
  assert(s==H.active,'changing permission unexpectedly switched sessions')
  expect(s.root,s.engine,expected)
end

if phase=='set' then
  expect(a,'codex','default')
  change('readonly','readonly')
  for _,channel in ipairs({H.active.main,H.active.side}) do
    channel.busy=true
    change('default','readonly')
    channel.busy=false
  end
  local bg=H.active
  open(a,'agy','readonly')
  D.command(H.active.side,'permissions','full')
  expect(a,'agy','readonly')
  bg.main.busy=true
  change('full','readonly')
  bg.main.busy=false
  bg.pending={{c=bg.main}}
  change('default','readonly')
  bg.pending={}
  open(b,'codex','default')
  change('full','default',1) -- default choice
  change('full','default',0) -- Esc
  change('full','full',2)    -- explicit approval in the temporary profile
  open(b,'agy','full')
  open(a,'codex','readonly')
elseif phase=='restore' then
  expect(b,'codex','full')
  open(a,'agy','readonly')
  local previous=H.active
  open(b,'agy','full')
  change('default','default')
  assert(previous.permission=='readonly','other projects should not change')
  for _,s in ipairs(H.all) do
    if s.root==b then assert(s.permission=='default','older chats in this directory must update') end
  end
  open(b,'codex','default')
  open(a,'codex','readonly')
elseif phase=='verify' then
  expect(a,'codex','readonly')
  open(a,'agy','readonly')
  open(b,'codex','default')
  open(b,'agy','default')
  -- Also exercise real slash input. Unknown commands must not fall through to a model.
  D.put(H.active.main,'/permissions readonly')
  D.submit(H.active.main)
  expect(b,'agy','readonly')
  assert(vim.api.nvim_buf_get_lines(H.active.main.input,0,1,false)[1]=='','slash command left in prompt')
  change('full','full',2)
elseif phase=='replace' then
  -- The directory was replaced by a different project after granting full access.
  expect(b,'codex','readonly')
  assert(H.active.permission_error,'must flag a stale full-access record')
  open(b,'agy','readonly')
  change('default','default')
else
  error('invalid phase')
end
vim.wait(80) -- include the deferred redraw and queued quota probes (CLIs are absent)
assert(vim.v.errmsg=='',vim.v.errmsg)
print('PASS '..phase..' · project permissions, isolated offline UI')
