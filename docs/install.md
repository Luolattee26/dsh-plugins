# 安装与排错

仓库里的每个条目都是独立的 DSH bundle，装法是同一个：link 进 profile + 登记到
`dsh.profile.bundles`。总安装器只是把这一步批量化、并补上 skill 链接和二进制权限。

## 命令

```bash
./install.sh                     # 安装全部条目
./install.sh sentinel            # 只装 sentinel
./install.sh --list              # 列出可装项
./install.sh --uninstall         # 卸载全部
./install.sh --uninstall sentinel
```

| 环境变量 | 默认 | 作用 |
|---|---|---|
| `DSH_PROFILE` | `desktop` | 装到哪个 profile |
| `DSH_HOME` | `~/.dsh` | DSH 数据目录 |

Windows 等价：`.\install.ps1`、`.\install.ps1 -List`、`.\install.ps1 -Uninstall sentinel`。

## 安装器实际做了什么

以 sentinel 为例：

1. `dsh plugin --profile desktop add <repo>/modes/sentinel`
   → 在 profile 的 `package.json` 里写入 `"@local/dsh-sentinel-preset": "link:<绝对路径>"`
2. 检查 `dsh.profile.bundles` 是否含该 bundle；**`add` 不保证登记**，缺了就警告
3. `~/.dsh/skills/sentinel` → 软链到 `<repo>/modes/sentinel/skills/sentinel`
   （agent 的 SKILL 与模板从这里读）
4. `chmod +x` 二进制；macOS 上额外 `xattr -d com.apple.quarantine`
5. `dsh --profile desktop --dump-config | grep preset-sentinel` 自检

第 2 步是最容易漏的：依赖装好了、skill 也链上了，但 `bundles` 没登记，
**模式下拉里就是不出现**。

## 验证

```bash
./scripts/verify.sh              # 逐项检查，只读
./scripts/verify.sh myprofile    # 指定 profile
```

判定标准：`失败 0`。出现「提示」不算问题——比如这台机器还没用过 Codex，
rollout 工具找不到记录是正常的。

## 为什么必须 link 而不是 copy

DSH 的 profile 通过 pnpm 的 `link:` 依赖引用 bundle，改仓库里的文件即时生效，
不用重装。代价是**仓库目录不能删**：删了 profile 的依赖就断了，DSH 起不来。

想换位置：重新跑 `./install.sh` 即可，会重新 link 到新路径。

## 排错

### DSH 起不来

最可能是 link 目标不存在。编辑 `~/.dsh/profiles/<name>/package.json`，
删掉 `@local/dsh-*` 相关的依赖与 bundles 条目，DSH 就能起来，再重新安装。

### `dsh plugin add` 报权限或路径错误

手动进 profile 目录执行：

```bash
cd ~/.dsh/profiles/desktop
dsh plugin --profile desktop add /绝对路径/dsh-plugins/modes/sentinel
```

### 装了但界面没有

1. 重启 DSH（preset 在启动时读，刷新页面不够）
2. `--dump-config` 里有没有
3. 旧会话持有旧配置，新建一个会话

### skill 没生效

```bash
ls -l ~/.dsh/skills/
```

应该是软链，指向仓库里的 `skills/<name>`。不是链接或指向失效时重新跑安装器。

### 换仓库位置后链接还指着旧路径

典型症状：`ls -l ~/.dsh/skills/sentinel` 指向一个已经不存在的目录，或者
profile 的 `package.json` 里 `link:` 还是老路径。

重跑安装器即可，它会刷新链接并重新登记依赖：

```bash
cd /新位置/dsh-plugins && ./install.sh sentinel
```

> 仓库从 `dsh-sentinel` 改名为 `dsh-plugins` 之后，旧的安装会留下指向旧路径的链接。
> 重跑一次就修好了。
