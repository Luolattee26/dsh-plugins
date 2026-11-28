# Codex 记录读取（执行侧参考）

**权威说明在 [docs/codex-rollout.md](../../../../../docs/codex-rollout.md)。** 这里只留执行时必须记住的几条，
避免两处描述漂移。

## 取数一律走工具

```bash
BIN=modes/sentinel/skills/sentinel/scripts/bin/codex-rollout-darwin-arm64

$BIN pick --root "<project_root>" --mode use     # 按 session_meta.cwd 匹配，取最新一条
$BIN read --file "<pick.file>" --tail 300        # 默认只出 message
$BIN read --file "<pick.file>" --tail 300 --with-tools
$BIN selftest
```

不要手写 shell 解压配方：记录多为 `.jsonl.zst`，用 shell 要分平台写两套。

## 必须记住的

- `sessions/` 与 `archived_sessions/` **都要扫**，两者零重叠，归档里可能是更新的一条
- 按 `session_meta.payload.cwd` 匹配项目，**不能只取全局最新**——最新那条常是别的项目
- 退出码 **3 = 本项目无记录（正常）**，**5 = 读失败（异常）**，两者不能混
- `reasoning` 不返回，工具层没有开关；要读必须由人明确要求并写进报告免责
- `content` 是数组 `{type, text}`，不是字符串
- `custom_tool_call.input` 是字符串（通常是 JSON 文本），需要时再解析

## 字段速查

| `type` | `payload.type` | 用途 |
|---|---|---|
| `session_meta` | —— | `payload.cwd` 决定归属 |
| `response_item` | `message` | 对话正文（主读物） |
| `response_item` | `custom_tool_call` | 执行了什么 |
| `response_item` | `custom_tool_call_output` | 命令输出 |
| `response_item` | `reasoning` | 思维链（跳过） |
