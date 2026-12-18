-- Small local-only accessory. No daemon, files, prompt or project data.
local M = {}
local binary = vim.fn.stdpath('config') .. '/bin/moon-pulse'
local job, sent

local function enabled(s)
  return s and s ~= '' and s ~= '0' and s ~= 'false'
end

local function close()
  if job then pcall(vim.fn.chanclose, job, 'stdin') end
  job, sent = nil, nil
end

function M.update(running, pending, done)
  if enabled(vim.env.MOON_QUIET) or enabled(vim.env.NO_PULSE) or enabled(vim.env.MOON_NO_PULSE)
      or #vim.api.nvim_list_uis() == 0 then
    close()
    return
  end
  running, pending = tonumber(running) or 0, tonumber(pending) or 0
  if running == 0 and pending == 0 and not done then
    close()
    return
  end
  local message = ('%d %d %d\n'):format(running, pending, done and 1 or 0)
  if job and sent == message and not done then return end
  if not job then
    if vim.fn.executable(binary) ~= 1 then return end
    local ok, id = pcall(vim.fn.jobstart, { binary }, {
      on_exit = function(id)
        if id == job then job, sent = nil, nil end
      end,
    })
    if not ok or id <= 0 then return end
    job = id
  end
  local ok, n = pcall(vim.fn.chansend, job, message)
  if ok and n > 0 then sent = message else close() end
end

vim.api.nvim_create_autocmd('VimLeavePre', { once = true, callback = close })
return M
