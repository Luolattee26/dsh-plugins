#!/usr/bin/env bash
# 安装后自检：逐项检查 Sentinel 模式是否真的可用。
# 只读，不修改任何东西。
#
#   ./scripts/verify.sh [profile名]

set -uo pipefail

PROFILE="${1:-${DSH_PROFILE:-desktop}}"
DSH_HOME="${DSH_HOME:-$HOME/.dsh}"
PROFILE_DIR="$DSH_HOME/profiles/$PROFILE"
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODE_DIR="$REPO_DIR/modes/sentinel"
SKILL_LINK="$DSH_HOME/skills/sentinel"

pass=0; fail=0; warn=0
ok()   { printf '  \033[32m[ok]\033[0m %s\n' "$*"; pass=$((pass+1)); }
bad()  { printf '  \033[31m[!!]\033[0m %s\n' "$*"; fail=$((fail+1)); }
soft() { printf '  \033[33m[~ ]\033[0m %s\n' "$*"; warn=$((warn+1)); }

echo "== dsh 命令"
if command -v dsh >/dev/null 2>&1; then ok "dsh: $(command -v dsh)"; else bad "找不到 dsh"; fi

echo "== profile '$PROFILE'"
if [ -d "$PROFILE_DIR" ]; then ok "$PROFILE_DIR"; else bad "profile 不存在"; fi
if [ -f "$PROFILE_DIR/package.json" ]; then
  if grep -q 'dsh-sentinel-preset' "$PROFILE_DIR/package.json"; then
    ok "package.json 含 dsh-sentinel-preset"
  else
    bad "package.json 未登记 dsh-sentinel-preset"
  fi
  if grep -q '"bundles"' "$PROFILE_DIR/package.json"; then
    if grep -q '"@local/dsh-sentinel-preset"' "$PROFILE_DIR/package.json"; then
      ok "dsh.profile.bundles 已包含"
    else
      bad "dsh.profile.bundles 缺 @local/dsh-sentinel-preset"
    fi
  else
    soft "package.json 没有 dsh.profile.bundles 字段"
  fi
fi

echo "== bundle 文件"
for f in package.json cordis.patch.yml skills/sentinel/SKILL.md; do
  [ -f "$MODE_DIR/$f" ] && ok "$f" || bad "缺 $f"
done

echo "== skill 链接"
if [ -L "$SKILL_LINK" ]; then
  target="$(readlink "$SKILL_LINK")"
  if [ -f "$target/SKILL.md" ]; then ok "-> $target"; else bad "链接指向无效: $target"; fi
elif [ -e "$SKILL_LINK" ]; then
  soft "$SKILL_LINK 存在但不是链接"
else
  bad "缺 $SKILL_LINK"
fi

echo "== preset 是否被 DSH 装载"
if command -v dsh >/dev/null 2>&1; then
  if dsh --profile "$PROFILE" --dump-config 2>/dev/null | grep -q 'preset-sentinel'; then
    ok "dump-config 里有 preset-sentinel"
  else
    bad "dump-config 里没有 preset-sentinel（重启 DSH 后再试）"
  fi
fi

echo "== rollout 工具"
BIN_DIR="$MODE_DIR/skills/sentinel/scripts/bin"
case "$(uname -s)" in
  Darwin) ARCH="$(uname -m)"; [ "$ARCH" = "arm64" ] && T="$BIN_DIR/codex-rollout-darwin-arm64" || T="$BIN_DIR/codex-rollout-darwin-amd64" ;;
  *) T="$BIN_DIR/codex-rollout-linux-amd64" ;;
esac
if [ -x "$T" ]; then
  if out="$("$T" selftest 2>&1)"; then
    ok "selftest 通过"
    echo "$out" | sed 's/^/      /'
  else
    # selftest 失败不一定是安装问题：未用过 Codex 时找不到记录是正常的
    if echo "$out" | grep -q '未找到任何 rollout'; then
      soft "没有 Codex 记录（用过 Codex 后会有）"
    else
      bad "selftest 未通过：$out"
    fi
  fi
else
  bad "$T 不可执行（chmod +x？）"
fi

echo
echo "────────────────────────────"
printf '通过 %d，失败 %d，提示 %d\n' "$pass" "$fail" "$warn"
[ "$fail" -eq 0 ] && echo "安装看起来是好的。" || echo "有失败项，见上。"
exit $([ "$fail" -eq 0 ] && echo 0 || echo 1)
