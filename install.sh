#!/usr/bin/env bash
# DSH Plugins 总安装器
#
#   ./install.sh                    一键装（复制到 ~/.dsh/modes，登记到 ~/.dsh/cordis.patch.yml）
#   ./install.sh sentinel           同上，只装这一个
#   ./install.sh --uninstall        卸载
#   ./install.sh --list             列出可装项
#
#   ./install.sh --bundle           另一种装法：作为插件包装进 profile（会出现在「插件」页，
#                                   代价是仓库目录必须保留）
#   ./install.sh --link             开发用：不复制，skill 直接链到仓库这份
#
# 一键方式不碰 DSH 的插件管理，也不碰 profile 的 package.json：
#   1. 把 modes/<名字> 复制到 $DSH_HOME/modes/<名字>
#   2. 在 $DSH_HOME/cordis.patch.yml（home 补丁层，用户自己的文件）登记这个 preset
#   3. 把 $DSH_HOME/skills/<名字> 链到复制过去的那份
# 所以装完 clone 可以删，DSH 数据目录里也只多出一个 modes/<名字>。
#
# 退出码：0 装好；1 失败；2 还差一步（脚本说清是哪一步）。

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROFILE="${DSH_PROFILE:-desktop}"
DSH_HOME="${DSH_HOME:-$HOME/.dsh}"
PROFILE_DIR="$DSH_HOME/profiles/$PROFILE"
SKILLS_ROOT="$DSH_HOME/skills"
MODES_ROOT="$DSH_HOME/modes"
HOME_PATCH="$DSH_HOME/cordis.patch.yml"

IS_DESKTOP=0
[ "$(printf '%s' "$PROFILE" | tr '[:upper:]' '[:lower:]')" = "desktop" ] && IS_DESKTOP=1

BLOCK_BEGIN='# >>> dsh-plugins:'
BLOCK_END='# <<< dsh-plugins:'

LINK_MODE=0
BUNDLE_MODE=0

# 条目表：类型|名字|目录|bundle|skill目录|preset id|交接区脚本
MODES=(
  "模式|sentinel|modes/sentinel|@local/dsh-sentinel-preset|sentinel|preset-sentinel|init-handoff.sh"
)
PLUGINS=()

banner() { printf '\033[36m==>\033[0m %s\n' "$*"; }
say()    { printf '%s\n' "$*"; }
die()    { printf '\n\033[31m%s\033[0m\n' "$*" >&2; exit 1; }

field() { printf '%s' "$1" | cut -d'|' -f"$2"; }

title_of() { printf '%s' "$1" | awk '{ print toupper(substr($0, 1, 1)) substr($0, 2) }'; }

all_entries() {
  local e
  for e in "${MODES[@]}"; do echo "$e"; done
  for e in "${PLUGINS[@]+"${PLUGINS[@]}"}"; do echo "$e"; done
}

find_entry() {
  local want="$1" e name
  want="$(printf '%s' "$want" | tr '[:upper:]' '[:lower:]')"
  while IFS= read -r e; do
    [ -n "$e" ] || continue
    name="$(printf '%s' "$(field "$e" 2)" | tr '[:upper:]' '[:lower:]')"
    if [ "$name" = "$want" ]; then
      printf '%s\n' "$e"
      return 0
    fi
  done <<EOF
$(all_entries)
EOF
  return 1
}

# ---------- 插件包方式的痕迹 ----------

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

# ---------- home 补丁层 ----------

patch_block() { # name patchfile
  local name="$1" file="$2"
  printf '%s%s\n' "$BLOCK_BEGIN" "$name"
  sed -e '${/^$/d;}' "$file"
  printf '%s%s\n' "$BLOCK_END" "$name"
}

# 去掉某个名字的块；不匹配时原样输出
strip_block() { # name file
  awk -v b="$BLOCK_BEGIN$1" -v e="$BLOCK_END$1" '
    index($0, b) == 1 { skip = 1; next }
    index($0, e) == 1 { skip = 0; next }
    !skip { print }' "$2"
}

# 只接受空的、或顶层是数组的补丁文件
patch_array_ok() {
  awk '
    { sub(/^[ \t\r]+/, "") }
    $0 == "" || substr($0, 1, 1) == "#" { next }
    { exit (substr($0, 1, 1) == "-" ? 0 : 1) }' "$1"
}

patch_has_block() { # name
  [ -f "$HOME_PATCH" ] && grep -qF "$BLOCK_BEGIN$1" "$HOME_PATCH"
}

write_home_patch() { # name patchfile
  local name="$1" file="$2" tmp
  if [ ! -f "$HOME_PATCH" ]; then
    mkdir -p "$(dirname "$HOME_PATCH")"
    patch_block "$name" "$file" > "$HOME_PATCH"
    return 0
  fi
  tmp="$(mktemp)"
  strip_block "$name" "$HOME_PATCH" > "$tmp"
  if ! patch_array_ok "$tmp"; then rm -f "$tmp"; return 2; fi
  awk 'NF { p = NR } { l[NR] = $0 } END { if (p > 0) for (i = 1; i <= p; i++) print l[i] }' "$tmp" > "$tmp.trim"
  mv "$tmp.trim" "$tmp"
  cp "$HOME_PATCH" "$HOME_PATCH.bak-$(date +%Y%m%d%H%M%S)"
  printf '\n' >> "$tmp"
  patch_block "$name" "$file" >> "$tmp"
  mv "$tmp" "$HOME_PATCH"
}

remove_home_patch() { # name
  [ -f "$HOME_PATCH" ] || return 1
  grep -qF "$BLOCK_BEGIN$1" "$HOME_PATCH" || return 1
  local tmp
  tmp="$(mktemp)"
  strip_block "$1" "$HOME_PATCH" > "$tmp"
  cp "$HOME_PATCH" "$HOME_PATCH.bak-$(date +%Y%m%d%H%M%S)"
  if [ -z "$(tr -d '[:space:]' < "$tmp")" ]; then
    rm -f "$tmp" "$HOME_PATCH"
  else
    mv "$tmp" "$HOME_PATCH"
  fi
}

patch_installed() { # name installeddir skill
  local name="$1" dir="$2" skill="$3"
  patch_has_block "$name" || return 1
  [ -f "$dir/package.json" ] || return 1
  [ -f "$SKILLS_ROOT/$skill/SKILL.md" ] || return 1
  return 0
}

# 优先建软链；建不了（Windows 的 git-bash 会退化成复制）就复制一份，并留个标记
LINK_KIND=''
make_link() { # target link
  LINK_KIND=''
  ln -sfn "$1" "$2" 2>/dev/null || true
  if [ -L "$2" ]; then LINK_KIND=link; return 0; fi
  rm -rf "$2" 2>/dev/null || true
  if cp -R "$1" "$2" 2>/dev/null; then
    : > "$2/.dsh-plugins-copy" 2>/dev/null || true
    LINK_KIND=copy
    return 0
  fi
  return 1
}

is_our_copy() { [ -f "$1/.dsh-plugins-copy" ]; }

# 只在这条 skill 链接真的动了的时候回一句话
sync_skill_link() { # name target
  local name="$1" target="$2" link="$SKILLS_ROOT/$1"
  mkdir -p "$SKILLS_ROOT"

  if [ -L "$link" ]; then
    [ "$(readlink "$link")" = "$target" ] && return 0
  elif [ -e "$link" ] && ! is_our_copy "$link"; then
    [ -f "$link/SKILL.md" ] && return 0
    say "    ~/.dsh/skills/$name 被别的东西占了，没动它。"
    return 1
  fi

  if ! make_link "$target" "$link"; then
    say "    skill 没装上：$link"
    return 1
  fi
  if [ "$LINK_KIND" = copy ]; then
    say "    skill 复制到：$link（这台机器建不了链接，改仓库后要重跑）"
  else
    say "    skill 链到：$link"
  fi
  return 0
}

chmod_bins() { # skilldir
  local bin_dir="$1/scripts/bin"
  [ -d "$bin_dir" ] || return 0
  chmod +x "$bin_dir"/codex-rollout-* 2>/dev/null || true
  if [ "$(uname -s)" = "Darwin" ]; then
    xattr -d com.apple.quarantine "$bin_dir"/codex-rollout-darwin-* 2>/dev/null || true
  fi
}

# ---------- 一键方式 ----------

install_patch() {
  local entry="$1" kind name title rel pkg skill dest target was=0
  kind="$(field "$entry" 1)"
  name="$(field "$entry" 2)"
  title="$(title_of "$name")"
  rel="$(field "$entry" 3)"
  pkg="$(field "$entry" 4)"
  skill="$(field "$entry" 5)"

  [ -d "$REPO_DIR/$rel" ] || die "目录不存在：$REPO_DIR/$rel"

  banner "装 $title（$kind）"
  say ''

  if [ -n "$(dep_spec "$PROFILE_DIR/package.json" "$pkg" || true)" ]; then
    say "    DSH 里已经有一份 $title（插件页那份）。两种装法只能选一种："
    say ''
    say '      - 想换成不用 clone 的一键方式：先「插件」页卸载，再跑一遍本脚本'
    say '      - 想保持现在这份：不用再跑，它已经装好了（--bundle 会确认）'
    exit 2
  fi

  if [ -e "$SKILLS_ROOT/$skill" ] && [ ! -L "$SKILLS_ROOT/$skill" ] && [ ! -f "$SKILLS_ROOT/$skill/SKILL.md" ]; then
    say "    ~/.dsh/skills/$skill 被别的东西占了。"
    say '    先把它移走（或改名），再跑一遍本脚本。'
    exit 2
  fi

  if patch_installed "$name" "$MODES_ROOT/$name" "$skill"; then
    was=1
    say '    已经装过，这次按仓库现在的版本更新。'
    say ''
  fi

  if [ "$LINK_MODE" -eq 1 ]; then
    dest="$REPO_DIR/$rel"
    target="$dest/skills/$skill"
  else
    dest="$MODES_ROOT/$name"
    mkdir -p "$MODES_ROOT"
    rm -rf "$dest"
    cp -R "$REPO_DIR/$rel" "$dest"
    target="$dest/skills/$skill"
    chmod_bins "$target"
  fi

  if ! write_home_patch "$name" "$REPO_DIR/$rel/cordis.patch.yml"; then

    die "没动 $HOME_PATCH：它的顶层不是列表（可能被别的东西写过）。
手动看一眼再跑，或者先把它移走。"
  fi

  if [ "$LINK_MODE" -eq 1 ]; then
    say "    仓库这份：$dest"
  elif [ "$was" -eq 1 ]; then
    say "    已更新：$dest"
  else
    say "    装好了：$dest"
  fi
  say "    登记：$HOME_PATCH"
  if ! sync_skill_link "$skill" "$target"; then
    say ''
    say '    模式和登记都写好了，只有 skill 链接没建起来（见上面的提示）。'
    say '    处理完重跑一遍本脚本即可。'
    exit 2
  fi
  say ''
  say "    重启 DSH（刷新页面不够），新建会话时模式选 $title。"
  say '    工作区指向交接区，不是项目目录：'
  say "        $dest/scripts/$(field "$entry" 7) <项目根>"
  say ''
  if [ "$LINK_MODE" -eq 1 ]; then
    say '    开发模式（--link）：skill 直接链到仓库，仓库不能删。'
  else
    say '    这个 clone 可以删了：装的那份在 ~/.dsh/modes/ 里，不引用仓库。'
    say '    升级：再 clone 一次，跑一遍本脚本。'
  fi
}

# ---------- 插件包方式 ----------

install_bundle() {
  local entry="$1" kind name title rel pkg skill path spec
  kind="$(field "$entry" 1)"
  name="$(field "$entry" 2)"
  title="$(title_of "$name")"
  rel="$(field "$entry" 3)"
  pkg="$(field "$entry" 4)"
  skill="$(field "$entry" 5)"

  banner "装 $title（$kind，插件包方式）"
  say ''

  if patch_has_block "$name"; then
    die "一键方式已经装过了（登记在 $HOME_PATCH）。
要改成插件包方式，先跑：./install.sh --uninstall"
  fi

  path="$REPO_DIR/$rel"
  spec="$(dep_spec "$PROFILE_DIR/package.json" "$pkg" || true)"

  if [ "$IS_DESKTOP" -eq 1 ]; then
    if [ -n "$spec" ] && [ "$(norm_spec "$spec")" = "$(norm_spec "$path")" ]; then
      say "    已经装好：$(norm_spec "$spec")"
      say ''
      say '    插件包方式下仓库不能删：DSH 直接引用这里的文件。'
      exit 0
    fi
    say '    插件包方式只能从界面装：'
    say ''
    say '      左侧「插件」→「添加插件」→「安装第三方插件」'
    say "      路径：$path"
    say ''
    say '    装完再跑一次 ./install.sh --bundle，它会确认。'
    exit 2
  fi

  [ -d "$PROFILE_DIR" ] || die "找不到 profile '$PROFILE'（$PROFILE_DIR）。插件包方式需要一个 profile。"

  if ! ( cd "$PROFILE_DIR" && dsh plugin --profile "$PROFILE" add "$path" ); then
    die '没装成（dsh plugin add 失败）。'
  fi

  say ''
  sync_skill_link "$skill" "$path/skills/$skill" || say '    （skill 链接没建起来，见上面的提示）'

  if ! bundles_has "$PROFILE_DIR/package.json" "$pkg"; then
    say ''
    say "    还差一步：$title 没进启动列表，重启 DSH 后模式下拉里不会出现。"
    say ''
    say "    编辑 $PROFILE_DIR/package.json，在 dsh.profile.bundles 末尾加一行："
    say ''
    say "        \"$pkg\""
    say ''
    say '    改完重启 DSH。'
    exit 2
  fi

  say ''
  say "    装好了。重启 DSH（刷新页面不够），新建会话时模式选 $title。"
  say '    插件包方式下仓库不能删：DSH 直接引用这里的文件。'
}

# ---------- 卸载 ----------

uninstall_entry() {
  local entry="$1" name title pkg skill dir link removed=0
  name="$(field "$entry" 2)"
  title="$(title_of "$name")"
  pkg="$(field "$entry" 4)"
  skill="$(field "$entry" 5)"
  dir="$MODES_ROOT/$name"

  banner "卸载 $title"
  say ''

  if remove_home_patch "$name"; then
    say "    已移除登记（$HOME_PATCH）"
    removed=1
  fi
  if [ -d "$dir" ]; then
    rm -rf "$dir"
    say "    已移除 $dir"
    removed=1
  fi
  link="$SKILLS_ROOT/$skill"
  if [ -L "$link" ]; then
    rm -f "$link"
    say "    已移除 skill 链接（$link）"
    removed=1
  elif is_our_copy "$link"; then
    rm -rf "$link"
    say "    已移除 skill 副本（$link）"
    removed=1
  elif [ -e "$link" ]; then
    say "    skill 目录还在（不是我们装的，没动）：$link"
  fi

  if [ "$removed" -eq 0 ]; then
    say '    本来就没装。'
  else
    say ''
    say '    重启 DSH 后模式下拉里就没有它了。'
  fi

  if [ -n "$(dep_spec "$PROFILE_DIR/package.json" "$pkg" || true)" ]; then
    say ''
    if [ "$IS_DESKTOP" -eq 1 ]; then
      say "    插件包那份还在：左侧「插件」→ $title → 卸载。"
      exit 2
    fi
    command -v dsh >/dev/null 2>&1 || die '插件包那份要用 dsh 才能卸，找不到 dsh 命令。'
    ( cd "$PROFILE_DIR" && dsh plugin --profile "$PROFILE" remove "$pkg" ) \
      || die '插件包那份没移干净，手动编辑 profile 的 package.json。'
    say '    插件包那份也移除了。'
  fi
}

# ---------- 入口 ----------

UNINSTALL=0
TARGET=""

for arg in "$@"; do
  case "$arg" in
    --help|-h) sed -n '2,19p' "$0"; exit 0 ;;
    --uninstall) UNINSTALL=1 ;;
    --bundle) BUNDLE_MODE=1 ;;
    --link) LINK_MODE=1 ;;
    --list)
      say '可装的条目：'
      while IFS= read -r e; do
        [ -n "$e" ] || continue
        say "  $(field "$e" 2)（$(field "$e" 1)） → $(field "$e" 3)"
      done <<EOF
$(all_entries)
EOF
      say ''
      say '用法：./install.sh sentinel    ./install.sh --uninstall    ./install.sh --list'
      say '      ./install.sh --bundle（装成插件包）    ./install.sh --link（开发用）'
      exit 0 ;;
    -*) die "未知选项：$arg" ;;
    *) TARGET="$arg" ;;
  esac
done

if [ -n "$TARGET" ]; then
  ENTRY="$(find_entry "$TARGET")" || die "没有叫 '$TARGET' 的条目。用 --list 看可装项。"
  if [ "$UNINSTALL" -eq 1 ]; then uninstall_entry "$ENTRY"
  elif [ "$BUNDLE_MODE" -eq 1 ]; then install_bundle "$ENTRY"
  else install_patch "$ENTRY"; fi
else
  while IFS= read -r e; do
    [ -n "$e" ] || continue
    if [ "$UNINSTALL" -eq 1 ]; then uninstall_entry "$e"
    elif [ "$BUNDLE_MODE" -eq 1 ]; then install_bundle "$e"
    else install_patch "$e"; fi
  done <<EOF
$(all_entries)
EOF
fi

exit 0
