#!/usr/bin/env bash
# DSH Plugins 总安装器
#
#   ./install.sh                    安装全部
#   ./install.sh sentinel           只装 sentinel
#   ./install.sh --uninstall        卸载全部
#   ./install.sh --uninstall sentinel
#   ./install.sh --list             列出可装项
#
# 每个条目是一个 bundle（目录里有 package.json + cordis.patch.yml），
# 装进 DSH profile 的方式是 pnpm 的 link: 依赖 + 登记到 dsh.profile.bundles。

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROFILE="${DSH_PROFILE:-desktop}"
DSH_HOME="${DSH_HOME:-$HOME/.dsh}"
PROFILE_DIR="$DSH_HOME/profiles/$PROFILE"
SKILLS_ROOT="$DSH_HOME/skills"

# 条目表：type|display|path|bundle-name
MODES=(
  "mode|sentinel|modes/sentinel|@local/dsh-sentinel-preset"
)
PLUGINS=()

info() { printf '\033[36m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[33m[!]\033[0m %s\n' "$*"; }
die()  { printf '\033[31m[x]\033[0m %s\n' "$*" >&2; exit 1; }

all_entries() {
  local e
  for e in "${MODES[@]}"; do echo "$e"; done
  for e in "${PLUGINS[@]+"${PLUGINS[@]}"}"; do echo "$e"; done
}

find_entry() {
  local want="$1" e name
  # 逐行读，避免 `for x in $(...)` 在路径含空格时被拆词
  while IFS= read -r e; do
    name="$(printf '%s' "$e" | cut -d'|' -f2)"
    if [ "$name" = "$want" ]; then
      printf '%s\n' "$e"
      return 0
    fi
  done <<EOF
$(all_entries)
EOF
  return 1
}

require_dsh() {
  command -v dsh >/dev/null 2>&1 || die "找不到 dsh 命令。请先安装 DeepSeek Harness，或把 dsh 加入 PATH。"
  [ -d "$PROFILE_DIR" ] || die "找不到 profile '$PROFILE'（$PROFILE_DIR）
创建：dsh --profile $PROFILE --from-default-profile web
或换一个：DSH_PROFILE=<名字> ./install.sh"
}

# ---------- 动作 ----------

do_list() {
  printf '%-10s %-10s %s\n' "名称" "类型" "路径"
  local e type name
  while IFS= read -r e; do
    [ -z "$e" ] && continue
    type="$(printf '%s' "$e" | cut -d'|' -f1)"
    name="$(printf '%s' "$e" | cut -d'|' -f2)"
    printf '%-10s %-10s %s\n' "$name" "$type" "$(printf '%s' "$e" | cut -d'|' -f3)"
  done <<EOF
$(all_entries)
EOF
  echo
  echo "用法：./install.sh [名称]    ./install.sh --uninstall [名称]"
}

install_entry() {
  local entry="$1"
  local type name path pkg
  type="$(echo "$entry" | cut -d'|' -f1)"
  name="$(echo "$entry" | cut -d'|' -f2)"
  path="$REPO_DIR/$(echo "$entry" | cut -d'|' -f3)"
  pkg="$(echo "$entry" | cut -d'|' -f4)"

  [ -d "$path" ] || { warn "$name: 目录不存在（$path），跳过"; return 0; }
  [ -f "$path/package.json" ] || { warn "$name: 缺 package.json，跳过"; return 0; }

  info "安装 $type '$name'"
  ( cd "$PROFILE_DIR" && dsh plugin --profile "$PROFILE" add "$path" ) \
    || { warn "$name: dsh plugin add 失败，跳过"; return 0; }

  if grep -q "\"$pkg\"" "$PROFILE_DIR/package.json"; then
    info "  $pkg 已登记"
  else
    warn "  package.json 里没有 $pkg —— 需手动加入 dsh.profile.bundles"
  fi

  # mode 的 skill 要链到 DSH 的默认技能根，否则 agent 看不到流程说明
  local skill_src="$path/skills/$name"
  if [ -d "$skill_src" ]; then
    mkdir -p "$SKILLS_ROOT"
    local link="$SKILLS_ROOT/$name"
    if [ -L "$link" ]; then
      ln -sfn "$skill_src" "$link"
      info "  skill 链接已刷新 -> $skill_src"
    elif [ -e "$link" ]; then
      warn "  $link 已存在且不是链接，跳过（如需替换请先手动移走）"
    else
      ln -sfn "$skill_src" "$link"
      info "  skill 已链接 -> $skill_src"
    fi
  fi

  # 平台相关的收尾
  local bin_dir="$skill_src/scripts/bin"
  if [ -d "$bin_dir" ]; then
    chmod +x "$bin_dir"/codex-rollout-* 2>/dev/null || true
    if [ "$(uname -s)" = "Darwin" ]; then
      xattr -d com.apple.quarantine "$bin_dir"/codex-rollout-darwin-* 2>/dev/null || true
    fi
  fi
}

uninstall_entry() {
  local entry="$1"
  local name path pkg
  name="$(echo "$entry" | cut -d'|' -f2)"
  path="$REPO_DIR/$(echo "$entry" | cut -d'|' -f3)"
  pkg="$(echo "$entry" | cut -d'|' -f4)"

  info "卸载 '$name'"
  if [ -f "$PROFILE_DIR/package.json" ]; then
    ( cd "$PROFILE_DIR" && dsh plugin --profile "$PROFILE" remove "$pkg" ) \
      || warn "  dsh plugin remove 失败，可手动编辑 $PROFILE_DIR/package.json"
  fi
  local link="$SKILLS_ROOT/$name"
  [ -L "$link" ] && rm -f "$link" && info "  skill 链接已移除"
}

verify() {
  info "自检"
  if dsh --profile "$PROFILE" --dump-config 2>/dev/null | grep -q 'preset-sentinel'; then
    info "  preset-sentinel 已出现在 profile 配置里"
  else
    warn "  dump-config 里没看到 preset-sentinel。检查 dsh.profile.bundles，然后重启 DSH。"
  fi
}

# ---------- 入口 ----------

UNINSTALL=0
TARGET=""

for arg in "$@"; do
  case "$arg" in
    --help|-h) sed -n '2,12p' "$0"; exit 0 ;;
    --uninstall) UNINSTALL=1 ;;
    --list) do_list; exit 0 ;;
    -*) die "未知选项：$arg" ;;
    *) TARGET="$arg" ;;
  esac
done

if [ -n "$TARGET" ]; then
  ENTRY="$(find_entry "$TARGET")" || die "没有名为 '$TARGET' 的条目。用 --list 看可装项。"
  require_dsh
  if [ "$UNINSTALL" -eq 1 ]; then uninstall_entry "$ENTRY"; else install_entry "$ENTRY"; fi
else
  require_dsh
  while IFS= read -r e; do
    [ -z "$e" ] && continue
    if [ "$UNINSTALL" -eq 1 ]; then uninstall_entry "$e"; else install_entry "$e"; fi
  done <<EOF
$(all_entries)
EOF
fi

[ "$UNINSTALL" -eq 0 ] && verify

cat <<'EOF'

────────────────────────────────────────
下一步：
  1. 重启 DSH（preset 在启动时读取）
  2. 新建会话，模式选 Sentinel
  3. 工作区指向「交接区」，不是项目目录
     建交接区：modes/sentinel/scripts/init-handoff.sh <项目根>
────────────────────────────────────────
EOF
