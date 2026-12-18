-- The embedded UI fixture uses a disposable HOME and no CLI binaries.
return function(lua,get,key,waitfor,call)
  lua([[
    local m=require('mooncontext')
    assert(not m.snapshot({usage={last={},total={totalTokens=300},modelContextWindow=100}}).pct)
    assert(not m.snapshot({usage={last={totalTokens=2},modelContextWindow=0}}).pct)
    assert(not m.snapshot({usage={last={totalTokens=-1},modelContextWindow=100}}).pct)
    local gem=m.snapshot({usage={contextTokens=256,modelContextWindow=1024}})
    assert(gem.pct=='25%' and not gem.hit and not gem.total)
    local stale=m.snapshot({usage={last={totalTokens=84},modelContextWindow=100},usage_stale=true})
    assert(not stale.pct and not stale.used)
    local rail=require('moonrail')
    assert(rail.shown())
    local b=rail.buf
    local tick=vim.api.nvim_buf_get_changedtick(b)
    local active=H.active
    for i=1,10 do H.tick=i;rail.render() end
    assert(vim.api.nvim_buf_get_changedtick(b)==tick)
    local title=active.title
    active.title='RENAME';rail.render()
    assert(table.concat(vim.api.nvim_buf_get_lines(b,0,-1,false)):find('RENAME'))
    active.title=title;rail.render()
    local r=require('moonrelay')
    local t={session={earlier={1,2,3,4}},messages={5,6}}
    assert(vim.deep_equal(r.transcript(t,3),{4,5,6}))
    assert(vim.deep_equal(r.transcript(t),{1,2,3,4,5,6}))
    CT=active.main
    CT.id='context-mock';CT._permission=active.permission
    local rpc=require('moonrpc')
    oldCall=rpc.call
    requests=0
    rpc.call=function(method,p,cb)
      assert(method=='thread/compact/start' and p.threadId==CT.id,method)
      requests=requests+1;cb({})
    end
    function ctxEvent(method,p) p.threadId=CT.id;rpc.on_event(method,p) end
    function ctxSample(id,n)
      local input=n==99999 and 98000 or 20000
      ctxEvent('thread/tokenUsage/updated',{turnId=id,tokenUsage={modelContextWindow=100000,
        last={inputTokens=input,cachedInputTokens=input*3/4,outputTokens=n-input,totalTokens=n},total={totalTokens=451234}}})
    end
    function ctxText() return table.concat(vim.api.nvim_buf_get_lines(0,0,-1,false),'\n') end
    function ctxBar()
      return vim.api.nvim_eval_statusline(vim.wo[CT.prompt].winbar,{winid=CT.prompt,use_winbar=true,maxwidth=vim.api.nvim_win_get_width(CT.prompt)}).str
    end
    D.put(CT,'keep this draft')
    ctxEvent('turn/started',{turn={id='first'}})
    ctxSample('first',99999)
  ]])
  waitfor([[ctxBar():find('99%',1,true)]])
  lua([[
    ctxEvent('item/started',{turnId='first',item={type='contextCompaction',id='auto'}})
    assert(CT.compacting=='auto' and requests==0)
  ]])
  waitfor([[ctxBar():find('自动压缩',1,true)]])
  lua([[
    D.put(CT,'/queue wait for the whole turn');D.submit(CT)
    assert(#H.active.outbox==1)
    ctxEvent('item/completed',{turnId='first',item={type='contextCompaction',id='auto'}})
    assert(CT.busy and not CT.compacting and CT.usage_stale)
    require('moonqueue').schedule(H,H.active)
  ]])
  vim.wait(200)
  lua([[
    assert(CT.busy and #H.active.outbox==1 and not H.active.paused and requests==0)
    H.active.outbox=nil
    D.put(CT,'keep this draft')
    ctxSample('first',23000)
    ctxEvent('turn/completed',{turn={id='first',status='completed'}})
  ]])
  waitfor([[ctxBar():find('23%',1,true)]])
  local pos=call('win_get_position',get('CT.prompt'))
  local offset=get([[vim.fn.strdisplaywidth(ctxBar():match('^(.-)上下文'))]])
  for _,what in ipairs({'press','release'}) do call('input_mouse','left',what,'',0,pos[1],pos[2]+offset+2) end
  waitfor('vim.bo.filetype=="moonpicker"')
  assert(get([[ctxText():find('15,000 · 75%',1,true) and ctxText():find('99,999 → 23,000',1,true) and ctxText():find('451,234',1,true) and requests==0]]))
  key('G<CR>')
  waitfor([[requests==1 and CT.compacting=='manual' and ctxBar():find('手动压缩',1,true)]])
  lua([[
    assert(ctxText()=='keep this draft')
    ctxEvent('turn/started',{turn={id='second'}})
    ctxEvent('item/completed',{turnId='second',item={type='contextCompaction',id='manual'}})
    ctxEvent('turn/completed',{turn={id='second',status='completed'}})
  ]])
  waitfor([[ctxBar():find('待更新',1,true)]])
  lua([[
    assert(ctxText()=='keep this draft' and requests==1 and not CT.busy)
    D.put(CT,'/compact ignored text');D.submit(CT)
    assert(ctxText()=='/compact ignored text' and requests==1)
    D.put(CT,'/context');D.submit(CT)
  ]])
  waitfor([[vim.bo.filetype=='moonpicker' and ctxText():find('压缩后等待更新',1,true)]])
  key('<Esc>')
  lua([[
    require('moonrpc').call=oldCall
    require('mooncompact').reset(CT)
    CT._permission=nil
    D.put(CT,'')
  ]])
  print('PASS context UI · automatic events, cache share, real mouse click, original draft, stale usage, rail and relay')
end
