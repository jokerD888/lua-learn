/*
 * lessons/10-cmod/mathx.c —— 第 10 课的 C 模块
 *
 * 演示 Lua 栈式 API 的核心：所有 C↔Lua 数据交换都过 lua_State 这条"栈"。
 * 编译后会得到 mathx.so，Lua 用 require "mathx" 加载。
 *
 * Lua 5.1 / LuaJIT ABI；接口名固定为 luaopen_<modname>。
 */
#include <math.h>
#include <lua.h>
#include <lauxlib.h>

/* 1) 最简：Lua 调 add(a, b) 返一个 number ----------------------------- */
static int l_add(lua_State *L) {
    /* 参数从栈底开始：1 是第一个，2 是第二个；lua_Number 在 LuaJIT 里就是 double */
    double a = luaL_checknumber(L, 1);
    double b = luaL_checknumber(L, 2);
    lua_pushnumber(L, a + b);    /* 把结果压栈 */
    return 1;                    /* 告诉 Lua "我返了 1 个值" */
}

/* 2) 多返回值：divmod(a, b) → (商, 余) -------------------------------- */
static int l_divmod(lua_State *L) {
    double a = luaL_checknumber(L, 1);
    double b = luaL_checknumber(L, 2);
    if (b == 0.0) {
        /* 抛 Lua 异常，会被 pcall 抓住；不要用 C 的 abort */
        return luaL_error(L, "divide by zero");
    }
    lua_pushnumber(L, floor(a / b));   /* 压第一个返回值 */
    lua_pushnumber(L, fmod(a, b));     /* 压第二个返回值 */
    return 2;                          /* 返回两个 */
}

/* 3) 操作 Lua 表：sum_table(t) 返回数组所有元素之和 ------------------- */
static int l_sum_table(lua_State *L) {
    luaL_checktype(L, 1, LUA_TTABLE);     /* 校验第一个参数是 table */
    double total = 0;
    /* lua_objlen 在 5.1 取 # 长度（5.2+ 改名 lua_rawlen） */
    int n = (int)lua_objlen(L, 1);
    for (int i = 1; i <= n; i++) {
        lua_rawgeti(L, 1, i);             /* 把 t[i] 压栈 */
        total += luaL_checknumber(L, -1); /* -1 = 栈顶 */
        lua_pop(L, 1);                    /* 弹掉这个元素，保持栈干净 */
    }
    lua_pushnumber(L, total);
    return 1;
}

/* 4) 函数表：把所有 C 函数注册成模块导出 ------------------------------ */
static const luaL_Reg mathx_funcs[] = {
    { "add",       l_add },
    { "divmod",    l_divmod },
    { "sum_table", l_sum_table },
    { NULL, NULL }    /* 哨兵，luaL_register 必备 */
};

/* 5) 模块入口：require "mathx" 时 Lua 会找 luaopen_mathx 并调用 ------- */
int luaopen_mathx(lua_State *L) {
    /* Lua 5.1 用 luaL_register；它会创建一个 table 并把函数表批量注册进去
       同时把这个 table 也设到全局/package.loaded（具体行为见 5.1 文档）
       LuaJIT 兼容此 API */
    luaL_register(L, "mathx", mathx_funcs);
    return 1;
}
