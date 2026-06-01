# LuaJIT 2.1 学习镜像 —— 游戏服务端工业界标准
# alpine 体积小；带 luarocks 方便后续装库
FROM alpine:3.19

RUN apk add --no-cache \
    luajit \
    lua5.1 \
    lua5.1-dev \
    luarocks5.1 \
    build-base \
    && ln -sf /usr/bin/luarocks-5.1 /usr/local/bin/luarocks

# 工作目录映射到容器内 /app
WORKDIR /app

# 默认入口：进入容器交互；具体跑哪一课由 make / docker run 命令指定
CMD ["sh"]
