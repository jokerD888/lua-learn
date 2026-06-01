-- lessons/14-server/match.lua —— 房间匹配服务 actor
-- 职责：玩家发来 join → 凑齐 N 人开局；超时自动取消

local M = {}

local ROOM_SIZE = 2   -- 演示用，2 人开局；改成 5/10 即可

function M.run(ctx, deps)
    print(("[%s] online, id=%d"):format(ctx.name, ctx.id))
    local queue = {}   -- 候选玩家 actor id 列表

    -- 第 05 课 metatable OO ：每个房间是个对象（就 1 个方法）
    local Room = {}
    Room.__index = Room
    function Room.new(players)
        return setmetatable({ id = math.random(10000, 99999), players = players }, Room)
    end
    function Room:start()
        for _, pid in ipairs(self.players) do
            ctx:send(pid, { cmd = "match_ack", ok = true, room = self.id, players = self.players })
        end
    end

    while true do
        local m = ctx:recv()
        local req = m.msg

        if req.cmd == "join" then
            queue[#queue + 1] = m.from
            -- 凑够人就开房
            if #queue >= ROOM_SIZE then
                local players = {}
                for i = 1, ROOM_SIZE do players[i] = table.remove(queue, 1) end
                Room.new(players):start()
            else
                -- 暂不回包，等开局；真实工程会立刻回 "queued"
            end

        elseif req.cmd == "cancel" then
            -- 从队列里摘掉
            for i = #queue, 1, -1 do
                if queue[i] == m.from then table.remove(queue, i); break end
            end
            ctx:reply(m.from, { ok = true }, m.session)

        elseif req.cmd == "stats" then
            ctx:reply(m.from, { ok = true, queue_len = #queue }, m.session)
        end
    end
end

return M
