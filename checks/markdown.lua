-- Verify the displayed cells in a real chat buffer without contacting a model.
vim.opt.rtp:prepend(vim.fn.getcwd()..'/config')
local a=vim.api
local feed=require('moonfeed')
local md=require('moonmarkdown')
assert(md.enabled())
local c={session={key='fixture',engine='codex',root='/tmp/sample'},messages={},index={},win=a.nvim_get_current_win()}
feed.init(c,{})
a.nvim_win_set_buf(c.win,c.buf)
local function add(kind,text) c.messages[#c.messages+1]={kind=kind,text=text} end
add('user','**原文** [这里](test)')
add('answer',table.concat({
  '# 计划',
  '## 安装步骤',
  '已完成 **下载**，输入 `moon` 和 [文档](https://example.org)',
  '> 试用 *侧聊*  ~~ok~~',
  '- [ ] 写测试',
  '- [x] 检查',
  '- 继续',
  '```lua',
  'print("**原文**")',
  '```',
  '| 名字 | 分数 |',
  '| :--- | ---: |',
  '| **你好** | 5 |',
  '---',
  '下划线 x_y_z 和 **未完成'
},'\n'))
feed.render(c)
vim.wait(192)
vim.cmd('redraw!')
local function screen(row)
  local cells={}
  for col=1,79 do cells[col]=vim.fn.screenstring(row,col) end
  return (table.concat(cells):gsub(' +$',''))
end

local function expect(n,text)
  local got=screen(n)
  assert(got=='  '..text,('row %d expected %q, got %q'):format(n,text,got))
end
expect(3,'**原文** [这里](test)')
expect(6,'▌ 计划')
expect(7,'▍ 安装步骤')
expect(8,'已完成 下载，输入 moon 和 文档 ↗')
expect(9,'┃ 试用 侧聊  ok')
expect(10,'☐ 写测试')
expect(11,'☑ 检查')
expect(12,'• 继续')
expect(13,'╭─ lua')
expect(14,'│ print("**原文**")')
expect(15,'╰────')
expect(16,'│ 名字 │ 分数 │')
expect(18,'│ 你好 │    5 │')
expect(20,'下划线 x_y_z 和 **未完成')

local function marks()
  return a.nvim_buf_get_extmarks(c.buf,md.ns,0,-1,{details=true})
end
local groups={}
for _,m in ipairs(marks()) do groups[m[4].hl_group or '-']=true end
for _,name in ipairs({'Bold','Italic','Strike','Code','Link','TableHead','Fence'}) do
  assert(groups['MoonMd'..name],name)
end
local source=a.nvim_buf_get_lines(c.buf,0,-1,false)
local tick=a.nvim_buf_get_changedtick(c.buf)
a.nvim_win_set_cursor(c.win,{7,2})
vim.g.moon_md=false
feed.render(c)
vim.cmd('redraw!')
assert(#marks()==0 and vim.wo.conceallevel==0)
for n,line in ipairs(source) do assert(screen(n)==line:gsub(' +$',''),line) end
vim.g.moon_md=true
feed.render(c)
assert(a.nvim_buf_get_changedtick(c.buf)==tick and a.nvim_win_get_cursor(c.win)[1]==7)
vim.cmd('redraw!')
expect(8,'已完成 下载，输入 moon 和 文档 ↗')
local first=marks()[1][1]
c.busy=true
add('answer','~~~~text\n# literal\n~~~')
feed.render(c)
add('answer','## **继续')
feed.render(c)
c.messages[4].text='## **继续**'
c.busy=false
feed.render(c)
assert(marks()[1][1]==first,'stream update redrew earlier replies')
local function styles(row)
  local seen={}
  for _,m in ipairs(marks()) do
    if m[2]+1==row then seen[m[4].hl_group or m[4].line_hl_group or '-']=true end
  end
  return seen
end
assert(styles(24).MoonMdBlock and not styles(24).MoonMdTitle)
assert(styles(25).MoonMdBlock and not styles(25).MoonMdFence)
assert(styles(28).MoonMdBold and not styles(28).MoonMdBlock,'unterminated fence escaped its reply')
c.messages[4].text='plain again'
feed.render(c)
assert(not next(styles(28)),'stale Markdown decorations')
print('PASS Markdown feed · real cells, source, cursor, incremental replies and fence boundaries')
