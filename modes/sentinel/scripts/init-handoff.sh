#!/usr/bin/env bash
# 为一个项目建 Sentinel 交接区。
#
#   ./scripts/init-handoff.sh <项目根> [交接区路径]
#
# 默认交接区：<项目父目录>/.<项目名>-sentinel
# 例如  ~/projects/litepan  ->  ~/projects/.litepan-sentinel
#
# 交接区是 Sentinel 会话的工作区：项目只读，写只落在这里。

set -euo pipefail

if [ $# -lt 1 ]; then
  echo "用法: $0 <项目根> [交接区路径]" >&2
  exit 2
fi

PROJECT_ROOT="$(cd "$1" 2>/dev/null && pwd)" || {
  echo "[x] 项目目录不存在: $1" >&2
  exit 1
}

PROJECT_NAME="$(basename "$PROJECT_ROOT")"
PARENT="$(dirname "$PROJECT_ROOT")"
HANDOFF="${2:-$PARENT/.$PROJECT_NAME-sentinel}"

if [ -e "$HANDOFF" ]; then
  echo "[!] 交接区已存在: $HANDOFF"
else
  mkdir -p "$HANDOFF"
  echo "==> 已创建交接区: $HANDOFF"
fi

# 不覆盖已有配置：交接区可能已经记录了 brief 等选择
CFG="$HANDOFF/project.yml"
if [ -f "$CFG" ]; then
  echo "[!] $CFG 已存在，未改动"
else
  cat > "$CFG" <<EOF
name: $PROJECT_NAME
mode: use              # use = 这个交接区用来管别的项目
project_root: $PROJECT_ROOT
brief: short           # short = 简洁版任务书；full = 完整版
EOF
  echo "==> 已写入 $CFG"
fi

cat <<EOF

下一步：
  1. 开新的 DSH 会话，模式选 Sentinel
  2. 工作区指向：$HANDOFF
     ——不是 $PROJECT_ROOT，这是「项目只读」的实现方式
  3. 会话里说「出任务书」或「审一下」

注意：交接区没有技术手段阻止 Codex 访问，也没有手段阻止 Sentinel 写项目。
      边界靠工作区设对，这一步没有兜底。
EOF
