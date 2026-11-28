# 在 macOS 上部署 Sentinel

从零到能用的完整步骤。已经装好 DSH 的话跳到[第 3 步](#3-安装-sentinel-模式)。

## 0. 前提

```bash
# DSH 是否可用
dsh --version

# profile 在哪（默认 desktop）
ls "${DSH_HOME:-$HOME/.dsh}/profiles"
```

如果 `dsh` 不在 PATH 里，先找到它的安装位置再加进去。

**不需要**装 Go、Node、zstd —— rollout 工具是预编译的单文件二进制。

## 1. 克隆总仓库

```bash
git clone https://github.com/Luolattee26/dsh-plugins.git ~/src/dsh-plugins
```

> **不要**放在 `/tmp`（macOS 重启会清空）。bundle 是用 `link:` 装进 profile 的，
> **源目录被删，DSH 就起不来**。
>
> 推荐：`~/src/dsh-plugins` 或 `~/Applications/dsh-plugins`。

## 2. 选一个 profile

```bash
# 看现有的
ls "${DSH_HOME:-$HOME/.dsh}/profiles"

# 没有 desktop 就建一个
dsh --profile desktop --from-default-profile web
```

Sentinel 是加进现有 profile 的**一个 mode**，不是独立 profile。你平时开 DSH 用哪个 profile，
就装到哪个。

## 3. 安装 Sentinel 模式

```bash
cd ~/src/dsh-plugins
chmod +x install.sh modes/sentinel/scripts/*.sh

./install.sh sentinel        # 只装 Sentinel
# 或 ./install.sh            # 装这个仓库里的全部
```

装到别的 profile：

```bash
DSH_PROFILE=myprofile ./install.sh sentinel
```

安装器做四件事：把 `modes/sentinel` 链进 profile、把 skill 链到 `~/.dsh/skills/sentinel`、
给二进制加执行权限并去掉 quarantine 标记、跑一遍自检。

## 4. 重启 DSH 并验证

preset 在 DSH 启动时读取，**不重启看不到 Sentinel 模式**。

```bash
# 方式一：自带脚本逐项检查
./scripts/verify.sh

# 方式二：直接看配置里有没有
dsh --profile desktop --dump-config | grep preset-sentinel
```

看到 `preset-sentinel` 就说明装载成功。新建会话时**模式下拉里应出现 Sentinel**。

## 5. 建一个交接区

```bash
modes/sentinel/scripts/init-handoff.sh ~/projects/litepan
```

产出 `~/projects/.litepan-sentinel/`，里面是 `project.yml`。

**关键一步**：开 Sentinel 会话时，工作区要指向**交接区**，不是项目目录。
这是"项目只读"的实现方式——DSH 的写权限按工作区划定，项目在工作区外就自动只读。

## 常见问题

### `dsh plugin add` 失败

手动装：

```bash
cd "${DSH_HOME:-$HOME/.dsh}/profiles/desktop"
dsh plugin --profile desktop add ~/src/dsh-plugins/modes/sentinel
```

然后确认 `package.json` 里两处都有：

```json
{
  "dependencies": {
    "@local/dsh-sentinel-preset": "link:/Users/you/src/dsh-plugins/modes/sentinel"
  },
  "dsh": {
    "profile": {
      "bundles": [
        "@deepseek-ai/dsh-base",
        "@local/dsh-sentinel-preset"
      ]
    }
  }
}
```

`dsh plugin add` 只负责装依赖，**不一定会自动登记到 `bundles`**——漏了这一步，
依赖装了但模式不出现。

### 模式下拉里没有 Sentinel

1. 重启 DSH（不是刷新页面）
2. `dsh --profile desktop --dump-config | grep preset-sentinel`
3. 有配置但界面没有 → 换个新会话，旧会话持有旧配置

### 二进制被 Gatekeeper 拦

```
"codex-rollout-darwin-arm64" cannot be opened because the developer cannot be verified
```

```bash
xattr -d com.apple.quarantine modes/sentinel/skills/sentinel/scripts/bin/codex-rollout-darwin-*
```

`install.sh` 已经做了这步。如果仍被拦，是下载路径带了隔离属性：

```bash
xattr -dr com.apple.quarantine ~/src/dsh-plugins
```

### selftest 报"未找到任何 rollout 文件"

不是安装问题——这台 Mac 上还没跑过 Codex，或者 Codex 的记录不在 `~/.codex`。
用过 Codex 之后自然就有。`verify.sh` 把这种情况算"提示"而不是"失败"。

### profile 起不来了

多半是仓库目录被移动或删除，而 `link:` 还指向旧路径。恢复：

```bash
cd ~/.dsh/profiles/desktop
dsh plugin --profile desktop add /新路径/dsh-plugins/modes/sentinel
```

实在不行，从 `package.json` 里删掉 `@local/dsh-sentinel-preset` 两处，DSH 就能起来，
再重新安装。

## 卸载

```bash
cd ~/src/dsh-plugins
./install.sh --uninstall sentinel   # 只卸 Sentinel
./install.sh --uninstall            # 卸全部
```

之后仓库目录可自行删除。

## 已知未验证项

这套流程在 Windows 上验证过（DSH profile 加载、467 个真实 Codex 记录、rollout 工具 selftest 7/7），
macOS 的**二进制是交叉编译产物**：Mach-O 格式、arm64 / x86_64 架构已核验，
但没在真机上运行过。首次跑 `./scripts/verify.sh` 如果只有"没有 Codex 记录"这一条提示，
其余全通过，就说明部署是对的。

**shell 脚本本身也没有被执行验证过。** 开发环境（Windows 沙箱）里所有 bash 都起不来：
Git Bash、scoop 的 `sh` 都报 `couldn't create signal pipe`，WSL 被拒，`bash -n` 也跑不了。
已做的替代检查：

- 所有 `.sh` 都有 `#!/usr/bin/env bash`
- 全部以 `set -euo pipefail` 开头
- 逐行审查过，无 bash 4+ 专有语法（macOS 自带的是 bash 3.2）；空数组展开用了
  `${PLUGINS[@]+"${PLUGINS[@]}"}`，避免 `set -u` 下未定义变量报错
- clone 后换行符确认为 LF、`install.sh` 与 `build.sh` 的 git 模式为 100755

如果 `./install.sh` 报语法错误，把行号和错误贴出来——那是真 bug，不是环境差异。
