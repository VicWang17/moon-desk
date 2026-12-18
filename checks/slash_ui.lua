-- Drive the embedded editor's real insert mappings without calling a model.
return function(lua,get,key,waitfor)
  lua([[
    local a=vim.api
    SL={c=H.active.main,command=D.command,calls={}}
    D.command=function(c,cmd,args)
      assert(c==SL.c)
      table.insert(SL.calls,{cmd,args})
    end
    function SL.draft()
      assert(a.nvim_get_current_win()==SL.c.prompt and a.nvim_get_current_buf()==SL.c.input)
      assert(vim.fn.mode()=='i','slash suggestions stole insert focus')
      return table.concat(a.nvim_buf_get_lines(SL.c.input,0,-1,false),'\n')
    end
    function SL.menu()
      local text=''
      for _,w in ipairs(a.nvim_list_wins()) do
        local b=a.nvim_win_get_buf(w)
        if vim.bo[b].filetype=='moonslash' then
          local cfg=a.nvim_win_get_config(w)
          assert(text=='' and cfg.relative~='' and not cfg.focusable)
          text=table.concat(a.nvim_buf_get_lines(b,0,-1,false),'\n')
        end
      end
      return text
    end
  ]])
  local function closed(draft)
    assert(get('SL.draft()')==draft,'unexpected slash draft for '..draft)
    assert(get([[SL.menu()=='' and #SL.calls==0]]),'completion ran a command or left a popup open')
  end
  local function clear() lua([[D.put(SL.c,'')]]) end
  waitfor([[vim.fn.mode()=='i' and vim.bo.filetype=='mooninput']])
  key('/')
  waitfor([[SL.menu():find('/model',1,true)]])
  assert(get([[SL.draft()=='/' and SL.menu():find('模型',1,true) and SL.menu():find('/gemini',1,true)]]))
  key('mo')
  assert(get([[SL.draft()=='/mo' and SL.menu():find('/model',1,true) and not SL.menu():find('/gemini',1,true)]]))
  key('<Esc>')
  closed('/mo')
  for _,accept in ipairs({'<Tab>','<CR>'}) do
    clear();key('/mo');key(accept)
    closed('/model ')
  end
  -- Follow the actual ordering, so changing the command list won't break navigation.
  for _,move in ipairs({'<Down>','<Down><Up>'}) do
    clear();key('/co')
    local first,second=get('SL.menu()'):match('(/co%w+).-(/co%w+)')
    assert(first and second and first~=second,'expected multiple /co choices')
    key(move);key('<Tab>')
    closed((move=='<Down>' and second or first)..' ')
  end
  -- A fast Enter can arrive before TextChangedI has refreshed the first list.
  clear();key('/');key('del<CR>')
  closed('/delete ')
  for _,suffix in ipairs({'/file',' arg'}) do
    clear();key('/mo');key(suffix)
    closed('/mo'..suffix)
  end
  for _,s in ipairs({'normal /','/tmp/file','/model arg','one<C-n>/mo'}) do
    clear();key(s)
    closed((s:gsub('<C%-n>','\n')))
  end
  local function exact(cmd)
    clear();key('/'..cmd);key('<CR>')
    assert(get('vim.deep_equal(SL.calls,{{"'..cmd..'",""}})'),'expected exact /'..cmd..', draft='..get('SL.draft()'))
    lua([[SL.calls={}]])
    closed('')
  end
  exact('model')
  exact('permission')
  -- On Gemini, /code is both a complete command and a prefix of /codex.
  lua([[SL.engine=H.active.engine; H.active.engine='agy']])
  key('/co')
  assert(get([[SL.menu():find('/codex',1,true) and not SL.menu():find('/compact',1,true)]]))
  for _,s in ipairs({'/gem','/ste','/pla'}) do clear();key(s);closed(s) end
  exact('code')
  lua([[
    assert(H.active.main==SL.c)
    H.active.engine=SL.engine
  ]])
  key('/side<CR>')
  lua([[SL.c=H.active.side]])
  waitfor([[H.active.panel=='side' and vim.api.nvim_get_current_buf()==SL.c.input]])
  assert(get('vim.fn.mode()')=='i','/side opened in mode '..get('vim.fn.mode()'))
  key('/mo')
  assert(get([[SL.draft()=='/mo' and SL.menu():find('/model',1,true)]]))
  for _,s in ipairs({'/gem','/comp','/del','/que','/sid'}) do clear();key(s);closed(s) end
  clear();key('<Esc>')
  lua([[
    D.panel();SL.c=H.active.main
    assert(#SL.calls==0)
    D.command=SL.command
    SL=nil
  ]])
  waitfor([[vim.fn.mode()=='i' and vim.api.nvim_get_current_buf()==H.active.main.input and vim.api.nvim_get_current_line()=='']])
  print('PASS slash UI · live filtering, insert focus, navigation, completion, escape, paths, exact commands, Gemini and side chat')
end
