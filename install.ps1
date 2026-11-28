# DSH Plugins 总安装器（Windows）
#
#   .\install.ps1                    安装全部
#   .\install.ps1 sentinel           只装 sentinel
#   .\install.ps1 -Uninstall         卸载全部
#   .\install.ps1 -Uninstall sentinel
#   .\install.ps1 -List              列出可装项
#
# 与 install.sh 等价。

param(
  [switch]$Uninstall,
  [switch]$List,
  [string]$Name
)

$ErrorActionPreference = 'Stop'
$RepoDir = $PSScriptRoot
$ProfileName = if ($env:DSH_PROFILE) { $env:DSH_PROFILE } else { 'desktop' }
$DshHome = if ($env:DSH_HOME) { $env:DSH_HOME } else { Join-Path $env:USERPROFILE '.dsh' }
$ProfileDir = Join-Path $DshHome "profiles\$ProfileName"
$SkillsRoot = Join-Path $DshHome 'skills'

# 条目表：Name / Type / Path / Bundle
$Entries = @(
  [pscustomobject]@{ Name = 'sentinel'; Type = 'mode'; Path = 'modes\sentinel'; Bundle = '@local/dsh-sentinel-preset' }
)

function Info($m) { Write-Host "==> $m" -ForegroundColor Cyan }
function Warn($m) { Write-Host "[!] $m" -ForegroundColor Yellow }
function Die($m)  { Write-Host "[x] $m" -ForegroundColor Red; exit 1 }

function Show-List {
  $Entries | Select-Object Name, Type, Path | Format-Table -AutoSize
  Write-Host '用法：.\install.ps1 [-Name] sentinel   .\install.ps1 -Uninstall sentinel'
}

function Require-Dsh {
  if (-not (Get-Command dsh -ErrorAction SilentlyContinue)) { Die '找不到 dsh 命令，请先安装 DeepSeek Harness' }
  if (-not (Test-Path $ProfileDir)) {
    Die "找不到 profile '$ProfileName'（$ProfileDir）`n可先创建：dsh --profile $ProfileName --from-default-profile web"
  }
}

function Install-Entry($e) {
  $path = Join-Path $RepoDir $e.Path
  if (-not (Test-Path $path)) { Warn "$($e.Name): 目录不存在，跳过"; return }
  if (-not (Test-Path (Join-Path $path 'package.json'))) { Warn "$($e.Name): 缺 package.json，跳过"; return }

  Info "安装 $($e.Type) '$($e.Name)'"
  Push-Location $ProfileDir
  try {
    dsh plugin --profile $ProfileName add $path
    if ($LASTEXITCODE -ne 0) { Warn "$($e.Name): dsh plugin add 失败"; return }
  } finally { Pop-Location }

  $pkgJson = Get-Content (Join-Path $ProfileDir 'package.json') -Raw
  if ($pkgJson -match [regex]::Escape($e.Bundle)) { Info "  $($e.Bundle) 已登记" }
  else { Warn "  package.json 里没有 $($e.Bundle) —— 需手动加入 dsh.profile.bundles" }

  $skillSrc = Join-Path $path "skills\$($e.Name)"
  if (Test-Path $skillSrc) {
    New-Item -ItemType Directory -Force -Path $SkillsRoot | Out-Null
    $link = Join-Path $SkillsRoot $e.Name
    if (Test-Path $link) {
      $item = Get-Item $link
      if ($item.LinkType) { $item.Delete() } else { Warn "  $link 已存在且不是链接，跳过"; return }
    }
    New-Item -ItemType Junction -Path $link -Target $skillSrc | Out-Null
    Info "  skill 已链接 -> $skillSrc"
  }
}

function Uninstall-Entry($e) {
  Info "卸载 '$($e.Name)'"
  if (Test-Path (Join-Path $ProfileDir 'package.json')) {
    Push-Location $ProfileDir
    try { dsh plugin --profile $ProfileName remove $e.Bundle } catch { Warn '  移除失败，可手动编辑 package.json' }
    finally { Pop-Location }
  }
  $link = Join-Path $SkillsRoot $e.Name
  if ((Test-Path $link) -and (Get-Item $link).LinkType) { (Get-Item $link).Delete(); Info '  skill 链接已移除' }
}

# ---------- 入口 ----------

if ($List) { Show-List; exit 0 }

Require-Dsh

if ($Name) {
  $entry = $Entries | Where-Object { $_.Name -eq $Name }
  if (-not $entry) { Die "没有名为 '$Name' 的条目。用 -List 看可装项。" }
  if ($Uninstall) { Uninstall-Entry $entry } else { Install-Entry $entry }
} else {
  foreach ($e in $Entries) {
    if ($Uninstall) { Uninstall-Entry $e } else { Install-Entry $e }
  }
}

if (-not $Uninstall) {
  Info '自检'
  $dump = dsh --profile $ProfileName --dump-config 2>$null
  if ($dump -match 'preset-sentinel') { Info '  preset-sentinel 已装载' }
  else { Warn '  dump-config 里没有 preset-sentinel，重启 DSH 后再试' }

  Write-Host @'

────────────────────────────────────────
下一步：
  1. 重启 DSH
  2. 新建会话，模式选 Sentinel
  3. 工作区指向交接区，不是项目目录
     建交接区：modes\sentinel\scripts\init-handoff.ps1（见文档）
────────────────────────────────────────
'@ -ForegroundColor Green
}
