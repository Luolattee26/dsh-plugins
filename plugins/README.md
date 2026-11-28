# plugins/ —— 加进任何 mode 的能力

一个 plugin 是往 DSH 里**加能力**的 bundle：工具、界面、后台服务。
它不定义 agent 的人格或流程——那是 `modes/` 的事。

判断标准：**如果它提供的功能在任何 mode 下都该能用，它就是 plugin。**

## 现有

目前为空。

## 结构约定

```
plugins/<name>/
├── package.json    name 用 @local/dsh-<name>，dsh.bundle.patch 指向自己的 patch
├── cordis.patch.yml
├── index.js        入口（如果是工具类插件）
├── client.js       如果有 Web 界面
├── locale/         zh.json / en.json
└── README.md       装什么、怎么验证
```

参考实现（另一个仓库里的 LitePan 运维插件）长这样：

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

## 加一个 plugin 的检查清单

- [ ] `package.json` 的 `exports` 与实际文件一致，`files` 列出了要发布的文件
- [ ] `cordis.patch.yml` 里插件 id 唯一，不与 mode 的 id 冲突
- [ ] 有 Web 界面才写 `dsh.client`，纯工具插件不要写
- [ ] 提供 `selftest` 或等效的自检入口，安装器要能验证它真的能用
- [ ] 在总 `install.sh` 的 `PLUGINS` 数组里加一行
- [ ] 在根 README 的表格里加一行

## 为什么现在为空

这个仓库先立住 **Sentinel 一个 mode**，把"区分类别、安装器、文档、验证"这条路走通。
插件等第一个真实需求出现再加——为虚空设计的插件目录，通常是错的。
