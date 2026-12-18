-- A synthetic rate-limit snapshot plus incremental updates. No account needed.
vim.opt.rtp:prepend(vim.fn.getcwd()..'/config')
local function window(used,minutes)
  return {usedPercent=used,windowDurationMins=minutes,resetsAt=os.time()+900}
end
package.loaded.moonrpc={
  start=function(_,ready) ready() end,
  call=function(method,_,finish)
    assert(method=='account/rateLimits/read')
    finish({rateLimits={primary=window(12,300),secondary=window(51,10080)}})
  end,
}
local quota=require('moonquota')
local function update(patch)
  quota.event('account/rateLimits/updated',{rateLimits=patch})
end
quota.refresh()
assert(quota.label()=='5h 88% · 7d 49%')
update({primary={usedPercent=20}})
assert(quota.label()=='5h 80% · 7d 49%')
update({secondary={resetsAt=os.time()-1}})
assert(quota.label()=='5h 80%')
update({primary={resetsAt=os.time()-1}})
assert(quota.label()==nil)
print('PASS Codex · offline quota, partial updates, expiry')
