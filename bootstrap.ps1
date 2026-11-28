# DSH Plugins 引导安装器（Windows）
#
#   irm https://raw.githubusercontent.com/Luolattee26/dsh-plugins/main/bootstrap.ps1 | iex
#
# 做的事只有三件：把仓库取到临时目录、跑它的 install.ps1、删掉临时目录。
# 所以不需要决定把它 clone 到哪，装完也不会在磁盘上留副本。
#
# 不想把远程内容直接交给 iex，就先存下来看一眼再跑：
#   irm <上面那个地址> -OutFile bootstrap.ps1
#   .\bootstrap.ps1
#
# 参数（直接跑文件时可用）：
#   -Name <条目>    只装某个条目（例如 -Name sentinel）
#   -Uninstall      卸载（装的时候同样不需要仓库常驻）
#   -Repo <url>     换个仓库 / 本地路径
#   -Ref <branch>   换个分支
#   -Keep           装完保留临时目录，看一眼里面是什么
#
# 退出码：0 成功；1 失败

param(
  [string]$Name,
  [switch]$Uninstall,
  [string]$Repo = 'https://github.com/Luolattee26/dsh-plugins.git',
  [string]$Ref  = 'main',
  [switch]$Keep
)

$ErrorActionPreference = 'Stop'

$tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('dsh-plugins-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$code = 1

try {
  if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    throw '找不到 git。先装 Git（https://git-scm.com），或自己下载这个仓库再跑 install.ps1。'
  }

  Write-Host "==> 取一份代码：$Repo（$Ref）" -ForegroundColor Cyan
  git clone --quiet --depth 1 --branch $Ref $Repo $tmp 2>&1 | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "取代码失败（git clone 退出码 $LASTEXITCODE）。" }

  $installer = Join-Path $tmp 'install.ps1'
  if ($Uninstall) { & $installer -Uninstall }
  elseif ($Name) { & $installer $Name }
  else { & $installer }
  $code = $LASTEXITCODE
} catch {
  Write-Host ''
  Write-Host $_.Exception.Message -ForegroundColor Red
} finally {
  if (Test-Path $tmp) {
    if ($Keep) { Write-Host "    临时目录留在这里：$tmp" -ForegroundColor Yellow }
    else { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
  }
}

exit $code
