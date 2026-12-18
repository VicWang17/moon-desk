-- Exercise the real picker in two clean Neovim processes sharing a disposable state directory.
local fn,uv=vim.fn,vim.uv
local root=fn.tempname()
local home=root..'/home'
local cfg=home..'/.config/moon-desk'
local state=home..'/.local/state/moon-desk'
for _,d in ipairs({cfg..'/lua',root..'/bin',root..'/project'}) do fn.mkdir(d,'p',448) end
assert(uv.fs_copyfile('config/init.lua',cfg..'/init.lua'))
for file,kind in vim.fs.dir('config/lua') do
  if kind=='file' then assert(uv.fs_copyfile('config/lua/'..file,cfg..'/lua/'..file)) end
end

local ch
local function call(method,...) return vim.rpcrequest(ch,'nvim_'..method,...) end
local function lua(code) return call('exec_lua',code,{}) end
local function waitfor(condition)
  assert(vim.wait(2500,function() return lua('return '..condition) end,15),
    condition..' timed out, '..lua('return vim.bo.filetype.." "..vim.v.errmsg'))
end
local function stop()
  if ch then fn.jobstop(ch);fn.jobwait({ch},1200);ch=nil end
end
local function boot()
  ch=fn.jobstart({fn.exepath('nvim'),'--embed','--headless','-n','-i','NONE','--cmd','set columns=150 lines=42'},{
    rpc=true,clear_env=true,cwd=root..'/project',env={HOME=home,PATH=root..'/bin',SHELL='/bin/sh',
      NVIM_APPNAME='moon-desk',MOON_QUIET='1',LANG='en_US.UTF-8',TMPDIR=root}})
  assert(ch>0)
  waitfor('package.loaded.moonhub and require("moonhub").active and vim.bo.filetype=="mooninput"')
  local actual=assert(uv.fs_realpath(lua('return vim.fn.stdpath("state")')))
  assert(actual==uv.fs_realpath(state),'unexpected state directory '..actual)
  lua([[
    assert(vim.fn.exepath('codex')=='' and vim.fn.exepath('agy')=='')
    H=require('moonhub')
    for _,provider in ipairs({require('moonagent'),require('moonagy')}) do
      provider.start=function() error('delete must not send a model prompt') end
      provider.archive=function() error('delete must not archive the native thread') end
    end
  ]])
end
local function keys(text)
  call('input',text)
  vim.wait(65)
  assert(lua('return vim.v.errmsg')=='',lua('return vim.v.errmsg'))
end
local function slash()
  keys('<Esc><C-e>/delete<CR>')
  waitfor('vim.bo.filetype=="moonpicker"')
  assert(lua([[return vim.fn.line('.')==1 and vim.fn.getline('.'):find('取消',1,true)~=nil]]))
end
local function confirm()
  keys('G<CR>')
  waitfor('vim.bo.filetype~="moonpicker"')
end
local function test()
  boot()
  local chat,relay=unpack(lua([[
    first=H.active
    first.main.id='offline-codex'
    first.title='Moon delete check'
    first.link=vim.fn.sha256(first.key)
    local dir=vim.fn.stdpath('state')..'/relays'
    vim.fn.mkdir(dir,'p',448)
    local path=dir..'/'..first.link..'.json'
    local row={version=1,key=first.key,root=first.root,engine=first.engine,history={},display={}}
    assert(vim.fn.writefile({vim.json.encode(row)},path)==0)
    assert(vim.uv.fs_chmod(path,384))
    H.save(first)
    return {first.key,first.link}
  ]]))
  local index=state..'/chats/'..chat..'.json'
  local cache=state..'/relays/'..relay..'.json'
  local function intact()
    assert(uv.fs_stat(index) and uv.fs_stat(cache),'chat or relay vanished before confirmation')
    assert(lua('return H.active==first and vim.tbl_contains(H.all,first)'))
  end
  intact()
  slash();keys('<Esc>');intact()
  slash();keys('<CR>');intact()
  lua([[
    local D=require('moondesk')
    D.put(first.main,'/delete wrong chat');D.submit(first.main)
    assert(vim.bo.filetype~='moonpicker' and vim.fn.getline(1)=='/delete wrong chat')
    D.put(first.main,'')
    D.command(first.side,'delete','')
    assert(vim.bo.filetype~='moonpicker')
  ]])

  -- Refuse during ongoing work, including a change between opening and accepting the picker.
  lua([[
    for _,channel in ipairs({first.main,first.side}) do
      for _,flag in ipairs({'busy','loading'}) do
        channel[flag]=true;H.delete(first);channel[flag]=false
        assert(vim.bo.filetype~='moonpicker')
      end
    end
    first.main.building=true;H.delete(first);first.main.building=false
    assert(vim.bo.filetype~='moonpicker')
    first.pending={{c=first.main}};H.delete(first);first.pending={}
    assert(vim.bo.filetype~='moonpicker')
  ]])
  slash();lua('first.side.busy=true');confirm();lua('first.side.busy=false');intact()

  -- If another record owns the relay, neither the relay nor the chat may disappear.
  local original=fn.readfile(cache)
  local mismatch={vim.json.encode({key='another-chat'})}
  assert(fn.writefile(mismatch,cache)==0)
  slash();confirm();intact()
  assert(vim.deep_equal(fn.readfile(cache),mismatch))
  assert(fn.writefile(original,cache)==0)

  -- Simulate an index deleted in a second window. Saving or handing off the
  -- stale row must not recreate it, send a prompt, or discard the draft.
  local before=fn.readfile(index)
  assert(uv.fs_unlink(index))
  lua([[
    first.title='stale row'
    H.save(first)
    local D=require('moondesk')
    D.put(first.main,'draft')
    D.submit(first.main)
    H.start(first.main,'forward',{}, {})
    assert(vim.api.nvim_buf_get_lines(first.main.input,0,-1,false)[1]=='draft')
    D.put(first.main,'')
    first.title='Moon delete check'
  ]])
  assert(not uv.fs_stat(index) and uv.fs_stat(cache))
  assert(fn.writefile(before,index)==0)
  intact()

  -- Deleting the current chat should return to an existing chat in its project.
  lua("H.new('agy');H.active.main.id='offline-active';H.save(H.active)")
  slash();confirm();intact()

  -- Right-click an inactive chat while the main input still owns keyboard focus.
  local other=lua([[
    H.new('agy')
    other=H.active;other.main.id='offline-gemini';H.save(other)
    H.enter(first)
    return other.key
  ]])
  local otherfile=state..'/chats/'..other..'.json'
  assert(uv.fs_stat(otherfile))
  waitfor('require("moonrail").current==first and vim.bo.filetype=="mooninput"')
  local row,col=unpack(lua([[
    local rail=require('moonrail')
    rail.render()
    vim.cmd('redraw')
    for line,item in ipairs(rail.rows) do
      if item.s==other then
        local pos=vim.fn.screenpos(rail.win,line,1)
        assert(pos.row>0 and pos.col>0)
        return {pos.row-1,pos.col+2}
      end
    end
    error('missing sidebar row')
  ]]))
  call('input_mouse','right','press','',0,row,col)
  call('input_mouse','right','release','',0,row,col)
  waitfor('vim.bo.filetype=="moonpicker"')
  lua([[assert(vim.fn.search('删除','w')>0,'missing delete action')]])
  keys('<CR>')
  waitfor('vim.bo.filetype=="moonpicker" and vim.fn.getline(1):find("取消")~=nil')
  confirm();intact()
  assert(not uv.fs_stat(otherfile) and lua('return #H.all==1 and H.all[1]==first'))

  -- Delete an archived record without restoring its native thread or disturbing the draft.
  lua([[
    H.new('codex')
    H.active.main.id='offline-archive';H.save(H.active);H.archive(H.active)
    require('moondesk').put(first.main,'keep this draft')
    H.search('',true)
  ]])
  keys('D')
  waitfor('vim.bo.filetype=="moonpicker" and vim.fn.getline(1):find("取消")~=nil')
  confirm();intact()
  assert(lua('return #H.all==1 and #H.sorted(true)==0'))
  lua([[
    assert(vim.api.nvim_buf_get_lines(first.main.input,0,-1,false)[1]=='keep this draft')
    require('moondesk').put(first.main,'')
  ]])

  slash();confirm()
  waitfor('#H.all==1 and H.active==H.all[1] and H.active~=first and vim.bo.filetype=="mooninput"')
  assert(lua('return H.active.root==first.root and H.active.main.id==nil'))
  -- A late callback holding the deleted session must not recreate the index.
  lua('first.title="stale change";first.main.id="offline-codex";H.save(first)')
  assert(not uv.fs_stat(index) and not uv.fs_stat(cache))
  stop();boot()
  assert(lua('return #H.all==1 and not H.active.main.resume_id and #H.sorted(true)==0'))
  print('PASS delete · cancellation, busy guards, right click, archives, final chat, relay cleanup and restart')
end
local ok,err=xpcall(test,debug.traceback)
stop()
fn.delete(root,'rf')
assert(ok,err)
