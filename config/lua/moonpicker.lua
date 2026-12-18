-- Shared keyboard/mouse list. Opening or dismissing the list never submits a prompt.
local a=vim.api
local P={}
local current
local ns=a.nvim_create_namespace('MoonPicker')
local function fit(text,width)
  text=tostring(text or ''):gsub('%c',' ')
  if vim.fn.strdisplaywidth(text)<=width then return text end
  while #text>0 and vim.fn.strdisplaywidth(text)>=width do
    text=vim.fn.strcharpart(text,0,vim.fn.strchars(text)-1)
  end
  return text..'…'
end
function P.open(o)
  local items=o.items
  if #items==0 then return end
  if current then current(false) end
  local w=math.max(20,math.min(o.width or 49,vim.o.columns-6))
  local h=math.max(1,math.min(#items,vim.o.lines-6,15))
  local b=a.nvim_create_buf(false,true)
  local lines,marks,swatches={},{},{}
  for i,it in ipairs(items) do
    local prefix=it.active and '  ●  ' or '     '
    if it.colors and w>=48 then
      swatches[i]=#prefix
      prefix=prefix..('●'):rep(#it.colors)..'  '
    end
    local note=fit(it.note,math.floor(w*0.38))
    local label=fit(it.label,w-vim.fn.strdisplaywidth(note)-8)
    local left=prefix..label
    local spaces=math.max(1,w-vim.fn.strdisplaywidth(left..note)-2)
    lines[i]=left..string.rep(' ',spaces)..note
    marks[i]=#left+spaces
  end
  a.nvim_buf_set_lines(b,0,-1,false,lines)
  vim.bo[b].filetype='moonpicker'; vim.bo[b].bufhidden='wipe'; vim.bo[b].modifiable=false
  for i,it in ipairs(items) do
    if it.active or it.group then a.nvim_buf_set_extmark(b,ns,i-1,0,{end_col=marks[i],hl_group=it.group or 'MoonAssistant'}) end
    if it.note then a.nvim_buf_set_extmark(b,ns,i-1,marks[i],{end_col=#lines[i],hl_group='MoonTool'}) end
    if swatches[i] then
      for j,color in ipairs(it.colors) do
        local group='MoonSwatch'..i..'_'..j
        a.nvim_set_hl(0,group,{fg=color})
        local col=swatches[i]+(j-1)*#'●'
        a.nvim_buf_set_extmark(b,ns,i-1,col,{end_col=col+#'●',hl_group=group,priority=150})
      end
    end
  end
  vim.cmd.stopinsert()
  local win=a.nvim_open_win(b,true,{
    relative='editor',style='minimal',zindex=80,width=w,height=h,
    row=math.max(0,math.floor((vim.o.lines-h-3)*0.43)),col=math.max(0,math.floor((vim.o.columns-w-2)/2)),
    border='rounded',title={{' '..fit(o.title,w-4)..' ','MoonAssistant'}},title_pos='left',
    footer={{' '..fit(o.footer or '↑↓ 选择    ↵ 确定    Esc 取消',w-4)..' ','MoonTip'}},footer_pos='right',
  })
  local wo=vim.wo[win]
  wo.wrap=false; wo.cursorline=true;wo.cursorlineopt='line';wo.scrolloff=2;wo.winbar=''
  wo.winhighlight='Normal:MoonInput,NormalFloat:MoonInput,FloatBorder:MoonAuthor,CursorLine:MoonPickerLine'
  a.nvim_win_set_cursor(win,{o.start or 1,2})
  local closed=false
  local function close(restore)
    if closed then return end
    closed=true;current=nil
    if a.nvim_win_is_valid(win) then a.nvim_win_close(win,true) end
    if restore and o.cancel then o.cancel() end
  end
  current=close
  local function accept(line)
    if closed or not a.nvim_win_is_valid(win) then return end
    local chosen=items[line or a.nvim_win_get_cursor(win)[1]]
    if not chosen or chosen.disabled then return end
    close(false);o.select(chosen)
  end
  local function map(key,fn)
    vim.keymap.set('n',key,fn,{buffer=b,nowait=true,silent=true})
  end
  for _,key in ipairs({'<Esc>','<C-c>','q'}) do map(key,function() close(true) end) end
  for _,key in ipairs({'<CR>','l','<Right>'}) do map(key,function() accept() end) end
  if o.delete then
    local function request_delete()
      local chosen=items[a.nvim_win_get_cursor(win)[1]]
      if closed or not chosen or chosen.disabled then return end
      close(false);o.delete(chosen)
    end
    map('D',request_delete);map('<Del>',request_delete)
  end
  if o.back then
    for _,key in ipairs({'<BS>','h','<Left>'}) do map(key,function() close(false);o.back() end) end
  end
  map('<LeftRelease>',function()
    local p=vim.fn.getmousepos()
    if p.winid==win and p.line>0 then accept(p.line) end
  end)
  for _,key in ipairs({'<Tab>','<C-n>'}) do map(key,function()
    a.nvim_win_set_cursor(win,{a.nvim_win_get_cursor(win)[1]%#items+1,2})
  end) end
  for _,key in ipairs({'<S-Tab>','<C-p>'}) do map(key,function()
    a.nvim_win_set_cursor(win,{(a.nvim_win_get_cursor(win)[1]-2)%#items+1,2})
  end) end
  a.nvim_create_autocmd('WinLeave',{buffer=b,once=true,callback=function()
    vim.schedule(function() if not closed then close(false) end end)
  end})
end
return P
