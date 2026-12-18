-- Synthetic redacted text only. nvim --clean -n -i NONE --headless -l checks/patch.lua
vim.opt.rtp:prepend(vim.fn.getcwd()..'/config')
local choose=require('moonpatch').select
local function has(text,part)
  assert(text:find(part,1,true),'missing '..part..' in '..text:sub(1,500))
end
local focus='检查 src/角标.lua 中的 badgeLimit'
local small=table.concat({
  'diff --git a/src/角标.lua b/src/角标.lua','index 0123..4567 100644',
  '--- a/src/角标.lua','+++ b/src/角标.lua','@@ -12,2 +12,2 @@ function badge()',
  '--- before','+++ after',' end','',
},'\n')
local text,stats=choose(small,focus)
assert(text==small and not stats.trimmed and stats.files==1 and stats.shown==1 and stats.omitted==0)
local empty,e=choose('','')
assert(empty=='' and e.files==0 and e.shown==0)

-- First file is much bigger than the budget. The relevant hunk is late in
-- the second file and both sides of the comparison must survive.
local noise=('+local shade = "some uninteresting value"\n'):rep(500)
local patch='diff --git a/colors.lua b/colors.lua\n--- a/colors.lua\n+++ b/colors.lua\n'
  ..'@@ -1,0 +1,500 @@\n'..noise..small..'@@ -51,3 +51,3 @@ function render()\n'
  ..' local count = unread()\n-if count > badgeLimit then\n+if count >= badgeLimit then\n return count\n'
local excerpt,s=choose(patch,focus)
assert(s.files==2 and s.shown==2 and s.trimmed and s.omitted>450 and #excerpt<1500)
has(excerpt,'--- a/colors.lua\n+++ b/colors.lua')
has(excerpt,'--- a/src/角标.lua\n+++ b/src/角标.lua')
has(excerpt,'@@ -51,3 +51,3 @@ function render()\n local count = unread()\n-if count > badgeLimit then\n+if count >= badgeLimit then\n return count')
has(excerpt,'省略 '..s.omitted..' 行')
assert(choose(patch,focus,{wide=true})==patch)
assert(choose(patch,focus,{selected=true})==patch)
assert(choose(patch,focus)==excerpt)

-- Tiny quotas should prefer the explicitly named file over unrelated files.
local tail,t=choose(patch,focus,{limit=270})
assert(#tail<=270 and t.shown==1)
has(tail,'+++ b/src/角标.lua')
has(tail,'@@ -51,3 +51,3 @@')
has(tail,'+if count >= badgeLimit then')
local standalone='--- /dev/null\n+++ added.lua\n@@ -0,0 +1,500 @@\n'..noise
  ..'--- deleted.lua\n+++ /dev/null\n@@ -20 +0,0 @@\n-badgeLimit = 100\n'
local deletion,d=choose(standalone,'badgeLimit',{limit=600})
assert(d.files==2 and d.shown==2)
has(deletion,'--- deleted.lua\n+++ /dev/null\n@@ -20 +0,0 @@\n-badgeLimit = 100')

-- Even thousands of hunks in the named file must not starve other files,
-- or leave just the removed side of the relevant replacement.
local many={'--- a/src/角标.lua','+++ b/src/角标.lua'}
for i=1,1000 do many[#many+1]=('@@ -%d +%d @@\n-a\n+b'):format(i*10,i*10) end
many[#many+1]='@@ -12345 +12345 @@\n-y = badgeLimit\n+y = badgeLimit - 1'
many[#many+1]='diff --git a/empty b/empty\nnew file mode 100644\nindex 0000000..e69de29'
local sampled,r=choose(table.concat(many,'\n'),focus,{limit=490})
assert(r.files==2 and r.shown==2)
has(sampled,'@@ -12345 +12345 @@\n-y = badgeLimit\n+y = badgeLimit - 1')
has(sampled,'diff --git a/empty b/empty\nnew file mode 100644')

local rows={'--- a/src/table.lua','+++ b/src/table.lua','@@ -40,0 +41,500 @@'}
for i=41,540 do rows[#rows+1]='+value = '..i end
for _,ref in ipairs({'src/table.lua:302','src/table.lua#L302','table.lua L302'}) do
  local marked=choose(table.concat(rows,'\n'),ref,{limit=270})
  has(marked,'+value = 301\n+value = 302\n+value = 303')
end

-- Oversized manual selections retain their line references and comments.
local where='src/角标.lua · 原 L2–1001（本轮改动）'
local selection=where..'\n'..noise:rep(2)..'批注：保留中文注释。'
local picked,p=choose(selection,focus,{selected=true})
assert(p.trimmed and p.files==1 and #picked<=30000 and #picked>12000)
has(picked,where)
has(picked,'批注：保留中文注释。')

-- A minified line may be larger than the whole budget. Keep the matching
-- symbol in its middle, avoid broken UTF-8 and account for partial lines.
local unicode=('夜🌙'):rep(400)
local long='--- a/夜.lua\n+++ b/夜.lua\n@@ -1 +1 @@\n-old\n+'..unicode..'badgeLimit'..unicode
local middle,m=choose(long,'badgeLimit',{limit=460})
assert(m.clipped==1)
has(middle,'badgeLimit')
for n=0,480 do
  local out=choose(long,'badgeLimit',{limit=n})
  assert(#out<=n,'quota overflow at '..n)
  assert(vim.fn.list2str(vim.fn.str2list(out,true),true)==out,'broken UTF-8 at '..n)
end
assert(choose('+\255\128','')=='+�')
print('patch selection passed')
