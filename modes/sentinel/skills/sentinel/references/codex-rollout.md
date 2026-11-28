# Codex CLI rollout 记录格式（已实测）

实测环境：`%USERPROFILE%\.codex\`，2026-11 的 Codex CLI（`cli_version` 0.171.0）。
取数一律走 `scripts/bin/` 里的 `codex-rollout`，不要手写 shell 配方。

## 1. 位置

| 路径 | 说明 |
|---|---|
| `%USERPROFILE%\.codex\sessions\YYYY\MM\DD\rollout-<时间戳>-<uuid>.jsonl` | 明文记录 |
| `%USERPROFILE%\.codex\sessions\...\rollout-*.jsonl.zst` | zstd 压缩，**占多数**（本机 270/298） |
| `%USERPROFILE%\.codex\archived_sessions\rollout-*.jsonl(.zst)` | 归档记录，**不是副本**（本机 176 个、410 MB，与 sessions 零重叠） |

两处都要扫，且归档里可能有更新的一条。`codex-rollout pick` 已合并两侧、按 mtime 倒序。

## 2. 行结构

每行一个 JSON：

```json
{ "timestamp": "...", "ordinal": 1, "type": "...", "payload": { ... } }
```

| `type` | `payload.type` | `payload` 字段 | 用途 |
|---|---|---|---|
| `session_meta` | —— | `cwd`、`model_provider`、`cli_version`、`session_id` | **判断这条属于哪个项目** |
| `response_item` | `message` | `role`（user/assistant/developer）、`content[]`（`{type, text}`） | 主读物 |
| `response_item` | `custom_tool_call` | `name`、`input`、`call_id`、`status` | 它执行了什么 |
| `response_item` | `custom_tool_call_output` | `call_id`、`output` | 执行结果 |
| `response_item` | `reasoning` | `summary`、`encrypted_content` | **默认跳过** |
| `response_item` | `additional_tools` / `configuration_update` | `tools` / `reasoning` | 环境变更 |
| `event_msg` | `item_completed`、`token_count`、`task_started`、`task_complete`、`thread_settings_applied` | —— | 事件与计量 |
| `token_usage_record`、`world_state`、`turn_context` | —— | —— | 计量与环境 |

`developer` 角色的 message 里通常就是任务书、系统指令一类被喂进去的东西——核查"它到底被交代了什么"时看这里。

## 3. 选哪一条记录

**不能只取 `LastWriteTime` 最新的**，最新那条很可能是别的项目。正确顺序：

1. 列出 `sessions/` 与 `archived_sessions/` 下所有 `*.jsonl` 和 `*.jsonl.zst`
2. 逐个读头部几行，取 `session_meta.payload.cwd`
3. 取 `cwd` 与 `project_root` 匹配的**最新**一条
4. 一条都不匹配 → 报告"本项目没有 Codex 记录"，并请用户指定路径

这条逻辑已在 `codex-rollout pick` 中实现，**不要重新手写**。

## 4. 取数

```bash
# 选：按 cwd 精确匹配项目，取最新一条（mode 取自 project.yml）
codex-rollout pick --root "<project_root>" --mode use

# 读：默认只出 message；要工具调用加 --with-tools
codex-rollout read --file "<pick.file>" --tail 300
codex-rollout read --file "<pick.file>" --tail 300 --with-tools

# 环境自检（含全量回归）
codex-rollout selftest
```

Windows 用 `scripts\bin\codex-rollout-windows-amd64.exe`，macOS 用
`scripts\bin\codex-rollout-darwin-arm64`（Apple Silicon）或 `-darwin-amd64`（Intel）。

实现与取舍见 `scripts/README.md`。要点：只读前 128 KB 压缩数据做流式解压，
432/432 个文件都能取到 `session_meta`，全部 123 ms；拿不到完整首行时回退整文件解压。

## 5. 坑

1. **文件可能数 MB。** 不要整文件读进内存再解析；`read` 已用 `--tail` 窗口化。
2. **字段名会随版本变。** 先跑一次 `pick`/`read`，解析失败就如实报告，不要猜字段。
3. **`content` 是数组不是字符串。** 元素形如 `{type, text}`，要把 `text` 拼起来。
4. **`custom_tool_call.input` 是字符串**（通常是 JSON 文本），需要时再单独解析。
5. **`.zst` 由工具处理**，不要手写解压。若遇解码失败（退出码 5），跳过该文件并在报告里说明，
   不要当作"本项目无记录"。
6. **`reasoning` 默认不读**，工具层也没有开关——需要读思维链必须由人明确要求并在报告里声明。
