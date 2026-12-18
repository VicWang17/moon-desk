-- Tables in the chat feed. Positions are 1-based UTF-8 byte offsets until
-- painting. Only the spaces and delimiters between cells become virtual text.
local T,a={},vim.api
local border='MoonMdTableBorder'

local function split(s)
  if not s or #s>4096 or not s:find('|',1,true) or s:find('\t',1,true) then return end
  local cells,first,p={},1,1
  local function add(last)
    local raw=s:sub(first,last-1)
    local pos=first+#raw:match('^ *')
    cells[#cells+1]={pos=pos,text=vim.trim(raw)}
  end
  -- Don't split escaped pipes or pipes inside a complete code span.
  while true do
    local k=s:find('[\\|`]',p)
    if not k then break end
    local ch=s:sub(k,k)
    if ch=='\\' then p=k+2
    elseif ch=='`' then
      local ticks=s:match('^`+',k)
      local _,close=s:find(ticks,k+#ticks,true)
      p=(close or k+#ticks-1)+1
    else
      if first~=1 or s:sub(1,k-1):find('%S') then add(k) end
      if #cells>32 then return end
      first,p=k+1,k+1
    end
  end
  if first==1 then return end
  if s:sub(first):find('%S') then add(#s+1) end
  if #cells>0 then return cells end
end

-- Measure displayed text, never byte counts. Keep the actual styled words
-- in the buffer so mouse selection and yanking still reach the source.
local function measure(buf,ns,row,cell)
  local s,visible,p=cell.text,{},1
  local function mark(start,stop,group)
    if start>=stop then return end
    a.nvim_buf_set_extmark(buf,ns,row,cell.pos+start,{
      end_col=cell.pos+stop,hl_group=group,conceal=not group and '' or nil,priority=170})
  end
  while true do
    local k=s:find('[\\`*%[_]',p)
    if not k then break end
    visible[#visible+1]=s:sub(p,k-1)
    local _,last,open,body=s:find('^(`+)(.-)%1',k)
    local group='MoonMdCode'
    if not last then
      _,last,open,body=s:find('^(%*%*)(.-)%1',k)
      if not last then _,last,open,body=s:find('^(__)(.-)%1',k) end
      group='MoonMdBold'
    end
    if not last then
      _,last,open,body=s:find('^(%[)([^%[%]]+)%]%b()',k)
      group='MoonMdLink'
    end
    if last and body~='' then
      local start=k+#open
      mark(k,start)
      mark(start,start+#body,group)
      mark(start+#body,last+1)
      -- In GFM an escaped pipe is literal even in inline code.
      visible[#visible+1]=body:gsub('()\\|',function(pos)
        mark(start+pos-1,start+pos)
        return '|'
      end)
      p=last+1
    elseif s:find('^\\%p',k) then
      mark(k,k+1)
      visible[#visible+1]=s:sub(k+1,k+1)
      p=k+2
    else
      visible[#visible+1]=s:sub(k,k)
      p=k+1
    end
  end
  visible[#visible+1]=s:sub(p)
  return vim.fn.strdisplaywidth(table.concat(visible))
end

function T.draw(buf,ns,lines,i,base,width)
  local sep=lines[i+1]
  if not sep or not sep:match('^[-: |]+$') then return end
  local head,rule=split(lines[i]),split(sep)
  if not head or not rule or #head~=#rule then return end
  local sizes,align={},{}
  for n,c in ipairs(rule) do
    if not c.text:match('^:?%-+:?$') then return end
    sizes[n]=1
    align[n]=c.text:sub(-1)==':' and (c.text:sub(1,1)==':' and 'center' or 'right') or 'left'
  end
  local rows,last={[i]=head},i+1
  while last<i+200 do
    local cells=split(lines[last+1])
    if not cells or #cells>#head then break end
    rows[last+1]=cells
    last=last+1
  end
  a.nvim_buf_set_extmark(buf,ns,base+i-1,2,{end_col=#lines[i]+2,hl_group='MoonMdTableHead',priority=140})
  for j,cells in pairs(rows) do
    for n,c in ipairs(cells) do
      c.width=measure(buf,ns,base+j-1,c)
      sizes[n]=math.max(sizes[n],c.width)
    end
  end

  -- Narrow side chats drop padding first, then let the original table
  -- wrap naturally instead of clipping, eliding or reordering cell text.
  local needed=3+#head
  for _,size in ipairs(sizes) do needed=needed+size end
  if needed>width or vim.fn.strdisplaywidth('│')~=1 then return last end
  local margin=needed+2*#head<=width and 1 or 0
  local function gap(j,first,stop,text)
    local opts={virt_text={{text,border}},virt_text_pos='inline',priority=160}
    if stop>first then opts.end_col=stop+1;opts.conceal='' end
    a.nvim_buf_set_extmark(buf,ns,base+j-1,first+1,opts)
  end
  local bars={}
  for n,size in ipairs(sizes) do bars[n]=('─'):rep(size+2*margin) end
  gap(i+1,1,#sep+1,'├'..table.concat(bars,'┼')..'┤')
  for j,cells in pairs(rows) do
    local first,padding=1,''
    for n,size in ipairs(sizes) do
      local c=cells[n]
      local extra=size-(c and c.width or 0)
      local left=align[n]=='right' and extra or align[n]=='center' and math.floor(extra/2) or 0
      padding=padding..'│'..(' '):rep(margin+left)
      if c and #c.text>0 then
        gap(j,first,c.pos,padding)
        first,padding=c.pos+#c.text,''
      end
      padding=padding..(' '):rep(margin+extra-left)
    end
    gap(j,first,#lines[j]+1,padding..'│')
  end
  return last
end
return T
