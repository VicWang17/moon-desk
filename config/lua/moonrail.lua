local a,H=vim.api,require('moonhub')
local R={}
local ns=a.nvim_create_namespace('MoonList')
local cache
local function width() return math.max(23,math.min(36,math.floor(vim.o.columns*.217))) end
function R.shown() return R.win and a.nvim_win_is_valid(R.win) end
function R.hide()
  if R.shown() then a.nvim_win_close(R.win,false) end
  R.win=nil;cache=nil
end
-- Streaming an answer changes badges much more often than it changes rows.
-- Keep click targets intact and only replace the badge extmark in that case.
local function same_rows(w)
  if not cache or cache.buf~=R.buf or cache.active~=H.active or cache.width~=w
      or cache.count~=#H.all or cache.tick~=a.nvim_buf_get_changedtick(R.buf) then return false end
  for _,s in ipairs(H.all) do
    local v=cache.list[s]
    if not v or v.root~=s.root or v.engine~=s.engine or v.title~=s.title or v.time~=s.time
        or v.pin~=s.pinned or v.archived~=s.archived then return false end
  end
  return true
end
local function badges()
  for s,v in pairs(cache.list) do
    if v.line then
      local badge,group=H.status(s)
      if badge~=v.badge or group~=v.group then
        if badge~=' ' then
          v.id=a.nvim_buf_set_extmark(R.buf,ns,v.line,0,{id=v.id,virt_text={{badge..' ',group}},virt_text_pos='right_align'})
        elseif v.id then
          a.nvim_buf_del_extmark(R.buf,ns,v.id);v.id=nil
        end
        v.badge,v.group=badge,group
      end
    end
  end
end
function R.render()
  if not R.shown() or not H.active then return end
  local w=a.nvim_win_get_width(R.win)
  if same_rows(w) then return badges() end
  local lines,marks,rows={},{},{}
  cache={buf=R.buf,active=H.active,width=w,count=#H.all,list={}}
  for _,s in ipairs(H.all) do
    cache.list[s]={root=s.root,engine=s.engine,title=s.title,time=s.time,pin=s.pinned,archived=s.archived}
  end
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
      row(text,nil,function() H.enter(s) end,s)
      cache.list[s].line=#lines-1
      if H.active==s then
        active=#lines
        marks[#marks+1]={#lines-1,0,{line_hl_group='MoonActive',priority=90}}
      end
      marks[#marks+1]={#lines-1,3,{hl_group=s.engine=='agy' and 'MoonSky' or 'MoonAssistant',end_col=#icon,priority=200}}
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
  cache.tick=a.nvim_buf_get_changedtick(b)
  badges()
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
  key('<LeftRelease>',function()
    local p=vim.fn.getmousepos()
    if p.winid==R.win and p.line>0 then activate(p.line,false) end
  end)
  R.render()
end
function R.resize()
  if not R.shown() then return end
  if vim.o.columns<76 then R.hide() else a.nvim_win_set_width(R.win,width()) end
end
return R
