-- Moon's project references, local image drafts, and non-destructive chat highlighting.
local M,a,fn,uv = {},vim.api,vim.fn,vim.uv
local picker=require('moonpicker')
local opt={}
local temporary={}
local function root(c) return (c.session and c.session.root) or opt.root end
local function notify(s) vim.notify(s,vim.log.levels.INFO) end
local function valid(c) return c and c.input and a.nvim_buf_is_valid(c.input) end
local function refresh(c) if valid(c) and opt.refresh then opt.refresh(c) end end
local function focus(c) if valid(c) and opt.focus then opt.focus(c) end end

-- Only insert an explicit project-relative reference. Never expand file contents implicitly.
local skip={node_modules=true,target=true,dist=true,__pycache__=true,vendor=true}
local function scan(dir,done)
  local names={}
  local function visible(name)
    local leaf=vim.fs.basename(name)
    return leaf:sub(1,1)~='.' and not skip[leaf]
  end
  local next_file=vim.fs.dir(dir,{plain=true,depth=48,skip=visible})
  local function batch()
    for _=1,600 do
      local ok,path,kind=pcall(next_file)
      if not ok or not path or #names>=60000 then return done(names) end
      if kind=='file' and visible(path) and not path:find('%c') then names[#names+1]=path end
    end
    vim.defer_fn(batch,1)
  end
  batch()
end
function M.complete(c)
  if not valid(c) or a.nvim_get_current_buf()~=c.input or not c.prompt then return false end
  local row,col=unpack(a.nvim_win_get_cursor(c.prompt))
  local line=a.nvim_get_current_line()
  local left=line:sub(1,col)
  local start,query=left:match('()@"([^"]*)$')
  if not start then start,query=left:match('()@([^@%s"]*)$') end
  if not start or (start>1 and left:sub(start-1,start-1):find('[%w_.+-]')) then return false end
  local tick=a.nvim_buf_get_changedtick(c.input)
  local function fresh()
    return valid(c) and a.nvim_buf_get_changedtick(c.input)==tick and c.prompt
      and a.nvim_win_is_valid(c.prompt) and a.nvim_win_get_buf(c.prompt)==c.input
  end
  scan(root(c),function(files)
    if not fresh() or a.nvim_get_current_win()~=c.prompt
      or not vim.deep_equal({row,col},a.nvim_win_get_cursor(c.prompt)) then return end
    if query~='' then files=fn.matchfuzzy(files,query,{limit=80}) end
    if #files==0 then return notify('没有匹配的项目文件。') end
    local items={}
    for i=1,math.min(#files,80) do
      local path=files[i]
      items[i]={label=vim.fs.basename(path),note=vim.fs.dirname(path),path=path}
    end
    picker.open({title='@  引用文件  '..query,items=items,width=76,
      footer='↵ 插入路径    Esc 取消',cancel=function() focus(c) end,select=function(item)
        if not fresh() then return notify('草稿已变化，请重新选择文件。') end
        local path=item.path
        if path:find('[%s"@]') then path='"'..path:gsub('(["\\])','\\%1')..'"' end
        local replacement='@'..path..' '
        a.nvim_buf_set_text(c.input,row-1,start-1,row-1,col,{replacement})
        focus(c)
        vim.schedule(function()
          if valid(c) and c.prompt and a.nvim_get_current_win()==c.prompt then
            a.nvim_win_set_cursor(c.prompt,{row,start-1+#replacement})
          end
        end)
      end})
  end)
  return true
end

-- Use macOS Pasteboard only on an explicit paste request. Binary data stays in
-- a private local file until a provider is asked to handle the sent message.
local capture=[[
ObjC.import('AppKit')
function run(args) {
  const pb=$.NSPasteboard.generalPasteboard
  let png=pb.dataForType($.NSPasteboardTypePNG)
  if (png.isNil()) {
    const tiff=pb.dataForType($.NSPasteboardTypeTIFF)
    if (tiff.isNil()) return 'empty'
    const bitmap=$.NSBitmapImageRep.imageRepWithData(tiff)
    if (bitmap.isNil()) return 'failed'
    png=bitmap.representationUsingTypeProperties(4,$.NSDictionary.dictionary)
  }
  return !png.isNil() && png.writeToFileAtomically(args[0],true) ? 'ok' : 'failed'
}
]]
local function image(path)
  local st=uv.fs_stat(path)
  if not st or st.type~='file' then return nil,'请选择存在的图片文件。' end
  local f=io.open(path,'rb')
  if not f then return nil,'无法读取图片。' end
  local sig=f:read(12) or '';f:close()
  if not (sig:sub(1,8)=='\137PNG\r\n\26\n' or sig:sub(1,3)=='\255\216\255'
    or sig:match('^GIF8[79]a') or sig:match('^RIFF....WEBP')) then
    return nil,'请使用 PNG、JPEG、GIF 或 WebP 图片。'
  end
  return st.size
end
local function forget(path)
  if temporary[path] and temporary[path]~='submitted' then
    uv.fs_unlink(path)
    temporary[path]=nil
  end
end
local function add(c,path)
  local n,err=image(path)
  if not n or not valid(c) then forget(path);if err then notify(err) end;return end
  c.moon_images=c.moon_images or {}
  if vim.tbl_contains(c.moon_images,path) then return notify('这张图片已添加。') end
  table.insert(c.moon_images,path)
  refresh(c)
  notify('已添加 '..fn.fnamemodify(path,':t')..'  ·  /attachments 查看或移除')
end
local function paste_text()
  -- Never feed clipboard bytes as keystrokes or Ex commands.
  local data=fn.getreg('+')
  if data~='' then vim.paste(data:gsub('\r\n','\n'),-1) end
end
local function clipboard(c,allow_text)
  if c.moon_capture then return notify('正在导入图片…') end
  local path=fn.tempname()..'.png'
  temporary[path]=true
  c.moon_capture=path; refresh(c)
  local tick=a.nvim_buf_get_changedtick(c.input)
  vim.system({'/usr/bin/osascript','-l','JavaScript','-e',capture,path},
    {text=true,timeout=12000},vim.schedule_wrap(function(r)
      if not valid(c) or c.moon_capture~=path then forget(path);return end
      c.moon_capture=nil
      if r.code==0 and vim.trim(r.stdout or '')=='ok' then
        uv.fs_chmod(path,384)
        add(c,path)
        return
      end
      refresh(c);forget(path)
      if r.code~=0 or vim.trim(r.stdout or '')~='empty' then
        return notify('剪贴板读取失败，可用 /image 图片路径 添加。')
      end
      if not allow_text then return notify('剪贴板没有图片，可用 /image 图片路径 添加。') end
      if a.nvim_get_current_buf()~=c.input or tick~=a.nvim_buf_get_changedtick(c.input) then
        return notify('草稿或焦点已变化，请重新粘贴。')
      end
      paste_text()
    end))
end
function M.attach(c,args)
  local path=vim.trim(args or '')
  if path=='' then return clipboard(c,false) end
  path=path:match('^"(.*)"$') or path:match("^'(.*)'$") or path:gsub('\\ ',' ')
  if path:sub(1,2)=='~/' then path=vim.fs.joinpath(uv.os_homedir(),path:sub(3))
  elseif path:sub(1,1)~='/' then path=vim.fs.joinpath(root(c),path) end
  add(c,uv.fs_realpath(path) or path)
end
function M.label(c)
  if c.moon_capture then return '导入中' end
  local n=#(c.moon_images or {})
  return n>0 and ('图片 '..n) or nil
end
function M.prepare(c,q)
  if c.moon_capture then return nil,nil,'图片正在导入，请稍候再发送。' end
  local paths=vim.list_slice(c.moon_images or {})
  for _,p in ipairs(paths) do
    local sz,err=image(p)
    if not sz then return nil,nil,err..'  /attachments 可移除。' end
  end
  for _,p in ipairs(paths) do if temporary[p] then temporary[p]='submitted' end end
  return q,paths,nil
end
function M.clear(c)
  c.moon_capture=nil
  for _,p in ipairs(c.moon_images or {}) do forget(p) end
  c.moon_images={}
  refresh(c)
end
function M.manage(c)
  local items={}
  for i,path in ipairs(c.moon_images or {}) do
    local size=image(path)
    items[i]={label=fn.fnamemodify(path,':t'),note=size and string.format('%.1f KB',size/1024) or '无法读取',path=path}
  end
  if #items==0 then return notify('暂无附件。按 Ctrl V 粘贴图片或输入 /image 路径。') end
  items[#items+1]={label='清空此栏附件',note='仅移除引用'}
  local function done() focus(c) end
  picker.open({title='图片附件',width=64,items=items,cancel=done,select=function(item)
    if not item.path then M.clear(c);return done() end
    picker.open({title=item.label,width=64,items={{label='快速预览',mode='show'},{label='从草稿移除',mode='remove'}},
      cancel=done,back=function() M.manage(c) end,select=function(action)
        if action.mode=='show' then
          vim.system({'/usr/bin/qlmanage','-p',item.path},{stdout=false,stderr=false},function() end)
        else
          for i,p in ipairs(c.moon_images or {}) do
            if p==item.path then table.remove(c.moon_images,i);forget(p);break end
          end
          refresh(c)
        end
        done()
      end})
  end})
end

-- Keep all Markdown source bytes selectable. Bundled Tree-sitter automatically
-- injects parsers into fenced snippets. Color unsupported snippet languages too.
local ns=a.nvim_create_namespace('MoonMarkdownFallback')
local waiting={}
local langs={js='javascript',ts='typescript',py='python',sh='bash',rs='rust'}
local keywords={}
for word in ('async await break case catch class const continue def else enum except export false False finally fn for from func function if import in interface let module new nil None null of package pub raise return struct switch this throw true True try type var while with yield'):gmatch('%S+') do
  keywords[word]=true
end
local function fallback(buf)
  a.nvim_buf_clear_namespace(buf,ns,0,-1)
  local fence,plain=nil,false
  local support={}
  local lines=a.nvim_buf_get_lines(buf,0,-1,false)
  for i,line in ipairs(lines) do
    local start,lang=line:match('^%s*([~'..string.char(96)..']+)%s*([%w_+%-]*)')
    if start and #start>=3 then
      if not fence then
        fence=start
        lang=langs[lang] or lang
        if support[lang]==nil then
          support[lang]=lang~='' and lang:match('^%w+$')~=nil and #a.nvim_get_runtime_file('parser/'..lang..'.*',false)>0
        end
        plain=not support[lang]
      elseif #start>=#fence and start:sub(1,1)==fence:sub(1,1) and lang=='' then fence=nil end
    elseif fence and plain and #line<3000 then
      local function mark(left,right,group)
        a.nvim_buf_set_extmark(buf,ns,i-1,left-1,{end_col=right,hl_group=group,priority=118})
      end
      local j=1
      while j<=#line do
        local l,r=line:find('[%w_#/"\']',j)
        if not l then break end
        local char=line:sub(l,l)
        if char=='#' or line:sub(l,l+1)=='//' then mark(l,#line,'Comment');break
        elseif char=='"' or char=="'" then
          r=line:find(char,l+1,true) or #line
          mark(l,r,'String')
        elseif char~='/' then
          r=line:find('[^%w_]',l)
          r=r and r-1 or #line
          local word=line:sub(l,r)
          if keywords[word] then mark(l,r,'Statement')
          elseif word:find('^%d') then mark(l,r,'Number')
          elseif line:sub(r+1,r+1)=='(' then mark(l,r,'Function') end
        end
        j=r+1
      end
    end
  end
end
function M.highlight(buf)
  if not buf or not a.nvim_buf_is_valid(buf) then return end
  if not vim.b[buf].moon_markdown then
    vim.b[buf].moon_markdown=true
    pcall(vim.treesitter.start,buf,'markdown')
  end
  if waiting[buf] then return end
  waiting[buf]=true
  vim.defer_fn(function()
    waiting[buf]=nil
    if a.nvim_buf_is_loaded(buf) then fallback(buf) end
  end,170)
end

function M.setup(opts)
  opt=opts
  local function paste()
    local c=opts.current()
    if valid(c) and c.input==a.nvim_get_current_buf() then clipboard(c,true)
    elseif vim.bo.modifiable then paste_text() end
  end
  vim.keymap.set({'n','x','i'},'<F12>',paste,{silent=true})
  vim.keymap.set('i','<C-v>',function()
    local c=opts.current()
    if not valid(c) or c.input~=a.nvim_get_current_buf() then return '<C-v>' end
    vim.schedule(function() if valid(c) and c.input==a.nvim_get_current_buf() then clipboard(c,true) end end)
    return ''
  end,{expr=true,silent=true})
  a.nvim_create_autocmd('VimLeavePre',{callback=function()
    for path in pairs(temporary) do uv.fs_unlink(path) end
  end})
  for g,style in pairs({
    ['@markup.heading.markdown']={fg='#f8c57e',bold=true},
    ['@markup.strong.markdown_inline']={fg='#f4d3a8',bold=true},
    ['@markup.raw.markdown_inline']={fg='#a8dbc6',bg='#333046'},
    ['@markup.raw.block.markdown']={fg='#c6bdd9'},
    ['@markup.link.label.markdown_inline']={fg='#9ccfd8',underline=true},
    ['@markup.italic.markdown_inline']={fg='#c7a7ee',italic=true},
  }) do a.nvim_set_hl(0,g,style) end
  for i=1,6 do
    a.nvim_set_hl(0,'@markup.heading.'..i..'.markdown',{fg=i==1 and '#f8c57e' or '#c7a7ee',bold=true})
  end
end
return M
