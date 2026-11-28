# 安装后自检：逐项检查这个仓库里的东西是否真的可用。只读，不修改任何东西。
#
#   .\scripts\verify.ps1              自检 $env:DSH_PROFILE（否则 desktop）
#   .\scripts\verify.ps1 myprofile    自检指定 profile
#
# 两种装法都认：一键方式（~/.dsh/modes + home 补丁层）和插件包方式（profile 依赖）。
# desktop profile 的配置只有 DSH 桌面应用能读，所以这一项在 desktop 上不跑 --dump-config。

param([string]$Profile)

$ErrorActionPreference = 'Stop'

if (-not $Profile) { $Profile = if ($env:DSH_PROFILE) { $env:DSH_PROFILE } else { 'desktop' } }
$DshHome    = if ($env:DSH_HOME) { $env:DSH_HOME } else { Join-Path $env:USERPROFILE '.dsh' }
$ProfileDir = Join-Path $DshHome "profiles\$Profile"
$RepoDir    = Split-Path $PSScriptRoot -Parent
$SkillsRoot = Join-Path $DshHome 'skills'
$ModesRoot  = Join-Path $DshHome 'modes'
$HomePatch  = Join-Path $DshHome 'cordis.patch.yml'
$IsDesktop  = $Profile -ieq 'desktop'

$Name   = 'sentinel'
$Bundle = '@local/dsh-sentinel-preset'
$Preset = 'preset-sentinel'
$Installed = Join-Path $ModesRoot $Name

$pass = 0; $fail = 0; $warn = 0
function Ok($m)   { Write-Host "  [ok] $m" -ForegroundColor Green;  $script:pass++ }
function Bad($m)  { Write-Host "  [!!] $m" -ForegroundColor Red;    $script:fail++ }
function Soft($m) { Write-Host "  [~ ] $m" -ForegroundColor Yellow; $script:warn++ }

function Resolve-SpecPath([string]$spec, [string]$base) {
  if (-not $spec) { return '' }
  $p = ($spec -replace '^link:', '') -replace '/', '\'
  try {
    if (-not [System.IO.Path]::IsPathRooted($p)) { $p = Join-Path $base $p }
    $p = [System.IO.Path]::GetFullPath($p)
  } catch { }
  return $p.TrimEnd('\')
}

Write-Host '== dsh 命令'
$dsh = Get-Command dsh -ErrorAction SilentlyContinue
if ($dsh) { Ok "dsh: $($dsh.Source)" }
elseif ($IsDesktop) { Soft '没有 dsh 命令（一键方式用不到它）' }
else { Bad '找不到 dsh 命令' }

Write-Host "== profile '$Profile'"
if (Test-Path $ProfileDir) { Ok $ProfileDir } else { Soft '没有这个 profile（一键方式不需要它）' }

Write-Host '== 安装方式'

$patchText = ''
if (Test-Path $HomePatch) { $patchText = Get-Content $HomePatch -Raw }
$patchBlock = $patchText -match [regex]::Escape("# >>> dsh-plugins:$Name")
$patchFiles = Test-Path (Join-Path $Installed 'package.json')
$skill = Join-Path $SkillsRoot $Name
$skillOk = Test-Path (Join-Path $skill 'SKILL.md')

$pkg = $null
$pkgFile = Join-Path $ProfileDir 'package.json'
if (Test-Path $pkgFile) { try { $pkg = Get-Content $pkgFile -Raw | ConvertFrom-Json } catch { } }
$depSpec = ''
$inBundles = $false
if ($pkg) {
  if ($pkg.dependencies) {
    $dep = $pkg.dependencies.PSObject.Properties[$Bundle]
    if ($dep) { $depSpec = Resolve-SpecPath ([string]$dep.Value) $ProfileDir }
  }
  if ($pkg.dsh -and $pkg.dsh.profile) {
    $inBundles = (@($pkg.dsh.profile.bundles) -contains $Bundle)
  }
}
$nm = Join-Path $ProfileDir "node_modules\@local\dsh-sentinel-preset"

$patchOn = $patchBlock -and $patchFiles -and $skillOk
$bundleOn = [bool]$depSpec

if ($patchOn -and $bundleOn) {
  Bad '两种装法都在：preset 会重复。跑 .\install.ps1 -Uninstall 把一键那份清掉，或到「插件」页卸掉插件包那份'
} elseif ($patchOn) {
  Ok '一键方式已装'
  Ok "登记：$HomePatch"
  Ok "模式文件：$Installed"
  Ok "skill：$skill"
} elseif ($bundleOn) {
  Ok '插件包方式已装'
  Ok "依赖指向：$depSpec"
  if ($inBundles) { Ok '启动列表里有它' } else { Soft 'dsh.profile.bundles 可能缺它（重启后模式下拉里不会出现）' }
  if (Test-Path $nm) { Ok 'node_modules 里有它' } else { Bad 'node_modules 里没有它（依赖没装成）' }
  if ($skillOk) { Ok "skill：$skill" } else { Bad "缺 skill 链接 $skill" }
} elseif ($patchBlock -or $patchFiles) {
  Bad '一键方式只装了一半：跑一遍 .\install.ps1 补齐（或 -Uninstall 清掉）'
} else {
  Bad '没装。跑 .\install.ps1；或按 docs/install.md 用插件包方式'
}

$rolloutDir = if ($patchFiles) { Join-Path $Installed 'skills\sentinel' } else { Join-Path $RepoDir 'modes\sentinel\skills\sentinel' }

Write-Host '== 交接区脚本'
$handoff = [System.IO.Path]::GetFullPath((Join-Path (Join-Path $rolloutDir '..\..\scripts') 'init-handoff.ps1'))
if (Test-Path $handoff) { Ok $handoff }
elseif (Test-Path (Join-Path $RepoDir 'modes\sentinel\scripts\init-handoff.ps1')) { Ok '仓库里的 modes\sentinel\scripts\init-handoff.ps1' }
else { Soft '没找到 init-handoff.ps1' }

Write-Host '== rollout 工具'
$bin = Join-Path (Join-Path $rolloutDir 'scripts\bin') 'codex-rollout-windows-amd64.exe'
if (Test-Path $bin) {
  $text = (& $bin selftest 2>&1 | Out-String)
  if ($text -match '"ok":\s*true') { Ok 'selftest 通过' }
  elseif ($text -match '未找到任何 rollout') { Soft '没有 Codex 记录（用过 Codex 后会有）' }
  else { Bad "selftest 未通过：$($text.Trim())" }
} else {
  Bad "缺 $bin"
}

Write-Host '== 配置里有没有它'
if ($IsDesktop) {
  Soft 'preset 由应用读取：重启 DSH 后新建会话，看模式下拉里有没有 Sentinel'
} elseif ($dsh) {
  $dump = & dsh --profile $Profile --dump-config 2>$null
  if ($dump -match $Preset) { Ok "dump-config 含 $Preset" }
  else { Bad "dump-config 缺 $Preset（重启 DSH 后再试）" }
} else {
  Soft '没有 dsh，跳过'
}

Write-Host ''
Write-Host '────────────────────────────'
Write-Host ("通过 {0}，失败 {1}，提示 {2}" -f $pass, $fail, $warn)
if ($fail -eq 0) { Write-Host '安装看起来是好的。' -ForegroundColor Green; exit 0 }
Write-Host '有失败项，见上。' -ForegroundColor Red
exit 1
