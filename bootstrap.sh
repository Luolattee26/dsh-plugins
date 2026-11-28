#!/usr/bin/env bash
# DSH Plugins 引导安装器
#
#   curl -fsSL https://raw.githubusercontent.com/Luolattee26/dsh-plugins/main/bootstrap.sh | bash
#
# 做的事只有三件：把仓库取到临时目录、跑它的 install.sh、删掉临时目录。
# 所以不需要决定把它 clone 到哪，装完也不会在磁盘上留副本。
#
# 参数原样传给 install.sh，例如：
#   ./bootstrap.sh --uninstall
#
# 环境变量：
#   DSH_PLUGINS_REPO   换仓库 / 本地路径（默认 GitHub）
#   DSH_PLUGINS_REF    换分支（默认 main）
#   DSH_PLUGINS_KEEP=1 装完保留临时目录

set -euo pipefail

REPO="${DSH_PLUGINS_REPO:-https://github.com/Luolattee26/dsh-plugins.git}"
REF="${DSH_PLUGINS_REF:-main}"

if ! command -v git >/dev/null 2>&1; then
  echo '找不到 git。先装 Git，或自己下载这个仓库再跑 install.sh。' >&2
  exit 1
fi

TMP="$(mktemp -d)"
cleanup() {
  if [ "${DSH_PLUGINS_KEEP:-0}" = "1" ]; then
    echo "    临时目录留在这里：$TMP"
  else
    rm -rf "$TMP"
  fi
}
trap cleanup EXIT

echo "==> 取一份代码：$REPO（$REF）"
git clone --quiet --depth 1 --branch "$REF" "$REPO" "$TMP/repo"
bash "$TMP/repo/install.sh" "$@"
