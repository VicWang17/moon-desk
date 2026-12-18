-- Check the actual rendered cells and the underlying, selectable Markdown.
vim.opt.rtp:prepend(vim.fn.getcwd()..'/config')
local T,a=require('moonmdtable'),vim.api
local ns=a.nvim_create_namespace('MoonTableTest')
vim.wo.conceallevel=2
vim.wo.concealcursor='ncv'
vim.wo.linebreak=true
vim.wo.breakindent=true

local lines={
  '摘要',
  '| 名字 | 结果 | N |',
  '| :--- | :---: | ---: |',
  '| **中文** |`a|b`| 10 |',
  'a\\|b|[link](https://example.org/doc)|1',
  '||   | 99 |',
  '|hi|',
  '|`x\\|y`| 好 | 8 |',
  '表后正文',
}
local src={'before'}
for _,line in ipairs(lines) do src[#src+1]='  '..line end
a.nvim_buf_set_lines(0,0,-1,false,src)
vim.bo.modifiable=false
local tick=a.nvim_buf_get_changedtick(0)
local function draw(width)
  a.nvim_buf_clear_namespace(0,ns,0,-1)
  assert(T.draw(0,ns,lines,2,1,width)==8)
  vim.cmd('redraw!')
end
local function screen(row,expected)
  local cells={}
  for col=1,60 do cells[col]=vim.fn.screenstring(row,col) end
  local got=table.concat(cells):gsub(' +$','')
  assert(got==expected,('row %d expected %q, got %q'):format(row,expected,got))
end
draw(60)
screen(2,src[2])
screen(3,'  │ 名字 │ 结果 │  N │')
screen(4,'  ├──────┼──────┼────┤')
screen(5,'  │ 中文 │ a|b  │ 10 │')
screen(6,'  │ a|b  │ link │  1 │')
screen(7,'  │      │      │ 99 │')
screen(8,'  │ hi   │      │    │')
screen(9,'  │ x|y  │  好  │  8 │')
screen(10,src[10])
vim.cmd('normal! 5GVjy')
assert(vim.fn.getreg('"')==src[5]..'\n'..src[6]..'\n')
draw(16)
screen(3,'  │名字│结果│ N│')
screen(4,'  ├────┼────┼──┤')
draw(10)
screen(3,src[3])
screen(4,src[4])
assert(a.nvim_buf_get_changedtick(0)==tick)
assert(vim.deep_equal(src,a.nvim_buf_get_lines(0,0,-1,false)))
a.nvim_buf_clear_namespace(0,ns,0,-1)
vim.cmd('redraw!')
for i,line in ipairs(src) do screen(i,line) end

for _,input in ipairs({
  {'a|b'}, {'a|b','---'}, {'a|b','-|---|---'}, {'a|b','---|:---::'},
  {'a\\|b','---|---'}, {'`a|b`','---|---'}, {'a|b','---|no'}, {'||','-|-'},
}) do
  assert(not T.draw(0,ns,input,1,0,60),vim.inspect(input))
end
assert(#a.nvim_buf_get_extmarks(0,ns,0,-1,{})==0)
print('PASS Markdown tables · CJK, alignment, inline code, links, selection and narrow windows')
