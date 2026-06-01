-- modules/player.lua —— 故意和 event.lua 互相 require，演示循环依赖
local event = require "modules.event"

local M = {}
local online = {}

function M.login(uid)
    online[uid] = true
    event.fire("player_login", uid)   -- 通知总线
end

function M.is_online(uid) return online[uid] == true end

return M
