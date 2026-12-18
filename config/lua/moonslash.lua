-- Keep typing in the original composer. The list never owns a draft or
-- submits a command. A complete command still goes through the usual checks.
local a,H=vim.api,require('moonhub')
local S={}
local ns=a.nvim_create_namespace('MoonSlash')
local active
local function prefix(c)
  if a.nvim_get_current_win()~=c.prompt or a.nvim_get_current_buf()~=c.input
    or a.nvim_buf_line_count(c.input)~=1 then return end
  local line=a.nvim_get_current_line()
  if #line<=32 and a.nvim_win_get_cursor(c.prompt)[2]==#line then
    return line:match('^/([%w_]*)$')
  end
end
local function close(c)
  if not active or active.c~=c then return end
  local p=active
  active=nil
  if a.nvim_buf_is_valid(c.input) then
    for _,key in ipairs({'<Down>','<Esc>'}) do vim.keymap.del('i',key,{buffer=c.input}) end
  end
  if a.nvim_win_is_valid(p.win) then a.nvim_win_close(p.win,true) end
end
local function render(p)
  local lines,marks={},{}
  local w,h=p.width,p.height
  local top=math.min(#p.items-h,math.max(0,p.index-math.ceil(h/2)))
  for i=top+1,top+h do
    local item=p.items[i]
    local cmd=(i==p.index and ' › /' or '   /')..item.cmd
    local name=cmd..string.rep(' ',math.max(2,17-vim.fn.strdisplaywidth(cmd)))
    local note=item.note and w>=49 and item.note or ''
    local left=name..H.trim(item.desc,math.max(1,w-#note-20))
    local row=left..string.rep(' ',math.max(1,w-vim.fn.strdisplaywidth(left..note)-2))..note
    lines[#lines+1]=H.trim(row,w)
    marks[#marks+1]={#cmd,i==p.index}
  end
  vim.bo[p.buf].modifiable=true
  a.nvim_buf_clear_namespace(p.buf,ns,0,-1)
  a.nvim_buf_set_lines(p.buf,0,-1,false,lines)
  vim.bo[p.buf].modifiable=false
  for i,mark in ipairs(marks) do
    if mark[2] then a.nvim_buf_set_extmark(p.buf,ns,i-1,0,{line_hl_group='MoonActive'}) end
    a.nvim_buf_set_extmark(p.buf,ns,i-1,0,{end_col=math.min(mark[1],#lines[i]),hl_group=mark[2] and 'MoonAssistant' or 'MoonSky'})
  end
end
local function move(step)
  local p=active
  if not p then return end
  p.index=(p.index-1+step)%#p.items+1
  p.moved=true
  render(p)
end
function S.up(c)
  if active and active.c==c then move(-1);return true end
end
local function refresh(c,D)
  local q=vim.fn.mode()=='i' and prefix(c) or nil
  if not q then return close(c) end
  if active and active.c~=c then close(active.c) end
  local w=math.min(60,a.nvim_win_get_width(c.prompt)-2)
  local room=a.nvim_win_get_position(c.prompt)[1]-4
  if w<20 or room<1 then return close(c) end
  if active and active.q==q and active.width==w and active.room==room and a.nvim_win_is_valid(active.win) then return end
  local items=D.matches(c,q)
  if #items==0 then return close(c) end
  local height=math.min(#items,7,room)
  local footer=w>=42 and ' ↑↓ 选择   Tab 填入   Esc 收起 ' or ' ↑↓  Tab 填入  Esc '
  local cfg={relative='win',win=c.prompt,anchor='SW',row=-2,col=0,width=w,height=height,
    border='rounded',focusable=false,style='minimal',zindex=64,
    title={{' 命令 · '..#items..' ','MoonAssistant'}},footer={{footer,'MoonTip'}}}
  if active and not a.nvim_win_is_valid(active.win) then close(c) end
  if not active then
    local buf=a.nvim_create_buf(false,true)
    local bo=vim.bo[buf]
    bo.bufhidden='wipe';bo.swapfile=false;bo.undolevels=-1;bo.modeline=false;bo.filetype='moonslash'
    local win=a.nvim_open_win(buf,false,cfg)
    local wo=vim.wo[win]
    wo.wrap=false;wo.winbar='';wo.scrolloff=0;wo.cursorline=false
    wo.winhighlight='Normal:MoonInput,NormalFloat:MoonInput,NormalNC:MoonInput,FloatBorder:MoonAuthor'
    active={c=c,buf=buf,win=win}
    local opts={buffer=c.input,silent=true,nowait=true}
    vim.keymap.set('i','<Down>',function() move(1) end,opts)
    vim.keymap.set('i','<Esc>',function() close(c) end,opts)
  else
    a.nvim_win_set_config(active.win,cfg)
  end
  local p=active
  p.items,p.q,p.index,p.moved=items,q,1,false
  p.width,p.height,p.room=w,height,room
  render(p)
end
function S.accept(c,D,enter)
  local q=prefix(c)
  if not q then close(c);return false end
  -- Fast typing can put Enter ahead of TextChangedI. Never use a stale row.
  local p=active and active.c==c and active.q==q and active
  local item=p and p.items[p.index] or D.matches(c,q)[1]
  close(c)
  if not item or (enter and (q==item.cmd or (q=='permission' and not (p and p.moved)))) then return false end
  local text='/'..item.cmd..' '
  a.nvim_buf_set_lines(c.input,0,-1,false,{text})
  a.nvim_win_set_cursor(c.prompt,{1,#text})
  return true
end
function S.attach(c,D)
  a.nvim_create_autocmd({'TextChangedI','CursorMovedI','InsertEnter'},{buffer=c.input,callback=function() refresh(c,D) end})
  a.nvim_create_autocmd({'InsertLeave','WinLeave','BufLeave'},{buffer=c.input,callback=function() close(c) end})
end
return S
