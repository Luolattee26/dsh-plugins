# 安装与排错

仓库里的每个条目都是一个 DSH bundle。默认装法是**一条命令**：复制进 DSH 自己的数据目录、
在 home 补丁层登记，不碰插件管理，也不需要点界面。装完 clone 可以删。

## 命令

不想先取代码，用引导脚本（取临时副本 → 装 → 删临时副本）：

```powershell
# Windows
irm https://raw.githubusercontent.com/Luolattee26/dsh-plugins/main/bootstrap.ps1 | iex
```

```bash
# macOS / Linux
curl -fsSL https://raw.githubusercontent.com/Luolattee26/dsh-plugins/main/bootstrap.sh | bash
```

已经有代码（自己的 clone、下载的 zip）就在仓库里跑：

```bash
./install.sh                  # 一键装
./install.sh sentinel         # 只装这一个
./install.sh --uninstall      # 卸载
./install.sh --list           # 看可装项
```

Windows 等价：`.\install.ps1`、`.\install.ps1 -Uninstall`、`.\install.ps1 -List`；
引导脚本是 `bootstrap.ps1`（参数 `-Name sentinel`、`-Uninstall`、`-Keep`）。

### 为什么不用选一个 clone 位置

安装器把模式复制进 `~/.dsh`，之后不再引用代码目录，所以没必要给仓库找个"家"，
更不该默认塞进 `~/src` 这种开发者习惯里。`bootstrap` 就是把这一层替你做了：
临时目录在系统 temp 下，装完就删；想自己来就随便放，装完删掉即可。

| 环境变量 | 默认 | 作用 |
|---|---|---|
| `DSH_HOME` | `~/.dsh` | DSH 数据目录 |
| `DSH_PROFILE` | `desktop` | 只影响插件包方式（一键方式不区分 profile） |

退出码：`0` 装好；`1` 失败；`2` 还差一步（脚本说清是哪一步）。

## 一键装做了什么

```text
> .\install.ps1
==> 装 Sentinel（模式）

    装好了：C:\Users\you\.dsh\modes\sentinel
    登记：C:\Users\you\.dsh\cordis.patch.yml
    skill 链到：C:\Users\you\.dsh\skills\sentinel

    重启 DSH（刷新页面不够），新建会话时模式选 Sentinel。
    工作区指向交接区，不是项目目录：
        C:\Users\you\.dsh\modes\sentinel\scripts\init-handoff.ps1 <项目根>

    这个 clone 可以删了：装的那份在 ~/.dsh/modes/ 里，不引用仓库。
    升级：再 clone 一次，跑一遍本脚本。
```

三件事：

1. `modes/<名字>` 复制到 `$DSH_HOME/modes/<名字>`
2. 在 `$DSH_HOME/cordis.patch.yml` 里加一段带标记的登记
3. `$DSH_HOME/skills/<名字>` 链到复制过去的那份

再跑一遍就是更新（会覆盖 `~/.dsh/modes/<名字>`），所以升级不必卸载。

### 为什么可以不碰插件管理

DSH 桌面版的 profile 归应用自己管，命令行的 `dsh plugin --profile desktop` 会被直接拒绝：

```text
error: profile "desktop" is managed exclusively by the Electron application
```

但 `$DSH_HOME/cordis.patch.yml` 是**你自己的**文件（home 补丁层），叠加在每个 profile 之上，
所有 profile 都读它。把 preset 直接登记在这里，就不需要经过插件管理器，也不需要进界面点。

代价说清楚：它**不会出现在「插件」页里**，只在新建会话的模式下拉里；卸载用
`--uninstall`（脚本会删掉那段登记和 `~/.dsh/modes/<名字>`）。

### 开发时

```bash
./install.sh --link      # 不复制，skill 直接链到仓库这份
```

改仓库里的文件即时生效，代价是仓库不能删。日常安装不需要它。

## 想出现在「插件」页：插件包方式

```bash
./install.sh --bundle      # 命令行 profile：全自动
.\install.ps1 -AsBundle    # desktop：会引导你在「插件」页点三下
```

| | 一键（默认） | 插件包 |
|---|---|---|
| 装在哪 | `~/.dsh/modes` + home 补丁层 | profile 的 `package.json` 依赖 |
| 出现在「插件」页 | 否 | 是 |
| 需要点界面 | 不需要 | desktop 上要 |
| 仓库能删吗 | 能 | 不能（`link:` 引用） |
| 升级 | 重跑脚本 | 重装或重跑 |

两种方式**不能同时装**（preset 会重复），脚本会拦下来让你选。

### dsh plugin 只装依赖

插件包方式里，`dsh plugin add` 底层是 pnpm，只改 `dependencies`。`dsh.profile.bundles`
是插件管理器的职责，命令行装完不会自动登记——漏了它，模式下拉里就是不出现。安装器发现
漏了会说：

```text
    还差一步：Sentinel 没进启动列表，重启 DSH 后模式下拉里不会出现。

    编辑 /Users/you/.dsh/profiles/web/package.json，在 dsh.profile.bundles 末尾加一行：

        "@local/dsh-sentinel-preset"

    改完重启 DSH。
```

## 验证

```bash
./scripts/verify.sh            # macOS / Linux
.\scripts\verify.ps1           # Windows
./scripts/verify.sh myprofile  # 指定 profile
```

判定标准：**失败 0**。「提示」不算问题——desktop 上「preset 由应用读取」、这台机器还没用
过 Codex，都属于正常。两种装法它都认。

## 排错

### 报 profile "desktop" is managed exclusively by the Electron application

预期行为。用默认的一键方式，或加 `--bundle` 到「插件」页装，或换一个非 desktop 的 profile。

### 装了但模式下拉里没有

1. 重启 DSH——preset 在启动时读，刷新页面不够
2. `~/.dsh/cordis.patch.yml` 里有没有 `id: preset-sentinel`（一键方式）
3. 插件包方式：`dsh --profile <名字> --dump-config | grep preset-sentinel`
4. 旧会话持有旧配置，新建一个会话

### skill 没生效

```bash
ls -l ~/.dsh/skills/
```

应该指向 `~/.dsh/modes/<名字>/skills/<名字>`。不是链接、或指向失效时重跑安装器。

> Windows 的 git-bash 建不了软链时会退化成复制一份，脚本会说明。用 `install.ps1`
> 建的是 junction，行为一致。

### DSH 起不来

先看 `~/.dsh/cordis.patch.yml`：删掉 `# >>> dsh-plugins:<名字>` 到
`# <<< dsh-plugins:<名字>` 之间那一段，DSH 就能起来（脚本每次改都会留 `.bak-时间戳`）。

插件包方式还可能是 `link:` 指向的目录没了：编辑 profile 的 `package.json`，删掉
`@local/dsh-*` 的依赖和 bundles 条目。

### 换仓库位置 / 想升级

一键方式：重新 clone，跑一遍安装器（会重新复制）。插件包方式：重装一次。

### 卸载

```bash
./install.sh --uninstall              # 在代码目录里
bootstrap.sh --uninstall              # 或者用引导脚本，不用留代码
```

（Windows：`.\install.ps1 -Uninstall` / `bootstrap.ps1 -Uninstall`。）

删掉登记那一段、`~/.dsh/modes/<名字>`、skill 链接；`cordis.patch.yml` 里如果只剩我们
那一段，文件会一并删掉，别人的内容会保留。
