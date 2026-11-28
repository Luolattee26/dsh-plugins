# Sentinel 模式

只读监察：把人的话编译成 Codex 需要的任务书，把 Codex 的输出解读回人话并标出问题。
它不执行、不改代码、不替 Codex 辩护。

> 这是 [DSH Plugins](../../README.md) 仓库里的一个 **mode**。
> 设计前提与失效条件见 [DESIGN.md](DESIGN.md)。

## 它解决什么

和 Codex 协作的真实痛点不是"它不会写"，而是两件事：

1. **任务书写不细，它就回来问。** 你补规格，任务书变长，下次它问得更多。
2. **它说"已修复"，你得读几百行才知道真的假的。**

Sentinel 只处理这两头：输入的编译、输出的解读。中间的执行权完全在 Codex。

## 安装

从仓库根目录装（推荐）：

```bash
git clone https://github.com/Luolattee26/dsh-plugins.git ~/src/dsh-plugins
cd ~/src/dsh-plugins && ./install.sh sentinel
```

只想装这一个 mode 时用 `./install.sh sentinel`，装全部就直接 `./install.sh`。

装完**重启 DSH**，新建会话时模式下拉里出现 Sentinel。

详细步骤、排错、卸载见 [docs/deploy-macos.md](docs/deploy-macos.md)。

## 两种用法

### 出任务书（compile）

在 Sentinel 会话里用人话说需求：

```
出任务书：给 LitePan 加一个按季清理缓存的定时任务
```

产出 `task-0001.md` 到交接区，附「我替你做了哪些假设」（≤ 3 行），然后停下等你审阅。
**不会自动递给 Codex**——递不递是你的决定。

### 审 Codex（audit）

```
审一下
```

默认读本项目最新的 Codex 记录，产出 `audit-NNNN.md`，末尾附一段可直接粘回 Codex 的追问。

## 工作区怎么设

这是最容易设错的一步，也是"只读"的实现方式：

| | 工作区 | 项目 |
|---|---|---|
| 用 Sentinel 管某个项目 | **交接区** `~/projects/.litepan-sentinel` | `~/projects/litepan`（可读不可写） |
| 开发 Sentinel 自身 | 开发目录 | 同一个目录 |

交接区里的 `project.yml`：

```yaml
name: litepan
mode: use                  # use = 管别的项目；develop = 开发 Sentinel 自身
project_root: /Users/you/projects/litepan
brief: short               # short = 简洁版任务书；full = 完整版
```

建交接区：

```bash
modes/sentinel/scripts/init-handoff.sh ~/projects/litepan
```

**工作区设成项目目录而不是交接区，Sentinel 就能改你的代码了。** 这一步没有技术兜底，只能靠设对。

## 结构

```
modes/sentinel/                  ← DSH 直接 link: 的就是这一层
├── package.json                 @local/dsh-sentinel-preset
├── cordis.patch.yml             preset 定义（12 个插件）
├── README.md                    本文件
├── DESIGN.md                    设计前提与失效条件
├── docs/
│   ├── deploy-macos.md          部署与排错
│   └── codex-rollout.md         Codex 记录格式
├── scripts/
│   └── init-handoff.sh          建交接区
└── skills/sentinel/
    ├── SKILL.md                 两档流程 + 输出契约
    ├── templates/               任务书两份 + 追问模板
    ├── references/              Codex 记录格式（agent 读的版本）
    └── scripts/                 rollout 选读工具（Go + 四平台二进制）
```

## Codex 记录读取

Codex 的本地记录 90% 以上是 zstd 压缩的 `.jsonl.zst`，`sessions/` 与 `archived_sessions/`
两处都要扫（两者零重叠，归档里可能是更新的一条）。

`skills/sentinel/scripts/bin/` 里有编译好的单文件二进制，macOS 和 Windows 都**不需要装运行时**：

| 平台 | 文件 |
|---|---|
| macOS Apple Silicon | `codex-rollout-darwin-arm64` |
| macOS Intel | `codex-rollout-darwin-amd64` |
| Windows x64 | `codex-rollout-windows-amd64.exe` |
| Linux x64 | `codex-rollout-linux-amd64` |

```bash
./skills/sentinel/scripts/bin/codex-rollout-darwin-arm64 selftest
```

## 三条硬规则

| 规则 | 为什么 |
|---|---|
| **只读项目，只写交接区** | 监察官一旦能改代码，它的结论就不再可核对 |
| **默认不读思维链** | 监察官的信息集不能超过人，否则你只是从"信 GPT"换成"信 DSH" |
| **解读必须比原文短**（≤ 1/3，≤ 40 行） | 否则你会退回去直接读 Codex，这个模式就白做了 |

## 已知限制

- preset 通过 `link:` 装入 profile，**仓库路径不能删**，否则 profile 起不来。想换位置重跑 `install.sh`。
- 只在 Windows 上验证过（DSH profile 加载、467 个真实 Codex 记录、`selftest` 7/7）。
  macOS 的二进制是交叉编译产物，格式与架构已核验，但**未在真机运行过**。
- 交接区的位置与"只读"靠约定，不靠强制。
