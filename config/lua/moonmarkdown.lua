-- Reading mode decorates the source. Keep message text, row numbers, yanks
-- and selection-based follow-ups independent of the display preference.
local a,fn,uv=vim.api,vim.fn,vim.uv
local tables=require('moonmdtable')
local M={ns=a.nvim_create_namespace('MoonMarkdown')}
local dir=fn.stdpath('state')
local path=dir..'/markdown'

function M.setup()
  local st=uv.fs_lstat(path)
  local ok,lines=false
  if st and st.type=='file' and st.size<=8 then ok,lines=pcall(fn.readfile,path,'',1) end
  vim.g.moon_md=not (ok and lines[1]=='raw')
end
function M.enabled() return vim.g.moon_md~=false end
local function save(on)
  fn.mkdir(dir,'p',448)
  local st=uv.fs_lstat(path)
  if st and (st.type~='file' or st.uid~=uv.getuid()) then return false end
  local fd,tmp=uv.fs_mkstemp(path..'.XXXXXX')
  if not fd then return false end
  local data=on and 'on\n' or 'raw\n'
  local ok=uv.fs_write(fd,data,0)==#data
  uv.fs_close(fd)
  if ok and uv.fs_rename(tmp,path) then return true end
  uv.fs_unlink(tmp)
  return false
end
function M.switch(args)
  args=vim.trim(args):lower()
  local on=({on=true,off=false,raw=false})[args]
  if args=='' then on=not M.enabled() end
  if on==nil then
    vim.notify('用 /md 切换，或输入 /md on、/md raw。已保留草稿。')
    return false
  end
  local ok,saved=pcall(save,on)
  vim.g.moon_md=on
  local note=on and 'Markdown 阅读模式' or 'Markdown 原文模式'
  if not (ok and saved) then note=note..'（无法保存，仅本次生效）' end
  vim.notify(note)
  return true
end
function M.window(win)
  local wo=vim.wo[win][0]
  local level=M.enabled() and 2 or 0
  if wo.conceallevel~=level then wo.conceallevel=level end
  if wo.concealcursor~='ncv' then wo.concealcursor='ncv' end
end

-- Neovim's default queries can conceal entire fence lines or parts of a
-- user prompt. Keep syntax injection, but leave conceal to the reply renderer.
function M.highlight(buf)
  local parser=vim.treesitter.get_parser(buf,'markdown')
  if not parser then return end
  vim.treesitter.highlighter.new(parser,{queries={
    markdown=[[
      (atx_heading) @markup.heading
      (fenced_code_block_delimiter) @markup.raw.block
      (info_string) @label
    ]],
    markdown_inline=[[
      (code_span) @markup.raw
      (strong_emphasis) @markup.strong
      (emphasis) @markup.italic
      (link_text) @markup.link.label
      (link_destination) @markup.link.url
    ]],
  }})
end

-- All offsets below are zero-based UTF-8 byte offsets in the original
-- response. The chat feed adds two spaces at the start of each source line.
local function mark(buf,row,first,stop,group,conceal)
  if first>=stop then return end
  a.nvim_buf_set_extmark(buf,M.ns,row,2+first,{
    end_col=2+stop,hl_group=group,conceal=conceal,priority=160})
end
local function replace(buf,row,first,stop,text,group)
  a.nvim_buf_set_extmark(buf,M.ns,row,2+first,{
    end_col=2+stop,conceal='',virt_text={{text,group}},virt_text_pos='inline',priority=165})
end
local styles={code_span='MoonMdCode',strong_emphasis='MoonMdBold',emphasis='MoonMdItalic',
  strikethrough='MoonMdStrike',link_text='MoonMdLink'}
local function decorate(buf,row,node,depth)
  if depth>24 then return end
  local kind=node:type()
  local _,first,_,stop=node:range()
  if kind=='emphasis_delimiter' or kind=='code_span_delimiter' then
    mark(buf,row,first,stop,nil,'')
    return
  elseif kind=='inline_link' then
    local label=node:named_child(0)
    if not label or label:type()~='link_text' then return end
    local _,left,_,right=label:range()
    mark(buf,row,first,left,nil,'')
    decorate(buf,row,label,depth+1)
    replace(buf,row,right,stop,' ↗','MoonMdLink')
    return
  elseif styles[kind] then
    mark(buf,row,first,stop,styles[kind])
  end
  for child in node:iter_children() do
    if child:named() then decorate(buf,row,child,depth+1) end
  end
end
local inline_available
local function inline(buf,row,text)
  if not text:find('[%[*_`~]') then return end
  if inline_available==nil then
    local ok,loaded=pcall(vim.treesitter.language.add,'markdown_inline')
    inline_available=ok and not not loaded
  end
  if not inline_available then return end
  -- A partial delimiter in a streamed line must not swallow later messages.
  local parser=vim.treesitter.get_string_parser(text,'markdown_inline')
  local trees=parser:parse()
  if trees and trees[1] then decorate(buf,row,trees[1]:root(),0) end
end

local function prose(buf,row,text,width)
  local space,hash=text:match('^( ? ? ?)(#+)%s+')
  local first=#text:match('^ *')
  local task=text:match('^ *[-*+] +%[([ xX])%] +')
  if hash and #hash<=6 then
    local group=#hash==1 and 'MoonMdTitle' or 'MoonMdHeading'
    replace(buf,row,#space,#space+#hash,({'▌','▍','▎','▏','▏','▏'})[#hash],group)
    mark(buf,row,#space+#hash,#text,group)
  elseif text:match('^ ? ? ?>') then
    replace(buf,row,first,first+1,'┃','MoonSky')
    mark(buf,row,first+1,#text,'MoonTip')
  elseif task then
    local stop=text:find(']',1,true)
    replace(buf,row,first,stop,task==' ' and '☐' or '☑',task==' ' and 'MoonSub' or 'MoonReady')
  elseif text:match('^ *[-*+] +') then
    replace(buf,row,first,first+1,'•','MoonAssistant')
  elseif text:match('^ ? ? ?%-%-%-+ *$') or text:match('^ ? ? ?%*%*%*+ *$') or text:match('^ ? ? ?___+ *$') then
    replace(buf,row,0,#text,('─'):rep(math.min(72,math.max(1,width-5))),'MoonMdTableBorder')
    return
  end
  inline(buf,row,text)
end

function M.draw(buf,lines,base,width)
  local i,fence=1,nil
  while i<=#lines do
    local s,row=lines[i],base+i-1
    local ticks=s:match('^ ? ? ?(```+)') or s:match('^ ? ? ?(~~~+)')
    -- A run of backticks paired on the same line is an inline code span.
    if not fence and ticks and ticks:sub(1,1)=='`' and s:find('`',#s:match('^ *')+#ticks+1,true) then ticks=nil end
    if ticks or fence then
      a.nvim_buf_set_extmark(buf,M.ns,row,0,{line_hl_group='MoonMdBlock',priority=90})
      local stop=ticks and #s:match('^ *')+#ticks
      if not fence then
        fence=ticks
        replace(buf,row,0,stop,'╭─ ','MoonMdFence')
        mark(buf,row,stop,#s,'MoonMdFence')
      elseif ticks and ticks:sub(1,#fence)==fence and not s:find('%S',stop+1) then
        fence=nil
        replace(buf,row,0,#s,'╰────','MoonMdFence')
      else
        a.nvim_buf_set_extmark(buf,M.ns,row,2,{virt_text={{'│ ','MoonMdTableBorder'}},virt_text_pos='inline'})
      end
    elseif #s<=4096 and s~='' then
      local last=tables.draw(buf,M.ns,lines,i,base,width)
      if last then i=last else prose(buf,row,s,width) end
    end
    i=i+1
  end
end
return M
