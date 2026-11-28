# modes/ —— 改了"会话怎么工作"的东西

一个 mode 是一个 **agent preset**：它决定新会话里 agent 的人格、工具集和流程，
也决定哪些工具被**拿掉**。

判断标准：**如果它改变的是"这个 agent 是谁、能做什么、按什么流程做事"，它就是 mode。**

## 现有

| mode | 一句话 | 文档 |
|---|---|---|
| `sentinel` | 只读监察，编译任务书、解读 Codex 输出 | [README](sentinel/README.md) · [设计](sentinel/DESIGN.md) |

## 结构约定

```
modes/<name>/
├── package.json        name 用 @local/dsh-<name>-preset，dsh.bundle.patch 指向下面的 patch
├── cordis.patch.yml    必须是 `- insert: [ { id: preset-<name>, name: '@deepseek-ai/dsh-agent-preset', ... } ]`
├── README.md           怎么用（给人看）
├── DESIGN.md           为什么这么设计、什么时候会失效
├── docs/               部署与平台相关的细节
├── scripts/            该 mode 专属的辅助脚本
└── skills/             agent 的 SKILL 与模板（DSH 从 ~/.dsh/skills 读）
```

## 加一个 mode 的检查清单

- [ ] `cordis.patch.yml` 里 preset id 唯一，`order` 不与其他 mode 冲突
- [ ] 明确列出了**从底板拿掉了什么**，以及理由（这比"加了什么"更容易出错）
- [ ] 如果依赖 shell 工具，`tool-pwsh` / `tool-bash` 两个都按平台 disable，不要只写一个
- [ ] SKILL 里的路径用相对或 `~`，不要写死开发机的绝对路径
- [ ] 在总 `install.sh` 的 `MODES` 数组里加一行
- [ ] 在根 README 的表格里加一行

## 注意

mode 是**互斥选择**：一个会话只能用一个 mode。所以 mode 越多，选择成本越高——
宁可一个 mode 里做得更深，也不要拆成一堆半成品。

需要给所有 mode 用的能力，做成 `plugins/` 里的 plugin，不要复制进每个 mode。
