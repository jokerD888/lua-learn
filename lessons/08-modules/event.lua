-- modules/event.lua —— 第 08 课循环依赖示例的一半
-- 故意做成单文件订阅总线，下面 player.lua 会 require 它，event.lua 也会 require player.lua
-- 这样就能演示循环依赖如何被 package.loaded 缓存"自动救回来"。

local M = {}
local handlers = {}

function M.on(event, fn)
    handlers[event] = handlers[event] or {}
    table.insert(handlers[event], fn)
end

function M.fire(event, ...)
    for _, fn in ipairs(handlers[event] or {}) do fn(...) end
end

-- 注意：这里如果在文件最顶层就 require "modules.player"，
-- 而 player.lua 又顶层 require "modules.event"，会形成"还没完成 return 就被回 require"的中间态。
-- Lua 的 package.loaded[name] = M 是在 require 调用 *返回前* 就被填的（标准 require 行为），
-- 所以下面这行如果放在文件最末端再调用，是安全的；放在 require 触发链中间则可能拿到半成品 M。

return M
