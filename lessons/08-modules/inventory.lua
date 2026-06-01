-- modules/inventory.lua —— 第 08 课配套的子模块
-- 服务端模块惯用法：local M = {} ... return M

local M = {}

-- 私有状态：local 在文件顶层，外部看不见，是天然的"单例私有数据"
local items = {}
local total = 0

function M.add(name, count)
    items[name] = (items[name] or 0) + count
    total = total + count
end

function M.size() return total end

function M.list()
    local out = {}
    for k, v in pairs(items) do out[#out + 1] = k .. "x" .. v end
    table.sort(out)
    return table.concat(out, ", ")
end

return M
