# Makefile —— 学习入口
# 用法：
#   make build           # 第一次先构建镜像
#   make lesson-01       # 跑第 01 课
#   make shell           # 进入容器手动玩
#   make check           # 语法检查所有课
#
# Windows 提示：装 GNU Make（scoop install make）或在 WSL 内执行；
#               不想用 make，直接看每条命令对应的 docker 调用即可。

DC      := docker compose
RUN     := $(DC) run --rm lua
LUAJIT  := luajit

.PHONY: build shell check clean
build:
	$(DC) build

shell:
	$(RUN) sh

check:
	@for f in lessons/*.lua lessons/08-modules/*.lua lessons/12-hotfix/*.lua lessons/14-server/*.lua; do \
		echo "== syntax: $$f"; \
		$(RUN) $(LUAJIT) -bl "$$f" /dev/null >/dev/null || exit 1; \
	done
	@echo "all lessons: syntax OK"

clean:
	$(DC) down --rmi local --volumes --remove-orphans

# === 课程入口 ===========================================================
# 每课一行；命名与 lessons/NN-xxx.lua 对齐
lesson-01:
	$(RUN) $(LUAJIT) lessons/01-types-and-control.lua

lesson-02:
	$(RUN) $(LUAJIT) lessons/02-table.lua

lesson-03:
	$(RUN) $(LUAJIT) lessons/03-functions.lua

lesson-04:
	$(RUN) $(LUAJIT) lessons/04-string-pattern.lua

lesson-05:
	$(RUN) $(LUAJIT) lessons/05-metatable-oo.lua

lesson-06:
	$(RUN) $(LUAJIT) lessons/06-closure.lua

lesson-07:
	$(RUN) $(LUAJIT) lessons/07-coroutine.lua

lesson-08:
	$(RUN) $(LUAJIT) lessons/08-module.lua

lesson-09:
	$(RUN) $(LUAJIT) lessons/09-pcall.lua

lesson-10:
	$(RUN) sh -c "gcc -O2 -fPIC -shared -I/usr/include/luajit-2.1 \
	    lessons/10-cmod/mathx.c -o lessons/10-cmod/mathx.so && \
	    $(LUAJIT) lessons/10-c-embedding.lua"

lesson-11:
	$(RUN) $(LUAJIT) lessons/11-luajit-ffi.lua

lesson-12:
	$(RUN) $(LUAJIT) lessons/12-hotfix.lua

lesson-13:
	$(RUN) $(LUAJIT) lessons/13-actor-mini-skynet.lua

lesson-14:
	$(RUN) $(LUAJIT) lessons/14-game-server-demo.lua
