-- Headless microbenchmark for synchronous chat and sidebar rendering.
-- Synthetic text only. No CLI calls, model inference or terminal painting.
local a=vim.api
package.path=(arg[1] or 'config/lua')..'/?.lua;'..package.path
local F=require('moonfeed')
local sample=180
local function run(name,history,body,change,diff)
  local c={session={engine='codex',key='fake'..name,root='/tmp/fixture'},messages={},index={},busy=true,win=a.nvim_get_current_win(),diff=diff}
  F.init(c,{})
  a.nvim_win_set_buf(c.win,c.buf)
  local rows,changes=0,0
  a.nvim_buf_attach(c.buf,false,{on_lines=function(_,_,_,first,_,last)
    rows=rows+last-first
    changes=changes+1
  end})
  for i=1,history do
    local s=i%2==1 and 'user' or 'answer'
    local msg=s=='user' and ('第 '..i..' 次检查') or ('Run '..i..'\n'..body)
    c.messages[#c.messages+1]={kind=s,text=msg,engine='codex'}
  end
  F.render(c)
  vim.wait(240)
  local count=a.nvim_buf_line_count(c.buf)
  for i=1,20 do change(c,i);F.render(c) end
  collectgarbage('collect')
  rows,changes=0,0
  local timings={}
  for i=1,sample do
    change(c,i+20)
    local t=vim.uv.hrtime()
    F.render(c)
    timings[i]=(vim.uv.hrtime()-t)/1e6
  end
  table.sort(timings)
  print(('%s: messages %d, rendered %d rows. median %.3fms, p95 %.3fms, %.1f rows written/frame, %d rewrites'):format(name,history,count,timings[sample/2],timings[math.ceil(sample*.95)],rows/sample,changes))
  vim.wait(210)
end
local long=string.rep('分析结果：测试覆盖用户输入 /cache 等边界。\n',32)
local diff='--- a/fake.lua\n+++ b/fake.lua\n'..string.rep('-from\n+to\n',2600)
local function append(c,i) local m=c.messages[#c.messages];m.text=m.text..' 测试' end
local function replace(c,i) c.messages[#c.messages-4].text='状态 '..i end
run('small',12,'brief reply',append)
run('stream',2000,long,append)
run('patch',2000,long,append,diff)
run('earlier',2000,long,replace,diff)
run('same',2000,long,function() end,diff)

local H,R=require('moonhub'),require('moonrail')
vim.o.columns=164;vim.o.lines=43
H.tick=0; H.all={}
for i=1,250 do
  local s={time=i,title=('第 %d 条历史记录 · 检查输入和输出格式'):format(i),root='/example/project'..i%10,engine='codex',main={busy=i==1},side={},pending={}}
  H.all[i]=s
end
H.active=H.all[1]
R.show()
local count,rows=0,0
a.nvim_buf_attach(R.buf,false,{on_lines=function(_,_,_,start,_,finish)
  count=count+1;rows=rows+finish-start
end})
local times={}
for i=1,200 do
  H.tick=math.floor(i/5)
  local t=vim.uv.hrtime()
  R.render()
  times[i]=(vim.uv.hrtime()-t)/1e6
end
table.sort(times)
print(('250 chats, 200 sidebar refreshes · %.3fms median, %.3fms p95, %d writes, %d rows'):format(times[100],times[190],count,rows))
