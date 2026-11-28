# 新增条目约定

仓库里每个条目都是一个独立的 DSH bundle：目录里有 `package.json` 和 `cordis.patch.yml`。
安装器默认把它整份复制进 `~/.dsh/modes/<名字>`、在 home 补丁层登记，再用 `--bundle`
也能作为插件包装进 profile（见 [安装与排错](install.md)）。区别只在它**提供什么**。

## 先判断它是 mode 还是 plugin

| 问自己 | 是 → | 放 |
|---|---|---|
| 它改变"这个 agent 是谁、能用什么工具、按什么流程做事"吗 | mode | `modes/<name>/` |
| 它的能力在任何 mode 下都该能用吗 | plugin | `plugins/<name>/` |

一个 mode 装满工具也不会变成 plugin；一个 plugin 也不会自带人格。
拿不准时想一件事：**用户换掉这个 mode，这个能力还应该存在吗？** 应该 → plugin。

## 共同要求

- `package.json` 的 `name` 用 `@local/dsh-<name>`（mode 用 `@local/dsh-<name>-preset`）
- `dsh.bundle.patch` 指向自己的 `cordis.patch.yml`，插件 id / preset id 全仓库唯一
- 文本统一 LF（`.gitattributes` 已钉死），编辑器按 `.editorconfig`
- shell 脚本：`#!/usr/bin/env bash` + `set -euo pipefail`，**兼容 bash 3.2**（macOS 自带）
- 路径不要写死开发机的绝对路径；需要用户目录时用 `$DSH_HOME` / `~`
- 条目的 `cordis.patch.yml` 不能引用自己目录的相对路径：默认装法会把它复制到
  `~/.dsh/modes/<名字>` 再登记，preset 里只认 shipped 包名或绝对路径
- 加进根 `install.sh` 的条目表（`MODES` 或 `PLUGINS` 数组），并在根 README 的表格里加一行
- 不适用的情况要在安装器里**显式跳过并说明**，不要静默失效

## mode 额外要求

```
modes/<name>/
├── package.json
├── cordis.patch.yml    必须是 `- insert: [ { id: preset-<name>, name: '@deepseek-ai/dsh-agent-preset', ... } ]`
├── README.md           怎么用（给人看）
├── DESIGN.md           为什么这么设计、什么时候会失效
├── docs/               平台与部署细节
└── skills/<name>/      DSH 从 ~/.dsh/skills 读，安装器负责建链接
```

- [ ] 明确写出**从底板拿掉了什么**和理由——这比"加了什么"更容易留坑
- [ ] 依赖 shell 时 `tool-pwsh` / `tool-bash` 两个都按平台 disable，不要只写一个
- [ ] preset 的 `order` 不与已有 mode 冲突
- [ ] 若依赖平台相关二进制，按 `bin/<name>-<os>-<arch>` 命名，安装器里补权限与 quarantine 处理

mode 是**互斥选择**：一个会话只能用一个。所以宁可一个 mode 做得更深，也不要拆成一堆半成品。
需要给所有 mode 用的能力，做成 plugin，不要复制进每个 mode。

## plugin 额外要求

参考形态（另一个仓库的 LitePan 运维插件）：

```json
{
  "name": "@local/litepan-ops",
  "exports": { ".": "./index.js", "./client": "./client.js" },
  "dsh": {
    "bundle": { "patch": "./cordis.patch.yml" },
    "client": { "platform": "web", "immediately": true }
  }
}
```

- [ ] `package.json` 的 `exports` 与实际文件一致，`files` 列出要发布的文件
- [ ] 有 Web 界面才写 `dsh.client`，纯工具插件不要写
- [ ] 提供 `selftest` 或等效自检入口，安装器要能验证它真的能用

## 发布前

```bash
./scripts/verify.sh          # 失败数为 0 才算装好
.\scripts\verify.ps1         # Windows 上的同一套检查
./install.sh --list          # 条目表里能看见
```

新条目在 macOS 上至少要验证一次——交叉编译的二进制、软链、权限都可能在 macOS 上表现不同。
