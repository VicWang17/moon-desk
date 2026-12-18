-- Create a separate checkout. Never reset/stash the source tree or submit a
-- prompt automatically; copying changes and bringing chat history are opt-in.
local uv,fn=vim.uv,vim.fn
local git=require('moondiff').git
local picker=require('moonpicker')
local M={}
local function warn(text) vim.notify(tostring(text),vim.log.levels.WARN) end
local function available(H,s,options)
  git.can_write(H,s)
  if options.copy or options.context then
    if H.busy(s) or H.pending(s) or s.main.loading or s.previous then
      error('请先等当前任务结束，或从起点创建空白工作树。',0)
    end
  end
end
local function copy_context(H,s,child)
  local c=child.main
  local tick=vim.api.nvim_buf_get_changedtick(c.input)
  require('moonhandoff').build({
    source=s.engine,target=s.engine,
    messages=require('moonrelay').transcript(s.main),question=''
  },function(content)
    if not content or not vim.api.nvim_buf_is_valid(c.input)
      or tick~=vim.api.nvim_buf_get_changedtick(c.input) or child.deleted then
      return warn('新会话已变化，未覆盖草稿。可从原会话选取上下文。')
    end
    local background=content:gsub('^Moon · [^\n]+\n','',1)
    H.ui.put(c,'以下是原工作树的背景，请以新工作树的实际文件为准。\n'..background)
  end)
end
local function create(H,s,options,active)
  local created
  git.start(s.root,function(repo)
    local base=repo:resolve(options.ref)
    if base~=options.sha then error('所选起点已变化，请重新确认。',0) end
    local patch=options.copy and repo:diff('copy','HEAD',true) or ''
    -- Always target a fresh branch and directory. In particular, never reuse
    -- a path left by an earlier failed attempt or an existing Git worktree.
    local parent=fn.stdpath('data')..'/worktrees'
    available(H,s,options)
    if vim.fs.relpath(repo.top,parent) then error('工作树存放目录必须在源仓库之外。',0) end
    fn.mkdir(parent,'p',448)
    parent=uv.fs_realpath(parent)
    if not parent or vim.fs.relpath(repo.top,parent) then error('工作树存放目录必须在源仓库之外。',0) end
    local name=options.name
    local dest=parent..'/'..name
    if uv.fs_lstat(dest) then error('目标已存在，请重新创建工作树。',0) end
    if repo:toplevel(s.root)~=repo.top then error('源工作树已变化，请重新打开项目。',0) end
    available(H,s,options)
    repo:run({'worktree','add','-b','moon/'..name,dest,base})
    created=dest
    local function verify()
      if repo:toplevel(dest)~=dest then error('新工作树路径不匹配。',0) end
      available(H,s,options)
    end
    verify()
    if patch~='' then
      repo:run({'apply','--check','--whitespace=nowarn'},patch,dest)
      verify()
      repo:run({'apply','--whitespace=nowarn'},patch,dest)
    end
    local suffix=vim.fs.relpath(repo.top,s.root)
    local newroot=suffix=='.' and dest or dest..'/'..suffix
    if fn.isdirectory(newroot)~=1 or uv.fs_realpath(newroot)~=newroot then
      error('所选起点缺少原项目子目录或含链接，未切换会话。',0)
    end
    if H.active~=active or s.deleted then return vim.notify('已创建工作树，当前会话已切换。目录 '..newroot) end
    H.new(s.engine,newroot)
    if H.active~=active and H.active.root==uv.fs_realpath(newroot) and options.context then
      copy_context(H,s,H.active)
    end
    vim.notify('已创建工作树 · '..newroot)
  end,function(err)
    warn((created and '已创建 '..created..'，后续操作未完成。' or '')..err)
  end)
end
local function confirm(H,s,options)
  local active=H.active
  options.name=os.date('%Y%m%d-%H%M%S-')..fn.sha256(s.key..uv.hrtime()):sub(1,7)
  local label=(options.copy and '复制已跟踪修改' or '仅起点')..' · '..(options.context and '带会话草稿' or '空白会话')
  picker.open({title='新建工作树 · '..options.ref..' · '..options.sha:sub(1,8),width=79,
    footer='原目录不变。新分支 moon/'..options.name,
    items={{label='取消'},{label='确认创建 · '..label,yes=true,group='MoonAssistant'}},
    select=function(x) if x.yes then create(H,s,options,active) end end})
end
local function choose(H,s,ref)
  local active=H.active
  git.start(s.root,function(repo)
    local sha=repo:resolve(ref)
    local options={ref=ref,sha=sha}
    local context=#s.main.messages>0 or s.earlier and #s.earlier>0
    local entries={{label='仅使用起点',note='空白会话'}}
    if context then entries[#entries+1]={label='带入会话上下文',note='可编辑草稿',context=true} end
    entries[#entries+1]={label='复制已跟踪的未提交改动',note='空白会话',copy=true}
    if context then entries[#entries+1]={label='复制改动并带入会话上下文',note='可编辑草稿',copy=true,context=true} end
    if H.active~=active or s.deleted then return end
    picker.open({title='新工作树 · '..ref,width=78,items=entries,
      footer='仅复制本项目已跟踪改动为未暂存状态，不含未跟踪文件',
      select=function(item)
        options.copy=item.copy;options.context=item.context
        confirm(H,s,options)
      end})
  end)
end
function M.open(H,s)
  local active=H.active
  git.start(s.root,function(repo)
    git.can_write(H,s)
    local head=repo:resolve('HEAD')
    local entries={{label='当前提交 · HEAD',note=head:sub(1,8),ref='HEAD'},
      {label='输入分支、标签或提交编号…'}}
    local refs=repo:run({'for-each-ref','--count=60','--sort=-committerdate','--format=%(refname)','refs/heads','refs/remotes'})
    for ref in refs:gmatch('[^\n]+') do
      if not ref:match('/HEAD$') then
        entries[#entries+1]={label=ref:gsub('^refs/[^/]+/',''),ref=ref,note=ref:match('^refs/heads/') and '本地' or '远端'}
      end
    end
    if H.active~=active or s.deleted then return end
    picker.open({title='新建工作树 · 选择起点',width=70,items=entries,select=function(item)
      if item.ref then choose(H,s,item.ref)
      else
        vim.ui.input({prompt='工作树起点 › '},function(ref)
          if ref and ref:find('%S') then choose(H,s,vim.trim(ref)) end
        end)
      end
    end})
  end)
end
return M
