# Sentinel

只读监察：把人的话编译成 Codex 需要的任务书，把 Codex 的输出解读回人话并标出问题。
它不执行、不改代码、不替 Codex 辩护。

> [DSH Plugins](../../README.md) 里的一个 **mode**。设计前提与失效条件见 [DESIGN.md](DESIGN.md)。

```text
人 ──人话──▶ Sentinel ──任务书──▶ Codex
人 ◀──人话── Sentinel ◀──rollout── Codex
                ▲
          项目代码（只读，用于事实核对）
```

它只处理两头：**输入的编译、输出的解读**。中间的执行权完全在 Codex。

- 任务书写不细，Codex 就回来问；你补规格，任务书变长，下次问得更多
- 它说"已修复"，你得读几百行才知道真的假的

## 装

```bash
# macOS / Linux
curl -fsSL https://raw.githubusercontent.com/Luolattee26/dsh-plugins/main/bootstrap.sh | bash
```

```powershell
# Windows
irm https://raw.githubusercontent.com/Luolattee26/dsh-plugins/main/bootstrap.ps1 | iex
```

装完**重启 DSH**，新建会话时模式下拉里出现 Sentinel。

一条命令，不用点界面：代码取到临时目录、模式被复制到 `~/.dsh/modes/sentinel`、
preset 登记在 `~/.dsh/cordis.patch.yml`、skill 链到复制过去的那份，最后临时目录删掉。
所以磁盘上不留副本，升级时再跑一遍即可。完整步骤见
[docs/install.md](../../docs/install.md) 与 [部署细节](docs/deploy-macos.md)。

## 怎么用

```text
出任务书：给 LitePan 加一个按季清理缓存的定时任务
```

产出 `task-0001.md` 到交接区，附「我替你做了哪些假设」（≤ 3 行），然后停下等你审阅。
**不会自动递给 Codex**——递不递是你的决定。

```text
审一下
```

读本项目最新的 Codex 记录，产出 `audit-NNNN.md`，末尾附一段可直接粘回 Codex 的追问。

## 工作区：最容易设错的一步

| | 工作区 | 项目 |
|---|---|---|
| 管某个项目 | **交接区** `~/projects/.litepan-sentinel` | `~/projects/litepan`（可读不可写） |
| 开发 Sentinel 自身 | 开发目录 | 同一个目录 |

```bash
modes/sentinel/scripts/init-handoff.sh ~/projects/litepan      # macOS / Linux
.\modes\sentinel\scripts\init-handoff.ps1 C:\projects\litepan  # Windows
```

交接区里的 `project.yml`：

```yaml
name: litepan
mode: use                  # use = 管别的项目；develop = 开发 Sentinel 自身
project_root: /Users/you/projects/litepan
brief: short               # short = 简洁版任务书；full = 完整版
```

**把工作区设成项目目录，Sentinel 就能改你的代码。** 这一步没有技术兜底，只能靠设对。

## 三条硬规则

1. **只读项目，只写交接区** —— 监察官一旦能改代码，它的结论就不再可核对
2. **默认不读思维链** —— 监察官的信息集不能超过人，否则你只是从"信 GPT"换成"信 DSH"
3. **解读必须比原文短**（≤ 1/3，≤ 40 行）—— 否则你会退回去直接读 Codex，这模式就白做了

## 结构

```text
modes/sentinel/                  安装时整份复制到 ~/.dsh/modes/sentinel
├── package.json                 @local/dsh-sentinel-preset
├── cordis.patch.yml             preset 定义
├── DESIGN.md                    设计前提与失效条件
├── docs/deploy-macos.md         部署与排错
├── scripts/init-handoff.sh      建交接区（Windows 用 init-handoff.ps1）
└── skills/sentinel/
    ├── SKILL.md                 两档流程 + 输出契约
    ├── templates/               任务书两份 + 追问模板
    ├── references/              Codex 记录格式（agent 读的精简版）
    └── scripts/                 rollout 工具（Go + 四平台二进制）
```

## Codex 记录读取

记录 90% 以上是 zstd 压缩的 `.jsonl.zst`。`skills/sentinel/scripts/bin/` 里有四平台二进制，
macOS 和 Windows 都**不需要装运行时**：

| 平台 | 文件 |
|---|---|
| macOS Apple Silicon | `codex-rollout-darwin-arm64` |
| macOS Intel | `codex-rollout-darwin-amd64` |
| Windows x64 | `codex-rollout-windows-amd64.exe` |
| Linux x64 | `codex-rollout-linux-amd64` |

```bash
./skills/sentinel/scripts/bin/codex-rollout-darwin-arm64 selftest
```

格式与退出码语义见 [docs/codex-rollout.md](../../docs/codex-rollout.md)。

## 已知限制

- 默认装法把模式复制进 `~/.dsh`，仓库可删；只有 `--bundle` / `--link` 要靠 `link:`
  引用仓库，那时仓库不能删
- 只在 Windows 上验证过；macOS 二进制是交叉编译产物，格式已核验但未在真机运行
- 交接区位置与"只读"靠约定，不靠强制
