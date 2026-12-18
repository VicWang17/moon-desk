-- Local, read-only excerpts for the reviewer. The caller redacts the entire
-- input first. This is never a patch for git apply or a change to the transcript.
local M={}
local gap='…'

local function sanitize(s)
  -- Git can return filenames and text in an encoding other than UTF-8.
  return (s:gsub('[\128-\255][\128-\191]*',function(x)
    local a,b=x:byte(1,2)
    if (#x==2 and a>=194 and a<=223) or
      (#x==3 and a>=224 and a<=239 and not (a==224 and b<160 or a==237 and b>=160)) or
      (#x==4 and a>=240 and a<=244 and not (a==240 and b<144 or a==244 and b>=144)) then return x end
    return '�'
  end))
end

-- Keep the diff sign, the matching identifier and the end of an oversized
-- line. All quotas below count the actual UTF-8 bytes sent in the preview.
local function shorten(s,n,pos)
  if #s<=n then return s end
  if n<3 then return '' end
  if n<20 then return gap end
  local function boundary(i)
    while i>1 and (s:byte(i) or 0)>=128 and s:byte(i)<192 do i=i-1 end
    return i
  end
  local tail=boundary(#s-math.floor(n*.15))
  local prefix=boundary(n-(#s-tail+1)-#gap+1)
  if not pos or pos<prefix-32 or pos>=tail then
    return s:sub(1,prefix-1)..gap..s:sub(tail)
  end
  local head=boundary(math.floor(n*.25)+1)
  local size=n-(head-1)-(#s-tail+1)-2*#gap
  local a=boundary(math.max(head,math.min(tail-size,pos-math.floor(size*.3))))
  local b=boundary(a+size)
  return s:sub(1,head-1)..gap..s:sub(a,b-1)..gap..s:sub(tail)
end

local function matcher(focus,terms)
  if not terms then terms=select(2,require('moontrim').focus({focus=focus})) end
  focus=focus:sub(1,6000):lower()
  local function reference(name)
    local _,last=focus:find(name,1,true)
    if last then
      local suffix=focus:sub(last+1,last+24)
      return true,tonumber(suffix:match('^[:#]l?(%d+)') or suffix:match('^%s+l(%d+)'))
    end
  end
  return function(line,path)
    local s=line:lower()
    if path and #s<=4096 then
      local name=s:gsub('^%s*[ab]/',''):gsub('%s+$','')
      local matched,target=reference(name)
      if #name>0 and matched then return 180,target end
      local leaf=name:match('^.*/([^/]+)$')
      if leaf and #leaf>2 then
        matched,target=reference(leaf)
        if matched then return 100,target end
      end
    end
    local score,at=0
    for _,term in ipairs(terms) do
      local i=s:find(term,1,true)
      if i then score=score+10;at=at or i end
    end
    return math.min(score,70),not path and at or nil
  end
end

local function parse(lines,score,selected)
  local files,blocks={},{}
  local file,h,old,new
  local function path_score(path)
    local rank,target=score(path,true)
    if rank>file.rank or (rank==file.rank and target) then file.rank,file.target=rank,target end
  end
  local function start(i,path)
    file={headers={i},rank=0}
    path_score(path)
    files[#files+1]=file
    h,old,new=nil,0,0
  end
  local function block(i,header)
    h={file=file,first=i,last=i-1,header=header,rank=header and score(lines[header]) or 0}
    blocks[#blocks+1]=h
  end
  local i=1
  while i<=#lines do
    local s=lines[i]
    local before=s:match('^%-%-%- (.+)$')
    local after=before and (lines[i+1] or ''):match('^%+%+%+ (.+)$')
    local note=selected and (s:match('^(.-) · [^%d]*L%d+.-（.+）$') or s:match('^([^+%- ].-):%d+$'))
    local a,len,b,size=s:match('^@@ %-(%d+),?(%d*) %+(%d+),?(%d*) @@')
    if note then
      start(i,note)
    elseif s:match('^diff %-%-git ') then
      start(i,s:match('^.* b/(.+)$') or s)
      file.git=true
    elseif after and (not h or (old<=0 and new<=0)) then
      -- Lines beginning with --- and +++ inside a hunk can be source text.
      if not file or not file.git or file.pair or (h and h.header) then start(i,after) end
      h=nil
      path_score(before);path_score(after)
      file.headers={i,i+1};file.pair=true
      i=i+1
    elseif len then
      if not file then start(i,'');file.headers={} end
      old,new=tonumber(len) or 1,tonumber(size) or 1
      block(i+1,i)
      h.old_end,h.new_end=tonumber(a)+old,tonumber(b)+new
    elseif selected and s:match('^批注：') and file then
      file.note=i
    elseif not h and file and (s:match('^index %x+%.%.%x+') or
        (s:match('file mode %d+$') and (lines[i+2] or ''):match('^%-%-%- '))) then
      -- The Git object pair adds no code. A following /dev/null marks creation or deletion.
    else
      if not file then start(i,'');file.headers={} end
      if not h then block(i) end
      h.last=i
      local mark=s:sub(1,1)
      local rank,pos=score(s)
      -- A path:line or path#Lline reference can identify a change even in
      -- the middle of a very large hunk with no distinctive identifiers.
      if file.target and h.header and file.target==
          (mark=='-' and h.old_end-old or h.new_end-new) then rank=rank+100 end
      if mark=='+' then new=new-1;h.add=h.add or i;h.tail=i
      elseif mark=='-' then old=old-1;h.del=i;h.tail=i
      elseif mark==' ' then old=old-1;new=new-1 end
      if rank>0 then h.match=i end
      if mark=='+' or mark=='-' then rank=rank+2 end
      if not h.best or rank>h.best or
          (rank==h.best and rank>2 and mark=='+' and lines[h.hot]:sub(1,1)=='-') then
        h.best,h.hot,h.pos=rank,i,pos
      end
      h.rank=math.max(h.rank,rank)
    end
    i=i+1
  end
  -- Cover the best hunk in each file before spending the rest on other
  -- hunks. Emit in original source order even when the question names a tail file.
  for _,b in ipairs(blocks) do
    local f=b.file
    b.related=b.rank>2
    b.rank=b.rank+f.rank
    if not f.best or f.best.rank<b.rank then f.best=b end
  end
  for _,f in ipairs(files) do if f.best then f.best.rank=f.best.rank+300 end end
  table.sort(blocks,function(a,b)
    if a.rank~=b.rank then return a.rank>b.rank end
    return a.first<b.first
  end)
  return files,blocks
end

function M.select(text,focus,opts)
  opts=opts or {}
  local limit=math.max(0,math.floor(opts.limit or (opts.wide and 48000 or opts.selected and 30000 or 12000)))
  text=sanitize(text)
  local lines=vim.split(text,'\n',{plain=true})
  if lines[#lines]=='' then table.remove(lines) end
  local score=#text>limit and matcher(focus or '',opts.words) or function() return 0 end
  local files,blocks=parse(lines,score,opts.selected)
  local stats={files=#files,shown=#files,trimmed=#text>limit,omitted=0,clipped=0}
  if not stats.trimmed then return text,stats end
  local kept,chosen={},{}
  stats.shown=0;stats.omitted=#lines
  local function summary(n,k)
    return ('[节选：省略 %d 行，截短 %d 行]'):format(n,k)
  end
  local left=limit-#summary(#lines,#lines)
  -- A disconnected run needs just one ellipsis line. Inserting a line
  -- between two runs removes one ellipsis. Charge the exact byte difference.
  local function add(n,value)
    if not n or kept[n] then return true end
    value=value or lines[n]
    local cost=#value+1+(1-(kept[n-1] and 1 or 0)-(kept[n+1] and 1 or 0))*(#gap+1)
    if cost>left then return false end
    left=left-cost
    kept[n]=value
    stats.omitted=stats.omitted-1
    if value~=lines[n] then stats.clipped=stats.clipped+1 end
    return true
  end
  local width=opts.wide and 2400 or 800
  local named=false
  for _,f in ipairs(files) do if f.rank>=100 then named=true end end
  for _,h in ipairs(blocks) do
    if left<12 then break end
    local f=h.file
    local center=h.hot or h.header
    h.brief=named and f.rank<100 and not h.related and not opts.wide and not opts.selected
    if center and (not h.brief or f.best==h) then
      local hs=h.header and shorten(lines[h.header],240)
      local annotation=f.note and shorten(lines[f.note],math.min(width*2,math.floor(limit/3)))
      local need=hs and #hs+5 or 0
      if not f.shown then
        for _,i in ipairs(f.headers) do need=need+#lines[i]+5 end
        if annotation then need=need+#annotation+5 end
      end
      -- Never show code without its path and hunk coordinates.
      if need+5+(h.hot and math.min(#lines[h.hot],24) or 0)<=left then
        if not f.shown then
          f.shown=true;stats.shown=stats.shown+1
          for _,i in ipairs(f.headers) do add(i) end
          add(f.note,annotation)
        end
        add(h.header,hs)
        if h.hot then
          add(h.hot,shorten(lines[h.hot],math.min(h.brief and 160 or width,left-5),h.pos))
          -- Other hunks can number in the thousands. Protect a replacement
          -- pair and the immediate context before allocating more headers.
          for _,i in ipairs({h.hot-1,h.hot+1}) do
            if i>=h.first and i<=h.last and #lines[i]<=240 and
                (h.related or lines[i]:match('^[+-]')) then add(i) end
          end
        end
        chosen[#chosen+1]=h
      end
    end
  end
  -- A huge unrelated file should not consume the remainder when the user
  -- mentions a path by name. Still include a sample of every changed file.
  for _,h in ipairs(chosen) do
    if left<=0 then break end
    for _,key in ipairs({'match','add','del','tail'}) do
      local i=h[key]
      if i and not kept[i] then add(i,shorten(lines[i],width)) end
    end
  end
  for _,h in ipairs(chosen) do
    if left<=0 then break end
    local anchors={h.hot,h.add,h.del,h.tail,h.match}
    for d=1,h.brief and 3 or h.last-h.first do
      local more=false
      for j=1,5 do
        local i=anchors[j]
        if i then
          if i-d>=h.first then more=true;add(i-d) end
          if i+d<=h.last then more=true;add(i+d) end
        end
      end
      if not more or left<=0 then break end
    end
  end
  local out,prev={},0
  for n=1,#lines do
    if kept[n] then
      if n>prev+1 then out[#out+1]=gap end
      out[#out+1]=kept[n];prev=n
    end
  end
  if #out==0 then return shorten(summary(#lines,0),limit),stats end
  out[#out+1]=summary(stats.omitted,stats.clipped)
  return table.concat(out,'\n'),stats
end
return M
