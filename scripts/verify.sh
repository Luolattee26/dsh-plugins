#!/usr/bin/env bash
# 安装后自检：逐项检查这个仓库里的东西是否真的可用。只读，不修改任何东西。
#
#   ./scripts/verify.sh [profile名]

set -uo pipefail

PROFILE="${1:-${DSH_PROFILE:-desktop}}"
DSH_HOME="${DSH_HOME:-$HOME/.dsh}"
PROFILE_DIR="$DSH_HOME/profiles/$PROFILE"
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SKILLS_ROOT="$DSH_HOME/skills"

pass=0; fail=0; warn=0
ok()   { printf '  \033[32m[ok]\033[0m %s\n' "$*"; pass=$((pass+1)); }
bad()  { printf '  \033[31m[!!]\033[0m %s\n' "$*"; fail=$((fail+1)); }
soft() { printf '  \033[33m[~ ]\033[0m %s\n' "$*"; warn=$((warn+1)); }

echo "== dsh 命令"
if command -v dsh >/dev/null 2>&1; then ok "dsh: $(command -v dsh)"; else bad "找不到 dsh"; fi

echo "== profile '$PROFILE'"
if [ -d "$PROFILE_DIR" ]; then ok "$PROFILE_DIR"; else bad "profile 不存在"; fi

echo "== 仓库条目"
check_mode() {
  local name="$1" pkg="$2" preset="$3"
  local dir="$REPO_DIR/modes/$name"
  [ -f "$dir/package.json" ] && ok "modes/$name/package.json" || bad "缺 modes/$name/package.json"
  [ -f "$dir/cordis.patch.yml" ] && ok "modes/$name/cordis.patch.yml" || bad "缺 modes/$name/cordis.patch.yml"

  if [ -f "$PROFILE_DIR/package.json" ]; then
    grep -q "$(printf '%s' "$pkg" | sed 's/[.]/\\./g')" "$PROFILE_DIR/package.json" \
      && ok "profile 依赖含 $pkg" || bad "profile 依赖缺 $pkg"
    grep -q "\"$(printf '%s' "$pkg" | sed 's/[.]/\\./g')\"" "$PROFILE_DIR/package.json" \
      && ok "bundles 含 $pkg" || soft "dsh.profile.bundles 可能缺 $pkg"
  fi

  if [ -L "$SKILLS_ROOT/$name" ]; then
    local target; target="$(readlink "$SKILLS_ROOT/$name")"
    [ -f "$target/SKILL.md" ] && ok "skill 链接 -> $target" || bad "skill 链接指向无效: $target"
  else
    bad "缺 skill 链接 $SKILLS_ROOT/$name"
  fi

  if command -v dsh >/dev/null 2>&1; then
    dsh --profile "$PROFILE" --dump-config 2>/dev/null | grep -q "$preset" \
      && ok "dump-config 含 $preset" || bad "dump-config 缺 $preset（重启 DSH 后再试）"
  fi

  # rollout 工具（sentinel 特有）
  local bindir="$dir/skills/$name/scripts/bin"
  if [ -d "$bindir" ]; then
    local tool
    case "$(uname -s)" in
      Darwin) [ "$(uname -m)" = "arm64" ] && tool="$bindir/codex-rollout-darwin-arm64" || tool="$bindir/codex-rollout-darwin-amd64" ;;
      *) tool="$bindir/codex-rollout-linux-amd64" ;;
    esac
    if [ -x "$tool" ]; then
      local out
      if out="$("$tool" selftest 2>&1)"; then
        ok "rollout selftest 通过"
      elif echo "$out" | grep -q '未找到任何 rollout'; then
        soft "没有 Codex 记录（用过 Codex 后会有）"
      else
        bad "rollout selftest 未通过：$out"
      fi
    else
      bad "$tool 不可执行（chmod +x？）"
    fi
  fi
}

check_mode sentinel '@local/dsh-sentinel-preset' 'preset-sentinel'

echo
echo "────────────────────────────"
printf '通过 %d，失败 %d，提示 %d\n' "$pass" "$fail" "$warn"
[ "$fail" -eq 0 ] && echo "安装看起来是好的。" || echo "有失败项，见上。"
exit $([ "$fail" -eq 0 ] && echo 0 || echo 1)
