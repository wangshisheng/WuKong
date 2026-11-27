#!/usr/bin/env bash
# =============================================================================
# entrypoint.sh —— 一个容器同时提供两样东西
#
#   3838  主界面（WuKong 的整套 pipeline：上传数据 → 手动分析 → LLM 辅助）
#   3839  模块启动器（72 个模块，点一下就开，替代 RStudio 的 "Run module"）
#   3870-3879  模块实例的实际端口（由启动器按需占用，需一并映射）
#
# 为什么不用 supervisor/s6：只有两个常驻进程，bash + wait 就够，
# 少一层依赖也少一个出问题的地方。任一进程退出则容器退出，便于 docker 重启策略接管。
# =============================================================================
set -uo pipefail

PORT_MAIN="${WK_PORT_MAIN:-3838}"
PORT_LAUNCH="${WK_PORT_LAUNCHER:-3839}"

echo "=============================================================="
echo " WuKong 1.5.1"
echo "   主界面      http://<host>:${PORT_MAIN}"
echo "   模块启动器  http://<host>:${PORT_LAUNCH}"
echo "   模块端口    ${PORT_BASE:-3870}-3879（用启动器时按需占用）"
echo "   R $(R --version | head -1 | sed 's/^R version //; s/ .*//')"
echo "=============================================================="

# 1) 主界面
R -s -e "shiny::runApp(system.file('home', package = 'WuKong'), \
                      host = '0.0.0.0', port = ${PORT_MAIN}, launch.browser = FALSE)" &
MAIN_PID=$!

# 2) 模块启动器（失败不影响主界面，只是少了"点开模块"的入口）
Rscript /opt/wukong/docker/module_launcher.R "$PORT_LAUNCH" &
LAUNCH_PID=$!

shutdown() {
  echo "[entrypoint] 收到退出信号，停止子进程..."
  kill "$MAIN_PID" "$LAUNCH_PID" 2>/dev/null || true
  wait 2>/dev/null || true
  exit 0
}
trap shutdown INT TERM

# 任一进程先退出就整体退出（避免"半死"状态难排查）
while kill -0 "$MAIN_PID" 2>/dev/null && kill -0 "$LAUNCH_PID" 2>/dev/null; do
  sleep 2
done

echo "[entrypoint] 有子进程已退出，容器关闭。"
shutdown
