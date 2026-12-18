-- Source only from relay_ui.py. Never let this check touch a real model executable.
local a=vim.api
local root=assert(vim.env.RELAY_ROOT)
assert(vim.env.HOME==root..'/home' and vim.env.PATH==root..'/bin')
for _,name in ipairs({'codex','agy'}) do
  assert(vim.fn.exepath(name)==root..'/bin/'..name)
end
assert(vim.fn.executable(vim.fn.stdpath('config')..'/bin/agy')==0)
local H,D=require('moonhub'),require('moondesk')
local function buffer(b)
  return table.concat(a.nvim_buf_get_lines(b,0,-1,false),'\n')
end
local function transcript() return buffer(H.active.main.buf) end
local function draft() return buffer(H.active.main.input) end
local function prompts()
  local t={}
  for _,l in ipairs(vim.fn.readfile(root..'/wire.jsonl')) do
    local r=vim.json.decode(l)
    if r.event=='prompt' then table.insert(t,r) end
  end
  return t
end
local function wait(what,fn)
  local ok=vim.wait(3700,fn,15)
  if not ok then
    error(what..' timeout, '..vim.bo.filetype..' '..H.active.engine..' draft='..draft()..'\n'..transcript())
  end
end
local function submit(text)
  local c=H.active.main
  D.put(c,text)
  assert(draft()==text,draft())
  D.submit(c)
end
local function preview(text,count)
  submit(text)
  wait('preview',function() return vim.bo.filetype=='moonpreview' end)
  assert(#prompts()==count,'unexpected dispatch before confirmation')
  assert(buffer(0):find(text:match('^/%w+%s+(.+)$'):gsub('^%-%-new ',''),1,true),buffer(0))
end
local function done(engine,answer)
  wait(answer,function()
    return H.active.engine==engine and not H.active.main.busy and transcript():find(answer,1,true)
  end)
  assert(not H.active.main.last_error,H.active.main.last_error)
end
local function transcript_check(n)
  local terms={'原始问题-Q1','CODEX_STARTED','帮我review（编辑后）','GEMINI_REVIEW','继续追问-Q3','GEMINI_FOLLOWUP','实现方案','CODEX_RETURNED','再审-Q5','GEMINI_RETURNED'}
  local screen=transcript()
  local prev=0
  for i=1,n do
    local s=terms[i]
    local pos=screen:find(s,1,true)
    assert(pos and pos>prev,'missing/out-of-order '..s..'\n'..screen)
    assert(not screen:find(s,pos+#s,true),'duplicate or raw handoff text: '..s..'\n'..screen)
    prev=pos
  end
  if n>=4 then assert(screen:find('Codex',1,true) and screen:find('Gemini',1,true),screen) end
  for _,p in ipairs(prompts()) do
    if p.text:find('CODEX_STARTED',1,true) or p.text:find('GEMINI_FOLLOWUP',1,true) then
      assert(not screen:find(p.text,1,true),'forwarded payload visible to user')
    end
  end
end
local keyfile=root..'/session-key'
local stop_at_gemini=vim.env.RELAY_END=='agy'
local function checkpoint(key)
  H.save(H.active)
  vim.fn.writefile({key},keyfile)
  local state=vim.fn.stdpath('state')
  local record=vim.json.decode(table.concat(vim.fn.readfile(state..'/chats/'..key..'.json'),'\n'))
  assert(record.engine==H.active.engine and record.id==H.active.main.id and record.link,vim.inspect(record))
  local saved=state..'/relays/'..record.link..'.json'
  assert(bit.band(vim.uv.fs_stat(saved).mode,63)==0)
  assert(not table.concat(vim.fn.readfile(saved),'\n'):find('PREVIEW_EDIT_ONLY',1,true))
end
if vim.env.RELAY_PHASE=='send' then
  local key=H.active.key
  assert(H.active.engine=='codex')
  submit('原始问题-Q1');done('codex','CODEX_STARTED');transcript_check(2)
  local original=H.active.main.id
  local cmd='/codex 请勿发送'
  submit(cmd);vim.wait(110)
  assert(#prompts()==1 and H.active.main.id==original and draft()==cmd and vim.bo.filetype~='moonpreview','same engine must retain draft')
  -- Exercise both budgets on a disposable long thread, leaving the real transcript intact.
  local c=H.active.main
  local saved=c.messages
  c.messages=vim.list_slice(saved)
  for i=1,72 do
    table.insert(c.messages,{kind='user',text='进度查询 '..i})
    table.insert(c.messages,{kind='answer',text=('Step %d '):format(i)..string.rep('example '..i..' ',24)})
  end
  table.insert(c.messages,{kind='user',text='更正：只改 front.lua，保留离线预览。'})
  submit('/gemini 帮我review API_KEY=remove-me')
  wait('redacted preview',function() return vim.bo.filetype=='moonpreview' end)
  assert(buffer(0):find('[REDACTED]',1,true) and not buffer(0):find('remove-me',1,true))
  local b,compact=a.nvim_get_current_buf(),buffer(0)
  assert(vim.wo.winbar:find('精简',1,true) and compact:find('原始问题-Q1',1,true) and compact:find('front.lua',1,true))
  c.messages[#c.messages].text='AFTER_SNAPSHOT'
  c.messages=saved
  a.nvim_feedkeys('W','xt',false)
  wait('expanded relay',function() return vim.wo.winbar:find('展开',1,true) and #buffer(0)>#compact end)
  assert(a.nvim_get_current_buf()==b and #prompts()==1 and buffer(0):find('front.lua',1,true))
  assert(not buffer(0):find('AFTER_SNAPSHOT',1,true) and not buffer(0):find('remove-me',1,true))
  a.nvim_feedkeys('W','xt',false)
  wait('compact relay',function() return vim.wo.winbar:find('精简',1,true) and buffer(0)==compact end)
  a.nvim_buf_set_lines(0,1,1,false,{'Authorization: Bearer edit-only'})
  local edited=buffer(0)
  a.nvim_feedkeys('W','xt',false)
  assert(a.nvim_get_current_buf()==b and buffer(0)==edited and vim.wo.winbar:find('精简',1,true) and #prompts()==1)
  require('moonrelay').confirm()
  assert(vim.bo.filetype=='moonpreview' and not buffer(0):find('edit-only',1,true) and #prompts()==1)
  require('moonrelay').cancel()
  assert(draft()=='/gemini 帮我review API_KEY=remove-me')
  preview('/gemini 帮我review',1)
  require('moonrelay').cancel()
  vim.wait(110)
  assert(H.active.key==key and H.active.main.id==original and #prompts()==1 and vim.bo.filetype~='moonpreview' and draft()=='/gemini 帮我review')
  preview('/gemini 帮我review',1)
  a.nvim_buf_set_lines(0,1,1,false,{'PREVIEW_EDIT_ONLY'})
  a.nvim_buf_set_lines(0,-2,-1,false,{'帮我review（编辑后）'})
  require('moonrelay').confirm()
  done('agy','GEMINI_REVIEW')
  assert(H.active.key==key and H.active.main.last=='帮我review（编辑后）')
  transcript_check(4)
  if not stop_at_gemini then
    submit('继续追问-Q3');done('agy','GEMINI_FOLLOWUP');transcript_check(6)
    preview('/codex 实现方案',3)
    assert(buffer(0):find('新增记录') and not buffer(0):find('CODEX_STARTED'))
    require('moonrelay').confirm()
    done('codex','CODEX_RETURNED')
    assert(H.active.key==key and H.active.main.last=='实现方案' and H.active.main.id==original)
    transcript_check(8)
  end
  checkpoint(key)
else
  local key=vim.fn.readfile(keyfile)[1]
  local s
  for _,row in ipairs(H.all) do if row.key==key then s=row end end
  assert(s,'saved session missing')
  H.enter(s)
  local verify=vim.env.RELAY_PHASE=='verify'
  if stop_at_gemini then
    if verify then done('codex','CODEX_RETURNED') else done('agy','GEMINI_REVIEW') end
  else
    if verify then done('agy','GEMINI_RETURNED') else done('codex','CODEX_RETURNED') end
  end
  wait('prior segment',function() return transcript():find('CODEX_STARTED',1,true) end)
  if verify then
    assert(#prompts()==(stop_at_gemini and 3 or 5))
    if not stop_at_gemini then transcript_check(10)
    else
      transcript_check(4)
      assert(transcript():find('新对话-Q5',1,true))
    end
  else
    local count=stop_at_gemini and 2 or 4
    transcript_check(stop_at_gemini and 4 or 8)
    local cmd=stop_at_gemini and '/codex 新对话-Q5' or '/gemini 再审-Q5'
    local old_link=s.link
    local continuity=require('mooncontinuity')
    local wrong=vim.deepcopy(s.return_to)
    wrong.profile=string.rep('0',64)
    local fake={root=s.root,key=s.key,return_to=wrong}
    assert(not continuity.delta(fake,wrong.engine,{{seq=wrong.seen},{seq=wrong.seen+1}}))
    assert(not continuity.delta(s,wrong.engine,{{seq=wrong.seen},{seq=wrong.seen+2}}))
    preview(cmd,count)
    local profile=stop_at_gemini and 'CODEX_HOME' or 'XDG_CONFIG_HOME'
    local home=vim.env[profile]
    vim.env[profile]=root..'/another-profile'
    require('moonrelay').confirm()
    vim.env[profile]=home
    assert(H.active==s and #prompts()==count and draft()==cmd,'unexpected send after profile change')
    local function reject(reason)
      vim.fn.writefile({reason},root..'/fail')
      preview(cmd,count)
      assert(buffer(0):find('新增记录') and not buffer(0):find('CODEX_STARTED'))
      require('moonrelay').confirm()
      wait('rollback '..reason,function() return H.active==s and not H.busy(s) end)
      vim.fn.delete(root..'/fail')
      assert(draft()==cmd and #prompts()==count and H.active.link==old_link)
      transcript_check(stop_at_gemini and 4 or 8)
    end
    -- Neither a changed history nor a rejected turn may lose the original chat.
    reject('user')
    if stop_at_gemini then
      assert(s.return_to.account and #s.return_to.account==64)
      assert(not table.concat(vim.fn.readfile(vim.fn.stdpath('state')..'/relays/'..s.link..'.json')):find('example.invalid',1,true))
      reject('id');reject('cwd');reject('account')
    end
    reject('send')
    if stop_at_gemini then
      preview(cmd,count)
      a.nvim_feedkeys('N','xt',false)
      wait('new session shortcut',function()
        return vim.bo.filetype=='moonpreview' and buffer(0):find('CODEX_STARTED')
      end)
      assert(#prompts()==count)
      require('moonrelay').cancel()
      assert(draft()==cmd)
      preview('/codex --new 新对话-Q5',count)
      assert(not buffer(0):find('新增记录') and buffer(0):find('CODEX_STARTED'))
      require('moonrelay').confirm()
      done('codex','CODEX_RETURNED')
      transcript_check(4)
    else
      preview(cmd,count)
      assert(buffer(0):find('新增记录') and not buffer(0):find('GEMINI_FOLLOWUP'))
      require('moonrelay').confirm()
      done('agy','GEMINI_RETURNED')
      transcript_check(10)
    end
    checkpoint(key)
    assert(not vim.uv.fs_stat(vim.fn.stdpath('state')..'/relays/'..old_link..'.json'))
  end
  assert(H.active.key==key and not H.busy(H.active))
end
assert(not transcript():find('PREVIEW_EDIT_ONLY',1,true),'handoff prompt leaked on screen')
print('PASS '..vim.env.RELAY_PHASE)
