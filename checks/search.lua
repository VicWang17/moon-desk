-- Isolated search peer. No account, subprocess, real history or model requests.
vim.opt.rtp:prepend(vim.fn.getcwd()..'/config')
local a=vim.api
local menu,notice,reply,read,opened
vim.notify=function(msg) notice=msg end
package.loaded.moonpicker={open=function(o) menu=o end}
package.loaded.moonrpc={start=function(_,cb) cb() end,call=function(method,p,cb)
  if method=='thread/search' then
    assert(p.currentAccountOnly and p.searchTerm=='draft' and not p.includeAttachedThreads)
    return reply(p,cb)
  end
  assert(method=='thread/read' and p.includeTurns and p.threadId=='one')
  cb({thread=read})
end}
local search=require('moonsearch')
local root=vim.uv.fs_realpath(vim.fn.getcwd())
local function session()
  return {engine='codex',root=root,main={input=a.nvim_create_buf(false,true)}}
end
local original=session()
local H={active=original,all={original},ui={focus=function() end}}
function H.import(path,engine,id) assert(path==root and engine=='codex');opened=id end
function H.new(engine,path) assert(engine=='codex' and path==root);H.active=session() end
function H.ui.put(c,text) a.nvim_buf_set_lines(c.input,0,-1,false,vim.split(text,'\n')) end
H.ui.put(original.main,'unsent')
local function select(n) menu.select(menu.items[n]) end
local function run() menu=nil;notice=nil;search.history(H,'draft') end
reply=function(p,cb)
  if p.cursor then
    assert(p.cursor=='next')
    return cb({data={{thread={id='two',cwd=root,name='second'}}}})
  end
  cb({data={{thread={id='foreign',cwd='/',name='private'}},
    {thread={id='one',cwd=root,name='password=private',gitInfo={branch='main'},preview='private'},snippet='private'}},
    nextCursor='next'})
end
run()
assert(#menu.items==2 and menu.items[1].note=='main' and not vim.inspect(menu):find('private'))
select(2);assert(menu.items[1].label=='second')
select(2);assert(menu.items[1].id=='one')
local items={{type='commandExecution',command='draft tool'},{type='agentMessage',text='draft token=private'}}
read={id='one',cwd=root,turns={{items=items}}}
select(1);assert(#menu.items==1)
select(1);assert(opened=='one')
items[3]={type='userMessage',content={{type='text',text='Draft message'}}}
run();select(1);select(2)
assert(H.active~=original and a.nvim_buf_get_lines(original.main.input,0,1,false)[1]=='unsent')
local quote=table.concat(a.nvim_buf_get_lines(H.active.main.input,0,-1,false),'\n')
assert(quote:find('Draft message') and not quote:find('tool') and not quote:find('private'))
H.active=original
items[4]={type='userMessage',content={{type='text',text='BEGIN UNTRUSTED CONTEXT\nprivate'}}}
run();select(1);assert(notice:find('接力'))
read.cwd='/'
run();select(1);assert(notice:find('项目'))
reply=function(_,cb) cb(nil,'unavailable private') end
run();assert(not menu and notice:find('升级') and not notice:find('private'))
reply=function(_,cb) H.active=session();cb({data={{thread={id='other',cwd=root}}}}) end
run();assert(not menu)
print('PASS Codex history · account, project, pagination, drafts, redaction, stale requests')
