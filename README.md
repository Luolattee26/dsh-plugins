# DSH Plugins

给 [DeepSeek Harness](https://github.com/deepseek-ai) 的**模式与插件**合集。装一次，按需启用。

**[Sentinel](modes/sentinel/)** —— 只读监察：把人的话编译成 Codex 任务书，把 Codex 的输出解读回人话。

```text
人 ──人话──▶ Sentinel ──任务书──▶ Codex
人 ◀──人话── Sentinel ◀──rollout── Codex
                ▲
          项目代码（只读）
```

## 装

Windows（PowerShell）：

```powershell
irm https://raw.githubusercontent.com/Luolattee26/dsh-plugins/main/bootstrap.ps1 | iex
```

macOS / Linux：

```bash
curl -fsSL https://raw.githubusercontent.com/Luolattee26/dsh-plugins/main/bootstrap.sh | bash
```

一条命令，不用点界面：取一份代码到临时目录 → 装进 `~/.dsh` → 把临时目录删掉。
装的东西都在 `~/.dsh` 里（`modes/sentinel`、`cordis.patch.yml` 里的一段登记、一条 skill 链接），
所以**不用给仓库找地方，装完也不留副本**。装完**重启 DSH**，新建会话时模式下拉里出现 Sentinel。

| 想做 | 怎么做 |
|---|---|
| 只装一个 | `bootstrap.ps1 -Name sentinel` / `bootstrap.sh sentinel` |
| 列出可装项 | 在取到的代码里跑 `./install.sh --list` |
| 卸载 | `bootstrap.ps1 -Uninstall` / `bootstrap.sh --uninstall` |
| 装后自检 | `./scripts/verify.sh`（macOS / Linux）、`.\scripts\verify.ps1`（Windows） |
| 想出现在「插件」页 | `./install.sh --bundle`（代价：仓库不能删） |

细节与排错见 [安装与排错](docs/install.md)。

<details>
<summary><b>不想把远程脚本直接交给 iex / bash</b></summary>

先存下来看一眼：

```powershell
irm https://raw.githubusercontent.com/Luolattee26/dsh-plugins/main/bootstrap.ps1 -OutFile bootstrap.ps1
.\bootstrap.ps1
```

或者自己取代码，装完删掉：

```powershell
git clone --depth 1 https://github.com/Luolattee26/dsh-plugins.git "$env:TEMP\dsh-plugins"
& "$env:TEMP\dsh-plugins\install.ps1"
Remove-Item "$env:TEMP\dsh-plugins" -Recurse -Force
```

</details>

<details>
<summary><b>仓库能不能删</b></summary>

默认的一键方式把模式**复制**进 `~/.dsh`，仓库删了也不影响。只有两种方式要靠 `link:`
引用仓库，不能删：`--bundle`（插件包方式）和 `--link`（开发用）。
所以默认方式放在 `/tmp` 里跑一次也没问题。

</details>

## 两栏

| 目录 | 放什么 | 现在 |
|---|---|---|
| `modes/` | agent preset：人格、工具集、流程 | [Sentinel](modes/sentinel/) |
| `plugins/` | 能力：工具、界面、服务 | 空 |

mode 和 plugin 在 DSH 里都是 bundle，但职责不同：**mode 决定"这个会话怎么工作"，plugin 给任何 mode 加能力**。
判据见 [docs/conventions.md](docs/conventions.md)。

## 用法

装好之后，在 Sentinel 会话里：

```text
出任务书：给 LitePan 加一个按季清理缓存的定时任务
审一下
```

前者产出 `task-NNNN.md` 并附「我替你做了哪些假设」，后者产出 `audit-NNNN.md`。

工作区要指向**交接区**，不是项目目录——这是"项目只读"的实现方式。
细节见 [Sentinel 用法](modes/sentinel/README.md)。

## 文档

| 文档 | 内容 |
|---|---|
| [安装与排错](docs/install.md) | 安装器做了什么、profile 起不来怎么救 |
| [macOS 部署](modes/sentinel/docs/deploy-macos.md) | 从零到能用，含未验证项 |
| [Sentinel 设计](modes/sentinel/DESIGN.md) | 前提、约束、这个模式会怎么死 |
| [Codex 记录格式](docs/codex-rollout.md) | `.jsonl.zst`、两处目录、退出码语义 |
| [新增条目约定](docs/conventions.md) | 加 mode 或 plugin 要满足什么 |

## 状态

- 只在 Windows 上验证过 DSH profile 加载与 rollout 工具（7/7 自检、467 个真实记录）
- macOS 二进制是交叉编译产物：格式与架构已核验，**未在真机运行**
- shell 脚本**未被执行验证**（开发环境禁止起子进程），只做了语法与兼容性审查

详见 [已知未验证项](modes/sentinel/docs/deploy-macos.md#已知未验证项)。
