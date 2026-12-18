-- Exercise the actual composer and yank the rendered reply into a private register.
return function(lua,get,key,waitfor)
  lua([[
    local a,c=vim.api,H.active.main
    MD={c=c,messages=c.messages,start=H.start,sends=0,text='## 说明\n保留 **原文** 和 `/md`'}
    H.start=function() MD.sends=MD.sends+1 end
    c.messages={{kind='answer',text=MD.text}}
    c.feed=nil
    require('moonfeed').render(c)
    function MD.ready(on)
      local ns=a.nvim_get_namespaces().MoonMarkdown
      return vim.fn.mode()=='i' and a.nvim_get_current_buf()==c.input and vim.g.moon_md==on
        and vim.wo[c.win].conceallevel==(on and 2 or 0) and ns~=nil
        and (#a.nvim_buf_get_extmarks(c.buf,ns,0,-1,{})>0)==on
    end
    function MD.check(draft)
      assert(vim.wo[c.prompt].conceallevel==0 and a.nvim_get_current_line()==draft,'composer changed')
      assert(MD.sends==0 and #c.messages==1 and c.messages[1].text==MD.text,'Markdown command changed the chat')
    end
  ]])
  local function check(on,draft)
    waitfor('MD.ready('..tostring(on)..')')
    lua(('MD.check(%q)'):format(draft or ''))
  end
  check(true)
  key('<Esc>')
  lua('vim.api.nvim_set_current_win(MD.c.win)')
  key('ggVG"zy')
  assert(get([[vim.fn.getreg('z'):find(MD.text:gsub('\n','\n  '),1,true)~=nil]]),'yank lost Markdown source')
  lua('D.focus(MD.c)')
  check(true)
  key('/md<CR>');check(false)
  lua([[
    vim.g.moon_md=nil
    require('moonmarkdown').setup()
    assert(vim.g.moon_md==false,'raw preference did not survive reload')
  ]])
  key('/md on<CR>');check(true)
  key('/md raw<CR>');check(false)
  key('/md invalid<CR>');check(false,'/md invalid')
  lua([[D.put(MD.c,'')]])
  key('/md<CR>');check(true)
  key('/md off<CR>');check(false)
  key('/md on<CR>');check(true)
  lua([[
    vim.g.moon_md=nil
    require('moonmarkdown').setup()
    assert(vim.g.moon_md==true,'reading preference did not survive reload')
    MD.side=H.active.side
    MD.oldSide=MD.side.messages
    MD.side.messages={{kind='answer',text='**侧聊**'}}
    D.panel('side')
    function MD.both(on)
      local side=MD.side
      return vim.fn.mode()=='i' and vim.api.nvim_get_current_buf()==side.input
        and vim.wo[side.win].conceallevel==(on and 2 or 0)
        and vim.wo[MD.c.win].conceallevel==vim.wo[side.win].conceallevel
        and (#vim.api.nvim_buf_get_extmarks(side.buf,require('moonmarkdown').ns,0,-1,{})>0)==on
    end
  ]])
  waitfor('MD.both(true)')
  key('/md raw<CR>');waitfor('MD.both(false)')
  key('/md<CR>');waitfor('MD.both(true)')
  lua([[MD.side.messages,MD.side.feed=MD.oldSide,nil;D.panel()]])
  check(true)
  lua([[
    local c=MD.c
    c.messages,c.feed,H.start=MD.messages,nil,MD.start
    MD=nil
    require('moonfeed').render(c)
    D.focus(c)
  ]])
  waitfor([[vim.fn.mode()=='i' and vim.api.nvim_get_current_buf()==H.active.main.input]])
  print('PASS Markdown UI · default reading mode, source yank, /md toggles and invalid draft')
end
