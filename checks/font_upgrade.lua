-- Start the managed Moon overlay in an isolated state directory.
local fn=vim.fn
vim.opt.rtp:prepend(fn.getcwd()..'/config')
local tmp=fn.tempname()
vim.env.XDG_STATE_HOME=tmp
local dir=fn.stdpath('state')
assert(vim.startswith(dir,tmp..'/'))
fn.mkdir(dir,'p',448)
local path=dir..'/appearance.conf'
vim.env.MOON_DESK_APPEARANCE=path
local style=require('moonstyle')
local function check(old,expected)
  fn.writefile(old,path)
  style.setup()
  assert(vim.deep_equal(fn.readfile(path),expected),'unexpected upgrade of '..table.concat(old,' '))
end
local original={'# Moon theme github-dark','# Moon font default','background #0d1117',
  'foreground #e6edf3','cursor #79c0ff','cursor_text_color #0d1117',
  'selection_background #26486d','selection_foreground #e6edf3','font_size 13.5'}
local updated=vim.deepcopy(original)
updated[#updated]='font_size 17.0'
table.insert(updated,3,'background_opacity 1.00')
check(original,updated)
original[#original]='font_size 15.0'
check(original,updated)
table.insert(original,3,'background_opacity 0.83')
updated[3]=original[3]
check(original,updated)
table.insert(original,'# user overrides')
check(original,original)
original[#original]=nil
original[#original]='font_size 16.0'
check(original,original)
fn.delete(tmp,'rf')
print('PASS font upgrade · previous defaults, opacity and hand-edited settings')
