-- lessons/14-server/login.lua —— 登录服务 actor
-- 职责：校验账号、签发 token、维护在线表

local M = {}

-- 模拟账号库（生产环境是 MySQL/Redis）
local accounts = {
    [101] = { passwd = "alpha", name = "Alice" },
    [202] = { passwd = "bravo", name = "Bob"   },
    [303] = { passwd = "charlie", name = "Carol" },
}

local function gen_token(uid)
    -- 真实工程：HMAC(uid|ts|nonce, secret)；这里只占位
    return string.format("tk-%d-%d", uid, os.time())
end

-- ctx 是 mq.spawn 注入的 self；提供 recv/send/reply/call
function M.run(ctx, deps)
    -- deps 是依赖注入的"其他服务地址表"，避免硬编码 id
    print(("[%s] online, id=%d"):format(ctx.name, ctx.id))
    local online = {}    -- uid → player_actor_id

    while true do
        local m = ctx:recv()
        local req = m.msg

        if req.cmd == "login" then
            local acc = accounts[req.uid]
            if not acc or acc.passwd ~= req.passwd then
                ctx:reply(m.from, { ok = false, err = "bad credential" }, m.session)
            elseif online[req.uid] then
                ctx:reply(m.from, { ok = false, err = "already online" }, m.session)
            else
                online[req.uid] = m.from
                ctx:reply(m.from, {
                    ok = true,
                    name  = acc.name,
                    token = gen_token(req.uid),
                }, m.session)
            end

        elseif req.cmd == "logout" then
            online[req.uid] = nil
            ctx:reply(m.from, { ok = true }, m.session)

        elseif req.cmd == "stats" then
            -- GM 命令：当前在线人数
            ctx:reply(m.from, { ok = true, online = (function()
                local n = 0; for _ in pairs(online) do n = n + 1 end; return n
            end)() }, m.session)
        end
    end
end

return M
