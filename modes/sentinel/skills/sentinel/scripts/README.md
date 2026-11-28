# codex-rollout 工具

`audit` 取数的唯一实现。读取 Codex 的 rollout 记录（`.jsonl` 与 `.jsonl.zst`）。

**格式与退出码语义见 [docs/codex-rollout.md](../../../../../docs/codex-rollout.md)。** 这里只讲怎么改它。

## 用法

```bash
codex-rollout pick --root <project_root> [--mode develop|use] [--scope both|sessions|archives]
codex-rollout read --file <rollout> [--tail N] [--with-tools]
codex-rollout selftest
```

## 依赖

Go ≥ 1.25 构建；运行端零依赖（单文件二进制）。依赖已 vendor，构建无需网络。

```bash
./build.sh      # macOS / Linux
.\build.ps1     # Windows
go test ./...   # 6 个用例，含截断流、损坏数据、退出码回归
```

## 改动时不要退化

1. **只读前 128 KB，且必须流式解压。** 一次性 API 遇到截断压缩流会整体抛错，
   一个字节都不给；流式可以在拿到换行后停止。实测：整文件解压 1880 ms → 流式 123 ms。
2. **`reasoning` 永不返回。** 没有开关。
3. **损坏数据必须报错**，不能吞掉异常返回空数组——那会伪装成"本项目无记录"。
4. **无记录（退出码 3）与读失败（5）必须分开。**
5. **自检不写临时文件。** 某些沙箱 Temp 不可写，写文件会让"工具正常"被误报成失败。

## 测试用样本的坑

不要用随机数据造截断样本。zstd 按块编码，不可压缩内容的截断点落在块中间时一个字节都解不出，
测到的是假场景。真实 rollout 是重复度很高的 JSONL，首块解压后就是 MB 级文本。
单元测试因此用"结构重复、内容唯一"的 JSONL 建模。
