-- The launcher and Neovim share these IDs. Keep the list plain Lua so a
-- launcher can read the surface colors without loading the rest of Moon.
local P={default='github-dark'}
P.list={
  {
    id='github-dark',name='GitHub Dark',desc='墨黑底，蓝紫强调',
    bg='#0d1117',fg='#e6edf3',rail='#10151c',bar='#161b22',entry='#1b222c',border='#363e49',
    active='#1a314d',selection='#26486d',muted='#9daab8',accent='#79c0ff',secondary='#d2a8ff',
    heading='#a5d6ff',green='#7ee787',red='#ff7b72',yellow='#f2cc60',
    keyword='#ff7b72',fn='#d2a8ff',str='#a5d6ff',number='#79c0ff',kind='#ffa657',
  },
  {
    id='one-dark',name='One Dark',desc='炭灰底，蓝紫与嫩绿',
    bg='#282c34',fg='#d3d9e3',rail='#21252b',bar='#252931',entry='#303640',border='#464e5b',
    active='#2f3d52',selection='#40536f',muted='#a5afc0',accent='#70bcfa',secondary='#d593e7',
    heading='#e5c07b',green='#a2d37e',red='#f58b95',yellow='#e5c07b',
    keyword='#d18ae4',fn='#61afef',str='#98c379',number='#dca271',kind='#e5c07b',
  },
  {
    id='catppuccin-mocha',name='Catppuccin Mocha',desc='柔和深紫，粉蓝点缀',
    bg='#1e1e2e',fg='#cdd6f4',rail='#181825',bar='#232335',entry='#292a3e',border='#45475a',
    active='#363958',selection='#454970',muted='#a6adc8',accent='#89b4fa',secondary='#f5c2e7',
    heading='#cba6f7',green='#a6e3a1',red='#f38ba8',yellow='#f9e2af',
    keyword='#cba6f7',fn='#89b4fa',str='#a6e3a1',number='#fab387',kind='#f9e2af',
  },
  {
    id='tokyo-night',name='Tokyo Night',desc='深夜蓝，霓虹青与紫',
    bg='#1a1b26',fg='#c0caf5',rail='#16161e',bar='#1e2030',entry='#24283b',border='#394166',
    active='#2a3456',selection='#364a82',muted='#9aa5ce',accent='#89afff',secondary='#7dcfff',
    heading='#bb9af7',green='#9ece6a',red='#ff829e',yellow='#e0af68',
    keyword='#bb9af7',fn='#7aa2f7',str='#9ece6a',number='#ff9e64',kind='#2ac3de',
  },
  {
    id='gruvbox-dark',name='Gruvbox Dark',desc='暖灰底，琥珀与青绿',
    bg='#282828',fg='#ebdbb2',rail='#1d2021',bar='#302e2b',entry='#363330',border='#504945',
    active='#484035',selection='#604f37',muted='#bdae93',accent='#fabd2f',secondary='#8ec9bd',
    heading='#ffaf65',green='#b8ca54',red='#ff8e7d',yellow='#fabd2f',
    keyword='#fb806b',fn='#b8bb26',str='#b8bb26',number='#d3869b',kind='#fabd2f',
  },
  {
    id='moon',name='Moon',desc='经典月紫，杏黄与湖蓝',
    bg='#252334',fg='#e9e3f2',rail='#292638',bar='#302d41',entry='#322e45',border='#484359',
    active='#453d57',selection='#534969',muted='#b1aac6',accent='#f8c57e',secondary='#9ccfd8',
    heading='#c7a7ee',green='#a8dbc6',red='#eb9b9e',yellow='#f8c57e',
    keyword='#c7a7ee',fn='#f8c57e',str='#a8dbc6',number='#f8c57e',kind='#9ccfd8',
  },
  {
    id='github-light',name='GitHub Light',desc='纸白底，深蓝与紫',light=true,
    bg='#ffffff',fg='#1f2328',rail='#f6f8fa',bar='#eff2f6',entry='#f1f5fa',border='#c7ced6',
    active='#dceafd',selection='#bddcff',muted='#57606a',accent='#0550ae',secondary='#6639ba',
    heading='#344c6c',green='#116329',red='#b42329',yellow='#854800',
    keyword='#cf222e',fn='#6639ba',str='#0a3069',number='#0550ae',kind='#953800',
  },
}

function P.get(id)
  for _,p in ipairs(P.list) do if p.id==id then return p end end
  return P.list[1]
end

local function mix(base,ink,weight)
  local function channel(i)
    local a,b=tonumber(base:sub(i,i+1),16),tonumber(ink:sub(i,i+1),16)
    return math.floor(a+(b-a)*weight+0.5)
  end
  return ('#%02x%02x%02x'):format(channel(2),channel(4),channel(6))
end

-- Leave the canvas transparent when the terminal paints the same theme.
-- A solid canvas also works in an existing terminal with a different palette.
function P.apply(id,transparent)
  local p=P.get(id)
  local mode=p.light and 'light' or 'dark'
  if vim.o.background~=mode then vim.o.background=mode end
  local function hl(names,fg,bg,bold)
    local style={fg=fg,bg=bg,bold=bold}
    for name in names:gmatch('%S+') do vim.api.nvim_set_hl(0,name,style) end
  end
  local text,muted,main,side=p.fg,p.muted,p.accent,p.secondary
  local tip=mix(muted,text,.45)
  local canvas=transparent==false and p.bg or 'NONE'
  hl('Normal NormalNC MoonChat',text,canvas)
  hl('WinBar StatusLine NormalFloat Pmenu',text,p.bar)
  hl('WinBarNC StatusLineNC MoonDimBar',muted,p.bar)
  hl('FloatBorder',side,p.bar)
  hl('WinSeparator',p.border)
  hl('LineNr Comment MoonTool MoonSub',muted)
  hl('CursorLine',nil,p.entry)
  hl('CursorLineNr Title MoonAssistant',main,nil,true)
  hl('Visual',text,p.selection)
  hl('Search',p.bg,p.yellow)
  hl('IncSearch CurSearch',p.bg,main,true)
  hl('PmenuSel',p.bg,side,true)
  hl('Identifier @variable MoonText',text)
  hl('Statement Keyword Operator',p.keyword)
  hl('Function',p.fn)
  hl('String',p.str)
  hl('Constant Number Boolean Float',p.number)
  hl('Special',p.red)
  hl('Type',p.kind)
  hl('PreProc Directory',side)
  hl('DiffAdd diffAdded',p.green,mix(p.bg,p.green,.12))
  hl('DiffDelete diffRemoved',p.red,mix(p.bg,p.red,.12))
  hl('DiffChange',nil,mix(p.bg,main,.10))
  hl('DiffText',text,p.selection)

  -- Existing views refer to the original Moon color names by role. Keep
  -- Codex (Gold) and Gemini (Blue/Sky) consistent across every surface.
  hl('MoonInput',text,p.entry)
  hl('MoonHint MoonComposeDim',muted,p.entry)
  hl('MoonCompose',p.heading,p.entry,true)
  hl('MoonComposeGold',main,p.entry,true)
  hl('MoonGoldBar MoonTreeTitle',main,p.bar,true)
  hl('MoonBlueBar',side,p.bar,true)
  hl('MoonSoftBar',p.heading,p.bar,true)
  hl('MoonBusy',p.green,p.bar)
  hl('MoonTag',p.green,p.bar,true)
  hl('MoonStop',p.red,p.bar)
  hl('MoonBrand MoonAskMain',p.bg,main,true)
  hl('MoonAskSide',p.bg,side,true)
  hl('MoonAskClose MoonHover',text,p.selection,true)
  hl('MoonRail MoonTreeNormal',text,p.rail)
  hl('MoonActive MoonPickerLine MoonTreeActive',nil,p.active,true)
  hl('MoonTreeCursor',nil,p.entry)
  hl('MoonTreeIcon',side)
  hl('MoonTreeGold',main)
  hl('MoonLight',text,nil,true)
  hl('MoonHeading',p.heading,nil,true)
  hl('MoonTip',tip)
  hl('MoonAuthor MoonSky',side,nil,true)
  hl('MoonQuote',side,p.entry)
  hl('MoonReady',p.green)
  hl('MoonWarn',p.red,nil,true)
  hl('MoonError',p.red)
  hl('MoonMdTitle',main,p.bar,true)
  hl('MoonMdHeading MoonMdTableHead',p.heading,nil,true)
  hl('MoonMdTableBorder',mix(p.border,muted,.55))
  hl('MoonMdBlock',nil,p.bar)
  hl('MoonMdFence',side,p.bar,true)
  hl('MoonMdCode',p.green,p.entry)
  hl('MoonMdBold',mix(main,text,.45),nil,true)
  vim.api.nvim_set_hl(0,'MoonMdItalic',{fg=p.heading,italic=true})
  vim.api.nvim_set_hl(0,'MoonMdStrike',{fg=muted,strikethrough=true})
  vim.api.nvim_set_hl(0,'MoonMdLink',{fg=side,underline=true})

  hl('@markup.heading.markdown',main,nil,true)
  for i=1,6 do hl('@markup.heading.'..i..'.markdown',i==1 and main or p.heading,nil,true) end
  hl('@markup.strong.markdown_inline',mix(main,text,.3),nil,true)
  hl('@markup.raw.markdown_inline',p.green,p.entry)
  hl('@markup.raw.block.markdown',tip)
  vim.api.nvim_set_hl(0,'@markup.link.label.markdown_inline',{fg=side,underline=true})
  vim.api.nvim_set_hl(0,'@markup.italic.markdown_inline',{fg=p.heading,italic=true})
  return p
end

return P
