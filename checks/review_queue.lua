-- Called by popup_offline.lua in a disposable, embedded editor. No provider binaries.
return function(lua,get,key,waitfor)
  lua([[
    S=H.active; C=S.main; C.id='original'; C.turn='first'; C.busy=true
    F=require('moonfeed')
    function text(b) return table.concat(vim.api.nvim_buf_get_lines(b,0,-1,false),'\n') end
    function submit(t) D.put(C,t); D.submit(C) end
    sent={}; reviewed={}
    require('moonagent').start=function(c,q)
      assert(c==C and c.id=='original')
      sent[#sent+1]=q; c.busy=true; F.log(c,'user',q)
    end
    require('moonagent').steer=function(c,t,cb) assert(c==C and t=='adjust'); cb() end
    require('moonagy').start=function(r,p)
      assert(r.is_review and r.is_side and r~=S.side and r.engine=='agy' and r.session==S)
      reviewed[#reviewed+1]=p; r.busy=true; F.log(r,'user','review')
      F.log(r,'answer','1. A_FIRST\n  why\n2. B_SECOND\n  details')
      r.busy=false;F.paint(r)
    end
    function finish(answer)
      C.busy=false;C.turn=nil;F.log(C,'answer',answer)
    end
    H.changed(C)
    submit('/steer adjust')
    assert(text(C.input)=='')
    submit('/queue next message')
    submit('/review gemini inspect once')
    assert(#S.outbox==2 and text(C.input)=='' and #reviewed==0)
    finish('FIRST_DONE')
  ]])
  waitfor('#sent==1 and C.busy')
  lua([[
    assert(sent[1]=='next message' and #reviewed==0 and #S.outbox==1)
    C.diff='diff --git a/example b/example\n+PATCH_READY\n+API_KEY=test-secret'
    savedEarlier=S.earlier
    S.earlier={}
    for i=1,72 do
      table.insert(S.earlier,{kind='user',text='检查模块 '..i})
      table.insert(S.earlier,{kind='answer',text=('Module %d '):format(i)..string.rep('line '..i..' ',32)})
    end
    finish('SECOND_DONE')
  ]])
  waitfor('vim.bo.filetype=="moonreviewpreview"')
  assert(get([[#reviewed==0 and text(0):find('SECOND_DONE') and text(0):find('PATCH_READY') and not text(0):find('test%-secret')]]))
  lua([[
    assert(vim.wo.winbar:find('精简',1,true))
    previewBuf,compact=vim.api.nvim_get_current_buf(),text(0)
    priorAnswer=S.earlier[#S.earlier].text
    S.earlier[#S.earlier].text='AFTER_SNAPSHOT'
  ]])
  key('W')
  waitfor([[vim.wo.winbar:find('展开',1,true) and #text(0)>#compact]])
  assert(get([[vim.api.nvim_get_current_buf()==previewBuf and #reviewed==0 and not text(0):find('AFTER_SNAPSHOT')
    and text(0):find('SECOND_DONE') and text(0):find('PATCH_READY') and not text(0):find('test%-secret')]]))
  key('W')
  assert(get([[vim.api.nvim_get_current_buf()==previewBuf and vim.wo.winbar:find('精简',1,true) and text(0)==compact]]))
  lua([[S.earlier[#S.earlier].text=priorAnswer]])
  key('<Esc>')
  waitfor('vim.bo.filetype=="mooninput"')
  assert(get('text(C.input)=="/review gemini inspect once" and #reviewed==0'))
  key('<CR>')
  waitfor('vim.bo.filetype=="moonreviewpreview"')
  key('W')
  lua([[
    S.earlier=savedEarlier
    assert(vim.wo.winbar:find('展开',1,true) and #text(0)>#compact)
    vim.api.nvim_buf_set_lines(0,1,1,false,{'API_KEY=added-secret'})
    edited=text(0)
  ]])
  key('W')
  assert(get([[#reviewed==0 and text(0)==edited and vim.wo.winbar:find('展开',1,true)]]))
  key('<CR>')
  assert(get([[#reviewed==0 and not text(0):find('added%-secret')]]))
  lua([[confirmed=text(0)]])
  key('<CR>')
  waitfor('S.panel=="review" and S.review and #S.review.findings==2')
  lua([[
    assert(C.id=='original' and S==H.active and #reviewed==1 and #sent==1 and text(C.input)=='')
    assert(reviewed[1]==confirmed,'review sent something other than the approved expanded preview')
    assert(reviewed[1]:find('PATCH_READY') and not reviewed[1]:find('added%-secret'))
    assert(vim.api.nvim_get_current_buf()==S.review.buf and vim.bo.filetype=='moonreview')
    for l,i in pairs(S.review.loc) do if i==2 then vim.api.nvim_win_set_cursor(0,{l,0});break end end
    vim.api.nvim_buf_set_lines(C.input,0,-1,false,{'prior draft'})
  ]])
  key('<Space>a')
  waitfor('vim.bo.filetype=="mooninput"')
  assert(get([[#sent==1 and text(C.input):find('prior draft') and text(C.input):find('B_SECOND') and not text(C.input):find('A_FIRST')]]))
  lua([[
    D.submit(C);assert(#sent==2 and sent[2]:find('B_SECOND') and S.review.stale)
    submit('/queue keep me')
    C.stopped=true;finish('STOPPED')
  ]])
  vim.wait(230)
  assert(get('S.paused and #S.outbox==1 and #sent==2'))
  lua([[submit('/queue')]])
  waitfor('vim.bo.filetype=="moonpicker"')
  key('j<CR>');key('<CR>')
  waitfor('vim.bo.filetype=="mooninput" and text(C.input)=="keep me"')
  lua([[
    local perms=require('moonpermissions')
    require('moonagent').permission_changed=function() end
    perms.choose(H,S,'default')
    assert(S.permission=='default')
    C.busy=true; C.stopped=false; H.changed(C)
    submit('/queue do not send after permission change')
    finish('DONE')
    perms.choose(H,S,'readonly')
    assert(S.permission=='readonly')
  ]])
  waitfor('S.paused and #S.outbox==1')
  assert(get('#sent==2'))
  lua([[submit('/queue')]])
  key('j<CR>');key('G<CR>')
  waitfor('#S.outbox==0 and vim.bo.filetype=="mooninput"')
  lua([[submit('/search SECOND_DONE')]])
  waitfor('vim.bo.filetype=="moonpicker"')
  key('<Esc>')
  lua([[submit('/diff')]])
  waitfor('S.panel=="diff" and text(S.patch):find("PATCH_READY")')
  key('q')
  lua([[submit('/terminal')]])
  waitfor('vim.bo.buftype=="terminal"')
  lua([[
    shell=vim.api.nvim_get_current_buf()
    vim.api.nvim_chan_send(vim.bo[shell].channel,'printf "moon-%s" check\n')
  ]])
  waitfor([[text(shell):find('moon%-check')]])
  key('<C-e>')
  waitfor('vim.bo.filetype=="mooninput"')
  lua([[D.panel();D.panel('terminal');assert(shell==vim.api.nvim_get_current_buf())]])
  print('PASS review & queue · deferred preview, compact/expanded snapshot, edit protection, redaction, selection, original thread, stop, permissions, search, diff and terminal')
end
