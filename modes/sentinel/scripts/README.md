# sentinel/scripts

该 mode 专属的辅助脚本。

## init-handoff.sh

为一个项目建 Sentinel 交接区：

```bash
./init-handoff.sh ~/projects/litepan
# 产出 ~/projects/.litepan-sentinel/project.yml
```

交接区是 Sentinel 会话的**工作区**——项目只读，写只落在这里。
工作区设成项目目录，Sentinel 就能改你的代码了，这一步没有技术兜底。

脚本不会覆盖已存在的 `project.yml`，可以放心重复运行。
