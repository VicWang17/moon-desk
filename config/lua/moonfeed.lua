local a,H,E=vim.api,require('moonhub'),require('moonextras')
local F={}
local slash=require('moonslash')
local md=require('moonmarkdown')
local relay=require('moonrelay')
local ns=a.nvim_create_namespace('MoonFeed')
local hints=a.nvim_create_namespace('MoonHints')
local function valid(w) return w and a.nvim_win_is_valid(w) end
function F.hint(c)
  if not c.input or not a.nvim_buf_is_valid(c.input) then return end
  a.nvim_buf_clear_namespace(c.input,hints,0,-1)
  if a.nvim_buf_line_count(c.input)==1 and a.nvim_buf_get_lines(c.input,0,1,false)[1]=='' then
    local h=c.is_side and '  继续追问…' or ('  说说你想做什么…    @ 引用文件    / 命令    /'..(c.session.engine=='agy' and 'codex' or 'gemini')..' 接力')
    if valid(c.prompt) and a.nvim_win_get_width(c.prompt)<vim.fn.strdisplaywidth(h)+2 then h='  输入问题…' end
    a.nvim_buf_set_extmark(c.input,hints,0,0,{virt_text={{h,'MoonHint'}},virt_text_pos='overlay',hl_mode='combine'})
  end
end
local art={
  codex={'     ██     ',' ██████████ ','██ ▄▄  ▄▄ ██','██ ▀▀  ▀▀ ██',' ▀████████▀ ','  ▀▀    ▀▀  '},
  agy={'      █   ▄ ','    ▄██▄ ▀█▀','  ▄▄████▄▄  ','▀▀████████▀▀','    ████    ','     ██     '},
}
local function welcome(c,line)
  local w,h=a.nvim_win_get_width(c.win),a.nvim_win_get_height(c.win)
  local s=c.session
  local function center(txt,g,action)
    line(string.rep(' ',math.max(0,math.floor((w-vim.fn.strdisplaywidth(txt))/2)-2))..txt,g,action)
  end
  if c.is_side then
    line('');line('从当前对话分支，主任务继续运行。','MoonTip')
    line('用 /new 从最新进度重新提问。','MoonTool')
    return
  end
  for _=1,math.max(1,math.floor((h-13)/2)) do line('') end
  local color=s.engine=='agy' and 'MoonSky' or 'MoonAssistant'
  if h>15 then
    for _,row in ipairs(art[s.engine]) do center(row,color) end
    line('')
  end
  center('今天想在 '..H.trim(vim.fs.basename(s.root),math.max(8,w-28))..' 做点什么？','MoonLight')
  line('')
  if w>48 then
    center('⌘ N  新会话     ⌘ P  找文件     ⌘ G  代码','MoonSub')
  end
end
-- Keep a snapshot of the visible messages, never the whole session. An
-- update can replace an earlier tool or plan, so comparing just the last
-- message (or just the number of messages) is not sufficient.
local limit=180
local colors={relay='MoonHeading',info='MoonTip',error='MoonError',user='MoonText'}
local function prefix(c,all,first,width)
  local view=c.feed
  if not view or view.buf~=c.buf or view.tick~=a.nvim_buf_get_changedtick(c.buf)
    or view.width~=width or view.engine~=c.session.engine or view.root~=c.session.root or #all==0 then
    return {buf=c.buf,width=width,engine=c.session.engine,root=c.session.root,reading=md.enabled()},first,0
  end
  local i=first
  while i<=#all do
    local old,m=view[i-first+1],all[i]
    if not old or old.item~=m or old.text~=m.text or old.open~=m.open
      or old.engine~=m.engine or old.kind~=m.kind then break end
    i=i+1
  end
  if i>#all and #view==i-first and view.diff==c.diff and view.busy==c.busy
    and view.restoring==c.restoring and view.compacting==c.compacting then
    return view
  end
  -- A tool group can grow or shrink. Its single clickable heading, count
  -- and expansion all depend on the last item in that group.
  if (all[i] and all[i].kind=='tool') or (view[i-first+1] and view[i-first+1].kind=='tool') then
    while i>first and all[i-1].kind=='tool' do i=i-1 end
  end
  local offset=i==first and 0 or view[i-first].rows
  for n=#view,i-first+1,-1 do view[n]=nil end
  return view,i,offset
end
local function highlight(c)
  -- Tree-sitter already reacts to partial buffer changes. During generation
  -- coalesce the auxiliary whole-buffer fallback for unsupported languages.
  if not c.busy or not vim.b[c.buf].moon_markdown then return E.highlight(c.buf) end
  if c.highlight_pending then return end
  c.highlight_pending=true
  local buf=c.buf
  vim.defer_fn(function()
    c.highlight_pending=nil
    if c.buf==buf and c.busy and a.nvim_buf_is_loaded(buf) then E.highlight(buf) end
  end,600)
end
local function diff_summary(c,width)
  local plus,minus,paths=0,0,{}
  for row in c.diff:gmatch('[^\n]+') do
    if row:match('^%+%+%+ ') then
      local path=row:sub(5):gsub('^b/','')
      paths[#paths+1]=vim.fs.relpath(c.session.root,path) or path
    elseif row:match('^%+') then plus=plus+1
    elseif row:match('^%-') and not row:match('^%-%-%- ') then minus=minus+1 end
  end
  local title=#paths==1 and paths[1] or #paths>1 and (#paths..' 个文件') or '本轮改动'
  return '  '..H.trim(title,math.max(10,width-29))..'   +'..plus..'  −'..minus..'    查看改动 ›'
end
function F.render(c)
  if not valid(c.win) or not c.buf or a.nvim_win_get_buf(c.win)~=c.buf then return end
  if c.buf==a.nvim_get_current_buf() and vim.tbl_contains({'v','V',string.char(22)},vim.fn.mode()) then
    c.deferred=true;return
  end
  c.deferred=nil
  md.window(c.win)
  local all=relay.transcript(c,limit)
  local first=math.max(1,#all-limit+1)
  local width=a.nvim_win_get_width(c.win)
  local view,i,offset=prefix(c,all,first,width)
  -- A display-only toggle must not replace text or move the reader's cursor.
  -- prefix() has already dropped any messages that are about to be rewritten.
  if view.reading~=md.enabled() then
    view.reading=md.enabled()
    a.nvim_buf_clear_namespace(c.buf,md.ns,0,-1)
    if view.reading then
      for _,m in ipairs(view) do
        if m.kind=='answer' then
          local body=vim.split(m.text:gsub('\r',''),'\n',{plain=true})
          md.draw(c.buf,body,m.rows-#body,width)
        end
      end
    end
  end
  if not i then
    if c.force then a.nvim_win_set_cursor(c.win,{a.nvim_buf_line_count(c.buf),0}) end
    c.force=nil
    return
  end
  local lines,marks,replies={},{},{}
  if offset==0 then c.actions={} else
    for row in pairs(c.actions) do if row>offset then c.actions[row]=nil end end
  end
  local function line(txt,group,action)
    lines[#lines+1]='  '..txt
    if group then marks[#marks+1]={#lines-1,group} end
    if action then c.actions[offset+#lines]=action end
  end
  if #all==0 then
    if not c.busy then welcome(c,line) end
  else
    while i<=#all do
      local start=i
      local m=all[i]
      local e=m.engine or c.session.engine
      if m.kind=='tool' then
        local j=i
        while all[j+1] and all[j+1].kind=='tool' do j=j+1 end
        line('')
        local act=function() m.open=not m.open;F.render(c) end
        line((m.open and '▾ ' or '▸ ')..(j-i+1)..' 项操作   '..H.trim(all[j].text,width-20),'MoonTool',act)
        if m.open then
          for k=i,j do
            for _,x in ipairs(vim.split(all[k].text,'\n',{plain=true})) do line('  '..x,'MoonTip') end
          end
        end
        i=j
      else
        line('')
        if m.kind=='answer' then line(H.icon(e)..'  '..H.name(e),e=='agy' and 'MoonSky' or 'MoonAssistant')
        elseif m.kind=='user' then line('你','MoonHeading')
        elseif m.kind=='error' then line('请求未完成','MoonWarn') end
        local body=vim.split(m.text:gsub('\r',''),'\n',{plain=true})
        if view.reading and m.kind=='answer' then
          replies[#replies+1]={lines=body,base=offset+#lines}
        end
        for _,x in ipairs(body) do line(x,colors[m.kind]) end
      end
      for n=start,i do
        local item=all[n]
        view[n-first+1]={item=item,text=item.text,open=item.open,engine=item.engine,kind=item.kind,rows=offset+#lines}
      end
      i=i+1
    end
  end
  if c.diff and c.diff~='' and not c.is_side then
    if view.diff~=c.diff then view.summary=diff_summary(c,width) end
    line('')
    line(view.summary,'MoonReady',function() require('moondiff').command(H,c,'turn') end)
  end
  if c.busy or c.compacting then
    local status=c.restoring and '恢复对话' or c.compacting=='auto' and '正在自动压缩上下文'
      or c.compacting=='manual' and '正在压缩上下文' or '正在处理'
    line('');line('···  '..status,'MoonTool')
  end
  local follow=a.nvim_win_get_cursor(c.win)[1]>=a.nvim_buf_line_count(c.buf)-1
  vim.bo[c.buf].modifiable=true
  a.nvim_buf_clear_namespace(c.buf,ns,offset,-1)
  a.nvim_buf_clear_namespace(c.buf,md.ns,offset,-1)
  a.nvim_buf_set_lines(c.buf,offset,-1,false,lines)
  for _,m in ipairs(marks) do a.nvim_buf_set_extmark(c.buf,ns,offset+m[1],0,{end_col=#lines[m[1]+1],hl_group=m[2]}) end
  vim.bo[c.buf].modifiable=false
  for _,reply in ipairs(replies) do md.draw(c.buf,reply.lines,reply.base,width) end
  view.diff,view.busy,view.restoring,view.compacting=c.diff,c.busy,c.restoring,c.compacting
  view.tick=a.nvim_buf_get_changedtick(c.buf)
  c.feed=#all>0 and view or nil
  if #all>0 then highlight(c) end
  if (follow or c.force) and #all>0 then a.nvim_win_set_cursor(c.win,{offset+#lines,0}) end
  c.force=nil
end
function F.paint(c)
  H.changed(c)
  if c.is_review then
    if not c.queued then
      c.queued=true
      vim.defer_fn(function() c.queued=false;require('moonreview').render(c) end,55)
    end
    return
  end
  if not H.current(c) or c.queued then return end
  c.queued=true
  vim.defer_fn(function() c.queued=false;F.render(c) end,52)
end
function F.log(c,kind,text,id,delta)
  if not text then return end
  local m=id and c.index[id]
  if m then m.text=delta and m.text..text or text
  else
    m={kind=kind,text=text,engine=c.engine or c.session.engine}
    c.messages[#c.messages+1]=m
    if id then c.index[id]=m end
  end
  if kind=='user' or kind=='error' or #c.messages==1 then c.force=true end
  F.paint(c)
end
function F.init(c,D)
  if c.input and a.nvim_buf_is_valid(c.input) then return end
  for _,k in ipairs({'buf','input'}) do
    local b=a.nvim_create_buf(false,true)
    c[k]=b
    vim.bo[b].bufhidden='hide'
    vim.bo[b].filetype=k=='input' and 'mooninput' or 'moonchat'
    vim.bo[b].swapfile=false
    vim.bo[b].undofile=false
    vim.bo[b].undolevels=k=='input' and 100 or -1
    vim.bo[b].modeline=false
    vim.bo[b].modifiable=k=='input'
    a.nvim_buf_set_name(b,'moon://'..(c.session.buffer_key or c.session.key)..(c.is_side and '/side/' or '/main/')..k)
  end
  local function map(b,m,k,f) vim.keymap.set(m,k,f,{buffer=b,silent=true,nowait=true}) end
  map(c.buf,'n','i',function() D.focus(c) end)
  local function act()
    local fn=(c.actions or {})[vim.fn.line('.')]
    if fn then fn() end
  end
  map(c.buf,'n','<CR>',act)
  map(c.buf,{'n','i'},'<LeftRelease>',function() vim.cmd.stopinsert();act() end)
  map(c.input,'n','<LeftRelease>',function() if a.nvim_get_current_buf()==c.input then vim.cmd.startinsert() end end)
  slash.attach(c,D)
  map(c.input,'n','<CR>',function() D.submit(c) end)
  map(c.input,'i','<CR>',function() if not slash.accept(c,D,true) then D.submit(c) end end)
  map(c.input,'i','<S-CR>','<CR>')
  map(c.input,'i','<C-n>','<CR>')
  map(c.input,{'n','i'},'<C-c>',function() D.stop(c) end)
  map(c.input,'i','<Tab>',function() if not slash.accept(c,D) and not E.complete(c) then D.completion(c) end end)
  map(c.input,'i','<Up>',function()
    if slash.up(c) then return end
    if a.nvim_buf_line_count(c.input)==1 and vim.fn.getline(1)=='' and c.last then D.put(c,c.last)
    else vim.cmd('normal! gk') end
  end)
  a.nvim_create_autocmd({'TextChanged','TextChangedI','InsertEnter'},{buffer=c.input,callback=function() F.hint(c) end})
  a.nvim_create_autocmd('ModeChanged',{buffer=c.buf,callback=function()
    if c.deferred then vim.schedule(function() F.render(c) end) end
  end})
end
function F.show(c,D,win,prompt)
  F.init(c,D)
  c.win=win
  if a.nvim_win_get_buf(win)~=c.buf then a.nvim_win_set_buf(win,c.buf) end
  if not valid(prompt) then
    prompt=a.nvim_open_win(c.input,false,{win=win,split='below',height=4})
  else a.nvim_win_set_buf(prompt,c.input) end
  c.prompt=prompt
  for _,w in ipairs({win,prompt}) do
    local wo=vim.wo[w]
    wo.number=false;wo.relativenumber=false;wo.signcolumn='no';wo.foldcolumn='0';wo.cursorline=false
    wo.wrap=true;wo.linebreak=true;wo.breakindent=true;wo.scrolloff=1
    if w==prompt then wo.conceallevel=0;wo.concealcursor='' end
    local g=w==win and 'MoonChat' or 'MoonInput'
    wo.winhighlight='Normal:'..g..',NormalNC:'..g..',EndOfBuffer:'..g
    wo.winfixheight=w==prompt
  end
  F.hint(c);F.render(c)
end
return F
