# DSH Plugins 总安装器（Windows）
#
#   .\install.ps1                    一键装（复制到 ~/.dsh/modes，登记到 ~/.dsh/cordis.patch.yml）
#   .\install.ps1 sentinel           同上，只装这一个
#   .\install.ps1 -Uninstall         卸载
#   .\install.ps1 -List              列出可装项
#
#   .\install.ps1 -AsBundle          另一种装法：作为插件包装进 profile（会出现在「插件」页，
#                                    代价是仓库目录必须保留）
#   .\install.ps1 -Link              开发用：不复制，skill 直接链到仓库这份
#
# 一键方式不碰 DSH 的插件管理，也不碰 profile 的 package.json：
#   1. 把 modes/<名字> 复制到 $DSH_HOME/modes/<名字>
#   2. 在 $DSH_HOME/cordis.patch.yml（home 补丁层，用户自己的文件）登记这个 preset
#   3. 把 $DSH_HOME/skills/<名字> 链到复制过去的那份
# 所以装完 clone 可以删，DSH 数据目录里也只多出一个 modes/<名字>。
#
# 退出码：0 装好；1 失败；2 还差一步（脚本说清是哪一步）。

param(
  [switch]$Uninstall,
  [switch]$List,
  [switch]$AsBundle,
  [switch]$Link,
  [string]$Name
)

$ErrorActionPreference = 'Stop'

$RepoDir     = $PSScriptRoot
$ProfileName = if ($env:DSH_PROFILE) { $env:DSH_PROFILE } else { 'desktop' }
$DshHome     = if ($env:DSH_HOME) { $env:DSH_HOME } else { Join-Path $env:USERPROFILE '.dsh' }
$ProfileDir  = Join-Path $DshHome "profiles\$ProfileName"
$SkillsRoot  = Join-Path $DshHome 'skills'
$ModesRoot   = Join-Path $DshHome 'modes'
$HomePatch   = Join-Path $DshHome 'cordis.patch.yml'
$IsDesktop   = $ProfileName -ieq 'desktop'

$BlockBegin = '# >>> dsh-plugins:'
$BlockEnd   = '# <<< dsh-plugins:'

$Entries = @(
  [pscustomobject]@{
    Name   = 'sentinel'
    Title  = 'Sentinel'
    Kind   = '模式'
    Path   = 'modes\sentinel'
    Bundle = '@local/dsh-sentinel-preset'
    Skill  = 'sentinel'
    Preset = 'preset-sentinel'
    Init   = 'init-handoff.ps1'
  }
)

function Head($m) { Write-Host "==> $m" -ForegroundColor Cyan }
function Say($m)  { Write-Host $m }
function Die($m)  { Write-Host ''; Write-Host $m -ForegroundColor Red; exit 1 }

function Show-List {
  Say '可装的条目：'
  foreach ($e in $Entries) { Say "  $($e.Name)（$($e.Kind)） → $($e.Path)" }
  Say ''
  Say '用法：.\install.ps1 sentinel    .\install.ps1 -Uninstall    .\install.ps1 -List'
  Say '      .\install.ps1 -AsBundle（装成插件包）    .\install.ps1 -Link（开发用）'
}

# ---------- 路径与状态 ----------

function Resolve-SpecPath([string]$spec, [string]$base) {
  if (-not $spec) { return '' }
  $p = ($spec -replace '^link:', '') -replace '/', '\'
  try {
    if (-not [System.IO.Path]::IsPathRooted($p)) { $p = Join-Path $base $p }
    $p = [System.IO.Path]::GetFullPath($p)
  } catch { }
  return $p.TrimEnd('\')
}

function Test-SamePath([string]$a, [string]$b) {
  if (-not $a -or -not $b) { return $false }
  return [string]::Equals($a.TrimEnd('\'), $b.TrimEnd('\'), [StringComparison]::OrdinalIgnoreCase)
}

function Get-LinkTarget([string]$path) {
  $item = Get-Item $path -ErrorAction SilentlyContinue
  if (-not $item) { return '' }

  $target = ''
  if ($item.PSObject.Methods['ResolveLinkTarget']) {
    try {
      $resolved = $item.ResolveLinkTarget($true)
      if ($resolved) { $target = $resolved.FullName }
    } catch { }
  }
  if (-not $target) {
    # Windows PowerShell 5.1 只有 .Target；junction 可能带 NT 路径前缀
    $target = [string]@($item.Target)[0]
    $target = $target -replace '^Global\\', '' -replace '^\\\\\?\\', '' -replace '^\\\?\\', ''
  }
  if (-not $target) { return '' }
  if (-not [System.IO.Path]::IsPathRooted($target)) { $target = Join-Path (Split-Path $path -Parent) $target }
  try { $target = [System.IO.Path]::GetFullPath($target) } catch { }
  return $target.TrimEnd('\')
}

function Read-Text([string]$path) {
  if (-not (Test-Path $path)) { return '' }
  return ((Get-Content $path -Raw) -replace "^\uFEFF", '')
}

function Write-Text([string]$path, [string]$text) {
  New-Item -ItemType Directory -Force -Path (Split-Path $path -Parent) | Out-Null
  $tmp = "$path.tmp"
  [System.IO.File]::WriteAllText($tmp, $text, [System.Text.UTF8Encoding]::new($false))
  Move-Item $tmp $path -Force
}

function Get-InstalledPath($e) { return (Join-Path $ModesRoot $e.Name) }

# 插件包方式留下的痕迹（profile 里的依赖 + 启动列表）
function Get-BundleState($e) {
  $state = [pscustomobject]@{ Installed = $false; SpecPath = ''; InBundles = $false }
  $pkgFile = Join-Path $ProfileDir 'package.json'
  if (-not (Test-Path $pkgFile)) { return $state }

  $pkg = $null
  try { $pkg = Get-Content $pkgFile -Raw | ConvertFrom-Json } catch { }
  if (-not $pkg) { return $state }

  if ($pkg.dependencies) {
    $dep = $pkg.dependencies.PSObject.Properties[$e.Bundle]
    if ($dep) {
      $state.Installed = $true
      $state.SpecPath = Resolve-SpecPath ([string]$dep.Value) $ProfileDir
    }
  }
  if ($pkg.dsh -and $pkg.dsh.profile) {
    $state.InBundles = (@($pkg.dsh.profile.bundles) -contains $e.Bundle)
  }
  return $state
}

function Test-PatchBlock($e) {
  return (Read-Text $HomePatch).Contains("$BlockBegin$($e.Name)")
}

function Test-PatchInstall($e) {
  if (-not (Test-PatchBlock $e)) { return $false }
  if (-not (Test-Path (Join-Path (Get-InstalledPath $e) 'package.json'))) { return $false }
  return (Test-Path (Join-Path (Join-Path $SkillsRoot $e.Skill) 'SKILL.md'))
}

# ---------- home 补丁层 ----------

function Remove-PatchBlock([string]$text, $e) {
  $pattern = "(?s)\r?\n?" + [regex]::Escape("$BlockBegin$($e.Name)") +
    '.*?' + [regex]::Escape("$BlockEnd$($e.Name)") + '[^\n]*\r?\n?'
  return [regex]::Replace($text, $pattern, "`n")
}

# 只接受「空的」或者「顶层是数组」的补丁文件，别把别人的映射写坏
function Test-PatchArray([string]$text) {
  foreach ($line in ($text -split "`r?`n")) {
    $t = $line.Trim()
    if (-not $t) { continue }
    if ($t.StartsWith('#')) { continue }
    return $t.StartsWith('-')
  }
  return $true
}

function Get-PatchBlock($e) {
  $body = (Read-Text (Join-Path (Join-Path $RepoDir $e.Path) 'cordis.patch.yml')).TrimEnd()
  return "$BlockBegin$($e.Name)`n$body`n$BlockEnd$($e.Name)`n"
}

# 返回 created / updated / unchanged / refused
function Set-HomePatch($e) {
  $block = Get-PatchBlock $e
  $existing = Read-Text $HomePatch

  if (-not $existing.Trim()) {
    Write-Text $HomePatch $block
    return 'created'
  }

  $stripped = Remove-PatchBlock $existing $e
  if (-not (Test-PatchArray $stripped)) { return 'refused' }

  $had = $existing.Contains("$BlockBegin$($e.Name)")
  $new = $stripped.TrimEnd()
  if ($new) { $new += "`n`n" }
  $new += $block
  if ($new -eq $existing) { return 'unchanged' }

  Copy-Item $HomePatch "$HomePatch.bak-$(Get-Date -Format yyyyMMddHHmmss)" -Force
  Write-Text $HomePatch $new
  if ($had) { return 'updated' }
  return 'created'
}

function Remove-HomePatch($e) {
  $existing = Read-Text $HomePatch
  if (-not $existing.Contains("$BlockBegin$($e.Name)")) { return $false }
  $new = (Remove-PatchBlock $existing $e).TrimEnd()
  Copy-Item $HomePatch "$HomePatch.bak-$(Get-Date -Format yyyyMMddHHmmss)" -Force
  if ($new) { Write-Text $HomePatch ($new + "`n") } else { Remove-Item $HomePatch -Force }
  return $true
}

# ---------- 动作 ----------

function Sync-SkillLink($e, [string]$target) {
  New-Item -ItemType Directory -Force -Path $SkillsRoot | Out-Null
  $skillLink = Join-Path $SkillsRoot $e.Skill

  if (Test-Path $skillLink) {
    $item = Get-Item $skillLink
    if (-not $item.LinkType) { return "~/.dsh/skills/$($e.Skill) 是真目录，没动它。" }
    if (Test-SamePath (Get-LinkTarget $skillLink) $target) { return $null }
    (Get-Item $skillLink).Delete()
  }

  New-Item -ItemType Junction -Path $skillLink -Target $target | Out-Null
  return "skill 链到：$skillLink"
}

function Remove-Dir([string]$path) {
  try { Remove-Item $path -Recurse -Force }
  catch { cmd /c rmdir /s /q "$path" | Out-Null }
}

function Install-ModeCopy($e) {
  $src = Join-Path $RepoDir $e.Path
  $dst = Get-InstalledPath $e
  New-Item -ItemType Directory -Force -Path $ModesRoot | Out-Null
  if (Test-Path $dst) { Remove-Dir $dst }
  Copy-Item $src $dst -Recurse -Force
  return $dst
}

function Install-Patch($e) {
  Head "装 $($e.Title)（$($e.Kind)）"
  Say ''

  $bundle = Get-BundleState $e
  if ($bundle.Installed) {
    Say '    DSH 里已经有一份 Sentinel（插件页那份）。两种装法只能选一种：'
    Say ''
    Say '      - 想换成不用 clone 的一键方式：先「插件」页卸载，再跑一遍本脚本'
    Say '      - 想保持现在这份：不用再跑，它已经装好了（-AsBundle 会确认）'
    exit 2
  }

  $skillLink = Join-Path $SkillsRoot $e.Skill
  if ((Test-Path $skillLink) -and -not (Get-Item $skillLink).LinkType -and
      -not (Test-Path (Join-Path $skillLink 'SKILL.md'))) {
    Say "    ~/.dsh/skills/$($e.Skill) 被别的东西占了。"
    Say '    先把它移走（或改名），再跑一遍本脚本。'
    exit 2
  }

  $was = Test-PatchInstall $e
  if ($was) { Say '    已经装过，这次按仓库现在的版本更新。'; Say '' }

  $dest = if ($Link) { Join-Path (Join-Path $RepoDir $e.Path) 'skills' } else { Install-ModeCopy $e }

  $patchState = Set-HomePatch $e
  if ($patchState -eq 'refused') {
    Die "没动 $HomePatch：它的顶层不是列表（可能被别的东西写过）。`n手动看一眼再跑，或者先把它移走。"
  }

  $skillTarget = if ($Link) { Join-Path $dest $e.Skill } else { Join-Path (Join-Path $dest 'skills') $e.Skill }
  $note = Sync-SkillLink $e $skillTarget

  if ($Link) {
    Say "    仓库这份：$dest"
  } else {
    Say "    $(if ($was) { '已更新' } else { '装好了' })：$dest"
  }
  Say "    登记：$HomePatch"
  if ($note) { Say "    $note" }
  Say ''
  Say "    重启 DSH（刷新页面不够），新建会话时模式选 $($e.Title)。"
  Say '    工作区指向交接区，不是项目目录：'
  Say "        $(Join-Path (Join-Path $dest 'scripts') $e.Init) <项目根>"
  Say ''
  if ($Link) {
    Say '    开发模式（-Link）：skill 直接链到仓库，仓库不能删。'
  } else {
    Say '    这个 clone 可以删了：装的那份在 ~/.dsh/modes/ 里，不引用仓库。'
    Say '    升级：再 clone 一次，跑一遍本脚本。'
  }
}

function Install-Bundle($e) {
  Head "装 $($e.Title)（$($e.Kind)，插件包方式）"
  Say ''

  if (Test-PatchBlock $e) {
    Die "一键方式已经装过了（登记在 $HomePatch）。`n要改成插件包方式，先跑：.\install.ps1 -Uninstall"
  }

  $path = Join-Path $RepoDir $e.Path
  $bundle = Get-BundleState $e

  if ($IsDesktop) {
    if ($bundle.Installed -and (Test-SamePath $bundle.SpecPath $path)) {
      Say "    已经装好：$($bundle.SpecPath)"
      Say ''
      Say '    插件包方式下仓库不能删：DSH 直接引用这里的文件。'
      exit 0
    }
    Say '    插件包方式只能从界面装：'
    Say ''
    Say '      左侧「插件」→「添加插件」→「安装第三方插件」'
    Say "      路径：$path"
    Say ''
    Say '    装完再跑一次 .\install.ps1 -AsBundle，它会确认。'
    exit 2
  }

  if (-not (Test-Path $ProfileDir)) {
    Die "找不到 profile '$ProfileName'（$ProfileDir）。插件包方式需要一个 profile。"
  }

  Push-Location $ProfileDir
  try {
    dsh plugin --profile $ProfileName add $path
    $code = $LASTEXITCODE
  } finally { Pop-Location }
  if ($code -ne 0) { Die "没装成（dsh plugin add 退出码 $code）。" }

  $after = Get-BundleState $e
  $note = Sync-SkillLink $e (Join-Path (Join-Path $path 'skills') $e.Skill)
  Say ''
  if ($note) { Say "    $note"; Say '' }

  if (-not $after.InBundles) {
    Say "    还差一步：$($e.Title) 没进启动列表，重启 DSH 后模式下拉里不会出现。"
    Say ''
    Say "    编辑 $ProfileDir\package.json，在 dsh.profile.bundles 末尾加一行："
    Say ''
    Say "        `"$($e.Bundle)`""
    Say ''
    Say '    改完重启 DSH。'
    exit 2
  }

  Say "    装好了。重启 DSH（刷新页面不够），新建会话时模式选 $($e.Title)。"
  Say '    插件包方式下仓库不能删：DSH 直接引用这里的文件。'
}

function Uninstall-Entry($e) {
  Head "卸载 $($e.Title)"
  Say ''

  $removed = @()

  if (Test-PatchBlock $e) {
    Remove-HomePatch $e | Out-Null
    $removed += "登记（$HomePatch）"
  }

  $dst = Get-InstalledPath $e
  if (Test-Path $dst) {
    Remove-Dir $dst
    $removed += $dst
  }

  $skill = Join-Path $SkillsRoot $e.Skill
  if ((Test-Path $skill) -and (Get-Item $skill).LinkType) {
    (Get-Item $skill).Delete()
    $removed += "skill 链接（$skill）"
  } elseif (Test-Path (Join-Path $skill 'SKILL.md')) {
    Say "    skill 目录还在（不是链接，没敢删）：$skill"
  }

  if ($removed.Count -eq 0) {
    Say '    本来就没装。'
  } else {
    Say '    已移除：'
    foreach ($r in $removed) { Say "      $r" }
    Say ''
    Say '    重启 DSH 后模式下拉里就没有它了。'
  }

  $bundle = Get-BundleState $e
  if ($bundle.Installed) {
    Say ''
    if ($IsDesktop) {
      Say "    插件包那份还在：左侧「插件」→ $($e.Title) → 卸载。"
      exit 2
    }
    Push-Location $ProfileDir
    try { dsh plugin --profile $ProfileName remove $e.Bundle } finally { Pop-Location }
    Say '    插件包那份也移除了。'
  }
}

# ---------- 入口 ----------

if ($List) { Show-List; exit 0 }

$targets = if ($Name) {
  $entry = $Entries | Where-Object { $_.Name -eq $Name }
  if (-not $entry) { Die "没有叫 '$Name' 的条目。用 -List 看可装项。" }
  @($entry)
} else { $Entries }

foreach ($e in $targets) {
  if ($Uninstall) { Uninstall-Entry $e }
  elseif ($AsBundle) { Install-Bundle $e }
  else { Install-Patch $e }
}

exit 0
