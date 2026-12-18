-- A user-operated shell shared by conversations in the same project window.
local a=vim.api
local shells={}
local M={}
function M.buffer(H,root)
  local b=shells[root]
  if b and a.nvim_buf_is_valid(b) and vim.bo[b].buftype=='terminal' then return b end
  b=a.nvim_create_buf(false,true)
  vim.bo[b].bufhidden='hide'
  vim.bo[b].modeline=false
  local ok,job=pcall(a.nvim_buf_call,b,function()
    return vim.fn.jobstart({vim.o.shell},{term=true,cwd=root,env={NVIM_APPNAME='nvim'},on_exit=function()
      if shells[root]==b then shells[root]=nil end
    end})
  end)
  if not ok or not job or job<=0 then
    if a.nvim_buf_is_valid(b) then a.nvim_buf_delete(b,{force=true}) end
    vim.notify('无法在项目目录启动终端。')
    return
  end
  shells[root]=b
  vim.keymap.set('t','<C-e>',function() vim.cmd.stopinsert();H.ui.focus(H.active.main) end,{buffer=b})
  vim.keymap.set('n','q',function() H.ui.panel() end,{buffer=b})
  return b
end
return M
