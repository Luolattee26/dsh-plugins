# 构建 codex-rollout 的三平台二进制（Windows 侧）
#
# 依赖已 vendor，构建不需要网络。前提：本机有 Go >= 1.25。
# macOS 侧请用同目录的 build.sh。

$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

$env:CGO_ENABLED = '0'
$env:GOFLAGS = '-mod=vendor'
$out = Join-Path '..' 'bin'
New-Item -ItemType Directory -Force -Path $out | Out-Null

function Build-Target($goos, $goarch, $name) {
  Write-Host "building $goos/$goarch -> $name"
  $env:GOOS = $goos
  $env:GOARCH = $goarch
  & go build -trimpath -ldflags '-s -w' -o (Join-Path $out $name) .
  if ($LASTEXITCODE -ne 0) { throw "build failed: $goos/$goarch" }
}

Build-Target 'darwin'  'arm64' 'codex-rollout-darwin-arm64'
Build-Target 'darwin'  'amd64' 'codex-rollout-darwin-amd64'
Build-Target 'windows' 'amd64' 'codex-rollout-windows-amd64.exe'
Build-Target 'linux'   'amd64' 'codex-rollout-linux-amd64'

Get-ChildItem $out | Select-Object Name, @{n = 'MB'; e = { [math]::Round($_.Length / 1MB, 2) } } | Format-Table -AutoSize
