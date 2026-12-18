-- Drive the Codex wire contract without an account, client binary or network.
vim.opt.rtp:prepend(vim.fn.getcwd()..'/config')
local a=vim.api
local noop=function() end
local rpc={start=function(_,ready) ready() end,close=noop}
local wire,respond={},{}
function rpc.call(method,params,cb)
  wire[method]=params
  assert(respond[method],'unexpected RPC '..method)
  local r,e=respond[method](params)
  if cb then cb(r,e) end
end
local menu,notice,child,replay
vim.notify=function(text) notice=text end
package.loaded.moonrpc=rpc
package.loaded.moonquota={setup=noop}
package.loaded.moonpicker={open=function(options) menu=options end}
package.loaded.moonpermissions={guard=function() return true end}
package.loaded.moonrelay={
  inherit=function(parent,s) s.alias=parent.main.display_inputs end,
  replay=function(_,text) replay=text end,
}
local agent=require('moonagent')
local desktop=require('mooncodex')
local s={root=vim.uv.fs_realpath(vim.fn.getcwd()),engine='codex',title='test',permission='default',side={}}
local c={session=s,input=a.nvim_create_buf(false,true),messages={}}
s.main=c
local H={save=noop,trim=function(x) return x end,ui={focus=noop,refresh=noop}}
function H.current(x) return x==c end
function H.busy() return c.busy end
function H.pending() return false end
function H.import(root,engine,id,_,init)
  assert(root==s.root and engine=='codex' and id~=c.id)
  child={id=id}
  assert(init(child)~=false)
end
function H.ui.log(x,kind,text) table.insert(x.messages,{kind=kind,text=text}) end
function H.ui.put(x,text) a.nvim_buf_set_lines(x.input,0,-1,false,{text}) end
function H.ui.submit(x)
  local text=a.nvim_buf_get_lines(x.input,0,-1,false)[1]
  H.ui.put(x,'')
  agent.start(x,text)
end
agent.setup({root=s.root,log=H.ui.log,paint=noop,refresh=noop,focus=noop,active=H.current,channels=function() return {c} end})
local function command(cmd,args) desktop.command(H,c,cmd,args) end
local function event(method,params) params.threadId=c.id;rpc.on_event(method,params) end
local function finish(status)
  event('turn/completed',{turn={id=c.turn,status=status or 'completed'}})
  assert(not c.busy)
end
local function thread(id,turns)
  return {thread={id=id,cwd=s.root,turns=turns},cwd=s.root,model='unit-test',reasoningEffort='medium',
    sandbox={type='workspaceWrite',networkAccess=false},approvalPolicy='on-request',approvalsReviewer='user'}
end
respond['thread/start']=function() return thread('main',{}) end
respond['thread/unsubscribe']=function() return {} end
respond['collaborationMode/list']=function() return {data={{mode='default'},{mode='plan'}}} end
respond['turn/start']=function() return {turn={id='turn-1'}} end
command('plan','/delete')
assert(not wire['turn/start'])
command('plan','Draft the migration')
local start=wire['turn/start']
assert(c.plan and start.input[1].text=='Draft the migration')
assert(start.collaborationMode.mode=='plan' and start.collaborationMode.settings.model=='unit-test')
assert(start.sandboxPolicy.type=='workspaceWrite' and start.approvalPolicy=='on-request')
local calls=0
rpc.on_request('item/commandExecution/requestApproval',{threadId=c.id,turnId='stale',command='exit 0'},function(reply)
  assert(reply.decision=='decline')
end,1)
respond['turn/steer']=function(p)
  assert(p.threadId=='main' and p.expectedTurnId=='turn-1')
  return {turnId=p.expectedTurnId}
end
agent.steer(c,'also include rollback',function(err) assert(not err);calls=calls+1 end)
assert(calls==1 and c.last=='also include rollback')
respond['turn/steer']=function() return {turnId='unrelated'} end
agent.steer(c,'unsent',function(err) assert(err);calls=calls+1 end)
assert(calls==2 and c.last=='also include rollback')
event('turn/plan/updated',{turnId=c.turn,plan={{step='Test rollback',status='inProgress'}}})
assert(c.messages[#c.messages].text:find('Test rollback'))
event('item/started',{item={type='subAgentActivity',agentThreadId='worker',agentPath='/tests',kind='started'}})
assert(c.agents.worker.state=='running')
event('item/completed',{item={type='collabAgentToolCall',receiverThreadIds={'worker'},
  agentsStates={worker={status='completed',message='Tested'}}}})
command('agents')
menu.select(menu.items[1])
assert(c.agents.worker.state=='completed' and c.messages[#c.messages].text:find('Tested'))
finish('interrupted')
assert(c.stopped)
command('plan','off')
assert(c.plan==false)

respond['skills/list']=function()
  return {data={{cwd=s.root,skills={{name='demo',enabled=true,path=s.root..'/SKILL.md'},{name='disabled',enabled=false}}}}}
end
H.ui.put(c,'use $de')
desktop.skills(H,c,'de')
assert(#menu.items==1)
menu.select(menu.items[1])
H.ui.submit(c)
start=wire['turn/start']
assert(start.input[1].text=='use $demo ' and start.input[2].type=='skill' and start.input[2].path==s.root..'/SKILL.md')
assert(start.collaborationMode.mode=='default' and not c.stopped)
finish()
command('skills')
menu.select(menu.items[1])
H.ui.put(c,'removed the mention')
H.ui.submit(c)
assert(#wire['turn/start'].input==1)
finish()
respond['mcpServerStatus/list']=function(p)
  if p.cursor=='more' then return {data={{name='other',runtimeStatus='disabled'}}} end
  return {data={{name='demo',runtimeStatus='connected',tools={read={}},httpUrl='private'}},nextCursor='more'}
end
command('mcp')
assert(#menu.items==2 and not vim.inspect(menu.items):find('private'))
menu.select(menu.items[1])
assert(menu.items[1].label=='read')

local objective
respond['thread/goal/set']=function(p)
  assert(p.threadId==c.id and p.origin=='user')
  objective=p.objective or objective
  return {goal={status=p.status,objective=objective}}
end
respond['thread/goal/get']=function() return {goal={status='active',objective=objective}} end
respond['thread/goal/clear']=function(p) assert(p.origin=='user');return {cleared=true} end
command('goal','Add offline checks')
assert(c.goal.objective=='Add offline checks')
command('goal','pause');assert(c.goal.status=='paused')
command('goal','resume');assert(c.goal.status=='active')
command('goal');assert(c.goal.objective==objective)
event('thread/goal/updated',{goal={status='complete',objective=objective}})
assert(c.goal.status=='complete')
command('goal','clear');assert(not c.goal)

respond['review/start']=function() return {turn={id='review'}} end
command('review','base main')
assert(c.busy and c.turn=='review' and wire['review/start'].delivery=='inline' and wire['review/start'].target.branch=='main')
event('item/completed',{item={type='exitedReviewMode',id='r',review='No findings'}})
assert(c.messages[#c.messages].text=='No findings')
finish()
respond['thread/compact/start']=function() return {} end
command('compact');assert(c.busy)
respond['turn/interrupt']=function() return {} end
agent.stop(c)
event('turn/started',{turn={id='compact'}})
assert(wire['turn/interrupt'].turnId=='compact' and wire['turn/interrupt'].threadId==c.id)
event('item/completed',{item={type='contextCompaction',id='co'}})
finish('interrupted')
respond['thread/compact/start']=function() return nil,'unsupported' end
command('compact');assert(not c.busy and c.last_error=='unsupported')

local accepted=false
c.relay_accepted=function() accepted=true end
agent.start(c,'private packet',nil,'human prompt')
assert(accepted and c.last=='human prompt')
c.relay_accepted=nil
finish()
local first={id='a',status='completed',items={{type='userMessage',content={{type='text',text='private packet'}}}}}
local later={id='b',status='completed',items={}}
respond['thread/read']=function() return thread(c.id,{first,{id='bad',status='failed'},later}) end
respond['thread/fork']=function(p)
  assert(p.ephemeral==false and p.threadId=='main' and p.lastTurnId=='a')
  return thread('branch',{first})
end
command('fork')
assert(#menu.items==2 and menu.items[2].label=='human prompt')
menu.select(menu.items[2])
assert(child.id=='branch' and child.alias==c.display_inputs and wire['thread/unsubscribe'].threadId=='branch')
child=nil
respond['thread/fork']=function() return thread('wrong',{first,later}) end
command('fork','1');assert(not child and notice:find('分叉'))
respond['thread/resume']=function()
  local r=thread('different',{})
  r.thread.cwd='/'
  return r
end
agent.resume(c,'different',function(err) assert(err and err:find('项目')) end)
assert(c.id=='main' and wire['thread/unsubscribe'].threadId=='different')
c.relay_anchor='anchor'
respond['thread/resume']=function() return thread('branch',{first}) end
agent.resume(c,'branch',function(err) assert(not err) end)
assert(replay=='private packet' and c.last=='human prompt')
-- A reconnect can precede turn/start. Stopping while it is in flight must
-- prevent an automatic send even if the resumed thread is otherwise valid.
agent.reset(c)
c.resume_id='branch'
wire['turn/start']=nil
respond['thread/resume']=function() agent.stop(c);return thread('branch',{first}) end
agent.start(c,'must not send')
assert(not c.busy and c.stopped and not wire['turn/start'])
respond['thread/resume']=function()
  local r=thread('branch',{first})
  r.sandbox.networkAccess=true
  return r
end
agent.start(c,'must not send')
assert(c.last_error and not c.id and not wire['turn/start'])
respond['collaborationMode/list']=function() return nil,'unavailable' end
command('plan','Do not fall back')
assert(a.nvim_buf_get_lines(c.input,0,-1,false)[1]=='/plan Do not fall back' and not wire['turn/start'])
print('PASS Codex · steer, plan, skills, MCP, agents, goals, review, compact, fork, resume guards')
