# Codex rollout 选读：契约说明

本目录提供 `codex-rollout` 的 Go 源码与三平台二进制，是 `audit` 取数的**唯一实现**。
文档不再写 PowerShell / bash 配方，避免"散文配方讲一套、程序做一套"两处漂移。

## 为什么是 Go（而非 Node / Rust）

Codex 本地记录 **432/467 是 `.jsonl.zst`**（zstd 压缩，本机 2026-11-28 实测）。
解压它需要 zstd，而三件事同时要满足：

| 方案 | 跨平台 | 用户侧要装什么 | 本机能否产出 Mac 产物 | 结论 |
|---|---|---|---|---|
| shell + `zstd` CLI | 路径不同 | 解压工具 | —— | 两套脚本，易漂移 |
| Node + `node:zlib`（≥23） | 是 | **Node ≥ 23** | 脚本通用 | 可用，但压了版本门槛 |
| **Go + klauspost/compress** | 是 | **什么都不用装** | **能（交叉编译）** | **采用** |
| Rust + `zstd` crate | 是 | 需编译或分发 | **不能**（crates.io 不可达、无 macOS target、无 MSVC） | 排除 |

关键差异不在性能——0.5 秒和 0.7 秒对人没有意义——而在**交付**：
Go 编成不依赖运行时的单文件二进制，2.5 MB，`cp` 过去就能跑；
macOS 的 arm64 / amd64 两份在本机 Windows 上直接交叉编译产出，用户侧零安装。

## 关键实现：只读前 128 KB

| 做法 | 实测（467 个真实文件） |
|---|---|
| 整文件解压取首行 | 对单个 104 MB 文件要 294 ms |
| 只读前 128 KB + 流式解压 | **432/432 成功取到 session_meta，全部 123 ms** |
| 只读前 64 KB | 仅 301/432 够用（首行被切断） |

`klauspost/compress` 的流式解码器在输入不完整时**返回已解出的数据**而非整体报错，
这是只读头部的技术前提。取不到完整首行时回退整文件解压（正确性优先）。

注意：真实 rollout 是重复度高的 JSONL，首块解压后就是 MB 级文本，所以截断点仍在首行之后。
不可压缩数据（随机字节）截断在块中间时一个字节都解不出——这是测试造样本时踩过的坑，
`main_test.go` 里的截断用例因此用"结构重复、内容唯一"的 JSONL 建模。

## 用法

```bash
# 1) 找到属于本项目的最新一条（按 session_meta.cwd 精确匹配）
codex-rollout pick --root <project_root> --mode use

# 2) 抽取消息（默认只出 message）
codex-rollout read --file <rollout> --tail 300

# 3) 需要看它执行了什么
codex-rollout read --file <rollout> --tail 300 --with-tools

# 4) 自检（含全量回归）
codex-rollout selftest
```

- `--home <dir>`：Codex 目录，默认 `$CODEX_HOME` 或 `~/.codex`
- `--scope both|sessions|archives`：扫描范围，默认 `both`（诊断/提速用）
- `--mode develop|use`：取自 `project.yml`，只影响"无匹配"时的判定与措辞
- `pick` 按 mtime 倒序取**第一条匹配**，即最新

## 二进制

| 平台 | 文件 |
|---|---|
| macOS Apple Silicon | `bin/codex-rollout-darwin-arm64` |
| macOS Intel | `bin/codex-rollout-darwin-amd64` |
| Windows x64 | `bin/codex-rollout-windows-amd64.exe` |
| Linux x64 | `bin/codex-rollout-linux-amd64` |

macOS 上首次运行可能被 Gatekeeper 拦。解除：

```bash
chmod +x codex-rollout-darwin-arm64
xattr -d com.apple.quarantine codex-rollout-darwin-arm64
```

## 重新构建

`vendor/` 已含全部依赖（0.9 MB），**构建不需要网络**。前提只有一个：构建机有 Go ≥ 1.25。

```bash
./build.sh          # macOS / Linux
.\build.ps1         # Windows
```

## 实测数据（本机 Windows，2026-11-28）

| 场景 | Go | 旧 Node 实现 |
|---|---|---|
| 命中（`E:\PFModel`） | 0.06 s | 0.19 s |
| 无命中，全量 467 个 | 0.48 s | 0.70 s |
| 无命中，仅归档（176 个 / 410 MB） | 0.26 s | 0.50 s |
| `read` 一个 26k 记录的 `.zst` | 0.9 s | 1.15 s |
| selftest | 0.42 s（7/7） | 0.37 s（7/7） |

两套实现的输出逐字段比对一致（pick 命中/三种无命中/read 的条数与正文），退出码 8 个用例全一致。
Go 版优势主要是启动开销更小，不是算法更优。

## 退出码

| 码 | 含义 | 该怎么处理 |
|---|---|---|
| 0 | 成功 | 继续 |
| 3 | **本项目无匹配记录** | 请人指定路径或粘贴文本；**不要**判定格式有问题 |
| 4 | 参数错误 | 按 `hint` 修正 |
| 5 | 解码失败 / 文件不可读 | 跳过该文件，在报告里说明 |
| 6 | 缺少 zstd 能力（保留） | 内置解码器不会触发；预留给将来换实现 |

## 硬约束（已落实，改动时不要退化）

1. **`reasoning` 永不返回。** 没有开关。需要读思维链必须由人明确要求并在报告里声明——
   监察官的信息集不能超过人。删掉 `--with-reasoning` 是刻意的。
2. **损坏数据必须报错。** 严禁吞掉异常返回空数组——那会伪装成"本项目无记录"。
3. **无记录（3）与读失败（5）必须区分。**
4. **只读**：不落盘、不修改 `~/.codex` 内任何记录。
5. **自检不写临时文件**：某些沙箱 Temp 不可写，写文件会让"工具正常"被误报成失败。

## 测试

```bash
go test ./...    # 6 个用例 / 9 个断言，含截断流、损坏数据、退出码回归
```

## 待在 macOS 上确认

当前只在 Windows 验证（Go 1.25.6，交叉编译产物，二进制格式与架构已核验）。
macOS 上需要确认：

- [ ] `chmod +x` 后能执行，Gatekeeper 未拦截
- [ ] `./codex-rollout-darwin-arm64 selftest` 7/7 通过
- [ ] `~/.codex` 布局与 `sessions/`、`archived_sessions/` 同名
