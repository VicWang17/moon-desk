-- Driven by a private PTY; no synthesized command callbacks or user desktop interaction.
local a=vim.api
local root=assert(vim.env.RELAY_ROOT)
assert(vim.env.HOME==root..'/home' and vim.env.PATH==root..'/bin')
for _,name in ipairs({'codex','agy'}) do assert(vim.fn.exepath(name)==root..'/bin/'..name) end
assert(vim.fn.executable(vim.fn.stdpath('config')..'/bin/agy')==0)
local H,D=require('moonhub'),require('moondesk')
local original,key=H.active.main,H.active.key
local stage,attempt='first',0
local function submit(text)
  D.put(H.active.main,text)
  D.submit(H.active.main)
end
local function screen_position(which)
  vim.cmd('redraw!')
  local row,col=unpack(a.nvim_win_get_position(0))
  local w=a.nvim_win_get_width(0)
  local out={}
  for y=math.max(1,row),row+3 do
    local s={}
    for x=col+1,col+w do
      local ch=vim.fn.screenstring(y,x)
      if ch==which and x>col+w/2 then return x,y end
      s[#s+1]=ch
    end
    out[#out+1]=table.concat(s)
  end
  error('button not found '..which..' '..table.concat(out,'|'))
end
local function request_mouse(marker,which)
  local x,y=screen_position(which)
  vim.fn.writefile({tostring(x)..' '..tostring(y)},root..'/'..marker)
end
local function check()
  attempt=attempt+1
  assert(attempt<180,'timeout '..stage..' '..vim.bo.filetype..' '..H.active.engine..' '..vim.fn.mode()..' '..vim.inspect(vim.fn.getmousepos())..' '..vim.fn.execute('messages'))
  if stage=='first' then
    submit('原始问题-Q1')
    stage='preview'
  elseif stage=='preview' and not original.busy and original.id then
    submit('/gemini 帮我review')
    stage='cancel-button'
  elseif stage=='cancel-button' and vim.bo.filetype=='moonpreview' then
    request_mouse('click-cancel','取')
    stage='cancelled'
  elseif stage=='cancelled' and vim.bo.filetype~='moonpreview' then
    assert(H.active.main==original and H.active.key==key and not original.busy)
    assert(a.nvim_buf_get_lines(original.input,0,1,false)[1]=='/gemini 帮我review')
    submit('/gemini 帮我review')
    stage='confirm-button'
  elseif stage=='confirm-button' and vim.bo.filetype=='moonpreview' then
    request_mouse('click-confirm','给')
    stage='sent'
  elseif stage=='sent' and H.active.engine=='agy' and not H.active.main.busy then
    local feed=table.concat(a.nvim_buf_get_lines(H.active.main.buf,0,-1,false),'\n')
    if feed:find('GEMINI_REVIEW',1,true) then
      assert(H.active.key==key and feed:find('CODEX_STARTED',1,true),feed)
      vim.fn.writefile({'PASS mouse'},root..'/mouse-result')
      return vim.cmd('qa!')
    end
  end
  return true
end
local function step()
  local ok,again=xpcall(check,debug.traceback)
  if not ok then vim.fn.writefile(vim.split(again,'\n'),root..'/mouse-result');vim.cmd('cq');return end
  if again then vim.defer_fn(step,45) end
end
vim.defer_fn(step,250)
