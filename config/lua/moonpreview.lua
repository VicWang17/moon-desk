-- Local preview only. Switching sizes never reruns Git or sends a turn.
local P={}
local a=vim.api

function P.attach(H,win,b,width,prompt,meta,compose,tag,buttons,onChange)
  local function render(edited)
    if not a.nvim_win_is_valid(win) then return end
    local patch=meta.patch
    local label=(' %s%s'):format(meta.wide and '展开' or '精简',tag)
    if edited then
      label=label..(' · 已编辑 · %.1f KiB'):format(#edited/1024)
    else
      label=label..(' · %d/%d 条 · %.1f KiB'):format(meta.messages,meta.messages+meta.omitted,meta.bytes/1024)
      if meta.commits>0 then label=label..(' · %d 次提交'):format(meta.commits) end
    end
    if meta.redacted then label=label..' · 已遮盖' end
    if patch and patch.trimmed then
      label=label..(' · 节选 %d/%d 文件'):format(patch.shown,patch.files)
    elseif meta.truncated then label=label..' · 节选' end
    vim.wo[win].winbar='%#MoonDimBar#'..H.trim(label,math.max(0,width-28))..buttons
  end
  render()
  a.nvim_create_autocmd({'TextChanged','TextChangedI'},{buffer=b,callback=function()
    local body=table.concat(a.nvim_buf_get_lines(b,0,-1,false),'\n')
    render(body~=prompt and body)
  end})
  vim.keymap.set('n','W',function()
    if a.nvim_get_current_win()~=win then return end
    if table.concat(a.nvim_buf_get_lines(b,0,-1,false),'\n')~=prompt then
      return vim.notify('已保留你的编辑。取消并重新预览后可切换篇幅。')
    end
    prompt,meta=compose(not meta.wide)
    a.nvim_buf_set_lines(b,0,-1,false,vim.split(prompt,'\n',{plain=true}))
    a.nvim_win_set_cursor(win,{1,0})
    onChange(prompt,meta)
    render()
  end,{buffer=b,nowait=true,silent=true,desc='切换精简和展开预览'})
end
return P
