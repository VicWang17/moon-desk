local a,H=vim.api,require('moonhub')
local R={}
local ns=a.nvim_create_namespace('MoonList')
local function width() return math.max(23,math.min(36,math.floor(vim.o.columns*.217))) end
function R.shown() return R.win and a.nvim_win_is_valid(R.win) end
function R.hide()
  if R.shown() then a.nvim_win_close(R.win,false) end
  R.win=nil
end
function R.render()
  if not R.shown() or not H.active then return end
  local lines,marks,rows={},{},{}
  local w=a.nvim_win_get_width(R.win)
  local function row(text,group,fn,s)
    lines[#lines+1]=text;rows[#lines]={fn=fn,s=s}
    if group then marks[#marks+1]={#lines-1,0,{hl_group=group,end_col=#text}} end
  end
  row('')
  row('  ＋  新会话','MoonLight',function() H.new() end)
  row('     搜索会话','MoonTip',function() H.search() end)
  row('     打开项目','MoonTip',function() H.ui.project() end)
  row('')
  local dirs,order={},{}
  for _,s in ipairs(H.sorted()) do
    if not dirs[s.root] then
      dirs[s.root]={}
      table.insert(order,s.root)
    end
    table.insert(dirs[s.root],s)
  end
  local active
  for _,dir in ipairs(order) do
    row('  ▾  '..H.trim(vim.fs.basename(dir),w-8),'MoonHeading',function() H.new(nil,dir) end)
    for _,s in ipairs(dirs[dir]) do
      local icon='   '..H.icon(s.engine)
      local text=icon..'  '..H.trim(s.title,w-10)
      local badge,group=H.status(s)
      row(text,nil,function() H.enter(s) end,s)
      if H.active==s then
        active=#lines
        marks[#marks+1]={#lines-1,0,{line_hl_group='MoonActive',priority=90}}
      end
      marks[#marks+1]={#lines-1,3,{hl_group=s.engine=='agy' and 'MoonSky' or 'MoonAssistant',end_col=#icon,priority=200}}
      if badge~=' ' then marks[#marks+1]={#lines-1,0,{virt_text={{badge..' ',group}},virt_text_pos='right_align'}} end
    end
    row('')
  end
  row('     项目历史','MoonSub',function() H.history(H.active.engine) end)
  row('     已归档','MoonSub',function() H.search('',true) end)
  local b=R.buf;R.rows=rows
  vim.bo[b].modifiable=true
  a.nvim_buf_set_lines(b,0,-1,false,lines)
  a.nvim_buf_clear_namespace(b,ns,0,-1)
  for _,m in ipairs(marks) do a.nvim_buf_set_extmark(b,ns,unpack(m)) end
  vim.bo[b].modifiable=false
  if active and R.current~=H.active then a.nvim_win_set_cursor(R.win,{active,0});R.current=H.active end
end
function R.show()
  if R.shown() or vim.o.columns<76 then return end
  local b=a.nvim_create_buf(false,true);R.buf=b;R.current=nil
  vim.bo[b].filetype='moonrail';vim.bo[b].bufhidden='wipe'
  R.win=a.nvim_open_win(b,false,{win=-1,split='left',width=width()})
  local wo=vim.wo[R.win]
  wo.number=false;wo.relativenumber=false;wo.wrap=false;wo.signcolumn='no';wo.cursorline=false;wo.winfixwidth=true
  wo.winhighlight='Normal:MoonRail,NormalNC:MoonRail,EndOfBuffer:MoonRail'
  wo.winbar='%#MoonGoldBar#  '..H.icon('moon')..'  Moon  %=%#MoonDimBar#%@v:lua.MoonRailToggle@ ◧  %T'
  local function activate(i,menu)
    local info=R.rows and R.rows[i]
    if not info then return end
    vim.cmd.stopinsert()
    if menu and info.s then H.options(info.s) elseif info.fn then info.fn() end
  end
  local function key(k,fn) vim.keymap.set({'n','i'},k,fn,{buffer=b,silent=true}) end
  key('<CR>',function() activate(vim.fn.line('.')) end)
  key('m',function() activate(vim.fn.line('.'),true) end)
  for _,mouse in ipairs({'<LeftRelease>','<RightMouse>'}) do
    key(mouse,function()
      local p=vim.fn.getmousepos()
      if p.winid==R.win and p.line>0 then activate(p.line,mouse=='<RightMouse>') end
    end)
  end
  R.render()
end
function R.resize()
  if not R.shown() then return end
  if vim.o.columns<76 then R.hide() else a.nvim_win_set_width(R.win,width()) end
end
return R
