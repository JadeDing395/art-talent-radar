#!/bin/bash
# 后台启动 TalentCompass，并在 /scan 就绪后打开浏览器。

set -euo pipefail

PROJECT_DIR="/Users/jade/Desktop/DD/TalentCompass"
PORT="3210"
URL="http://127.0.0.1:${PORT}/scan"
LOG_DIR="${PROJECT_DIR}/logs"
LOG_FILE="${LOG_DIR}/scouter-launcher.log"

mkdir -p "${LOG_DIR}"
touch "${LOG_FILE}"

log() {
  printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "${LOG_FILE}"
}

fail() {
  log "ERROR: $*"
  printf 'Scouter 启动失败：%s\n日志：%s' "$*" "${LOG_FILE}" >&2
  exit 1
}

healthcheck() {
  /usr/bin/curl --fail --silent --show-error --connect-timeout 1 --max-time 3 \
    --output /dev/null "${URL}"
}

process_belongs_to_project() {
  local pid="$1"
  local command cwd

  command="$(/bin/ps -p "${pid}" -o command= 2>/dev/null || true)"
  cwd="$(/usr/sbin/lsof -a -p "${pid}" -d cwd -Fn 2>/dev/null | /usr/bin/sed -n 's/^n//p' | /usr/bin/head -n 1)"

  [[ "${command}" == *"${PROJECT_DIR}"* || "${cwd}" == "${PROJECT_DIR}" ]]
}

listening_pids() {
  /usr/sbin/lsof -nP -t -iTCP:"${PORT}" -sTCP:LISTEN 2>/dev/null || true
}

stop_stale_project_listener() {
  local pid
  local pids

  pids="$(listening_pids)"
  [[ -n "${pids}" ]] || return 0

  while IFS= read -r pid; do
    [[ -n "${pid}" ]] || continue
    if ! process_belongs_to_project "${pid}"; then
      fail "端口 ${PORT} 正被其他应用占用（PID ${pid}）；为避免影响其他项目，Scouter 没有停止它。"
    fi
    log "Stopping stale TalentCompass listener PID ${pid} on port ${PORT}."
    /bin/kill -TERM "${pid}" 2>/dev/null || true
  done <<< "${pids}"

  for _ in {1..8}; do
    [[ -z "$(listening_pids)" ]] && return 0
    /bin/sleep 1
  done

  # Next 的孤儿开发子进程有时不会响应 TERM。再次确认归属后才强制结束，
  # 避免影响任何其他项目。
  pids="$(listening_pids)"
  while IFS= read -r pid; do
    [[ -n "${pid}" ]] || continue
    if ! process_belongs_to_project "${pid}"; then
      fail "端口 ${PORT} 在等待期间被其他应用占用；为避免影响其他项目，Scouter 没有停止它。"
    fi
    log "Force-stopping confirmed stale TalentCompass listener PID ${pid}."
    /bin/kill -KILL "${pid}" 2>/dev/null || true
  done <<< "${pids}"

  for _ in {1..5}; do
    [[ -z "$(listening_pids)" ]] && return 0
    /bin/sleep 1
  done

  fail "TalentCompass 的旧进程仍占用端口 ${PORT}，请稍后重试。"
}

export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:${PATH}"

if ! command -v node >/dev/null 2>&1 && [[ -s "${HOME}/.nvm/nvm.sh" ]]; then
  # shellcheck disable=SC1090
  . "${HOME}/.nvm/nvm.sh"
fi

command -v node >/dev/null 2>&1 || fail "找不到 Node.js。请安装 Node.js 20 或更高版本后重试。"
command -v npm >/dev/null 2>&1 || fail "找不到 npm。请重新安装 Node.js 后重试。"

if healthcheck; then
  log "${URL} is already healthy; opening browser."
  /usr/bin/open "${URL}" || fail "无法打开默认浏览器。"
  exit 0
fi

stop_stale_project_listener

if [[ ! -x "${PROJECT_DIR}/node_modules/.bin/next" ]]; then
  log "Dependencies are missing; running npm install."
  (cd "${PROJECT_DIR}" && npm install >> "${LOG_FILE}" 2>&1) || fail "依赖安装失败。"
fi

log "Starting TalentCompass on port ${PORT}."
(
  cd "${PROJECT_DIR}"
  exec nohup env RADAR_MULTI_USER=true PORT="${PORT}" npm run dev >> "${LOG_FILE}" 2>&1
) &

for _ in {1..60}; do
  if healthcheck; then
    log "${URL} is healthy; opening browser."
    /usr/bin/open "${URL}" || fail "服务已启动，但无法打开默认浏览器。"
    exit 0
  fi
  /bin/sleep 1
done

fail "服务在 60 秒内未就绪。"
