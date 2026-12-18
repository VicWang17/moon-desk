-- Moon Desk file browser. Only expanded directories are read.
local M, a, fs = {}, vim.api, vim.fs
local ns = a.nvim_create_namespace('MoonTree')
local state = a.nvim_create_namespace('MoonTreeState')
local win, buf, root, open, current
local expanded, rows, index, hidden = {}, {}, {}, false
local ignored = { ['.git']=true, node_modules=true, __pycache__=true, ['.venv']=true, target=true, dist=true }
local icons = {
  lua='', py='', js='', ts='', tsx='', jsx='', rs='', go='', rb='', html='',
  css='', md='', json='', yml='', yaml='', toml='', sh='', zsh='', swift='',
}
local function label(s) return (s:gsub('%c', ' ')) end
local function visible(name)
  return hidden or (not ignored[name] and name:sub(1,1) ~= '.')
end

function M.window()
  if win and a.nvim_win_is_valid(win) and a.nvim_win_get_buf(win) == buf then return win end
end

local function mark()
  if not M.window() then return end
  a.nvim_buf_clear_namespace(buf, state, 0, -1)
  if index[current] then
    a.nvim_buf_set_extmark(buf, state, index[current]-1, 0, { line_hl_group='MoonTreeActive' })
  end
  for _, b in ipairs(a.nvim_list_bufs()) do
    local i = index[a.nvim_buf_get_name(b)]
    if i and vim.bo[b].modified then
      a.nvim_buf_set_extmark(buf, state, i-1, 0, {virt_text={{' ● ', 'MoonTreeGold'}}, virt_text_pos='right_align'})
    end
  end
end

local function go(i)
  if i and M.window() then a.nvim_win_set_cursor(win, {i, 0}) end
end

function M.refresh()
  if not M.window() then return end
  local old = rows[a.nvim_win_get_cursor(win)[1]]
  local lines = {}
  rows, index = {}, {}
  local function visit(dir, indent)
    local entries = {}
    for name, kind in fs.dir(dir, {plain=true}) do
      if visible(name) then
        local path = fs.joinpath(dir, name)
        if kind == 'link' then kind = (vim.uv.fs_stat(path) or {}).type end
        if kind == 'directory' or kind == 'file' then
          entries[#entries+1] = {path=path, name=name, dir=kind == 'directory'}
        end
      end
    end
    table.sort(entries, function(x,y)
      if x.dir ~= y.dir then return x.dir end
      return x.name:lower() < y.name:lower()
    end)
    for _, e in ipairs(entries) do
      local icon = e.dir and (expanded[e.path] and '' or '') or icons[e.name:match('%.([^.]*)$')] or ''
      e.prefix = indent .. icon .. '  '
      rows[#rows+1], lines[#lines+1] = e, e.prefix .. label(e.name)
      index[e.path] = #lines
      if e.dir and expanded[e.path] then visit(e.path, indent .. '  ') end
    end
  end
  visit(root, ' ')
  vim.bo[buf].modifiable = true
  a.nvim_buf_set_lines(buf, 0, -1, false, #lines > 0 and lines or {'  空目录 · . 显示隐藏项'})
  vim.bo[buf].modifiable = false
  a.nvim_buf_clear_namespace(buf, ns, 0, -1)
  for i, e in ipairs(rows) do
    a.nvim_buf_set_extmark(buf, ns, i-1, 0, {
      end_col=e.dir and #lines[i] or #e.prefix, hl_group=e.dir and 'MoonTreeGold' or 'MoonTreeIcon',
    })
  end
  mark()
  go(old and index[old.path] or index[current] or 1)
end

local function follow(b)
  if vim.bo[b].buftype ~= '' then return end
  local path = a.nvim_buf_get_name(b)
  if path == '' then return end
  local rel = fs.relpath(root, path)
  if not rel or rel == '.' then return end
  current = path
  local dir, changed = fs.dirname(path), false
  while dir and dir ~= root and dir ~= fs.dirname(dir) do
    if not expanded[dir] then expanded[dir], changed = true, true end
    dir = fs.dirname(dir)
  end
  if changed then M.refresh() else mark() end
  go(index[path])
end

local function activate(action)
  if not M.window() then return end
  local e = rows[a.nvim_win_get_cursor(win)[1]]
  if not e then return end
  if action == 'back' and not (e.dir and expanded[e.path]) then
    go(index[fs.dirname(e.path)])
  elseif e.dir then
    expanded[e.path] = action=='expand' or not expanded[e.path]
    M.refresh()
  else
    open(e.path)
  end
end

-- Walk in short batches and cap the result list, without following symlinks.
function M.find()
  vim.ui.input({prompt='项目文件 › '}, function(input)
    if not input or input=='' then return end
    local hits = {}
    local next_file = fs.dir(root, {plain=true, depth=64,
      skip=function(name) return visible(fs.basename(name)) and fs.basename(name) ~= '.git' end})
    local function step()
      for _ = 1, 300 do
        local name, kind = next_file()
        if not name or #hits >= 30 then
          if #hits == 0 then return vim.notify('没有匹配的文件') end
          vim.ui.select(hits, {prompt='项目文件', format_item=label}, function(choice)
            if choice then open(fs.joinpath(root, choice)) end
          end)
          return
        end
        if kind=='file' and visible(fs.basename(name)) and name:lower():find(input:lower(), 1, true) then
          hits[#hits+1] = name
        end
      end
      vim.defer_fn(step, 1)
    end
    step()
  end)
end

function M.hide()
  if M.window() and #a.nvim_tabpage_list_wins(0) > 1 then a.nvim_win_close(win, false) end
end

local function width()
  return math.min(26,math.max(17,math.floor(vim.o.columns*0.17)))
end

function M.show()
  if M.window() then return end
  buf = a.nvim_create_buf(false, true)
  local bo = vim.bo[buf]
  bo.bufhidden, bo.filetype, bo.modifiable = 'wipe', 'moontree', false
  win = a.nvim_open_win(buf, false, {split='left', win=-1, width=width()})
  local wo = vim.wo[win]
  wo.number, wo.relativenumber, wo.wrap, wo.spell = false, false, false, false
  wo.signcolumn, wo.foldcolumn, wo.winfixwidth = 'no', '0', true
  wo.cursorline, wo.cursorlineopt, wo.list = true, 'line', false
  wo.winhighlight = 'Normal:MoonTreeNormal,NormalNC:MoonTreeNormal,CursorLine:MoonTreeCursor,EndOfBuffer:MoonTreeNormal'
  wo.winbar = '%#MoonTreeTitle#   ' .. label(fs.basename(root)):gsub('%%','%%%%') .. '%='
  local function key(lhs, rhs)
    vim.keymap.set('n', lhs, rhs, {buffer=buf, silent=true, nowait=true})
  end
  key('<CR>', activate)
  vim.keymap.set({'n','i'}, '<LeftRelease>', function()
    local m = vim.fn.getmousepos()
    if m.winid == win and m.line > 0 then
      if vim.fn.mode() == 'i' then vim.cmd.stopinsert() end
      go(m.line)
      activate()
    end
  end, {buffer=buf, silent=true})
  key('h', function() activate('back') end)
  key('l', function() activate('expand') end)
  key('.', function() hidden = not hidden; M.refresh() end)
  key('r', M.refresh)
  key('q', M.hide)
  key('f', M.find)
  M.refresh()
  go(index[current])
end

function M.toggle()
  if M.window() then M.hide() else M.show() end
end

function M.setup(opts)
  root, open = vim.uv.fs_realpath(opts.root) or fs.normalize(opts.root, {plain=true}), opts.open
  for name, attrs in pairs({
    Title={fg='#F6C177', bg='#302D41', bold=true}, Normal={fg='#DFD9F0', bg='#282537'},
    Active={bg='#403953', bold=true}, Cursor={bg='#342F46'}, Icon={fg='#9CCFD8'}, Gold={fg='#F6C177'},
  }) do a.nvim_set_hl(0, 'MoonTree' .. name, attrs) end
  local group = a.nvim_create_augroup('MoonTreeEvents', {clear=true})
  a.nvim_create_autocmd('VimResized', {group=group,callback=function()
    if M.window() then a.nvim_win_set_width(win,width()) end
  end})
  a.nvim_create_autocmd('BufEnter', {group=group, callback=function(e) follow(e.buf) end})
  a.nvim_create_autocmd({'TextChanged', 'TextChangedI', 'BufWritePost'}, {group=group, callback=function(e)
    local bo = vim.bo[e.buf]
    if bo.buftype == '' and vim.b[e.buf].moonMarked ~= bo.modified then
      vim.b[e.buf].moonMarked = bo.modified
      mark()
    end
  end})
  a.nvim_create_autocmd('BufWritePost', {group=group, callback=M.refresh})
  follow(a.nvim_get_current_buf())
end

return M
