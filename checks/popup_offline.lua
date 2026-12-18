-- Simulate the real UI in an embedded Neovim with no credential sources, apps or CLI executables.
local tmp=vim.fn.tempname()
vim.fn.mkdir(tmp..'/home/.config/moon-desk/lua','p',448)
vim.fn.mkdir(tmp..'/bin','p',448)
vim.fn.mkdir(tmp..'/workspace','p',448)
local function copy(name)
 local target=tmp..'/home/.config/moon-desk/'..name
 assert(vim.uv.fs_copyfile('config/'..name,target))
end
copy('init.lua')
for name,kind in vim.fs.dir('config/lua') do if kind=='file' then copy('lua/'..name) end end
local nvim=vim.fn.exepath('nvim')
local ch=vim.fn.jobstart({nvim,'--embed','--headless','--cmd','set columns=110 lines=45','-i','NONE','-n'},{rpc=true,clear_env=true,cwd=tmp..'/workspace',env={
 HOME=tmp..'/home',NVIM_APPNAME='moon-desk',SHELL='/bin/sh',PATH=tmp..'/bin',LANG='en_US.UTF-8',MOON_QUIET='1',TMPDIR=tmp}})
local function call(k,...) return vim.rpcrequest(ch,'nvim_'..k,...) end
local function lua(code) return call('exec_lua',code,{}) end
local function get(code) return lua('return '..code) end
local function waitfor(c)
 assert(vim.wait(3100,function() return get(c) end,20),c..' timed out, '..get('vim.bo.filetype.." "..vim.v.errmsg'))
end
local function key(s) call('input',s);vim.wait(95);assert(get('vim.v.errmsg')=='',get('vim.v.errmsg')) end
local function check(permission,ft)
 waitfor('H.active.permission=="'..permission..'" and vim.bo.filetype=="'..ft..'"')
end
local function test()

 waitfor('package.loaded.moonhub and require("moonhub").active ~=nil')
 lua('vim.api.nvim_list_uis=function() return {{width=110,height=45}} end;H=require("moonhub");D=require("moondesk");assert(vim.fn.exepath("codex")=="" and vim.fn.exepath("agy")=="");H.backend(H.active.main).start=function() error("test should never send") end')
 check('default','mooninput')
 dofile('checks/slash_ui.lua')(lua,get,key,waitfor,call)
 dofile('checks/appearance_ui.lua')(lua,get,key,waitfor,call)
 dofile('checks/markdown_ui.lua')(lua,get,key,waitfor,call)
 local w=get('H.active.main.prompt')
 local y=call('win_get_position',w)[1]
 call('input_mouse','left','press','',0,y,96);vim.wait(60);call('input_mouse','left','release','',0,y,96)
 check('default','moonpicker')
 key('k<CR>');check('readonly','mooninput')
 key('<F10>');key('jj<CR>');check('readonly','moonpicker')
 assert(get('vim.api.nvim_get_current_line():find("取消")~=nil'))
 key('<Esc>');check('readonly','mooninput')
 key('<Esc><C-e>/permissions default<CR>');check('default','mooninput')
 key('/permissions full<CR>');check('default','moonpicker')
 key('<CR>');check('default','mooninput')
 key('<F10>');key('j<CR>');key('j<CR>');check('full','mooninput')
 key('/permissions readonly<CR>');check('readonly','mooninput')
 key('/gemini review<CR>');check('readonly','moonpreview')
 key('<Esc>');check('readonly','mooninput')
 assert(get('vim.api.nvim_get_current_line()=="/gemini review"'))
 assert(get('vim.v.errmsg')=='')
 print('PASS embedded UI · click / permission switching / full confirmation, cancellation / cross-model preview')
 dofile('checks/context_ui.lua')(lua,get,key,waitfor,call)
 dofile('checks/review_queue.lua')(lua,get,key,waitfor)
end
local ok,err=xpcall(test,debug.traceback)
vim.fn.jobstop(ch);vim.fn.jobwait({ch},1200);vim.fn.delete(tmp,'rf')
assert(ok,err)
