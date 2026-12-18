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
vim.o.mousemodel='extend'
vim.opt.shortmess:append('W')
require('moonstyle').setup()
vim.api.nvim_create_autocmd('VimEnter',{once=true,callback=function()
  local file=vim.fn.argc()>0 and vim.fn.expand('%:p') or nil
  require('moondesk').setup(root,file)
end})
