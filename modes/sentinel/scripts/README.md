# sentinel/scripts

```bash
./init-handoff.sh ~/projects/litepan
# Windows: .\init-handoff.ps1 C:\projects\litepan
# 产出 ~/projects/.litepan-sentinel/project.yml
```

交接区是 Sentinel 会话的**工作区**——项目只读，写只落在这里。
工作区设成项目目录，Sentinel 就能改你的代码，这一步没有技术兜底。

不会覆盖已存在的 `project.yml`，可放心重复运行。
