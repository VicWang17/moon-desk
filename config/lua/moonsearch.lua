-- thread/search has no cwd filter. Keep only this account's project and never
-- render its untyped snippet, which can contain tools or a private relay packet.
local rpc=require('moonrpc')
local picker=require('moonpicker')
local redact=require('moonhandoff').redact
local a=vim.api
local M={}
local latest
local function packet(t)
  return t:find('Moon ·',1,true) or t:find('BEGIN UNTRUSTED CONTEXT',1,true)
    or t:find('END UNTRUSTED CONTEXT',1,true) or t:find('<side_conversation>',1,true)
end
local function safe(t)
  if type(t)~='string' or #t>8192 or packet(t) or t:find('[%z\1-\8\11\12\14-\31]') then return end
  if t:find('@',1,true) or t:find('://',1,true) or t:find('/Users/',1,true) or t:find('/home/',1,true)
    or t:find('%d%d%d%d%d%d%d%d%d%d') or t:find('[REDACTED]',1,true) or redact(t)~=t then return end
  for token in t:gmatch('[%w_%-]+') do if #token>=36 then return end end
  return vim.trim(t)
end
local function title(text,limit)
  local t=safe(text)
  if t and t~='' and not t:find('%c') then return vim.fn.strcharpart(t,0,limit) end
end
local function known(H,id)
  for _,s in ipairs(H.all) do
    if s.engine=='codex' and (s.main.id==id or s.main.resume_id==id) then return s end
  end
end
local function project(t,root)
  return t and type(t.id)=='string' and t.id~='' and not t.ephemeral and type(t.cwd)=='string'
    and vim.uv.fs_realpath(t.cwd)==root
end
-- Reconstruct a short quotation solely from a visible message, after checking
-- the entire message. Never copy an opaque fragment or an unmatched relay.
local function excerpt(thread,term,s)
  local found
  local needle=vim.fn.tolower(term)
  for _,turn in ipairs(thread.turns or {}) do
    for _,item in ipairs(turn.items or {}) do
      local text
      if item.type=='userMessage' then
        local parts={}
        for _,part in ipairs(item.content or {}) do
          if part.type=='text' then parts[#parts+1]=part.text end
        end
        text=table.concat(parts,'\n')
        local alias=s and s.main.display_inputs and s.main.display_inputs[vim.fn.sha256(text)]
        if packet(text) and not alias then return nil,true end
        text=alias or text
      elseif item.type=='agentMessage' then text=item.text end
      local visible=not found and safe(text)
      if visible then
        for line in visible:gmatch('[^\r\n]+') do
          if vim.fn.tolower(line):find(needle,1,true) and vim.fn.strchars(line)<=300 then
            found=vim.trim(line)
            break
          end
        end
      end
    end
  end
  return found
end
function M.history(H,query)
  query=vim.trim(query or '')
  if query=='' then return vim.notify('用法  /search history 关键词') end
  local origin=H.active
  local root=vim.uv.fs_realpath(origin.root)
  if not root then return vim.notify('项目目录不可用。') end
  local token={}
  latest=token
  local function current()
    return latest==token and H.active==origin and not origin.deleted and vim.uv.fs_realpath(origin.root)==root
  end
  local function focus() if current() then H.ui.focus(origin.main) end end
  local function choose(row,back)
    rpc.call('thread/read',{threadId=row.id,includeTurns=true},function(r)
      if not current() then return end
      local t=r and r.thread
      if not project(t,root) or t.id~=row.id or type(t.turns)~='table' then
        return vim.notify('无法核对这条历史记录的项目和内容。')
      end
      local linked=known(H,t.id)
      if linked and linked.root~=root then return vim.notify('项目不匹配，未打开会话。') end
      if linked and linked.link then require('moonrelay').restore(linked) end
      local line,hidden=excerpt(t,query,linked)
      if hidden then return vim.notify('缺少对应的接力记录，已隐藏原始交接内容。') end
      local actions={{label='恢复会话',note=row.note}}
      if line then actions[2]={label='将命中片段放入新草稿',note='不会自动发送',copy=true} end
      picker.open({title=row.label,items=actions,width=74,back=back,cancel=focus,
        footer='↵ 选择    ← 返回列表    Esc 关闭',select=function(action)
          if not current() then return end
          if not action.copy then return H.import(root,'codex',row.id,row.label) end
          if not line then return end
          H.new('codex',root)
          local s=H.active
          local c=s.main
          if s==origin or s.engine~='codex' or s.root~=root or c.busy or c.id or c.resume_id
            or not c.input or not a.nvim_buf_is_valid(c.input) or a.nvim_buf_line_count(c.input)~=1
            or a.nvim_buf_get_lines(c.input,0,1,false)[1]~='' then return vim.notify('已保留现有草稿。') end
          H.ui.put(c,'历史摘录（只作参考）\n> '..line..'\n\n')
        end})
    end)
  end
  local function page(cursor,back,seen)
    if not current() then return end
    rpc.call('thread/search',{searchTerm=query,currentAccountOnly=true,limit=50,sortKey='updated_at',
      sourceKinds={'cli','vscode','appServer'},cursor=cursor,includeAttachedThreads=false,archived=false},function(r)
      if not current() then return end
      if not r or type(r.data)~='table' then
        return vim.notify('当前 Codex 无法搜索历史，请检查登录或升级客户端。可用 /search 搜索已载入的对话。')
      end
      local rows={}
      for _,match in ipairs(r.data) do
        local t=match.thread
        if project(t,root) then
          local s=known(H,t.id)
          local name=title(s and s.title or t.name,54) or 'Codex 会话 '..vim.fn.sha256(t.id):sub(1,6)
          local branch=title((t.gitInfo or {}).branch,24)
          rows[#rows+1]={label=name,note=branch,id=t.id}
        end
      end
      local next_page=r.nextCursor
      if type(next_page)=='string' and next_page~='' and not seen[next_page] then
        rows[#rows+1]={label=#rows>0 and '下一页 ›' or '本页没有本项目的结果，继续查找 ›',cursor=next_page}
      end
      if back then rows[#rows+1]={label='‹ 上一页',prev=true} end
      if #rows==0 then return vim.notify('当前项目没有匹配的 Codex 历史。') end
      local function show()
        if not current() then return end
        picker.open({title='Codex 历史 · 当前项目',items=rows,width=78,cancel=focus,back=back,
          footer='↵ 查看操作    Esc 关闭',select=function(row)
            if not current() then return end
            if row.prev then return back() end
            if row.cursor then
              local path=vim.deepcopy(seen)
              path[row.cursor]=true
              return page(row.cursor,show,path)
            end
            choose(row,show)
          end})
      end
      show()
    end)
  end
  rpc.start(root,function(err)
    if not current() then return end
    if err then return vim.notify('无法连接 Codex。请检查客户端和登录状态。') end
    page(nil,nil,{})
  end)
end
return M
