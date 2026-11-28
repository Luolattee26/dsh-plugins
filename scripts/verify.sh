#!/usr/bin/env bash
# 安装后自检：逐项检查这个仓库里的东西是否真的可用。只读，不修改任何东西。
#
#   ./scripts/verify.sh [profile名]
#
# 两种装法都认：一键方式（~/.dsh/modes + home 补丁层）和插件包方式（profile 依赖）。
# desktop profile 的配置只有 DSH 桌面应用能读，所以这一项在 desktop 上不跑 --dump-config。

set -uo pipefail

PROFILE="${1:-${DSH_PROFILE:-desktop}}"
DSH_HOME="${DSH_HOME:-$HOME/.dsh}"
PROFILE_DIR="$DSH_HOME/profiles/$PROFILE"
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SKILLS_ROOT="$DSH_HOME/skills"
MODES_ROOT="$DSH_HOME/modes"
HOME_PATCH="$DSH_HOME/cordis.patch.yml"
IS_DESKTOP=0
[ "$(printf '%s' "$PROFILE" | tr '[:upper:]' '[:lower:]')" = "desktop" ] && IS_DESKTOP=1

NAME='sentinel'
BUNDLE='@local/dsh-sentinel-preset'
PRESET='preset-sentinel'
INSTALLED="$MODES_ROOT/$NAME"

pass=0; fail=0; warn=0
ok()   { printf '  \033[32m[ok]\033[0m %s\n' "$*"; pass=$((pass+1)); }
bad()  { printf '  \033[31m[!!]\033[0m %s\n' "$*"; fail=$((fail+1)); }
soft() { printf '  \033[33m[~ ]\033[0m %s\n' "$*"; warn=$((warn+1)); }

dep_spec() {
  local file="$1" pkg="$2"
  [ -f "$file" ] || return 0
  sed -n 's|.*"'"$pkg"'"[[:space:]]*:[[:space:]]*"\([^"]*\)".*|\1|p' "$file" | head -n 1
}

bundles_has() {
  local file="$1" pkg="$2"
  [ -f "$file" ] || return 1
  awk -v pkg="\"$pkg\"" '
    /"bundles"/ { inb = 1 }
    inb && index($0, pkg) > 0 { found = 1 }
    inb && /\]/ { inb = 0 }
    END { exit(found ? 0 : 1) }' "$file"
}

norm_spec() { printf '%s' "$1" | sed 's/^link://; s#\\#/#g; s#/*$##'; }

echo '== dsh 命令'
if command -v dsh >/dev/null 2>&1; then
  ok "dsh: $(command -v dsh)"
elif [ "$IS_DESKTOP" -eq 1 ]; then
  soft '没有 dsh 命令（一键方式用不到它）'
else
  bad '找不到 dsh 命令'
fi

echo "== profile '$PROFILE'"
if [ -d "$PROFILE_DIR" ]; then ok "$PROFILE_DIR"; else soft '没有这个 profile（一键方式不需要它）'; fi

echo '== 安装方式'

patch_block=0
[ -f "$HOME_PATCH" ] && grep -qF "# >>> dsh-plugins:$NAME" "$HOME_PATCH" && patch_block=1
patch_files=0
[ -f "$INSTALLED/package.json" ] && patch_files=1
skill="$SKILLS_ROOT/$NAME"
skill_ok=0
[ -f "$skill/SKILL.md" ] && skill_ok=1

spec="$(dep_spec "$PROFILE_DIR/package.json" "$BUNDLE" || true)"
bundle_on=0
[ -n "$spec" ] && bundle_on=1

if [ "$patch_block" -eq 1 ] && [ "$patch_files" -eq 1 ] && [ "$skill_ok" -eq 1 ] && [ "$bundle_on" -eq 1 ]; then
  bad '两种装法都在：preset 会重复。跑 ./install.sh --uninstall 把一键那份清掉，或到「插件」页卸掉插件包那份'
elif [ "$patch_block" -eq 1 ] && [ "$patch_files" -eq 1 ] && [ "$skill_ok" -eq 1 ]; then
  ok '一键方式已装'
  ok "登记：$HOME_PATCH"
  ok "模式文件：$INSTALLED"
  ok "skill：$skill"
elif [ "$bundle_on" -eq 1 ]; then
  ok '插件包方式已装'
  ok "依赖指向：$(norm_spec "$spec")"
  if bundles_has "$PROFILE_DIR/package.json" "$BUNDLE"; then ok '启动列表里有它'
  else soft 'dsh.profile.bundles 可能缺它（重启后模式下拉里不会出现）'; fi
  if [ -e "$PROFILE_DIR/node_modules/$BUNDLE" ]; then ok 'node_modules 里有它'
  else bad 'node_modules 里没有它（依赖没装成）'; fi
  if [ "$skill_ok" -eq 1 ]; then ok "skill：$skill"; else bad "缺 skill 链接 $skill"; fi
elif [ "$patch_block" -eq 1 ] || [ "$patch_files" -eq 1 ]; then
  bad '一键方式只装了一半：跑一遍 ./install.sh 补齐（或 --uninstall 清掉）'
else
  bad '没装。跑 ./install.sh；或按 docs/install.md 用插件包方式'
fi

rollout_dir="$REPO_DIR/modes/sentinel/skills/sentinel"
[ "$patch_files" -eq 1 ] && rollout_dir="$INSTALLED/skills/sentinel"

echo '== 交接区脚本'
if [ -f "$MODES_ROOT/sentinel/scripts/init-handoff.sh" ]; then
  ok "$MODES_ROOT/sentinel/scripts/init-handoff.sh"
elif [ -f "$REPO_DIR/modes/sentinel/scripts/init-handoff.sh" ]; then
  ok '仓库里的 modes/sentinel/scripts/init-handoff.sh'
else
  soft '没找到 init-handoff.sh'
fi

echo '== rollout 工具'
case "$(uname -s)" in
  Darwin) [ "$(uname -m)" = "arm64" ] && tool="$rollout_dir/scripts/bin/codex-rollout-darwin-arm64" || tool="$rollout_dir/scripts/bin/codex-rollout-darwin-amd64" ;;
  *) tool="$rollout_dir/scripts/bin/codex-rollout-linux-amd64" ;;
esac
if [ -x "$tool" ]; then
  if out="$("$tool" selftest 2>&1)"; then ok 'selftest 通过'
  elif echo "$out" | grep -q '未找到任何 rollout'; then soft '没有 Codex 记录（用过 Codex 后会有）'
  else bad "selftest 未通过：$out"; fi
else
  bad "$tool 不可执行（chmod +x？）"
fi

echo '== 配置里有没有它'
if [ "$IS_DESKTOP" -eq 1 ]; then
  soft 'preset 由应用读取：重启 DSH 后新建会话，看模式下拉里有没有 Sentinel'
elif command -v dsh >/dev/null 2>&1; then
  dsh --profile "$PROFILE" --dump-config 2>/dev/null | grep -q "$PRESET" \
    && ok "dump-config 含 $PRESET" || bad "dump-config 缺 $PRESET（重启 DSH 后再试）"
else
  soft '没有 dsh，跳过'
fi

echo
echo "────────────────────────────"
printf '通过 %d，失败 %d，提示 %d\n' "$pass" "$fail" "$warn"
[ "$fail" -eq 0 ] && echo "安装看起来是好的。" || echo "有失败项，见上。"
exit $([ "$fail" -eq 0 ] && echo 0 || echo 1)
