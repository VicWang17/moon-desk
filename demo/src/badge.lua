-- Moonbar  /  顶栏未读数
-- 试试「让超过 99 条的未读显示为 99+」

local theme = require("src.theme")
local badge = {}

function badge.format(count)
  if count <= 0 then
    return "–"
  end
  return tostring(count)
end

function badge.render(app)
  local unread = badge.format(app.unread)
  return {
    icon = app.icon,
    text = unread,
    color = theme.gold,
  }
end

return badge
