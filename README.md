# DSH Sentinel

一个给 [DeepSeek Harness](https://github.com/deepseek-ai) 用的 **Sentinel 模式**（agent preset）：
在三方协作里只做**监察**——把人的大白话编译成严丝合缝的任务书，把 Codex 的输出翻译回人话并标出问题。

Sentinel 不写代码、不改项目、不替 Codex 辩护。

```
人 ──人话──▶ Sentinel 编译 ──任务书──▶ Codex
人 ◀──人话── Sentinel 解读 ◀──rollout── Codex
                  ▲
            项目代码（只读，用于事实核对）
```

## 它解决什么

和 Codex 协作的真实痛点不是"它不会写"，而是两件事：

1. **任务书写不细，它就回来问。** 你补规格，任务书变长，下次它问得更多。
2. **它说"已修复"，你得读几百行才知道真的假的。**

Sentinel 只处理这两头：输入的编译、输出的解读。中间的执行权完全在 Codex。

## 三条硬规则

| 规则 | 为什么 |
|---|---|
| **只读项目，只写交接区** | 监察官一旦能改代码，它的结论就不再可核对 |
| **默认不读思维链** | 监察官的信息集不能超过人，否则你只是从"信 GPT"换成"信 DSH" |
| **解读必须比原文短**（≤ 1/3，≤ 40 行） | 否则你会退回去直接读 Codex，这个模式就白做了 |

## 快速开始（macOS）

```bash
# 1. 克隆到不会随手删的位置
#    （/tmp 重启会清空，而 preset 用 link: 指向源目录，删了 DSH 起不来）
git clone https://github.com/Luolattee26/dsh-sentinel.git ~/src/dsh-sentinel
cd ~/src/dsh-sentinel

# 2. 安装
chmod +x install.sh scripts/*.sh
./install.sh

# 3. 验证
./scripts/verify.sh
```

装好后在 DSH 里**新建会话，模式选 Sentinel**。

预编译二进制在 git 里存的是 644，`install.sh` 会自动 `chmod +x` 并去掉 macOS 的
quarantine 标记。**手动跑二进制**时才需要自己 chmod：

```bash
chmod +x modes/sentinel/skills/sentinel/scripts/bin/codex-rollout-darwin-arm64
```

详细步骤与排错见 [docs/deploy-macos.md](docs/deploy-macos.md)。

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

**工作区设成项目目录而不是交接区，Sentinel 就能改你的代码了。** 这一步没有技术兜底，只能靠设对。

## 仓库结构

```
dsh-sentinel/
├── install.sh              一键安装（macOS / Linux）
├── install.ps1             一键安装（Windows）
├── modes/
│   └── sentinel/           可直接被 DSH 装载的 bundle
│       ├── package.json
│       ├── cordis.patch.yml      preset 定义（12 个插件）
│       └── skills/sentinel/
│           ├── SKILL.md          两档流程 + 输出契约
│           ├── templates/        任务书两份 + 追问模板
│           ├── references/       Codex 记录格式
│           └── scripts/          rollout 选读工具（Go，已编译三平台）
├── scripts/
│   ├── init-handoff.sh     建交接区 + 写 project.yml
│   └── verify.sh           安装后自检
└── docs/
    ├── deploy-macos.md
    ├── sentinel.md         设计说明与失效条件
    └── codex-rollout.md    Codex 记录格式与取数工具
```

## Codex 记录读取

Codex 的本地记录 90% 以上是 zstd 压缩的 `.jsonl.zst`，`sessions/` 与 `archived_sessions/`
两处都要扫（两者零重叠，归档里可能是更新的一条）。

`modes/sentinel/skills/sentinel/scripts/bin/` 里有编译好的单文件二进制，
**macOS 和 Windows 都不需要装任何运行时**：

| 平台 | 文件 |
|---|---|
| macOS Apple Silicon | `codex-rollout-darwin-arm64` |
| macOS Intel | `codex-rollout-darwin-amd64` |
| Windows x64 | `codex-rollout-windows-amd64.exe` |
| Linux x64 | `codex-rollout-linux-amd64` |

```bash
./codex-rollout-darwin-arm64 selftest
```

## 卸载

```bash
cd /tmp/dsh-sentinel && ./install.sh --uninstall
```

## 已知限制

- preset 通过 `link:` 装入 profile，**仓库路径不能删**，否则 profile 起不来。想换位置重新跑 `install.sh`。
- 只在 Windows 上验证过（DSH profile 加载、467 个真实 Codex 记录、`selftest` 7/7）。
  macOS 的二进制是交叉编译产物，格式与架构已核验，但**未在真机运行过**。
- 交接区的位置与"只读"靠约定，不靠强制。
