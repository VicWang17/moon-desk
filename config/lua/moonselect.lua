-- Keep Visual mode and its native selection intact until the user chooses a target.
local M, a, fn = {}, vim.api, vim.fn
local ns = a.nvim_create_namespace('MoonSelection')
local options, popup
local actions = {
  {label=' 问主栏 ', group='MoonAskMain', target='main'},
  {label=' 问侧栏 ', group='MoonAskSide', target='side'},
  {label=' × ', group='MoonAskClose', target='close'},
}

local function close()
  local p=popup
  popup=nil
  if p and a.nvim_win_is_valid(p.win) then a.nvim_win_close(p.win,true) end
end

local function reference()
  local mode,buf=fn.mode(),a.nvim_get_current_buf()
  if mode~='v' and mode~='V' and mode~='\22' then return end
  local start,finish=fn.getpos('v'),fn.getpos('.')
  local first,last=math.min(start[2],finish[2]),math.max(start[2],finish[2])
  local label,language
  if buf==options.main.buf then label='主对话'
  elseif buf==options.side.buf then label='侧聊'
  elseif vim.bo[buf].buftype=='' then
    local path=fn.expand('%:.')
    label=(path=='' and '未命名文件' or path)..' · L'..first
    if first~=last then label=label..'–L'..last end
    language=vim.bo[buf].filetype
  elseif vim.bo[buf].filetype=='diff' then label='代码差异';language='diff'
  elseif vim.bo[buf].buftype=='terminal' then label='终端输出';language='text'
  else return end
  local text=table.concat(fn.getregion(start,finish,{type=mode}),'\n')
  if not text:find('%S') then return end
  if #text>100000 then return nil,'所选内容超过 100 KB，请缩小选区。' end
  local n=3
  for run in text:gmatch('`+') do n=math.max(n,#run+1) end
  local fence=string.rep('`',n)
  return '选自 '..label..'\n'..fence..(language or '')..'\n'..text..'\n'..fence
end

function M.ask(target)
  local text,err
  if popup then text=popup.text else text,err=reference() end
  close()
  if not text then return vim.notify(err or '请先选择代码或对话内容。') end
  vim.cmd('normal! '..vim.keycode('<Esc>'))
  options.attach(target,text)
end

local function show()
  close()
  local text=reference()
  if not text then return end
  local line=''
  for _,button in ipairs(actions) do line=line..button.label end
  local width=fn.strdisplaywidth(line)
  if vim.o.columns<width then return end
  local mouse=fn.getmousepos()
  local col=math.max(0,math.min(vim.o.columns-width,mouse.screencol-1-math.floor(width/2)))
  local row=mouse.screenrow
  if row>=vim.o.lines-2 then row=math.max(0,row-2) end
  local buf=a.nvim_create_buf(false,true)
  vim.bo[buf].bufhidden='wipe'
  a.nvim_buf_set_lines(buf,0,-1,false,{line})
  local byte=0
  for _,button in ipairs(actions) do
    a.nvim_buf_set_extmark(buf,ns,0,byte,{hl_group=button.group,end_col=byte+#button.label})
    byte=byte+#button.label
  end
  local win=a.nvim_open_win(buf,false,{relative='editor',row=row,col=col,width=width,height=1,
    style='minimal',border='none',focusable=false,mouse=false,noautocmd=true})
  popup={win=win,text=text,row=row,col=col,at=fn.getpos('.')}
end

-- Resolve clicks before Neovim moves the Visual cursor. All other presses pass through.
local function hit()
  if popup then
    local mouse=fn.getmousepos()
    if mouse.screenrow==popup.row+1 then
      local x=mouse.screencol-popup.col
      if x>0 then
        for _,button in ipairs(actions) do
          x=x-fn.strdisplaywidth(button.label)
          if x<=0 then return button.target end
        end
      end
    end
  end
end

local function release()
  local target=hit()
  if target=='close' then vim.cmd('normal! '..vim.keycode('<Esc>'))
  elseif target then M.ask(target)
  else show() end
end

function M.setup(opts)
  options=opts
  a.nvim_set_hl(0,'MoonAskMain',{fg='#211f2e',bg='#f8c57e',bold=true})
  a.nvim_set_hl(0,'MoonAskSide',{fg='#211f2e',bg='#9ccfd8',bold=true})
  a.nvim_set_hl(0,'MoonAskClose',{fg='#e9e3f2',bg='#534969',bold=true})
  local group=a.nvim_create_augroup('MoonSelectionEvents',{clear=true})
  a.nvim_create_autocmd({'ModeChanged','WinLeave','VimResized','WinScrolled'},{group=group,callback=close})
  a.nvim_create_autocmd('CursorMoved',{group=group,callback=function()
    if popup and not vim.deep_equal(popup.at,fn.getpos('.')) then close() end
  end})
  vim.keymap.set('x','<Plug>(MoonAskMain)',function() M.ask('main') end)
  vim.keymap.set('x','<Plug>(MoonAskSide)',function() M.ask('side') end)
  vim.keymap.set('x','<leader>a','<Plug>(MoonAskMain)')
  vim.keymap.set('x','<leader>b','<Plug>(MoonAskSide)')
  for _,key in ipairs({'<LeftRelease>','<2-LeftRelease>','<3-LeftRelease>','<4-LeftRelease>'}) do
    vim.keymap.set('x',key,release,{silent=true})
  end
  vim.keymap.set('x','<LeftMouse>',function() return hit() and '<Ignore>' or '<LeftMouse>' end,{expr=true,silent=true})
end
return M
