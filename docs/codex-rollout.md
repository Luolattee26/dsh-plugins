# Codex 记录格式与取数

Sentinel 的 `audit` 要读 Codex 的本地记录。这份文档是**权威说明**，agent 侧的精简版在
[skills/sentinel/references](../modes/sentinel/skills/sentinel/references/codex-rollout.md)。

## 位置

| 路径 | 说明 |
|---|---|
| `~/.codex/sessions/YYYY/MM/DD/rollout-<ts>-<uuid>.jsonl` | 明文记录 |
| `~/.codex/sessions/.../rollout-*.jsonl.zst` | zstd 压缩，**占多数** |
| `~/.codex/archived_sessions/rollout-*.jsonl(.zst)` | 归档记录，**不是副本** |

本机实测（2026-11-28，467 个文件）：

| 目录 | 文件数 | 体积 | 压缩占比 |
|---|---|---|---|
| `sessions/` | 291 | 52 MB | 270/298 |
| `archived_sessions/` | 176 | **410 MB** | 162/169 |

**两处 session id 零交集**：归档是另一批记录。某个项目最新的记录**可能只在归档里**，
跳过归档会让 audit 拿旧记录当新故事讲。

## 行结构

每行一个 JSON：`{ "timestamp", "ordinal", "type", "payload" }`。
`session_meta` 永远是**第一行**，且带 `payload.cwd` —— 这是"按项目筛选"的根据。

| `type` | `payload.type` | 用途 |
|---|---|---|
| `session_meta` | —— | `cwd` 决定归属 |
| `response_item` | `message` | 对话正文（主读物） |
| `response_item` | `custom_tool_call` | 执行了什么 |
| `response_item` | `custom_tool_call_output` | 命令输出 |
| `response_item` | `reasoning` | 思维链（**默认跳过**） |

## 为什么用 Go 写的工具

`.jsonl.zst` 要 zstd 解压，而三件事要同时满足：跨平台、用户侧零安装、能从一台机器产出另一平台的产物。

| 方案 | 用户侧要装 | 能否交叉编译 |
|---|---|---|
| shell + `zstd` CLI | 解压工具 | —— |
| Node + `node:zlib`（≥23） | Node ≥ 23 | 脚本通用 |
| **Go + klauspost/compress** | **零** | **能** |
| Rust + `zstd` crate | 需编译 | 不能（开发机 crates.io 不可达） |

## 只读前 128 KB

判定归属只需要 `session_meta` 一行，不该为此解压整个文件（单文件最大 104 MB）。

| 做法 | 实测 |
|---|---|
| 整文件解压取首行 | 单个 104 MB 文件 294 ms |
| 只读前 128 KB + 流式解压 | **432/432 成功，全部 123 ms** |
| 只读前 64 KB | 仅 301/432 够用 |

关键：`klauspost/compress` 的流式解码器在输入不完整时**返回已解出的数据**而不是整体报错。

> 测试上的坑：不能用随机数据造样本。zstd 按块编码，不可压缩内容的截断点落在块中间时
> 一个字节都解不出，测到的是假场景。单元测试因此用"结构重复、内容唯一"的 JSONL 建模。

## 用法

```bash
BIN=modes/sentinel/skills/sentinel/scripts/bin/codex-rollout-darwin-arm64

$BIN pick --root "$HOME/projects/litepan" --mode use
$BIN read --file "<pick.file>" --tail 300
$BIN read --file "<pick.file>" --tail 300 --with-tools
$BIN selftest
```

| 选项 | 作用 |
|---|---|
| `--home <dir>` | Codex 目录，默认 `$CODEX_HOME` 或 `~/.codex` |
| `--scope both\|sessions\|archives` | 扫描范围，默认 `both`（诊断/提速用） |
| `--mode develop\|use` | 取自 `project.yml`，只影响"无匹配"时的措辞 |
| `--with-tools` | 除 message 外还输出 `custom_tool_call` |

`pick` 按 mtime 倒序取**第一条 cwd 匹配**的记录，即最新。

## 退出码

| 码 | 含义 | 该怎么处理 |
|---|---|---|
| 0 | 成功 | 继续 |
| 3 | **本项目无匹配记录** | 请人指定路径或粘贴文本；**不要**判定格式有问题 |
| 4 | 参数错误 | 按 `hint` 修正 |
| 5 | 解码失败 / 文件不可读 | 跳过该文件，在报告里说明 |
| 6 | 缺少 zstd 能力 | 内置解码器不会触发，预留给换实现 |

**3 和 5 必须分开**：无记录是正常的（还没用 Codex 跑过这个项目），读失败是异常。
混在一起会让"工具坏了"伪装成"没有记录"。

## 硬约束

1. **`reasoning` 永不返回。** 没有开关，删掉 `--with-reasoning` 是刻意的。
2. **损坏数据必须报错**，不能吞掉异常返回空数组。
3. **只读**：不落盘、不修改 `~/.codex` 内任何记录。
4. **自检不写临时文件**：某些沙箱 Temp 不可写，写文件会让"工具正常"被误报成失败。

## 重新构建

```bash
cd modes/sentinel/skills/sentinel/scripts
./build.sh      # 需要 Go ≥ 1.25；vendor/ 已含全部依赖，不需要网络
```

产物在 `bin/`。
