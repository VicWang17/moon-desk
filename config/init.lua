-- Moon Desk · dedicated NVIM_APPNAME; ordinary nvim keeps its own runtime.
local a=vim.api
local root=vim.uv.fs_realpath(vim.fn.getcwd()) or vim.fn.getcwd()
vim.g.mapleader=' '
vim.g.loaded_netrwPlugin=1
vim.g.editorconfig=false
vim.opt.termguicolors=true
vim.o.background='dark'
vim.o.mouse='a'
vim.o.mousemoveevent=false
vim.o.hidden=true
vim.o.hlsearch=false
vim.o.modeline=false
vim.o.autoread=true
vim.o.splitbelow=true
vim.o.splitright=true
vim.o.equalalways=false
vim.o.number=true
vim.o.relativenumber=false
vim.o.cursorline=true
vim.o.wrap=false
vim.o.scrolloff=4
vim.o.expandtab=true
vim.o.shiftwidth=2
vim.o.tabstop=2
vim.o.laststatus=3
vim.o.winminheight=1
vim.o.winminwidth=1
vim.o.showmode=false
vim.o.ruler=false
vim.o.showcmd=false
vim.o.updatetime=450
vim.o.timeoutlen=450
vim.o.confirm=true
vim.o.fillchars='eob: ,vert:│,horiz:─,horizup:┴,horizdown:┬,vertleft:┤,vertright:├,verthoriz:┼'
vim.opt.shortmess:append('I')
vim.cmd('syntax enable')
local function hl(k,fg,bg,bold)
  a.nvim_set_hl(0,k,{fg=fg,bg=bg,bold=bold or false})
end
local text,dim,gold,blue,violet,green,rose='#e9e3f2','#a59db9','#f8c57e','#9ccfd8','#c7a7ee','#a8dbc6','#eb9b9e'
local plate,bar,entry='#252334','#302d41','#322e45'
hl('Normal',text,'NONE');hl('NormalNC',text,'NONE');hl('LineNr','#8c839d')
hl('CursorLine',nil,'#302d42');hl('CursorLineNr',gold,nil,true)
hl('WinSeparator','#484359');hl('WinBar',text,bar);hl('WinBarNC',dim,bar)
hl('StatusLine',text,bar);hl('StatusLineNC',dim,bar)
hl('Visual',text,'#534969');hl('Search','#211f2e',gold)
hl('Pmenu',text,'#38344e');hl('PmenuSel','#211f2e',violet)
hl('Comment',dim);hl('Statement',violet);hl('Function',gold);hl('Identifier',text)
hl('String',green);hl('Special',rose);hl('Number',gold);hl('Type',blue)
hl('Constant',rose);hl('PreProc',blue);hl('Directory',blue);hl('Title',gold,nil,true)
hl('DiffAdd',green,'#26403e');hl('DiffDelete',rose,'#482e41')
hl('MoonChat',text,'NONE');hl('MoonInput',text,entry);hl('MoonHint','#b6adc7',entry)
hl('MoonText',text);hl('MoonAssistant',gold,nil,true);hl('MoonAuthor',blue,nil,true)
hl('MoonTool',dim);hl('MoonError',rose);hl('MoonTip','#c6bdd9')
hl('MoonCompose',violet,entry,true);hl('MoonComposeDim',dim,entry);hl('MoonComposeGold',gold,entry,true)
hl('MoonGoldBar',gold,bar,true);hl('MoonBlueBar',blue,bar,true);hl('MoonDimBar',dim,bar)
hl('MoonBusy',green,bar);hl('MoonStop',rose,bar);hl('MoonBrand','#262135',gold,true)
vim.o.mousemodel='extend'
vim.opt.shortmess:append('W')
hl('MoonSky','#96d4eb',nil,true);hl('MoonReady',green);hl('MoonWarn',rose,nil,true)
hl('MoonRail','#ddd5ec','#292638');hl('MoonActive',nil,'#463e59',true)
hl('MoonSub','#a59ab7');hl('MoonHeading',violet,nil,true)
hl('MoonSoftBar',violet,bar,true);hl('MoonTag',green,bar,true)
hl('MoonHover','#f4edff','#49435a',true)
hl('MoonQuote',blue,'#302c40');hl('MoonLight',text,nil,true)
hl('FloatBorder',blue,bar);hl('NormalFloat',text,bar)
vim.api.nvim_create_autocmd('VimEnter',{once=true,callback=function()
  local file=vim.fn.argc()>0 and vim.fn.expand('%:p') or nil
  require('moondesk').setup(root,file)
end})
