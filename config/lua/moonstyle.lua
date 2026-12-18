-- A shared Moon-only Kitty overlay doubles as the preference file. Never
-- copy a command argument into it: only render known palettes and fonts.
local M={}
local a,fn,uv=vim.api,vim.fn,vim.uv
local palette=require('moonpalette')
local picker=require('moonpicker')
local dir=fn.stdpath('state')
local path=dir..'/appearance.conf'
local family='Fusion Pixel 12px Mono zh-Hans'
local chinese='U+3000-U+303F,U+3400-U+4DBF,U+4E00-U+9FFF,U+F900-U+FAFF,U+FF01-U+FF60'
local fonts={
  {id='default',name='Kitty',desc='沿用终端字体'},
  {id='pixel',name='Fusion Pixel',desc='中文和英文都用像素字',base='Menlo',pixel=true},
  {id='mixed',name='Menlo + Fusion Pixel',desc='中文像素，英文等宽',base='Menlo',pixel=true},
  {id='menlo',name='Menlo',desc='系统等宽，中文用苹方',base='Menlo'},
  {id='monaco',name='Monaco',desc='经典等宽，中文用苹方',base='Monaco'},
}
local aliases={
  theme={default='github-dark',github='github-dark',onedark='one-dark',catppuccin='catppuccin-mocha',
    mocha='catppuccin-mocha',tokyo='tokyo-night',gruvbox='gruvbox-dark',light='github-light',['默认']='github-dark'},
  font={kitty='default',fusion='pixel',['像素']='pixel',['混合']='mixed',['默认']='default'},
}
local function opacityItem(n)
  local desc=n==100 and '完全不透明 · 默认' or n==90 and '轻微透出壁纸' or n==0 and '背景完全透明' or ''
  return {id=n,name=n..'%',desc=desc}
end
local function opacityItems(value)
  local list={}
  for _,n in ipairs({100,90,80,70,60,50}) do list[#list+1]=opacityItem(n) end
  for _,item in ipairs(list) do if item.id==value then return list end end
  list[#list+1]=opacityItem(value)
  table.sort(list,function(x,y) return x.id>y.id end)
  return list
end
local function find(kind,id)
  if kind=='opacity' then
    id=vim.trim(id):lower()
    if id=='default' or id=='默认' then return opacityItem(100) end
    local n=tonumber(id:match('^(%d%d?%d?)%%?$') or '')
    if n and n<=100 then return opacityItem(n) end
    return
  end
  id=vim.trim(id):lower():gsub('[%s_]+','-')
  id=aliases[kind][id] or id
  for _,item in ipairs(kind=='theme' and palette.list or fonts) do
    if item.id==id or item.name:lower():gsub(' ','-')==id then return item end
  end
end

function M.load()
  local fallback={theme=palette.default,font='default',opacity=100}
  local stat=uv.fs_lstat(path)
  if not stat or stat.type~='file' or stat.size>65536 then return fallback end
  local ok,lines=pcall(fn.readfile,path,'',3)
  if not ok then return fallback end
  local theme=find('theme',(lines[1] or ''):match('^# Moon theme ([a-z%-]+)$') or '')
  local font=find('font',(lines[2] or ''):match('^# Moon font ([a-z%-]+)$') or '')
  local alpha=tonumber((lines[3] or ''):match('^background_opacity ([%d.]+)$') or '')
  local opacity=alpha and alpha<=1 and math.floor(alpha*100+.5) or fallback.opacity
  return {theme=theme and theme.id or fallback.theme,font=font and font.id or fallback.font,opacity=opacity}
end

local function render(choice,regularSize)
  local t,font=palette.get(choice.theme),find('font',choice.font)
  local lines={'# Moon theme '..t.id,'# Moon font '..font.id,
    ('background_opacity %d.%02d'):format(math.floor(choice.opacity/100),choice.opacity%100),
    'background '..t.bg,'foreground '..t.fg,
    'cursor '..t.accent,'cursor_text_color '..t.bg,'selection_background '..t.selection,
    'selection_foreground '..t.fg,'font_size '..(font.pixel and '12.0' or regularSize or '17.0')}
  if font.base then
    vim.list_extend(lines,{'font_family '..font.base,'bold_font auto','italic_font auto','bold_italic_font auto'})
    -- CoreText reports the double-width CJK family as proportional. Match it
    -- by symbol range to avoid a silent fallback to Menlo in Kitty.
    if font.pixel then
      if font.id=='pixel' then lines[#lines+1]='symbol_map U+0021-U+007E '..family end
      for _,ranges in ipairs(require('moonpixel')) do lines[#lines+1]='symbol_map '..ranges..' '..family end
      lines[#lines+1]='disable_ligatures always'
    else
      lines[#lines+1]='symbol_map '..chinese..' PingFang SC'
    end
  end
  return table.concat(lines,'\n')..'\n'
end

local function save(choice)
  fn.mkdir(dir,'p',448)
  local stat=uv.fs_lstat(path)
  if stat and (stat.type~='file' or stat.uid~=uv.getuid()) then return false end
  local data=render(choice)
  local fd,tmp=uv.fs_mkstemp(path..'.XXXXXX')
  if not fd then return false end
  local ok=uv.fs_write(fd,data,0)==#data
  uv.fs_close(fd)
  if ok and uv.fs_rename(tmp,path) then return true end
  uv.fs_unlink(tmp)
  return false
end

local managed=vim.env.MOON_DESK_APPEARANCE==path
local function apply(choice)
  palette.apply(choice.theme,managed)
  vim.g.moon_theme=choice.theme
  vim.g.moon_font=choice.font
  vim.g.moon_opacity=choice.opacity
end
-- Upgrade only byte-for-byte matches for Moon's old generated overlays.
-- Keep hand-edited Kitty settings and pixel font sizes intact.
local function upgradeSize(choice)
  local st=uv.fs_lstat(path)
  if not st or st.type~='file' or st.size>4096 or st.uid~=uv.getuid() then return end
  local data=table.concat(fn.readfile(path,'b'),'\n')
  local oldSize=data:match('\nfont_size ([%d.]+)\n')
  if oldSize~='13.5' and oldSize~='15.0' then return end
  local before=render(choice,oldSize)
  if data==before or data==before:gsub('background_opacity 1%.00\n','') then save(choice) end
end
function M.setup()
  local choice=M.load()
  apply(choice)
  -- In separate Moon windows, keep the editor in sync with the same
  -- Kitty overlay. Observe only this file, never the user's kitty.conf.
  if managed then
    pcall(upgradeSize,choice)
    local watch=uv.new_fs_event()
    if watch then
      watch:start(dir,{},vim.schedule_wrap(function(err,file)
        if not err and file=='appearance.conf' and not watch:is_closing() then
          local x=M.load()
          if x.theme~=vim.g.moon_theme or x.font~=vim.g.moon_font or x.opacity~=vim.g.moon_opacity then apply(x) end
        end
      end))
      a.nvim_create_autocmd('VimLeavePre',{once=true,callback=function() watch:stop();watch:close() end})
    end
  end
end

function M.command(H,c,kind,args)
  local theme=kind=='theme'
  local opacity=kind=='opacity'
  local label=theme and '主题' or opacity and '背景不透明度' or '字体'
  local function focus() if H.current(c) then H.ui.focus(c) end end
  local function choose(item)
    if not H.current(c) then return end
    local x=M.load()
    x[kind]=item.id
    local ok,saved=pcall(save,x)
    if not ok or not saved then
      focus()
      return vim.notify('无法保存 Moon 外观设置，请检查 '..path,vim.log.levels.WARN)
    end
    apply(x)
    a.nvim_buf_set_lines(c.input,0,-1,false,{''})
    H.ui.refresh()
    focus()
    if not theme and not managed then vim.notify('已保存'..label..'。用 moon 新开专用 Kitty 窗口时生效。') end
  end
  if args~='' then
    local item=find(kind,args)
    if item then return choose(item) end
    if opacity then return vim.notify('不透明度请输入 0 到 100 的整数，例如 /opacity 90。已保留草稿。') end
    return vim.notify('没有这个选项。输入 /'..kind..' 查看列表，草稿已保留。')
  end
  a.nvim_buf_set_lines(c.input,0,-1,false,{''})
  local items,start={},1
  local options=theme and palette.list or opacity and opacityItems(vim.g.moon_opacity) or fonts
  for i,v in ipairs(options) do
    local active=vim.g['moon_'..kind]==v.id
    if active then start=i end
    items[i]={id=v.id,label=v.name..'   '..v.desc,active=active,note='/'..kind..' '..v.id,
      colors=theme and {v.accent,v.secondary,v.green} or nil}
  end
  picker.open({title='外观 · '..label,width=78,items=items,start=start,
    footer=theme and '↑↓ 选择    ↵ 应用并记住    Esc 取消'
      or opacity and '数值越大越不透明    /opacity 85 自定义    ↵ 应用    Esc 取消'
      or '中英示例   月光 Moon 0123    ↵ 应用    Esc 取消',
    cancel=focus,select=choose})
end
return M
