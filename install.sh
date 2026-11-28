#!/usr/bin/env bash
# DSH Sentinel 安装脚本（macOS / Linux）
#
# 做四件事：
#   1. 把 modes/sentinel 作为 bundle 链接进 DSH profile
#   2. 把 skill 链接进 ~/.dsh/skills/sentinel（DSH 的默认用户技能根）
#   3. 给二进制加执行权限（macOS 首次运行还要去掉 quarantine）
#   4. 自检：preset 出现在 profile 里、rollout 工具能跑
#
# 幂等：重复运行只会刷新链接。
# 卸载：./install.sh --uninstall

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MODE_DIR="$REPO_DIR/modes/sentinel"
PROFILE="${DSH_PROFILE:-desktop}"
DSH_HOME="${DSH_HOME:-$HOME/.dsh}"
PROFILE_DIR="$DSH_HOME/profiles/$PROFILE"
SKILLS_ROOT="$DSH_HOME/skills"

info() { printf '\033[36m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[33m[!]\033[0m %s\n' "$*"; }
die()  { printf '\033[31m[x]\033[0m %s\n' "$*" >&2; exit 1; }

# ---------- 卸载 ----------

if [ "${1:-}" = "--uninstall" ]; then
  info "从 profile '$PROFILE' 移除 sentinel bundle"
  if [ -f "$PROFILE_DIR/package.json" ]; then
    ( cd "$PROFILE_DIR" && dsh plugin --profile "$PROFILE" remove @local/dsh-sentinel-preset ) \
      || warn "dsh plugin remove 失败，可手动编辑 $PROFILE_DIR/package.json"
  else
    warn "找不到 $PROFILE_DIR/package.json"
  fi
  if [ -L "$SKILLS_ROOT/sentinel" ]; then
    rm -f "$SKILLS_ROOT/sentinel"
    info "已移除 skill 链接"
  fi
  info "完成。仓库目录可自行删除。"
  exit 0
fi

# ---------- 前置检查 ----------

info "仓库位置: $REPO_DIR"
[ -d "$MODE_DIR" ] || die "找不到 $MODE_DIR，请在仓库根目录运行"

if ! command -v dsh >/dev/null 2>&1; then
  die "找不到 dsh 命令。请先安装 DeepSeek Harness，或把 dsh 加入 PATH。"
fi
info "dsh: $(command -v dsh)"

if [ ! -d "$PROFILE_DIR" ]; then
  die "找不到 profile '$PROFILE'（$PROFILE_DIR）。
可先创建：dsh --profile $PROFILE --from-default-profile web
或用 --profile 指定已有 profile：DSH_PROFILE=<名字> ./install.sh"
fi

# ---------- 1. 链接 bundle 进 profile ----------

info "把 sentinel bundle 链入 profile '$PROFILE'"
# dsh plugin 转发给 pnpm；对一个本地目录执行 add 会写成 link: 依赖
( cd "$PROFILE_DIR" && dsh plugin --profile "$PROFILE" add "$MODE_DIR" ) \
  || die "dsh plugin add 失败。可手动在 $PROFILE_DIR 执行 pnpm add link:$MODE_DIR"

# 注册到 dsh.profile.bundles（add 只装依赖，不一定登记 bundle）
if ! grep -q 'dsh-sentinel-preset' "$PROFILE_DIR/package.json"; then
  warn "package.json 里没有 dsh-sentinel-preset，需手动把 \"@local/dsh-sentinel-preset\" 加入 dsh.profile.bundles"
else
  info "package.json 已登记"
fi

# ---------- 2. 链接 skill ----------

info "链接 skill 到 $SKILLS_ROOT/sentinel"
mkdir -p "$SKILLS_ROOT"
if [ -e "$SKILLS_ROOT/sentinel" ] && [ ! -L "$SKILLS_ROOT/sentinel" ]; then
  warn "$SKILLS_ROOT/sentinel 已存在且不是链接，跳过（如需替换请先手动移走）"
else
  ln -sfn "$MODE_DIR/skills/sentinel" "$SKILLS_ROOT/sentinel"
  info "已链接 -> $MODE_DIR/skills/sentinel"
fi

# ---------- 3. 二进制权限 ----------

BIN_DIR="$MODE_DIR/skills/sentinel/scripts/bin"
if [ -d "$BIN_DIR" ]; then
  chmod +x "$BIN_DIR"/codex-rollout-* 2>/dev/null || true
  case "$(uname -s)" in
    Darwin)
      # Gatekeeper：去掉下载标记，否则首次运行会被拦
      xattr -d com.apple.quarantine "$BIN_DIR"/codex-rollout-darwin-* 2>/dev/null || true
      ARCH="$(uname -m)"
      if [ "$ARCH" = "arm64" ]; then TOOL="$BIN_DIR/codex-rollout-darwin-arm64"
      else TOOL="$BIN_DIR/codex-rollout-darwin-amd64"; fi
      ;;
    *)
      TOOL="$BIN_DIR/codex-rollout-linux-amd64"
      ;;
  esac
  info "rollout 工具: $TOOL"
else
  warn "找不到 $BIN_DIR，跳过权限设置"
  TOOL=""
fi

# ---------- 4. 自检 ----------

info "自检：preset 是否被 DSH 识别"
if dsh --profile "$PROFILE" --dump-config 2>/dev/null | grep -q 'preset-sentinel'; then
  info "preset-sentinel 已出现在 profile 配置里"
else
  warn "dump-config 里没看到 preset-sentinel。
检查 $PROFILE_DIR/package.json 的 dsh.profile.bundles 是否包含 \"@local/dsh-sentinel-preset\"，
然后重启 DSH。"
fi

if [ -n "${TOOL:-}" ] && [ -x "$TOOL" ]; then
  info "自检：rollout 工具"
  if "$TOOL" selftest >/dev/null 2>&1; then
    info "selftest 通过"
  else
    warn "selftest 未通过，手动看详情：$TOOL selftest"
  fi
fi

cat <<'EOF'

────────────────────────────────────────
安装完成。

接下来：
  1. 重启 DSH（preset 在启动时读取）
  2. 新建会话，模式选 Sentinel
  3. 工作区指向「交接区」，不是项目目录
     （交接区可这样建：./scripts/init-handoff.sh <项目根>）

验证：
  dsh --profile desktop --dump-config | grep preset-sentinel
────────────────────────────────────────
EOF
