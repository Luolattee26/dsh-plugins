# 为一个项目建 Sentinel 交接区（Windows）。
#
#   .\init-handoff.ps1 <项目根> [交接区路径]
#
# 默认交接区：<项目父目录>\.<项目名>-sentinel
# 例如  C:\Users\you\projects\litepan  ->  C:\Users\you\projects\.litepan-sentinel
#
# 交接区是 Sentinel 会话的工作区：项目只读，写只落在这里。
# 与 init-handoff.sh 等价。

param(
  [Parameter(Position = 0)][string]$ProjectRoot,
  [Parameter(Position = 1)][string]$Handoff
)

$ErrorActionPreference = 'Stop'

if (-not $ProjectRoot) {
  Write-Host '用法: .\init-handoff.ps1 <项目根> [交接区路径]' -ForegroundColor Red
  exit 2
}

$root = Resolve-Path -LiteralPath $ProjectRoot -ErrorAction SilentlyContinue
if (-not $root) {
  Write-Host "[x] 项目目录不存在: $ProjectRoot" -ForegroundColor Red
  exit 1
}
$root = $root.Path

$name = Split-Path $root -Leaf
$parent = Split-Path $root -Parent
if (-not $Handoff) { $Handoff = Join-Path $parent ".$name-sentinel" }

if (Test-Path -LiteralPath $Handoff) {
  Write-Host "[!] 交接区已存在: $Handoff" -ForegroundColor Yellow
} else {
  New-Item -ItemType Directory -Force -Path $Handoff | Out-Null
  Write-Host "==> 已创建交接区: $Handoff" -ForegroundColor Cyan
}

# 不覆盖已有配置：交接区可能已经记录了 brief 等选择
$cfg = Join-Path $Handoff 'project.yml'
if (Test-Path $cfg) {
  Write-Host "[!] $cfg 已存在，未改动" -ForegroundColor Yellow
} else {
  @(
    "name: $name"
    'mode: use              # use = 这个交接区用来管别的项目'
    "project_root: $root"
    'brief: short           # short = 简洁版任务书；full = 完整版'
  ) | Set-Content $cfg -Encoding utf8
  Write-Host "==> 已写入 $cfg" -ForegroundColor Cyan
}

Write-Host @"

下一步：
  1. 开新的 DSH 会话，模式选 Sentinel
  2. 工作区指向：$Handoff
     ——不是 $root，这是「项目只读」的实现方式
  3. 会话里说「出任务书」或「审一下」

注意：交接区没有技术手段阻止 Codex 访问，也没有手段阻止 Sentinel 写项目。
      边界靠工作区设对，这一步没有兜底。
"@
