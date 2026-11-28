# DSH Plugins

给 [DeepSeek Harness](https://github.com/deepseek-ai) 用的**模式（modes）与插件（plugins）**合集。
一个仓库，装一次，按需启用。

| 名称 | 类型 | 是什么 | 状态 |
|---|---|---|---|
| [Sentinel](modes/sentinel/) | mode | 只读监察：把人的话编译成 Codex 任务书，把 Codex 的输出解读回人话 | 可用 |

> 装了但没有想要的？见 [docs/install.md](docs/install.md) 的选择性安装。

## 两种东西，别混

DSH 里 mode 和 plugin 都是 bundle，但职责不同：

| | mode | plugin |
|---|---|---|
| 提供 | **agent preset**：人格、工具集、流程 | **能力**：工具、界面、服务 |
| 作用范围 | 定义一个会话怎么工作 | 加进任何 mode |
| 例子 | Sentinel（监察） | 某个容器运维面板 |
| 在仓库里 | `modes/<name>/` | `plugins/<name>/` |

一个 mode 装满工具也不会变成 plugin，一个 plugin 也不会自带人格。

## 快速开始

```bash
git clone https://github.com/Luolattee26/dsh-plugins.git ~/src/dsh-plugins
cd ~/src/dsh-plugins

# 装全部（目前就是 Sentinel 一个 mode）
./install.sh

# 或只装/只卸某一项
./install.sh sentinel
./install.sh --list
./install.sh --uninstall sentinel
```

Windows 用 `.\install.ps1`，参数相同。

**不要放在 `/tmp`** —— bundle 是用 `link:` 装进 DSH profile 的，源目录被删，DSH 就起不来。
推荐 `~/src/dsh-plugins` 或 `~/Applications/dsh-plugins`。

装完**重启 DSH**，新建会话时模式下拉里会出现 Sentinel。

> 预编译二进制在 git 里是 644，`install.sh` 会自动 `chmod +x` 并去掉 macOS 的 quarantine 标记。

## 仓库结构

```
dsh-plugins/
├── install.sh / install.ps1     总安装器（装哪个、卸哪个、列清单）
├── scripts/verify.sh            安装后自检
├── docs/
│   └── install.md               安装细节与排错
├── modes/
│   └── sentinel/                只读监察模式
│       ├── README.md            用法
│       ├── DESIGN.md            设计前提与失效条件
│       ├── cordis.patch.yml     preset 定义
│       ├── package.json
│       ├── docs/                macOS 部署、Codex 记录格式
│       ├── scripts/             建交接区
│       └── skills/sentinel/     SKILL + 模板 + rollout 工具（Go，四平台二进制）
└── plugins/
    └── README.md                加插件的规矩（目前为空）
```

## 加新东西的规矩

- **mode 放 `modes/<name>/`**，plugin 放 `plugins/<name>/`，各自独立可被 DSH 直接 `link:`
- 每个条目一个 `package.json`，`dsh.bundle.patch` 指向自己的 `cordis.patch.yml`
- 二进制如果平台相关，按 `bin/<name>-<os>-<arch>` 命名，并在安装器里加一行
- 文本统一 LF（`.gitattributes` 已钉死），shell 脚本用 `#!/usr/bin/env bash` 且兼容 bash 3.2
- 不适用的条目在 `install.sh` 里显式跳过并说明原因，不静默失效

## 已知限制

- bundle 走 `link:`，**仓库目录不能删**。换位置重跑安装器即可。
- 只在 Windows 上验证过 DSH profile 加载。macOS 的二进制是交叉编译产物：
  Mach-O 格式与 arm64 / x86_64 架构已核验，未在真机运行。
  详见 [Sentinel 部署说明](modes/sentinel/docs/deploy-macos.md#已知未验证项)。
- shell 脚本未被执行验证（开发环境的沙箱禁止起子进程），只做了语法与兼容性审查。

## 卸载

```bash
./install.sh --uninstall          # 全部
./install.sh --uninstall sentinel # 单项
```

之后仓库目录可自行删除。
