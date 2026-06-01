-- lessons/14-server/mq.lua —— 第 13 课 mini Skynet 抽成模块
-- 作为第 14 课实战的"内核"。改动相对第 13 课：加 session id 让 call 精确匹配回包

local M = {}

local actors = {}        -- id → actor self
local ready  = {}        -- 待调度 id 列表
local next_id = 0
local next_session = 0

local function bind_ctx(self)
    -- 邮箱空就 yield；返回 {from, msg, session}
    function self:recv()
        while #self.mailbox == 0 do
            self.waiting = true
            coroutine.yield()
        end
        return table.remove(self.mailbox, 1)
    end

    -- 异步发送：可选 session（call 内部使用），普通业务消息不带 session
    function self:send(to_id, msg, session)
        local a = actors[to_id]
        if not a then return false end
        table.insert(a.mailbox, { from = self.id, msg = msg, session = session })
        if a.waiting then
            a.waiting = false
            table.insert(ready, to_id)
        end
        return true
    end

    -- 同步调用：发出去带 session，循环 recv 直到拿到同 session 的回包
    -- 真实 Skynet 用 64 位 session 计数，溢出回绕；这里简化成单调递增
    function self:call(to_id, msg)
        next_session = next_session + 1
        local sid = next_session
        if not self:send(to_id, msg, sid) then
            error("call to non-exist actor #" .. to_id)
        end
        local pending = {}
        while true do
            local m = self:recv()
            if m.session == sid then
                -- 把暂存的"非目标消息"按原顺序放回邮箱头
                for i = #pending, 1, -1 do table.insert(self.mailbox, 1, pending[i]) end
                return m.msg
            else
                pending[#pending + 1] = m
            end
        end
    end

    -- 服务端常用：处理完请求后回包，session 必须用请求里的那个
    function self:reply(to_id, msg, session)
        return self:send(to_id, msg, session)
    end
    return self
end

function M.spawn(fn, name)
    next_id = next_id + 1
    local id = next_id
    local self = { id = id, name = name or ("a#" .. id), mailbox = {}, waiting = false }
    self.co = coroutine.create(function() fn(bind_ctx(self)) end)
    actors[id] = self
    table.insert(ready, id)
    return id
end

-- 外部"驱动"用：模拟一条来自系统外的消息（比如网络层收到客户端包）
function M.post(to_id, msg)
    local a = actors[to_id]
    if not a then return false end
    table.insert(a.mailbox, { from = 0, msg = msg, session = nil })
    if a.waiting then
        a.waiting = false
        table.insert(ready, to_id)
    end
    return true
end

function M.run()
    while #ready > 0 do
        local cur = ready
        ready = {}
        for _, id in ipairs(cur) do
            local a = actors[id]
            if a and coroutine.status(a.co) ~= "dead" then
                local ok, err = coroutine.resume(a.co)
                if not ok then
                    print(("[crash] %s: %s"):format(a.name, tostring(err)))
                    actors[id] = nil
                end
            end
        end
    end
end

function M.kill(id) actors[id] = nil end
function M.exists(id) return actors[id] ~= nil end

return M
