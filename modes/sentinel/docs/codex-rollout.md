# Codex 记录格式与取数

Sentinel 的 `audit` 要读 Codex 的本地记录。这里记的是**实测过的**格式，以及为什么取数走工具而不是手写脚本。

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

**两处 session id 零交集**：归档是另一批记录，不是副本。而且某个项目最新的记录**可能只在归档里**。
所以不能跳过归档，否则 audit 会拿旧记录当新故事讲。

## 行结构

每行一个 JSON：

```json
{ "timestamp": "...", "ordinal": 1, "type": "...", "payload": { ... } }
```

| `type` | `payload.type` | 用途 |
|---|---|---|
| `session_meta` | —— | `payload.cwd` 决定这条属于哪个项目 |
| `response_item` | `message` | 对话正文（主读物） |
| `response_item` | `custom_tool_call` | 执行了什么命令 |
| `response_item` | `custom_tool_call_output` | 命令输出 |
| `response_item` | `reasoning` | 思维链（**默认跳过**） |
| `event_msg` | `item_completed` / `token_count` / ... | 事件与计量 |

`session_meta` 永远是**第一行**，且带 `cwd` —— 这是"按项目筛选"的根据。

## 为什么需要工具

`.jsonl.zst` 要 zstd 解压。三条路：

| 方案 | 跨平台 | 用户侧要装 | 能否从 Windows 产出 Mac 产物 |
|---|---|---|---|
| shell + `zstd` CLI | 路径不同 | 解压工具 | —— |
| Node + `node:zlib`（≥23） | 是 | Node ≥ 23 | 脚本通用 |
| **Go + klauspost/compress** | 是 | **零** | **能（交叉编译）** |
| Rust + `zstd` crate | 是 | 需编译 | 不能（crates.io 不可达、无 macOS target） |

选了 Go：编译成不依赖运行时的单文件二进制，2.5 MB，两个平台各一份。

## 只读前 128 KB

判定一条记录属于哪个项目，只需要 `session_meta` 这一行。但为了读它把 104 MB 的文件整个解压是浪费。

实测：

| 做法 | 结果 |
|---|---|
| 整文件解压取首行 | 单个 104 MB 文件 294 ms |
| 只读前 128 KB + 流式解压 | **432/432 成功，全部 123 ms** |
| 只读前 64 KB | 仅 301/432 够用 |

关键：`klauspost/compress` 的流式解码器在输入不完整时**返回已解出的数据**而不是整体报错。

> 踩过的坑：这个测试不能用随机数据造样本。zstd 按块编码，不可压缩内容的截断点落在块中间时
> 一个字节都解不出，测到的是假场景。真实 rollout 是重复度很高的 JSONL，首块解压后就是 MB 级文本。
> 单元测试因此用"结构重复、内容唯一"的 JSONL 建模。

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
