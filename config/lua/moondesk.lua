local a,fn=vim.api,vim.fn
local H,F,R,E,T,P,Q,G,M= require('moonhub'),require('moonfeed'),require('moonrail'),require('moonextras'),require('moontree'),require('moonpicker'),require('moonquota'),require('moonagy'),require('moonmodels')
local pulse=require('moonpulse')
local permissions=require('moonpermissions')
local context=require('mooncontext')
local queue,review,changes=require('moonqueue'),require('moonreview'),require('moondiff')
local codexCommands={plan=true,goal=true,review=true,compact=true,skills=true,mcp=true,agents=true,fork=true}
local D={log=F.log,paint=F.paint}
local selectopts={}
local function ok(w) return w and a.nvim_win_is_valid(w) end
local function valid(b) return b and a.nvim_buf_is_valid(b) end
local function buftext(b) return table.concat(a.nvim_buf_get_lines(b,0,-1,false),'\n') end
local function escape(s) return (tostring(s):gsub('%%','%%%%'):gsub('%c',' ')) end
local function button(name,text,color)
  return '%#'..(color or 'MoonDimBar')..'#%@v:lua.Moon'..name..'@'..escape(text)..'%T'
end
local function bar(w,s) if ok(w) and vim.wo[w].winbar~=s then vim.wo[w].winbar=s end end
local function current()
  local s=H.active
  if not s then return end
  local b=a.nvim_get_current_buf()
  return (b==s.side.input or b==s.side.buf) and s.side or s.main
end
local function model(c) return c.session.engine=='agy' and G or M end
local function header(c)
  if not ok(c.win) or not ok(c.prompt) then return end
  local s=c.session
  local w=a.nvim_win_get_width(c.win)
  local e,side=s.engine,c.is_side
  local color=e=='agy' and 'MoonBlueBar' or 'MoonGoldBar'
  local src=e=='agy' and G or Q
  local quota=src.label(c) or (src.waiting() and '读取中…' or '暂不可用')
  local title=H.trim(s.title,math.max(6,math.min(35,w-39-fn.strdisplaywidth(quota))))
  local suffix=side and 'Side' or 'Main'
  local agent=button('Engine','  '..H.icon(e)..'  '..H.name(e)..'  ',color)
  local low=false
  for num in quota:gmatch('(%d+)%%') do if tonumber(num)<=10 then low=true end end
  local q=button('Quota'..suffix,(quota:find('%%') and '  剩余 ' or '  额度 ')..quota..'  ',low and 'MoonGoldBar' or 'MoonTag')
  local top
  if side then
    top=button('ResetSide',e=='agy' and '  侧聊 · Plan  ' or '  侧聊 · 只读  ','MoonSoftBar')..'%='..button('Close','  ×  ','MoonGoldBar')
  else
    top=button('Options','  '..title..'  ⌄ ','MoonSoftBar')..'%='
    if H.pending(s) then top=top..button('Approve',' 待确认 ','MoonStop') end
    if w>=40 and w<70 then
      top=q..'%='
      if H.pending(s) then top=button('Approve',' 待确认 ','MoonStop')..'%=' end
    elseif w>=70 then top=top..q end
    if w>=52 or s.review then
      top=top..button('Review',s.review and (s.review.busy and ' 审查中 ' or ' 审查 • ') or ' 审查 ',
        s.panel=='review' and 'MoonBlueBar' or 'WinBar')
    end
    top=top..button('Code',' 代码 ',s.panel=='code' and 'MoonGoldBar' or 'WinBar')
      ..button('Diff',' 改动'..(c.diff and ' • ' or ' '),s.panel=='diff' and 'MoonGoldBar' or 'WinBar')..button('Options',' •••  ')
  end
  bar(c.win,top)
  local attach=E.label(c)
  local right=attach and button('Attachment'..suffix,' '..attach..' ','MoonSoftBar') or ''
  if not side and w<40 then right=button('QuotaMain',' 额度 ','MoonTag')..right end
  local stop=c.busy and ' 停止 ■  ' or ' 发送 ↵  '
  right=right..button('Submit'..suffix,stop,c.busy and 'MoonStop' or 'MoonGoldBar')
  local badge=''
  if not side then
    local label=permissions.label(s)
    if s.permission_error then label=label..' !' end
    badge='  '..label..' ⌄  '
    if w<52 then badge=' '..label..'  ' end
    right=button('Permissions',badge,permissions.color(s))..right
  end
  local ctx,colorCtx=context.label(c,w<74 or attach~=nil)
  local room=fn.strdisplaywidth(ctx)+2
  if w>=17+room+fn.strdisplaywidth(badge)+(attach and 10 or 0)+((not side and w<40) and 6 or 0) then
    right=button('Context'..suffix,' '..ctx..' ',colorCtx)..right
  else room=0 end
  local compact=w-room<50 or (w-room<60 and attach)
  if compact then agent=button('Engine',' '..H.icon(e)..'  ',color) end
  local reserve=(compact and 17 or 26)+(attach and 10 or 0)+((not side and w<40) and 6 or 0)+fn.strdisplaywidth(badge)+room
  local caption=model(c).caption(c)
  if e=='agy' then caption=caption=='Gemini' and '选择模型' or caption:gsub('^Gemini ','') end
  caption=H.trim(caption,math.max(0,w-reserve))
  if w-reserve<4 then caption='' end
  local mod=button('Model'..suffix,caption~='' and caption..' ⌄' or '⌄','MoonDimBar')
  bar(c.prompt,agent..mod..'%='..right)
  if c==s.main and s.panel=='diff' and D.diff~=c.diff then D.renderdiff(c) end
end
local lastCount
local function redraw()
  if not H.active or D.exiting then return end
  local running,pending=0,0
  for _,s in ipairs(H.all) do
    running=running+(s.main.busy and 1 or 0)+(s.side.busy and 1 or 0)+(s.review and s.review.busy and 1 or 0)
    pending=pending+#s.pending
  end
  D.running=running
  local key=running..'/'..pending
  if key~=lastCount or H.pulse then
    pulse.update(running,pending,H.pulse and running==0)
    lastCount=key;H.pulse=false
  end
  local s=H.active
  header(s.main);header(s.side);R.render()
  if ok(D.right) and s.panel=='code' then
    local name=fn.fnamemodify(a.nvim_buf_get_name(a.nvim_win_get_buf(D.right)),':~:.')
    bar(D.right,button('Tree','    ','MoonBlueBar')..'%#WinBar#'..escape(H.trim(name,a.nvim_win_get_width(D.right)-18))..' %m%='..button('Close','  ×  ','MoonGoldBar'))
  elseif ok(D.right) then
    local close='%='..button('Close',' × ','MoonGoldBar')
    if s.panel=='review' and s.review then
      bar(D.right,button('Review',' Gemini · 只读 ','MoonBlueBar')..(s.review.busy and button('ReviewStop',' 停止 ','MoonStop')
        or button('ReviewApply',' 加入草稿 ','MoonSoftBar'))..close)
    elseif s.panel=='diff' then
      bar(D.right,button('Scopes',' '..H.trim(changes.title(s),math.max(6,a.nvim_win_get_width(D.right)-16))..' ','MoonBlueBar')
        ..button('DiffMenu',' m 菜单 ','MoonSoftBar')..close)
    elseif s.panel=='terminal' then
      bar(D.right,button('Terminal',' 本地终端 ','MoonBlueBar')..button('Focus',' 返回提问 ','MoonSoftBar')..close)
    end
  end
  local left=button('RailToggle',R.shown() and '  ◧  ' or ' ◧ 会话 ','MoonSoftBar')..button('Project',H.trim(vim.fs.basename(s.root),22)..'   ','MoonBlueBar')
  if queue.count(s)>0 then left=left..button('Queue',(s.paused and ' 暂停 ' or ' 队列 ')..queue.count(s)..' ','MoonGoldBar') end
  if s.main.plan then left=left..button('Plan',' Plan ','MoonBlueBar') end
  if type(s.main.goal)=='table' then left=left..button('Goal',' 目标 '..(s.main.goal.status or '')..' ','MoonSoftBar') end
  if running>0 then left=left..'%#MoonBusy#'..({'◐','◓','◑','◒'})[H.tick%4+1]..' '..running..' 运行中  ' end
  if pending>0 then left=left..button('Approve',pending..' 待确认  ','MoonStop') end
  local right=vim.o.columns>125 and '%#MoonDimBar#⌘ N 新会话    ⌘ J 切换    ⌘ E 提问    ' or ''
  if vim.o.columns>=78 then right=right..button('Terminal',' 终端 ','MoonDimBar') end
  local status=left..'%='..right..button('Help',' F1 帮助  ','MoonSoftBar')
  if vim.o.statusline~=status then vim.o.statusline=status end
  vim.cmd('redrawstatus')
end
function D.refresh()
  if D.dirty or D.exiting then return end
  D.dirty=true
  vim.defer_fn(function() D.dirty=false;redraw() end,39)
end
function D.focus(c)
  c=c or H.active.main
  if not ok(c.prompt) or not H.current(c) then return end
  a.nvim_set_current_win(c.prompt)
  local n=a.nvim_buf_line_count(c.input)
  local len=#a.nvim_buf_get_lines(c.input,n-1,n,false)[1]
  a.nvim_win_set_cursor(c.prompt,{n,len})
  vim.cmd('startinsert!')
end
function D.put(c,text)
  if not valid(c.input) then return end
  a.nvim_buf_set_lines(c.input,0,-1,false,vim.split(text,'\n',{plain=true}))
  F.hint(c)
  if H.current(c) then D.focus(c) end
end
function D.stop(c)
  if c.busy then c.stopped=true;H.backend(c).stop(c) else vim.cmd.stopinsert() end
end
local function sessions()
  if R.shown() then return end
  if T.window() then T.hide() end
  D.hidden=false;D.autoHidden=nil
  R.show()
  if not R.shown() then return H.search('') end
  D.resize()
end
local function rail()
  if not R.shown() then return sessions() end
  R.hide();D.hidden=true
  D.resize()
end
local function tree()
  if T.window() then return rail() end
  R.hide();T.show()
  bar(T.window(),button('RailToggle','  ‹ 会话   ','MoonGoldBar')..'%#MoonBlueBar#文件')
  D.resize()
end
local function hide(s)
  if not s then return end
  if T.window() then T.hide();if not D.hidden then R.show() end end
  if ok(s.side.prompt) then a.nvim_win_close(s.side.prompt,false) end
  if ok(s.side.win) then a.nvim_win_close(s.side.win,false) end
  s.side.prompt=nil;s.side.win=nil
  if ok(D.right) then
    if s.panel=='code' then s.editor=a.nvim_win_get_buf(D.right) end
    a.nvim_win_close(D.right,false)
  end
  D.right=nil;D.diff=nil
end
local function rerender()
  if not H.active then return end
  for _,c in ipairs({H.active.main,H.active.side}) do
    if ok(c.win) then
      if #c.messages==0 or (c.feed and c.feed.width~=a.nvim_win_get_width(c.win)) then F.render(c) end
      F.hint(c)
    end
  end
  D.refresh()
end
function D.resize()
  R.resize()
  local s=H.active
  if s and ok(s.main.win) then
    local space=vim.o.columns-(R.shown() and a.nvim_win_get_width(R.win)+1 or T.window() and a.nvim_win_get_width(T.window())+1 or 0)
    local right=D.right or s.side.win
    if ok(right) and space>50 then a.nvim_win_set_width(right,math.floor(space*(s.panel=='side' and .40 or .52))) end
    for _,c in ipairs({s.main,s.side}) do
      if ok(c.prompt) then a.nvim_win_set_height(c.prompt,vim.o.lines<28 and 3 or 5) end
    end
    rerender()
  end
end
function D.renderdiff(c)
  D.diff=c.diff
  changes.render(H,c)
end
local function codebuf(s,path)
  if not path and valid(s.editor) then return s.editor end
  if not path then
    for _,name in ipairs({'src/badge.lua','README.md','README','src/main.lua','package.json','pyproject.toml','main.py','init.lua'}) do
      if fn.filereadable(s.root..'/'..name)==1 then path=s.root..'/'..name;break end
    end
  end
  local b
  if path then
    if fn.filereadable(path)~=1 then vim.notify('无法打开文件');return end
    if fn.getfsize(path)>8000000 then vim.notify('文件超过 8 MB，请选择较小的文件。');return end
    b=fn.bufadd(path);fn.bufload(b);vim.bo[b].buflisted=true
  else b=a.nvim_create_buf(true,false) end
  s.editor=b
  return b
end
function D.panel(kind,path)
  local s=H.active
  local b
  if kind=='review' then
    if not s.review then return vim.notify('还没有审查结果。使用 /review gemini 发起审查。') end
    b=review.buffer(H,s);s.unread=false
  elseif kind=='terminal' then
    b=require('moonterminal').buffer(H,s.root)
    if not b then return end
  elseif kind=='code' then
    b=codebuf(s,path)
    if not b then return end
    if s.panel=='code' and ok(D.right) then
      a.nvim_win_set_buf(D.right,b);a.nvim_set_current_win(D.right);vim.cmd.stopinsert();D.refresh();return
    end
  end
  -- A pending stopinsert would cancel the new prompt's startinsert on /side.
  if kind and kind~='side' then vim.cmd.stopinsert() end
  if s.panel=='side' and kind=='side' and ok(s.side.win) then return D.focus(s.side) end
  hide(s)
  s.panel=kind
  if kind then
    if vim.o.columns<113 and R.shown() then R.hide();D.autoHidden=true end
    if kind=='side' then s.unread=false;F.init(s.side,D);b=s.side.buf
    elseif kind=='diff' then
      if not valid(s.patch) then
        s.patch=a.nvim_create_buf(false,true);vim.bo[s.patch].bufhidden='hide'
        vim.bo[s.patch].filetype='diff'
        vim.keymap.set('n','q',function() D.panel() end,{buffer=s.patch})
      end
      b=s.patch;D.renderdiff(s.main)
    end
    local win=a.nvim_open_win(b,false,{win=-1,split='right',width=math.floor(vim.o.columns*.36)})
    if kind=='side' then F.show(s.side,D,win);D.focus(s.side)
    else
      D.right=win
      if kind=='code' then
        if vim.o.columns>=98 then tree() end
        vim.wo[win].number=true;vim.wo[win].cursorline=true
        vim.cmd('checktime '..b)
      elseif kind=='review' then vim.wo[win].wrap=true;vim.wo[win].linebreak=true
      else vim.wo[win].wrap=false end
      a.nvim_set_current_win(win)
      if kind=='terminal' then vim.cmd.startinsert() end
    end
  else
    if D.autoHidden and not D.hidden then R.show() end
    D.autoHidden=nil
    D.focus(s.main)
  end
  D.resize()
  D.refresh()
end
local function toggle(kind) if H.active.panel==kind then D.panel() else D.panel(kind) end end
function D.open(path) D.panel('code',path) end
function D.switch(s,prev)
  vim.cmd.stopinsert()
  local win,prompt
  if prev then
    hide(prev)
    win,prompt=prev.main.win,prev.main.prompt
    prev.main.win=nil;prev.main.prompt=nil
  end
  if not ok(win) then win=a.nvim_get_current_win() end
  fn.chdir(s.root)
  T.setup({root=s.root,open=D.open})
  F.show(s.main,D,win,prompt)
  selectopts.main=s.main;selectopts.side=s.side
  if not D.hidden then R.show() end
  D.autoHidden=nil
  local panel=s.panel;s.panel=nil
  if panel then D.panel(panel) else D.focus(s.main);D.resize() end
end
function D.attach(target,text)
  local s=H.active
  if target=='side' then D.panel('side') end
  local c=s[target]
  local old=buftext(c.input)
  D.put(c,(old~='' and old..'\n' or '')..text..'\n')
end
function D.project(input)
  local function start(path)
    if not path or path=='' then return end
    local dir=vim.uv.fs_realpath(fn.fnamemodify(vim.fs.normalize(path),':p'))
    if not dir or fn.isdirectory(dir)==0 then return vim.notify('请选择已有的项目目录。') end
    H.new(nil,dir)
  end
  if input and input~='' then return start(input) end
  vim.cmd.stopinsert()
  if fn.executable('/usr/bin/osascript')==1 and #a.nvim_list_uis()>0 then
    vim.system({'/usr/bin/osascript','-e','POSIX path of (choose folder with prompt "选择 Moon 项目")'},{text=true},vim.schedule_wrap(function(r)
      if r.code==0 then start(vim.trim(r.stdout)) end
    end))
  else vim.ui.input({prompt='项目目录 › ',completion='dir'},start) end
end
local commands={
  {'model','选择模型与推理强度','F5'},
  {'gemini','接力给 Gemini，先预览'},{'codex','接力给 Codex，先预览'},
  {'side','打开侧聊或直接提问','⌘ K'},{'review','Codex 审查 · 加 gemini 开只读侧栏'},
  {'context','上下文占用、缓存与自动压缩'},{'usage','剩余额度、重置时间','F8'},
  {'theme','切换配色主题'},{'font','选择字体 · 中英文像素字'},
  {'opacity','背景不透明度 · 100 为完全不透明'},
  {'md','Markdown 阅读模式与原文切换 · on / raw'},
  {'permissions','切换并记住项目权限','F10'},{'queue','管理排队消息或追加一句话'},
  {'steer','给正在运行的 Codex 补充要求'},{'plan','Codex 计划模式 · on / off'},
  {'goal','管理 Codex 目标'},{'fork','从某一轮分叉 Codex 会话'},
  {'skills','插入技能 · $ + Tab'},{'agents','查看 Codex 子代理'},{'mcp','查看 MCP 工具'},
  {'compact','提前压缩 Codex 上下文'},{'terminal','切换项目终端'},
  {'new','新建会话','⌘ N'},{'switch','切换会话','⌘ J'},{'search','搜索标题、项目、分支或已载入对话'},
  {'sessions','打开左侧会话列表'},
  {'project','打开其他项目'},{'history','恢复当前项目的历史会话'},
  {'image','添加图片或粘贴截图','⌘ V'},{'attachments','查看或移除附件'},
  {'code','打开或收起代码','⌘ G'},{'file','附上当前代码文件'},{'diff','审阅改动 · menu 选择范围'},
  {'status','查看会话信息'},{'rename','修改会话标题'},{'pin','切换置顶'},
  {'archive','归档当前会话'},{'archived','恢复或删除已归档的会话'},
  {'delete','删除当前会话的 Moon 本地记录'},{'worktree','新建独立 Git 工作树'},
  {'approve','处理待确认操作'},{'stop','停止当前任务','⌃ C'},{'hide','收起右侧面板'},
  {'help','快捷键与操作提示','F1'},{'quit','退出 Moon Desk · 也可用 /q'}
}
local aliases={q='quit',permission='permissions'}
function D.help()
  local c=current()
  local items={}
  for _,p in ipairs({
    {'跨引擎接力 · 预览后发送','/gemini 或 /codex'},
    {'只读审查 · 空格勾选，a 加入草稿','/review gemini'},
    {'改动 · m 菜单，c 批注，g 审查','/diff menu'},
    {'任务期间排队或补充要求','/queue 或 /steer'},
    {'分叉会话 / 独立工作树','/fork 或 /worktree'},
    {'计划模式 / 管理目标','/plan 或 /goal'},
    {'上下文与缓存 · Codex 自动压缩','/context 或 /compact'},
    {'技能、工具、子代理','$ Tab · /mcp · /agents'},
    {'本地终端 · Ctrl+E 回到提问','/terminal'},
    {'打开左侧会话列表','/sessions'},
    {'新会话 / 切换会话','⌘ N / ⌘ J'},{'聚焦提问 / 切换左栏','⌘ E / ⌘ B'},{'打开代码 / 查找文件','⌘ G / ⌘ P'},
    {'划选代码或回答，再点浮条','空格 A 或 B'},{'侧聊 · /side 问题','⌘ K'},
    {'文件补全 / 命令提示','@ 后按 Tab · / 自动提示'},{'粘贴图片与文字','⌘ V'},{'发送 / 换行','↵ / ⇧ ↵'},
    {'项目权限 / 处理审批','F10 / F9'},{'选择模型 / 账户额度','F5 / F8'},{'会话菜单','右键会话'},
    {'归档 / 删除本地会话','/archive /delete'},
    {'保存文件 / 停止任务','⌘ S / ⌃ C'},{'正在运行的任务需要保留窗口','后台可切换会话'},
    {'退出 Moon Desk','/q 或 /quit'},
    {'主题和字体','/theme 或 /font'},
    {'背景不透明度 · 默认 100%','/opacity'},
    {'Markdown 阅读模式与原文切换','/md'},
  }) do table.insert(items,{label=p[1],note=p[2]}) end
  local done=function() D.focus(c) end
  P.open({title='Moon  /  帮助',items=items,width=62,select=done,cancel=done,footer='↵ 或 Esc 关闭'})
end
function D.usage(c,status)
  local e=c.session.engine
  local function open()
    if not H.current(c) then return end
    local items={}
    if status then
      items={{label=H.name(e),note=model(c).caption(c)},{label=H.trim(c.session.title,28),note=c.busy and '运行中' or '就绪'}}
      items[#items+1]={label='项目权限',note=permissions.label(c.session),access=true,group=c.session.permission=='full' and 'MoonWarn' or 'MoonAssistant'}
      if c.is_side then items[#items+1]={label='侧聊',note=e=='agy' and 'Plan · 拒绝额外授权' or '只读'} end
      vim.list_extend(items,permissions.path_rows(c.session.root,math.max(11,math.min(64,vim.o.columns-6)-9)))
      local x=context.snapshot(c)
      local detail=x.used and x.used..(x.size and ' / '..x.size or '') or (c.usage_stale and '等待更新' or '待上报')
      table.insert(items,{label='上下文 · '..(x.busy and '正在压缩' or x.pct and '已用 '..x.pct or '查看详情'),note=detail,context=true})
      if x.total then table.insert(items,{label='本会话累计 tokens',note=tostring(x.total)}) end
    end
    vim.list_extend(items,(e=='agy' and G or Q).items())
    vim.list_extend(items,(e=='agy' and Q or G).items())
    table.insert(items,1,{label='刷新两端额度',note='↵',refresh=true})
    local done=function() D.focus(c) end
    P.open({title=status and '会话与额度' or '账户额度  /  本地时间',items=items,width=64,footer='↑↓ 滚动    ↵ 刷新或关闭    Esc 返回',
      cancel=done,select=function(i)
        if i.access then return permissions.menu(H,c.session.main) end
        if i.context then return context.open(H,c) end
        if not i.refresh then return done() end
        local count=0
        local function update()
          count=count+1
          if count==2 and H.current(c) and vim.bo.filetype~='moonpicker' then open() end
        end
        vim.notify('正在读取最新额度…');Q.refresh(update);G.refresh(update)
      end})
  end
  open()
end
local function approve()
  if H.pending(H.active) then H.review(H.active);return end
  for _,s in ipairs(H.all) do if H.pending(s) then return H.enter(s) end end
  vim.notify('没有待处理的操作。')
end
local function engine(c,arg)
  local key=({codex='codex',gemini='agy',agy='agy',antigravity='agy'})[arg:lower()]
  if key then H.new(key) else H.new() end
end
local function reset(c)
  if c.busy then return vim.notify('请先停止当前侧聊。') end
  H.backend(c).reset(c);D.focus(c)
end
local function attach_file(c,name)
  local b=c.session.editor
  local question=''
  if name and name~='' then
    local path=vim.fs.normalize(name)
    if path:sub(1,1)~='/' then path=c.session.root..'/'..path end
    if fn.filereadable(path)==0 then
      question=name
    else
      if fn.getfsize(path)>100000 then return vim.notify('文件超过 100 KB。') end
      b=fn.bufadd(path);fn.bufload(b)
    end
  end
  if not valid(b) then D.put(c,'/file '..(name or ''));return vim.notify('请先点击代码并打开文件，也可以使用 /file 路径。') end
  local text=buftext(b)
  if #text>100000 then return vim.notify('文件超过 100 KB，请选中相关内容提问。') end
  local path=fn.fnamemodify(a.nvim_buf_get_name(b),':.')
  D.put(c,'文件 '..path..'\n~~~'..vim.bo[b].filetype..'\n'..text..'\n~~~\n'..question)
end
-- Neovim checks unsaved files and running terminals. Also guard work that
-- exists only in Moon, including hidden chats and drafts in the other pane.
local function quitRisks()
  local tasks,queued,drafts=0,0,0
  for _,s in ipairs(H.all) do
    if H.busy(s) or H.pending(s) or s.reviewing or s.main.building or s.side.loading
      or s.main.compacting or s.side.compacting or s.previous then tasks=tasks+1 end
    queued=queued+queue.count(s)
    for _,c in ipairs({s.main,s.side}) do
      if E.label(c) or (valid(c.input) and buftext(c.input):find('%S')) then drafts=drafts+1 end
    end
    if (s.diff_notes and #s.diff_notes>0) or (s.review and next(s.review.selected)) then drafts=drafts+1 end
  end
  local warnings={}
  if tasks>0 then warnings[#warnings+1]=tasks..' 个会话有未完成任务' end
  if queued>0 then warnings[#warnings+1]=queued..' 条消息排队中' end
  if drafts>0 then warnings[#warnings+1]=drafts..' 处草稿或批注' end
  return table.concat(warnings,' · ')
end
local function quit(c)
  local function focus() if H.current(c) then D.focus(c) end end
  local function leave()
    -- On Cancel, :confirm qall can put a hidden modified file in the
    -- composer window. Keep it loaded and restore the original panes.
    local panes={}
    for _,win in ipairs(a.nvim_tabpage_list_wins(0)) do
      if a.nvim_win_get_config(win).relative=='' then panes[win]=a.nvim_win_get_buf(win) end
    end
    local ok,err=pcall(vim.cmd,'confirm qall')
    for win,b in pairs(panes) do
      if a.nvim_win_is_valid(win) and valid(b) and a.nvim_win_get_buf(win)~=b then a.nvim_win_set_buf(win,b) end
    end
    if not ok then vim.notify(tostring(err),vim.log.levels.WARN) end
    focus()
  end
  local risks=quitRisks()
  if risks=='' then return leave() end
  P.open({title='退出 Moon Desk？',width=76,footer=risks,
    items={{label='取消，返回对话',note='Esc'},
      {label='仍然退出，停止任务并丢弃未发送内容',group='MoonWarn',confirm=true}},
    cancel=focus,select=function(choice)
      if not choice.confirm or not H.current(c) then return focus() end
      if quitRisks()~=risks then return quit(c) end
      leave()
    end})
end
function D.command(c,cmd,args)
  local s=c.session
  if cmd=='quit' then return quit(c) end
  if cmd=='md' then
    if not require('moonmarkdown').switch(args) then return end
    a.nvim_buf_set_lines(c.input,0,-1,false,{''})
    F.hint(c)
    F.render(s.main)
    F.render(s.side)
    return
  end
  if cmd=='theme' or cmd=='font' or cmd=='opacity' then return require('moonstyle').command(H,c,cmd,args) end
  if cmd=='context' then return context.open(H,c) end
  if cmd=='gemini' or cmd=='codex' then return require('moonrelay').request(H,c,cmd,args) end
  if cmd=='queue' then
    if args=='' then return queue.menu(H,s) end
    return queue.enqueue(H,c,args)
  end
  if cmd=='steer' then return queue.steer(H,c,args) end
  if cmd=='review' then
    if args=='show' then return D.panel('review') end
    if args=='gemini' or args:match('^gemini%s') then return review.request(H,c,vim.trim(args:sub(7))) end
  end
  if codexCommands[cmd] then return require('mooncodex').command(H,c,cmd,args) end
  if cmd=='new' and c.is_side and args=='' then return reset(c) end
  if cmd=='new' or cmd=='engine' then return engine(c,args)
  elseif cmd=='permissions' or cmd=='permission' or cmd=='approvals' then return permissions.menu(H,c,args)
  elseif cmd=='model' then return model(c).command(c,args)
  elseif cmd=='status' or cmd=='usage' or cmd=='quota' then return D.usage(c,cmd=='status')
  elseif cmd=='switch' then return H.search('')
  elseif cmd=='sessions' then return sessions()
  elseif cmd=='search' then
    local query=args:match('^history%s+(.+)$')
    if query then return require('moonsearch').history(H,query) end
    return H.search(args~='' and args or nil)
  elseif cmd=='project' then return D.project(args)
  elseif cmd=='resume' or cmd=='history' then return H.history(s.engine)
  elseif cmd=='code' then return toggle('code')
  elseif cmd=='file' then return attach_file(c,args)
  elseif cmd=='diff' then return changes.command(H,c,args)
  elseif cmd=='terminal' then return toggle('terminal')
  elseif cmd=='hide' then return D.panel()
  elseif cmd=='approve' then return approve()
  elseif cmd=='stop' then return D.stop(c)
  elseif cmd=='attachments' then return E.manage(c)
  elseif cmd=='image' then return E.attach(c,args)
  elseif cmd=='rename' then return H.rename(s,args)
  elseif cmd=='pin' then return H.pin(s)
  elseif cmd=='archive' then return H.archive(s)
  elseif cmd=='archived' then return H.search('',true)
  elseif cmd=='delete' then
    if c.is_side then return vim.notify('请从主对话删除整个会话。仅重置侧聊请用 /new。') end
    return H.delete(s)
  elseif cmd=='worktree' then return H.worktree(s)
  elseif cmd=='help' then return D.help() end
end
local mainOnly={side=true,queue=true,steer=true,gemini=true,codex=true,delete=true}
function D.matches(c,prefix)
  local items={}
  local engine=c.session.engine
  for _,it in ipairs(commands) do
    local name,desc=it[1],it[2]
    local available=not (c.is_side and mainOnly[name])
      and not (codexCommands[name] and (c.is_side or engine~='codex'))
      and not (name=='steer' and engine~='codex')
      and not (name=='gemini' and engine=='agy' or name=='codex' and engine=='codex')
    if available and vim.startswith(name,prefix) then
      if name=='new' and c.is_side then desc='从最新进度重新侧聊' end
      local alias=aliases[prefix]==name
      table.insert(items,(name==prefix or alias) and 1 or #items+1,
        {label='/'..name..'    '..desc,desc=desc,note=it[3],cmd=name,alias=alias})
    end
  end
  return items
end
function D.completion(c)
  local text=buftext(c.input)
  local skill=text:match('^%$([^%s]*)$')
  if skill then return require('mooncodex').skills(H,c,skill) end
  local prefix=text:match('^/([%w_]*)$')
  if not prefix then return end
  local items=D.matches(c,prefix)
  if #items==0 then return vim.notify('没有这个命令。') end
  local function use(x)
    if H.current(c) then D.put(c,'/'..x.cmd..' ') end
  end
  if #items==1 then return use(items[1]) end
  P.open({title='命令',width=58,items=items,select=use,cancel=function() D.focus(c) end,footer='↵ 填入    Esc 取消'})
end
function D.submit(c)
  local q=vim.trim(buftext(c.input))
  local target=c
  local function clear()
    a.nvim_buf_set_lines(c.input,0,-1,false,{''});F.hint(c)
  end
  if q=='/' then D.put(c,'/');return D.completion(c) end
  local cmd,args=q:match('^/([%w_]+)%s*(.*)$')
  if (cmd=='quit' or cmd=='q') and (q=='/'..cmd or q:find('^/'..cmd..'[%s!]')) then
    if args~='' then return vim.notify('请单独输入 /q 或 /quit。已保留草稿。') end
    clear()
    return D.command(c,'quit','')
  end
  if cmd=='delete' and q:find('^/delete%s') then
    return vim.notify('请单独输入 /delete 删除当前会话。已保留草稿。')
  end
  if cmd and (q=='/'..cmd or q:find('^/'..cmd..'%s')) then
    local s=c.session
    if cmd=='theme' or cmd=='font' or cmd=='opacity' or cmd=='md' then return D.command(c,cmd,args) end
    if cmd=='queue' or cmd=='steer' then
      if cmd=='queue' and args=='' then clear() end
      return D.command(c,cmd,args)
    end
    if cmd=='gemini' or cmd=='codex' or (cmd=='review' and (args=='gemini' or args:match('^gemini%s'))) then
      if not c.is_side and (H.busy(s) or queue.count(s)>0) then return queue.follow(H,c,q) end
      return D.command(c,cmd,args)
    end
    if codexCommands[cmd] and not (cmd=='review' and args=='show') and (s.engine~='codex' or c.is_side) then
      return vim.notify('请在 Codex 主对话使用 /'..cmd..'。'..(cmd=='compact' and '用 /context 查看当前上下文。' or ''))
    end
    if cmd=='compact' then
      if args~='' then return vim.notify('请单独输入 /compact。已保留草稿。') end
      if queue.count(s)>0 or H.busy(s) or H.pending(s) or c.building or s.reviewing then
        return vim.notify('请先处理当前任务、审批或队列。Codex 仍会按需自动压缩。')
      end
    end
  end
  if (cmd=='side' or cmd=='btw') and (q=='/'..cmd or q:find('^/'..cmd..'%s')) then
    target=c.session.side
    if args=='' then clear();return D.panel('side') end
    if target.busy then return vim.notify('侧聊仍在运行。已保留草稿。') end
    q=args
  elseif cmd then
    local known={resume=true,engine=true,quota=true,permission=true,approvals=true}
    for _,i in ipairs(commands) do known[i[1]]=true end
    if known[cmd] and (q=='/'..cmd or q:find('^/'..cmd..'%s')) then clear();return D.command(c,cmd,args) end
  end
  if not target.is_side and (target.busy or queue.count(target.session)>0) and q~='' then return queue.follow(H,c,q) end
  if target.busy or target.loading or (not target.is_side and (target.session.relay_pending or target.steering)) then
    return vim.notify('这段对话还在处理，草稿已保留。')
  end
  if not permissions.guard(H,target) then return end
  local text,images,err=E.prepare(c,q)
  if err then return vim.notify(err) end
  if text=='' and #images==0 then return end
  if target~=c then
    if target.id or #target.messages>0 then H.backend(target).reset(target) end
    D.panel('side')
  end
  target.send_after=function()
    target.send_after=nil
    clear();E.clear(c);target.last=text
    D.focus(target)
  end
  H.start(target,text,images)
end
local function bindings()
  local function bind(key,cb) vim.keymap.set({'n','i'},key,cb,{silent=true}) end
  -- Neovim dispatches a right click to the focused buffer, even over the rail.
  vim.keymap.set({'n','i'},'<RightMouse>',function()
    local p=fn.getmousepos()
    if p.winid==D.right and H.active.panel=='diff' then
      local s=H.active
      vim.schedule(function()
        if H.active==s and s.panel=='diff' and ok(D.right) then
          vim.cmd.stopinsert();a.nvim_set_current_win(D.right);changes.act(H,s,'m',p.line)
        end
      end)
      return '<Ignore>'
    end
    local row=p.winid==R.win and R.rows and R.rows[p.line]
    if not row or not row.s then return '<RightMouse>' end
    vim.schedule(function() vim.cmd.stopinsert();H.options(row.s) end)
    return '<Ignore>'
  end,{expr=true,silent=true})
  local function buttonfn(name,cb) _G['Moon'..name]=function() vim.schedule(cb) end end
  for _,suffix in ipairs({'Main','Side'}) do
    local function chan() return suffix=='Side' and H.active.side or H.active.main end
    buttonfn('Submit'..suffix,function() local c=chan();if c.busy then D.stop(c) else D.submit(c) end end)
    buttonfn('Model'..suffix,function() local c=chan();D.focus(c);model(c).command(c,'') end)
    buttonfn('Quota'..suffix,function() D.usage(chan()) end)
    buttonfn('Context'..suffix,function() context.open(H,chan()) end)
    buttonfn('Attachment'..suffix,function() E.manage(chan()) end)
  end
  local buttons={
    Review=function()
      local s=H.active
      if s.review then return toggle('review') end
      review.request(H,s.main,'')
    end,
    ReviewApply=function() review.apply(H,H.active) end,
    ReviewStop=function() if H.active.review then D.stop(H.active.review) end end,
    Scopes=function() changes.command(H,H.active.main,'menu') end,
    DiffMenu=function()
      if H.active.panel=='diff' and ok(D.right) then
        vim.cmd.stopinsert();a.nvim_set_current_win(D.right);changes.act(H,H.active,'m',fn.line('.'))
      end
    end,
    Queue=function() queue.menu(H,H.active) end,
    Plan=function() D.command(H.active.main,'plan','off') end,
    Goal=function() D.command(H.active.main,'goal','status') end,
    Terminal=function() toggle('terminal') end,Focus=function() D.focus(H.active.main) end,
    New=function() H.new() end,Engine=function() H.new(nil,nil,true) end,
    Permissions=function() permissions.menu(H,H.active.main) end,
    Options=function() H.options(H.active) end,Project=function() D.project() end,
    RailToggle=rail,Tree=tree,Close=function() D.panel() end,Help=D.help,Approve=approve,
    Code=function() toggle('code') end,Diff=function() toggle('diff') end,ResetSide=function() reset(H.active.side) end,
  }
  for k,v in pairs(buttons) do buttonfn(k,v) end
  bind('<C-e>',function() D.focus(H.active.main) end)
  bind('<C-k>',function() toggle('side') end)
  bind('<C-g>',buttons.Code)
  bind('<C-b>',rail)
  bind('<C-p>',function() vim.cmd.stopinsert();T.find() end)
  bind('<C-s>',function()
    local b=H.active.editor
    if valid(b) and a.nvim_buf_get_name(b)~='' then a.nvim_buf_call(b,function() vim.cmd.update() end) end
  end)
  bind('<F2>',function() if H.active.panel~='code' then D.panel('code') else tree() end end)
  bind('<F3>',function() D.focus(H.active.main) end)
  bind('<F4>',function() toggle('side') end)
  bind('<F1>',D.help);bind('<F5>',function() local c=current();model(c).command(c,'') end)
  bind('<F6>',buttons.New);bind('<F7>',function() H.search('') end)
  bind('<F8>',function() D.usage(current()) end)
  bind('<F9>',approve)
  bind('<F10>',buttons.Permissions)
end
function D.setup(root,file)
  require('moonmarkdown').setup()
  bindings()
  E.setup({root=root,current=current,focus=D.focus,refresh=D.refresh})
  selectopts.attach=D.attach
  require('moonselect').setup(selectopts)
  H.setup(root,D)
  if file and file~='' then D.open(file) end
  a.nvim_create_autocmd('VimResized',{callback=function() vim.schedule(D.resize) end})
  a.nvim_create_autocmd('BufWritePost',{callback=function(args)
    H.invalidate_reviews(nil,a.nvim_buf_get_name(args.buf));D.refresh()
  end})
  a.nvim_create_autocmd('BufEnter',{callback=function()
    if D.exiting or not ok(D.right) or H.active.panel~='code' or a.nvim_get_current_win()~=D.right or vim.bo.buftype~='' then return end
    H.active.editor=a.nvim_get_current_buf();D.refresh()
  end})
  local timer=vim.uv.new_timer()
  timer:start(300,260,vim.schedule_wrap(function()
    if D.running and D.running>0 and not D.exiting then H.tick=H.tick+1;D.refresh() end
  end))
  a.nvim_create_autocmd('VimLeavePre',{callback=function()
    D.exiting=true;timer:stop();timer:close()
    for _,s in ipairs(H.all) do H.save(s) end
  end})
  redraw()
end
return D
