-- Real input mappings and live highlights in popup_offline.lua's disposable HOME.
return function(lua,get,key,waitfor)
  key('<Esc>')
  lua([[
    local a=vim.api
    AP={chat=H.active,root=H.active.root,start=H.start,sends=0}
    H.start=function() AP.sends=AP.sends+1 end
    H.new('agy')
    AP.other=H.active
    D.put(AP.other.main,'background draft')
    H.enter(AP.chat)
    table.insert(AP.chat.main.messages,{kind='user',text='keep this turn'})
    function AP.hint(cmd)
      for _,w in ipairs(a.nvim_list_wins()) do
        local b=a.nvim_win_get_buf(w)
        if vim.bo[b].filetype=='moonslash' then
          return table.concat(a.nvim_buf_get_lines(b,0,-1,false)):find(cmd,1,true)~=nil
        end
      end
    end
    function AP.check(theme,font)
      local saved=require('moonstyle').load()
      assert(vim.g.moon_theme==theme and saved.theme==theme,theme)
      assert(vim.g.moon_font==font and saved.font==font,font)
      assert(AP.sends==0 and H.active==AP.chat and H.active.root==AP.root)
      assert(H.active.main.messages[1].text=='keep this turn')
      assert(vim.tbl_contains(H.all,AP.other) and a.nvim_buf_get_lines(AP.other.main.input,0,1,false)[1]=='background draft')
      return {a.nvim_get_hl(0,{name='MoonInput',link=false}).bg,a.nvim_get_hl(0,{name='MoonRail',link=false}).bg}
    end
    function AP.overlay()
      return table.concat(vim.fn.readfile(vim.fn.stdpath('state')..'/appearance.conf'),'\n')
    end
  ]])
  local function input()
    waitfor([[vim.fn.mode()=='i' and vim.api.nvim_get_current_buf()==AP.chat.main.input]])
  end
  local function check(theme,font)
    input()
    return get(('AP.check(%q,%q)'):format(theme,font))
  end
  local initial=check('github-dark','default')
  assert(initial[1] and initial[2])
  for _,cmd in ipairs({'/theme','/font'}) do
    key(cmd:sub(1,4))
    waitfor(('AP.hint(%q)'):format(cmd))
    key(cmd:sub(5)..'<CR>')
    waitfor([[vim.bo.filetype=='moonpicker']])
    key('j<Esc>')
    assert(vim.deep_equal(check('github-dark','default'),initial))
    local invalid=cmd..' invalid-style'
    key(invalid..'<CR>')
    check('github-dark','default')
    assert(get('vim.api.nvim_get_current_line()')==invalid,'invalid option lost its draft')
    lua([[D.put(AP.chat.main,'')]])
  end
  key('/theme<CR>')
  waitfor([[vim.bo.filetype=='moonpicker']])
  key('j<CR>')
  check('one-dark','default')
  key('/theme github<CR>')
  check('github-dark','default')
  key('/font<CR>')
  waitfor([[vim.bo.filetype=='moonpicker']])
  key('j<CR>')
  check('github-dark','pixel')
  local function mapped(overlay,ch)
    local code=vim.fn.char2nr(ch)
    for ranges in overlay:gmatch('symbol_map (%S+) Fusion Pixel') do
      for token in ranges:gmatch('[^,]+') do
        local lo=token:match('^U%+(%x+)')
        local hi=token:match('%-U%+(%x+)$') or lo
        if tonumber(lo,16)<=code and code<=tonumber(hi,16) then return true end
      end
    end
  end
  local overlay=get('AP.overlay()')
  for _,ch in ipairs({'中','文','M','o','1','+'}) do assert(mapped(overlay,ch),ch) end
  for _,theme in ipairs({'one-dark','github-light','catppuccin-mocha','tokyo-night','gruvbox-dark','moon','github-dark'}) do
    key('/theme '..theme..'<CR>')
    local colors=check(theme,'pixel')
    for i=1,2 do assert(colors[i] and (colors[i]==initial[i])==(theme=='github-dark'),theme) end
  end
  key('/font mixed<CR>')
  check('github-dark','mixed')
  overlay=get('AP.overlay()')
  assert(mapped(overlay,'月') and not mapped(overlay,'M'))
  key('/font default<CR>')
  check('github-dark','default')
  assert(not get('AP.overlay()'):find('Fusion Pixel',1,true))
  lua([[
    assert(vim.api.nvim_get_current_line()=='' and H.all[1]==AP.other)
    table.remove(AP.chat.main.messages)
    table.remove(H.all,1)
    require('moonrelay').discard(H,AP.other)
    H.start=AP.start
    AP=nil
    D.refresh()
  ]])
  print('PASS appearance · slash hints, pickers, live highlights, saved fonts and themes, drafts and session isolation')
end
