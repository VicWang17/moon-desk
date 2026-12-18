-- Exercise the actual exit path in disposable Neovim processes, never this runner.
local fn=vim.fn
local tmp=fn.tempname()
fn.mkdir(tmp..'/bin','p',448)
local config=fn.getcwd()..'/config'
local function test(cmd)
  local home=tmp..'/'..cmd
  fn.mkdir(home,'p',448)
  local status
  local ch=fn.jobstart({vim.v.progpath,'--headless','--embed','-n','-i','NONE',
    '--cmd','lua vim.opt.rtp:prepend(vim.env.TEST_CONFIG)','-u',config..'/init.lua'},{
    rpc=true,clear_env=true,cwd=home,on_exit=function(_,code) status=code end,
    env={HOME=home,TEST_CONFIG=config,PATH=tmp..'/bin',TMPDIR=tmp,SHELL='/bin/sh',
      NVIM_APPNAME='moon-desk',MOON_QUIET='1',LANG='en_US.UTF-8'}})
  assert(ch>0)
  local function lua(code) return vim.rpcrequest(ch,'nvim_exec_lua',code,{}) end
  local function waitfor(condition)
    assert(vim.wait(2500,function() return lua('return '..condition) end,15),condition)
  end
  local function key(text,condition)
    vim.rpcrequest(ch,'nvim_input',text)
    waitfor(condition)
    assert(lua([[return sent==0 and vim.v.errmsg=='']]),text)
  end
  local function exercise()
    waitfor([[vim.bo.filetype=='mooninput' and vim.fn.mode()=='i']])
    lua([[
      H=require('moonhub')
      assert(vim.fn.exepath('codex')=='' and vim.fn.exepath('agy')=='')
      sent=0
      H.start=function() sent=sent+1 end
      H.backend(H.active.main).start=H.start
      vim.api.nvim_create_autocmd('VimLeavePre',{callback=function()
        vim.fn.writefile({tostring(H.ui.exiting),tostring(sent)},vim.env.HOME..'/result')
      end})
    ]])
    if cmd=='q' then
      lua([[
        require('moonqueue').menu=function() openedQueue=true end
        function hasChoices()
          for _,w in ipairs(vim.api.nvim_list_wins()) do
            local b=vim.api.nvim_win_get_buf(w)
            if vim.bo[b].filetype=='moonslash' then
              local menu=table.concat(vim.api.nvim_buf_get_lines(b,0,-1,false),'\n')
              return menu:find('/queue',1,true) and menu:find('/quit',1,true)
            end
          end
        end
      ]])
      key('/q','hasChoices()')
      key('u<CR>',[[vim.api.nvim_get_current_line():match('^/qu%a+ ')~=nil and not openedQueue]])
      lua([[H.ui.put(H.active.main,'')]])
      key('/queue<CR>',[[openedQueue and vim.api.nvim_get_current_line()=='']])
      key('/quit extra<CR>',[[vim.api.nvim_get_current_line()=='/quit extra']])
      lua([[H.ui.put(H.active.main,'')]])
      key('/q','hasChoices()')
      key('<Down><CR>',[[vim.api.nvim_get_current_line()=='/queue ']])
      lua([[H.ui.put(H.active.main,'')]])
      key('/side<CR>',[[vim.api.nvim_get_current_buf()==H.active.side.input and vim.fn.mode()=='i']])
      lua([[vim.api.nvim_buf_set_lines(H.active.main.input,0,-1,false,{'keep this draft'})]])
      key('/q<CR>',[[vim.bo.filetype=='moonpicker' and vim.api.nvim_get_current_line():find('取消')]])
      key('<Esc>',[[vim.api.nvim_get_current_buf()==H.active.side.input and vim.fn.mode()=='i']])
      lua([[
        assert(vim.api.nvim_buf_get_lines(H.active.main.input,0,1,false)[1]=='keep this draft')
        vim.api.nvim_buf_set_lines(H.active.main.input,0,-1,false,{''})
        H.active.main.busy=true
      ]])
      key('/quit<CR>',[[vim.bo.filetype=='moonpicker']])
      key('<CR>',[[vim.bo.filetype=='mooninput' and H.active.main.busy and vim.fn.mode()=='i']])
      lua([[H.active.main.busy=false;H.active.outbox={{text='queued'}};H.active.paused='test']])
      key('/q<CR>',[[vim.bo.filetype=='moonpicker']])
      key('<Esc>',[[vim.bo.filetype=='mooninput' and #H.active.outbox==1 and vim.fn.mode()=='i']])
      lua([[H.active.outbox=nil;H.active.paused=nil;H.ui.panel()]])
      waitfor([[vim.api.nvim_get_current_buf()==H.active.main.input and vim.fn.mode()=='i']])
      key('/q','hasChoices()')
      vim.rpcnotify(ch,'nvim_input','<CR>')
    else
      vim.rpcnotify(ch,'nvim_input','/quit<CR>')
    end
    assert(vim.wait(3000,function() return status~=nil end,15) and status==0,'/'..cmd..' did not exit cleanly')
    assert(vim.deep_equal(fn.readfile(home..'/result'),{'true','0'}),'expected normal shutdown without a send')
  end
  local ok,err=xpcall(exercise,debug.traceback)
  if status==nil then fn.jobstop(ch);fn.jobwait({ch},1500) end
  assert(ok,err)
end
local ok,err=xpcall(function() test('q');test('quit') end,debug.traceback)
fn.delete(tmp,'rf')
assert(ok,err)
print('PASS /q and /quit · slash completion, arguments, no model calls and clean shutdown')
