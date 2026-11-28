# DSH Sentinel 安装脚本（Windows）
#
#   .\install.ps1              安装
#   .\install.ps1 -Uninstall   卸载
#
# 与 install.sh 等价，只是平台不同。

param([switch]$Uninstall)

$ErrorActionPreference = 'Stop'
$RepoDir = $PSScriptRoot
$ModeDir = Join-Path $RepoDir 'modes\sentinel'
$ProfileName = if ($env:DSH_PROFILE) { $env:DSH_PROFILE } else { 'desktop' }
$DshHome = if ($env:DSH_HOME) { $env:DSH_HOME } else { Join-Path $env:USERPROFILE '.dsh' }
$ProfileDir = Join-Path $DshHome "profiles\$ProfileName"
$SkillsRoot = Join-Path $DshHome 'skills'

function Info($m) { Write-Host "==> $m" -ForegroundColor Cyan }
function Warn($m) { Write-Host "[!] $m" -ForegroundColor Yellow }
function Die($m)  { Write-Host "[x] $m" -ForegroundColor Red; exit 1 }

if ($Uninstall) {
  Info "从 profile '$ProfileName' 移除 sentinel bundle"
  if (Test-Path (Join-Path $ProfileDir 'package.json')) {
    Push-Location $ProfileDir
    try { dsh plugin --profile $ProfileName remove '@local/dsh-sentinel-preset' } catch { Warn "移除失败，可手动编辑 package.json" }
    Pop-Location
  }
  $link = Join-Path $SkillsRoot 'sentinel'
  if (Test-Path $link) { (Get-Item $link).Delete(); Info '已移除 skill 链接' }
  Info '完成。'
  exit 0
}

Info "仓库位置: $RepoDir"
if (-not (Test-Path $ModeDir)) { Die "找不到 $ModeDir" }

$dsh = Get-Command dsh -ErrorAction SilentlyContinue
if (-not $dsh) { Die '找不到 dsh 命令，请先安装 DeepSeek Harness' }
Info "dsh: $($dsh.Source)"

if (-not (Test-Path $ProfileDir)) {
  Die "找不到 profile '$ProfileName'（$ProfileDir）`n可先创建：dsh --profile $ProfileName --from-default-profile web"
}

Info "把 sentinel bundle 链入 profile '$ProfileName'"
Push-Location $ProfileDir
try {
  dsh plugin --profile $ProfileName add $ModeDir
  if ($LASTEXITCODE -ne 0) { Die 'dsh plugin add 失败' }
} finally { Pop-Location }

$pkg = Join-Path $ProfileDir 'package.json'
if ((Get-Content $pkg -Raw) -notmatch 'dsh-sentinel-preset') {
  Warn 'package.json 未出现 dsh-sentinel-preset，需手动登记到 dsh.profile.bundles'
} else { Info 'package.json 已登记' }

Info "链接 skill 到 $SkillsRoot\sentinel"
New-Item -ItemType Directory -Force -Path $SkillsRoot | Out-Null
$skillLink = Join-Path $SkillsRoot 'sentinel'
if (Test-Path $skillLink) {
  $item = Get-Item $skillLink
  if ($item.LinkType) { $item.Delete() } else { Warn "$skillLink 已存在且不是链接，跳过" }
}
if (-not (Test-Path $skillLink)) {
  New-Item -ItemType Junction -Path $skillLink -Target (Join-Path $ModeDir 'skills\sentinel') | Out-Null
  Info '已链接'
}

$bin = Join-Path $ModeDir 'skills\sentinel\scripts\bin\codex-rollout-windows-amd64.exe'
if (Test-Path $bin) {
  Info '自检：rollout 工具'
  & $bin selftest | Out-Null
  if ($LASTEXITCODE -eq 0) { Info 'selftest 通过' } else { Warn "selftest 未通过，手动看：$bin selftest" }
}

Info '自检：preset 是否被识别'
$dump = dsh --profile $ProfileName --dump-config 2>$null
if ($dump -match 'preset-sentinel') { Info 'preset-sentinel 已装载' } else { Warn 'dump-config 里没有，重启 DSH 后再试' }

Write-Host @'

────────────────────────────────────────
安装完成。
  1. 重启 DSH
  2. 新建会话，模式选 Sentinel
  3. 工作区指向交接区，不是项目目录
────────────────────────────────────────
'@ -ForegroundColor Green
