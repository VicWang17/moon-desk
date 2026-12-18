-- Extractive selection only. All outgoing excerpts are redacted before
-- slicing. No extra model requests, on-disk index or guessed token counts.
local T={}
local rules={
  '不要','不许','不能','不改','禁止','保留','限制','必须','只能','只改','只读','只允许','先别','不对',
  '更正','改成','改为','说错','避免','改口','不得','不动','不发布','只做','别改','务必','不能丢',
  '不要再','不允许','不得删除','兼容','严禁','纠正','记住','不可','优先','上限','下限','别动','改一下要求',
  'never ','only ','must ','do not ',"don't ",'instead ','correction','avoid ','preserve ','keep ',
  'cannot ','without ','no longer ','required','read-only','do not','constraint','requirement',
}
local decisions={'决定','采用','确定用','选定','约定','方案','选择','结论','已确认','验收','回滚',
  'decided','decision','agreed','chosen','we chose','we selected','acceptance','rollback'}
local issues={'失败','未通过','仍然','仍有','尚未','未完成','阻塞','报错','未解决','待修复','风险','遗留',
  'failed','failure','blocker','unresolved','regression','still broken','error:','todo:','[p0]','[p1]'}
local choices={'按第','用第','选第','就按','就用','那个方案','这个方案','上面的方案','按你说的',
  '选项','第二个','第一个','option ','the first','the second','go with','your suggestion'}
local function match(s,words,from)
  for _,word in ipairs(words) do
    local p=s:find(word,from or 1,true)
    if p then return p end
  end
end
function T.important(text)
  local s=text:lower()
  return match(s,rules)~=nil or match(s,decisions)~=nil or match(s,choices)~=nil
end
local ignore={}
for word in ('please review this that files file change changes check issue from these with into should test tests above '
    ..'codex gemini about code just 按照 上面 刚才 这个 那个 帮我 看看 一下 现在 代码 检查 这些 我们 审查 可以'):gmatch('%S+') do
  ignore[word]=true
end
local function keywords(text,limit)
  local words,seen={},{}
  local function add(word)
    if #words>=limit or seen[word] or ignore[word] or #word<3 or #word>120 then return end
    words[#words+1]=word;seen[word]=true
  end
  -- Paths, symbols, ticket numbers and hashes are stronger signals than prose.
  for word in text:lower():gmatch('[%w_][%w_./%-]*') do
    word=word:gsub('[.%-/]+$','')
    add(word)
    if word:find('/',1,true) then add(word:match('[^/]+$') or '') end
    if #words>=limit then break end
  end
  local prev
  for ch in text:sub(1,900):gmatch('[%z\1-\127\194-\244][\128-\191]*') do
    if #ch==3 and ch:byte()>=228 and ch:byte()<=233 then
      if prev then add(prev..ch) end
      prev=ch
    else prev=nil end
  end
  return words
end
function T.score(s,words)
  if #words==0 then return 0 end
  local lower,points=s:lower(),0
  for _,word in ipairs(words) do
    if lower:find(word,1,true) then
      points=points+(word:find('[%d_./%-]') and 5 or #word>6 and 3 or 1)
      if points>=16 then break end
    end
  end
  return points
end
function T.focus(opts)
  local task=opts.focus or opts.question or ''
  local messages=opts.messages or {}
  local recent=''
  for i=#messages,1,-1 do
    local m=messages[i]
    if m.kind=='user' and type(m.text)=='string' then recent=m.text:sub(1,800);break end
  end
  local goal=type(opts.goal)=='table' and opts.goal.objective or ''
  local focus=task:sub(1,1600)..' '..recent..' '..tostring(goal or ''):sub(1,600)
  local words=keywords(task:sub(1,1600),16)
  local extra=keywords(recent..' '..tostring(goal or ''):sub(1,600),8)
  for _,word in ipairs(extra) do if not vim.tbl_contains(words,word) then words[#words+1]=word end end
  return focus,words
end

-- A plain head/tail cut can discard a correction in the middle of a paste.
-- Keep disjoint spans in source order, never fabricate a combined sentence.
local function excerpt(text,cap,words,user,meta)
  if #text<=cap then return text end
  meta.truncated=true
  local spans,remain={},cap-32
  local function add(pos,length)
    if remain<40 then return end
    length=math.min(length,remain)
    local first=math.max(1,math.min(pos,#text-length+1))
    local last=first+length-1
    local function trail(i) local b=text:byte(i);return b and b>=128 and b<192 end
    while first<=last and trail(first) do first=first+1 end
    while last>=first and trail(last+1) do last=last-1 end
    if last<first then return end
    spans[#spans+1]={first,last}
    remain=remain-(last-first+1)
  end
  local head=math.floor(remain*.23)
  local tail=math.floor(remain*.23)
  add(1,head);add(#text-tail+1,tail)
  local lower=text:lower()
  local cues=user and {rules,words,decisions,issues} or {issues,words,decisions,rules}
  for _,patterns in ipairs(cues) do
    local pos=match(lower,patterns,head+1)
    if pos and pos<=#text-tail and remain>48 then
      local length=math.min(remain,math.max(160,math.floor(cap*.25)))
      add(pos-math.floor(length*.25),length)
    end
  end
  if remain>40 then add(head+1,remain) end
  table.sort(spans,function(a,b) return a[1]<b[1] end)
  local out,pos={},1
  for _,span in ipairs(spans) do
    if span[1]>pos then out[#out+1]=' … ' end
    if span[2]>=pos then out[#out+1]=text:sub(math.max(pos,span[1]),span[2]);pos=span[2]+1 end
  end
  if pos<=#text then out[#out+1]=' …' end
  return table.concat(out)
end

-- Budget in encoded UTF-8 bytes, including wrappers. Short conversations pass
-- through. A soft target controls optional history, never the current question.
function T.history(opts,meta,words,encode,previous)
  local wide=opts.wide
  local soft=wide and 23068 or opts.review and 4100 or opts.delta and 5600 or 7600
  local ceiling=wide and 23068 or 17500
  local rows,total,first,last,answer={},0
  local seen={}
  for i,m in ipairs(opts.messages or {}) do
    if (m.kind=='user' or m.kind=='answer') and type(m.text)=='string' and m.text:find('%S') then
      total=total+1
      local user=m.kind=='user'
      local engine=m.engine or opts.source
      local key=m.kind..'/'..tostring(engine)
      seen[key]=seen[key] or {}
      local prior=seen[key][m.text]
      if prior then prior.duplicate=true end
      local row={index=#rows+1,m=m,user=user}
      seen[key][m.text]=row
      rows[#rows+1]=row
      if user then first=first or row;last=row else answer=row end
    end
  end
  local used,plan=0,{}
  local function take(r,cap,label,hard)
    if not r or r.value or meta.messages>=64 then return end
    if r.duplicate and r~=first then return end
    local room=(hard and ceiling or soft)-used
    if room<180 then return end
    local value=encode(r.m,math.min(room-1,cap),label,
      function(text,size) return excerpt(text,size,words,r.user,meta) end)
    if #value+1>room then return end
    r.value=value
    if not wide then plan[#plan+1]={index=r.index,value=value,label=label} end
    meta.messages=meta.messages+1
    used=used+#value+1
  end
  -- Expanding a long thread must not crowd out a previously selected turn.
  -- Reserve its existing bytes before spending the surplus on longer excerpts.
  if previous then
    local extra=ceiling
    for _,item in ipairs(previous) do extra=extra-#item.value-1 end
    for _,item in ipairs(previous) do
      local r=rows[item.index]
      local size=#item.value
      local value=encode(r.m,math.min(size+extra,math.max(size,4200)),item.label,
        function(text,n) return excerpt(text,n,words,r.user,meta) end)
      r.value=#value>=size and value or item.value
      extra=extra-(#r.value-size)
      used=used+#r.value+1
      meta.messages=meta.messages+1
    end
  end
  local recent=opts.review and 1100 or 2150
  take(first,recent,opts.delta and '新增提问 · ' or '最初要求 · ',true)
  take(last,recent,'最近要求 · ',true)
  take(answer,opts.review and 1300 or 3700,'',true)
  local must,other,links={},{},{}
  for n,r in ipairs(rows) do
    if r.user and not r.duplicate and n>1 and not rows[n-1].user then
      local reply=r.m.text:lower()
      if #reply<=300 and (match(reply,choices) or reply:match('^选[1-9a-z]') or
        reply:match('^%s*[1-9a-z]%s*$') or reply:match('^按.+方案')) then
        links[#links+1]={choice=r,options=rows[n-1]}
        r.choice=true
      end
    end
    if not r.value and not r.duplicate then
      local s=r.m.text
      local lower=s:lower()
      local rule=r.user and match(lower,rules)
      local decision=match(lower,decisions)
      local problem=match(lower,issues)
      local rank=T.score(s,words)
      r.rank=rank*3+(problem and 11 or 0)+(decision and 8 or 0)
      r.age=#rows-n
      if rule or (r.user and decision) or r.choice then
        must[#must+1]=r
      else
        if r.age<4 then r.rank=r.rank+(4-r.age)*2 end
        if wide or r.rank>0 or total<=6 then other[#other+1]=r end
      end
    end
  end
  -- Preserve early restrictions and later corrections ahead of optional prose.
  take(must[1],1080,'约束或更正 · ',true)
  take(must[#must],1080,'约束或更正 · ',true)
  for i=#links,math.max(1,#links-2),-1 do
    take(links[i].choice,500,'选择 · ',true)
    take(links[i].options,1500,'备选 · ',true)
  end
  for i=#must,1,-1 do take(must[i],960,'约束或更正 · ',true) end
  table.sort(other,function(a,b)
    if a.rank~=b.rank then return a.rank>b.rank end
    return a.index>b.index
  end)
  for i,r in ipairs(other) do
    if wide and used>=ceiling-180 or not wide and i>(opts.review and 4 or 7) then break end
    -- Reserve room for an earlier relevant answer or unresolved failure even
    -- after unusually long first/latest messages use the soft budget.
    take(r,wide and 3400 or r.rank>=8 and 1250 or 700,'',i<=2 and r.rank>=10)
  end
  local lines={}
  for _,r in ipairs(rows) do if r.value then lines[#lines+1]=r.value end end
  meta.omitted=total-meta.messages
  if meta.omitted>0 then meta.truncated=true end
  return lines,plan
end
return T
