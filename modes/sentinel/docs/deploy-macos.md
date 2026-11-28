# 在 macOS 上部署 Sentinel

从零到能用的完整步骤。已经装好 DSH 的话跳到[第 1 步](#1-装)。

## 0. 前提

```bash
# 是否有命令行
dsh --version

# DSH 数据目录在哪（默认 ~/.dsh）
ls "${DSH_HOME:-$HOME/.dsh}"
```

**不需要**装 Go、Node、zstd：rollout 工具是预编译的单文件二进制。
用桌面版应用也一样——默认装法不经过插件管理，不需要在界面里点。

## 1. 装

```bash
curl -fsSL https://raw.githubusercontent.com/Luolattee26/dsh-plugins/main/bootstrap.sh | bash
```

它取一份代码到临时目录、装进去、再把临时目录删掉——所以你不用给仓库找地方，
装完也不会在磁盘上留副本。只想装 Sentinel 就带上参数：`| bash -s -- sentinel`。

不想把远程脚本直接交给 `bash` 的，自己取代码装（装完删掉即可）：

```bash
git clone --depth 1 https://github.com/Luolattee26/dsh-plugins.git /tmp/dsh-plugins
/tmp/dsh-plugins/install.sh sentinel
```

它会做三件事：把 `modes/sentinel` 复制到 `~/.dsh/modes/sentinel`、在
`~/.dsh/cordis.patch.yml` 里登记这个 preset、把 `~/.dsh/skills/sentinel` 链到复制过去的那份。

再跑一遍就是更新，所以升级不用先卸载。开发 Sentinel 本身时用 `./install.sh --link`，
skill 会直接链到仓库，改文件即时生效（代价是仓库不能删）。

## 2. 重启 DSH 并验证

preset 在 DSH 启动时读取，**不重启看不到 Sentinel 模式**。

```bash
./scripts/verify.sh
```

判定标准是「失败 0」。desktop profile 上会有一行提示「preset 由应用读取」——命令行读不到
桌面应用的配置，所以那一项靠重启后看模式下拉确认。之后新建会话时**模式下拉里应出现
Sentinel**。

## 3. 建一个交接区

```bash
modes/sentinel/scripts/init-handoff.sh ~/projects/litepan
# 或者用装好的那份：
~/.dsh/modes/sentinel/scripts/init-handoff.sh ~/projects/litepan
```

产出 `~/projects/.litepan-sentinel/`，里面是 `project.yml`。

**关键一步**：开 Sentinel 会话时，工作区要指向**交接区**，不是项目目录。
这是「项目只读」的实现方式——DSH 的写权限按工作区划定，项目在工作区外就自动只读。

## 常见问题

### 模式下拉里没有 Sentinel

1. 重启 DSH（不是刷新页面）
2. `grep preset-sentinel ~/.dsh/cordis.patch.yml` 有没有
3. 有登记但界面没有 → 换个新会话，旧会话持有旧配置

### 想让 Sentinel 出现在「插件」页

用插件包方式：

```bash
./install.sh --bundle
```

它把 Sentinel 作为插件包装进 profile，插件页里能看见、能开关；代价是 profile 用 `link:`
引用仓库，**仓库不能删**。桌面版应用那边这一步只能在界面里点（命令行的 `dsh plugin`
对 `desktop` 会被 DSH 拒绝），脚本会把路径给你。

两种方式不能同时装，preset 会重复——脚本会拦下来。

### 二进制被 Gatekeeper 拦

```
"codex-rollout-darwin-arm64" cannot be opened because the developer cannot be verified
```

```bash
xattr -d com.apple.quarantine ~/.dsh/modes/sentinel/skills/sentinel/scripts/bin/codex-rollout-darwin-*
```

如果仍被拦，是下载路径带了隔离属性：

```bash
xattr -dr com.apple.quarantine ~/src/dsh-plugins
```

用 `--bundle` 方式时装的是仓库那份，路径换成 `~/src/dsh-plugins/modes/sentinel/...`。

### selftest 报"未找到任何 rollout 文件"

不是安装问题——这台 Mac 上还没跑过 Codex，或者 Codex 的记录不在 `~/.codex`。
用过 Codex 之后自然就有。`verify.sh` 把这种情况算"提示"而不是"失败"。

### DSH 起不来了

先看 `~/.dsh/cordis.patch.yml`，把 `# >>> dsh-plugins:sentinel` 到
`# <<< dsh-plugins:sentinel` 之间那一段删掉（脚本每次改都会留 `.bak-时间戳`）。

插件包方式则多半是 `link:` 指向的仓库被移动或删除：编辑
`~/.dsh/profiles/<名字>/package.json`，删掉 `@local/dsh-sentinel-preset` 的依赖和
bundles 条目，DSH 就能起来。

## 卸载

```bash
cd ~/src/dsh-plugins
./install.sh --uninstall           # 卸全部
./install.sh --uninstall sentinel  # 只卸 Sentinel
```

一键方式会删掉登记那一段、`~/.dsh/modes/sentinel` 和 skill 链接；`cordis.patch.yml`
里如果只剩我们那一段，文件会一并删掉。

## 已知未验证项

这套流程在 Windows 上验证过（DSH profile 加载、467 个真实 Codex 记录、rollout 工具
selftest 7/7）；一键方式用 DSH 0.2.2-rc.5 自己的 `--dump-config` 在临时 DSH_HOME 里
确认过：装完 `preset-sentinel` 出现在 home 补丁层，卸载后消失。

macOS 的**二进制是交叉编译产物**：Mach-O 格式、arm64 / x86_64 架构已核验，
但没在真机上运行过。首次跑 `./scripts/verify.sh` 如果只有「没有 Codex 记录」
「preset 由应用读取」这类提示，失败为 0，就说明部署是对的。

**shell 脚本没有在 macOS 上跑过。** 已在 Git Bash 下用假 DSH_HOME 跑过两条装法
（一键 / 插件包）的安装、更新、冲突、卸载和拒绝写坏补丁文件这些分支。已做的替代检查：

- 所有 `.sh` 都有 `#!/usr/bin/env bash`
- 全部以 `set -euo pipefail` 开头（`verify.sh` 用 `set -uo pipefail`，它要跑完全部检查再汇总）
- 逐行审查过，无 bash 4+ 专有语法（macOS 自带的是 bash 3.2）；空数组展开用了
  `${PLUGINS[@]+"${PLUGINS[@]}"}`，避免 `set -u` 下未定义变量报错
- clone 后换行符确认为 LF、`install.sh` 与 `build.sh` 的 git 模式为 100755

如果 `./install.sh` 报语法错误，把行号和错误贴出来——那是真 bug，不是环境差异。
