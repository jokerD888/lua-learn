-- lessons/14-server/player.lua —— 玩家 actor（每个玩家一只）
-- 职责：模拟客户端流程：登录 → 入队 → 开局通知 → 退出

local M = {}

function M.run(ctx, deps)
    -- ctx.uid / passwd 是 spawn 时塞进 self 的（见 main.lua）
    local uid    = ctx.self.uid
    local passwd = ctx.self.passwd

    -- 1) 登录：同步 call
    -- 第 09 课 xpcall ：每个外部调用都包一层，单玩家崩不影响其他人
    local ok, login_ack = xpcall(function()
        return ctx:call(deps.login, { cmd = "login", uid = uid, passwd = passwd })
    end, function(err) return debug.traceback(err, 2) end)

    if not ok then
        print(("[player#%d] login crash: %s"):format(uid, login_ack)); return
    end
    if not login_ack.ok then
        print(("[player#%d] login fail: %s"):format(uid, login_ack.err)); return
    end
    print(("[player#%d] login ok, name=%s token=%s"):format(uid, login_ack.name, login_ack.token))

    -- 2) 入队（异步发送，不等回包）
    ctx:send(deps.match, { cmd = "join" })
    print(("[player#%d] join queue, waiting..."):format(uid))

    -- 3) 等开局通知
    while true do
        local m = ctx:recv()
        if m.msg.cmd == "match_ack" then
            print(("[player#%d] room=%d players=%s"):format(
                uid, m.msg.room, table.concat(m.msg.players, ",")))
            break
        end
    end

    -- 4) 玩完登出
    ctx:call(deps.login, { cmd = "logout", uid = uid })
    print(("[player#%d] logout, bye"):format(uid))
end

return M
