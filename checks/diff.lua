-- The fixtures, Git index, worktrees, task state and unsaved drafts are disposable.
-- nvim --clean -n -i NONE --headless -l checks/diff.lua
local fn,uv,api=vim.fn,vim.uv,vim.api
local tmp=fn.tempname()
fn.mkdir(tmp,'p',448)
tmp=assert(uv.fs_realpath(tmp))
local repo=tmp..'/sample project'
local filename='说明 sample.txt'
local file=repo..'/'..filename
fn.mkdir(repo,'p',448)
vim.env.XDG_DATA_HOME=tmp..'/data'
vim.env.XDG_STATE_HOME=tmp..'/state'
vim.env.HOME=tmp
assert(vim.fn.stdpath('data'):find(tmp,1,true)==1)
vim.opt.rtp:prepend(fn.getcwd()..'/config')
vim.o.lines=42;vim.o.columns=160
local D=require('moondiff')
local W=require('moonworktree')
local messages={}
vim.notify=function(msg) messages[#messages+1]=tostring(msg) end
local function git(...)
  local env={HOME=tmp,PATH='/usr/bin:/bin',GIT_CONFIG_NOSYSTEM='1',GIT_CONFIG_GLOBAL='/dev/null',
    GIT_AUTHOR_NAME='Moon',GIT_COMMITTER_NAME='Moon',
    GIT_AUTHOR_EMAIL='mock@example.invalid',GIT_COMMITTER_EMAIL='mock@example.invalid'}
  local res=vim.system({'git','-c','core.hooksPath=/dev/null',...},{cwd=repo,clear_env=true,env=env}):wait()
  assert(res.code==0,res.stderr);return res.stdout
end
local s={key='demo',root=repo,permission='default',engine='codex',main={messages={{kind='user',text='Keep the badge value'}}}}
local c=s.main;c.session=s
local H={active=s,all={s},busy=function() return c.busy end,pending=function() return false end,ui={}}
local reviewed
package.loaded.moonreview={request=function(h,main,question,selection)
  assert(h==H and main==c and question:find('只读'))
  reviewed=selection
end}
c.input=api.nvim_create_buf(false,true)
s.patch=api.nvim_create_buf(false,true)
api.nvim_set_current_buf(s.patch)
function H.ui.put(channel,value)
  api.nvim_buf_set_lines(channel.input,0,-1,false,vim.split(value,'\n',{plain=true}))
end
function H.ui.panel(kind)
  s.panel=kind
  if kind=='diff' then D.render(H,c) end
end
function H.ui.refresh() H.title=D.title(s) end
function H.new(engine,root)
  H.active={engine=engine,root=assert(uv.fs_realpath(root)),main={input=api.nvim_create_buf(false,true)}}
end
local function wait(test)
  assert(vim.wait(6000,test,10),'timeout · '..table.concat(messages,' / ')..' · '..vim.inspect(api.nvim_buf_get_lines(s.patch,0,3,false)))
end
local function keys(input)
  fn.feedkeys(vim.keycode(input),'xt')
  assert(vim.v.errmsg=='',vim.v.errmsg)
end
local function accept()
  wait(function() return vim.bo.filetype=='moonpicker' end)
  keys('G<CR>')
end
local function body()
  wait(function() return s.diff_view and s.diff_view.raw end)
  return s.diff_view.raw
end
local function view(spec)
  D.command(H,c,spec)
  return body()
end
local function row(text)
  for i,v in ipairs(s.diff_view.lines) do if v==text then return i end end
  error('missing line '..text..'\n'..body())
end
local function mutate(k,line)
  local old=s.diff_view
  D.act(H,s,k,line)
  accept()
  wait(function() return s.diff_view~=old and s.diff_view.raw end)
end
-- First hunk inserts 20 lines. A later hunk has identical context at offsets
-- +/-20, so a detached hunk using its original destination line would pass
-- git apply --check but stage or undo a different occurrence.
local function repeated_hunks(original)
  local text=vim.list_slice(original)
  text[45]='changed repeat'
  for i=1,20 do table.insert(text,1,'insert '..i) end
  fn.writefile(text,repo..'/repeat.txt')
  local function index()
    return vim.split(git('show',':repeat.txt'),'\n',{plain=true})
  end
  view('work')
  mutate('s',row('+changed repeat'))
  local staged=index()
  assert(staged[45]=='changed repeat' and staged[65]=='original repeat','wrong occurrence staged')
  git('add','--','repeat.txt')
  view('staged')
  mutate('s',row('+changed repeat'))
  staged=index()
  assert(staged[45]=='changed repeat' and staged[65]=='original repeat','wrong occurrence unstaged')
  -- Reset only the fixture index so the earlier insertion is again unstaged.
  git('restore','--staged','--','repeat.txt')
  view('work')
  mutate('u',row('+changed repeat'))
  local disk=fn.readfile(repo..'/repeat.txt')
  assert(disk[45]=='changed repeat' and disk[65]=='original repeat' and disk[1]=='insert 20','wrong occurrence undone')
end
local function redirected_root()
  local outside=tmp..'/sample project sibling'
  fn.mkdir(outside,'p',448)
  fn.writefile({'unrelated'},outside..'/'..filename)
  git('config','core.worktree',outside)
  D.command(H,c,'work')
  wait(function() return s.diff_view.raw or s.diff_view.lines[1]:find('无法读取') end)
  assert(not s.diff_view.raw and s.diff_view.lines[1]:find('工作树'),'redirected diff was read')
  local before=#messages
  W.open(H,s)
  wait(function() return #messages>before or vim.bo.filetype=='moonpicker' end)
  assert(#messages>before and messages[#messages]:find('工作树'),'redirected worktree accepted')
  git('config','--unset','core.worktree')
  assert(fn.readfile(outside..'/'..filename)[1]=='unrelated')
end
local function newtree()
  W.open(H,s)
  wait(function() return vim.bo.filetype=='moonpicker' end)
  keys('<CR>')
  accept();accept()
  wait(function() return H.active~=s and fn.getbufline(H.active.main.input,1)[1]~='' end)
end
local function test()
  git('init','-q','-b','base')
  local repeated={}
  for i=1,80 do repeated[i]='repeat '..(i%20) end
  repeated[25]='changed repeat';repeated[45]='original repeat';repeated[65]='original repeat'
  fn.writefile(repeated,repo..'/repeat.txt')
  local content={}
  for i=1,28 do content[i]='line '..i end
  fn.writefile(content,file)
  fn.mkdir(repo..'/sub','p')
  fn.writefile({'nested'},repo..'/sub/file')
  git('add','--',filename,'repeat.txt','sub/file');git('commit','-qm','initial')
  redirected_root()
  content[2]='changed 2';content[27]='changed 27';fn.writefile(content,file)
  fn.writefile({'keep out'},repo..'/untracked')
  assert(view('work'):find('changed 2'))
  assert(view('staged')=='')
  assert(H.title=='已暂存')
  assert(view('branch base'):find('changed 27'))
  assert(view('commit HEAD'):find('line 2'))
  c.diff='--- demo.txt\n+++ demo.txt\n@@ -9 +9 @@\n-before\n+after\n'
  assert(view('turn')==c.diff)
  D.act(H,s,'s',row('+after'))
  assert(vim.bo.filetype~='moonpicker' and git('diff','--cached')=='')
  view('work')
  H.ui.put(c,'existing draft')
  vim.ui.input=function(_,done) done('Should this have a boundary test?') end
  local line=row('+changed 2')
  api.nvim_win_set_cursor(0,{line,0});keys('Vc')
  assert(#s.diff_notes==1 and s.diff_notes[1].where==filename..' · L2')
  keys('a')
  local draft=table.concat(api.nvim_buf_get_lines(c.input,0,-1,false),'\n')
  assert(draft:match('^existing draft') and draft:find('boundary') and not draft:find('changed 27'))
  keys('g')
  assert(reviewed:find('boundary') and reviewed:find('L2'))
  D.act(H,s,'g',row('-line 27'),row('-line 27'))
  assert(reviewed:find('原 L27') and not reviewed:find('boundary'))
  c.busy=true;D.act(H,s,'s',line);c.busy=false
  assert(vim.bo.filetype~='moonpicker')
  D.act(H,s,'s',line);keys('<CR>');assert(git('diff','--cached')=='')
  local before=#messages
  D.act(H,s,'s',line)
  s.permission='readonly'
  accept()
  wait(function() return #messages>before end)
  assert(messages[#messages]:find('权限') and git('diff','--cached')=='')
  s.permission='default'
  mutate('s',line)
  local staged=git('diff','--cached')
  assert(staged:find('changed 2\n') and not staged:find('changed 27'))
  assert(body():find('changed 27') and not body():find('changed 2\n'))
  view('staged')
  mutate('s',row('+changed 2'));assert(git('diff','--cached')=='')
  view('work')
  local count=#messages
  D.act(H,s,'u',row('+changed 2'))
  content[27]='newer change';fn.writefile(content,file)
  accept()
  wait(function() return #messages>count end)
  assert(fn.readfile(file)[2]=='changed 2','stale undo was applied')
  view('work')
  mutate('u',row('+changed 2'))
  assert(fn.readfile(file)[2]=='line 2' and fn.readfile(file)[27]=='newer change')
  repeated_hunks(repeated)
  local source=git('status','--porcelain')
  newtree()
  assert(H.active.root:find(tmp,1,true)==1)
  assert(fn.readfile(H.active.root..'/'..filename)[27]=='newer change')
  assert(fn.filereadable(H.active.root..'/untracked')==0)
  assert(table.concat(fn.getbufline(H.active.main.input,1,'$'),'\n'):find('Keep the badge value'))
  assert(git('status','--porcelain')==source)
  -- A project opened in a subdirectory must not pick up edits from its parent.
  s.root=repo..'/sub';H.active=s
  fn.writefile({'nested edited'},s.root..'/file')
  local scoped=view('work')
  assert(scoped:find('nested edited') and not scoped:find('newer change'))
  newtree()
  assert(H.active.root:match('/sub$') and fn.readfile(H.active.root..'/file')[1]=='nested edited')
  assert(fn.readfile(H.active.root..'/../'..filename)[27]=='line 27')
  assert(fn.readfile(file)[27]=='newer change')
  print('PASS diff · scopes, annotations, review, repeated hunks, stale protection, project boundaries, worktrees and drafts')
end
local ok,err=xpcall(test,debug.traceback)
fn.delete(tmp,'rf')
assert(ok,err)
