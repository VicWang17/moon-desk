-- Exercise the actual scrollback buffer with synthetic events and no backend.
vim.opt.rtp:prepend(vim.fn.getcwd()..'/config')
local a=vim.api
local feed=require('moonfeed')
local c={session={key='fixture',engine='codex',root='/tmp/sample'},messages={},index={},win=a.nvim_get_current_win()}
feed.init(c,{})
a.nvim_win_set_buf(c.win,c.buf)
local function add(kind,text)
  local m={kind=kind,text=text}
  c.messages[#c.messages+1]=m
  return m
end
local function lines()
  return a.nvim_buf_get_lines(c.buf,0,-1,false)
end
local function find(s)
  for n,x in ipairs(lines()) do if x:find(s,1,true) then return n end end
end
local function capture()
  local groups={}
  local ns=a.nvim_get_namespaces().MoonFeed
  for _,m in ipairs(a.nvim_buf_get_extmarks(c.buf,ns,0,-1,{details=true})) do
    groups[#groups+1]={m[2],m[3],m[4].end_row,m[4].end_col,m[4].hl_group}
  end
  return {lines(),groups,vim.fn.sort(vim.tbl_keys(c.actions),'n')}
end
local function compare()
  feed.render(c)
  local actual=capture()
  c.feed=nil
  feed.render(c)
  assert(vim.deep_equal(actual,capture()),'incremental render differs from full redraw')
end
local writes,start=0,nil
assert(a.nvim_buf_attach(c.buf,false,{on_lines=function(_,_,_,first)
  start=first;writes=writes+1
end}))
feed.render(c)
for i=1,1999 do add(i%2==1 and 'user' or 'answer',('msg:%d\nmore'):format(i)) end
local last=add('answer','delta')
c.busy=true
feed.render(c)
assert(not find('msg:1820') and find('msg:1821'))
local head=find('delta')
local observed=writes
feed.render(c)
assert(observed==writes,'unchanged feed rewrote the buffer')
c.compacting='auto'
feed.render(c)
assert(find('正在自动压缩上下文') and start==a.nvim_buf_line_count(c.buf)-2)
c.compacting='manual'
feed.render(c)
assert(find('正在压缩上下文') and not find('正在自动压缩上下文'))
c.compacting=nil
feed.render(c)
assert(find('正在处理') and not find('压缩上下文'))
a.nvim_win_set_cursor(c.win,{5,0})
last.text='delta + 测试\nline two'
feed.render(c)
assert(start==head-3 and find('测试') and a.nvim_win_get_cursor(c.win)[1]==5,'lost scroll position or stable prefix')
c.messages[1996].text='prior replacement'
compare()
assert(find('prior replacement'))
c.force=true
feed.render(c)
assert(a.nvim_win_get_cursor(c.win)[1]==a.nvim_buf_line_count(c.buf))

-- Visual selections must survive a streaming update until Visual mode ends.
vim.cmd('normal! V')
last.text='after selection'
feed.render(c)
assert(c.deferred and not find('after selection'))
vim.cmd('normal! V')
assert(vim.wait(900,function() return find('after selection')~=nil end,10))

c.messages={};c.busy=false
c.session.earlier={{kind='user',text='earlier'}}
c.session.relay_loading=true
add('answer','replay hidden')
compare()
assert(find('earlier') and not find('replay hidden'))
c.session.relay_loading=nil
compare()
assert(find('replay hidden'))
local first=add('tool','one')
compare()
local next_tool=add('tool','two')
compare()
c.actions[assert(find('2 项操作'))]()
assert(first.open and find('one'))
next_tool.text='edited tool\noutput line'
compare()
assert(find('output line'))
table.remove(c.messages)
compare()
assert(find('1 项操作') and not find('output line'))
add('answer','completed')
c.diff='--- a/app\n+++ b/app\n-old\n+new'
compare()
assert(find('+1  −1'))
c.diff=c.diff..'\n+another'
compare()
assert(find('+2  −1'))
local opened=false
package.loaded.moondiff={command=function(_,channel,scope) opened=channel==c and scope=='turn' end}
c.actions[assert(find('查看改动'))]()
assert(opened)
c.diff=nil
compare()
assert(not find('查看改动'))
vim.bo[c.buf].modifiable=true
a.nvim_buf_set_lines(c.buf,0,1,false,{'external edit'})
vim.bo[c.buf].modifiable=false
compare()
assert(not find('external edit'))
print('PASS feed · bounded history, incremental rows, unchanged frame, selection, tool actions, replay and diff')
