#!/usr/bin/env bash
# 构建 codex-rollout 的三平台二进制
#
# 依赖已 vendor（vendor/ 目录，0.9 MB），因此构建**不需要网络**，也不需要预装任何东西。
# 唯一前提：本机有 Go >= 1.25（构建机），运行端什么都不用装。
#
# 在 macOS 上构建：
#   ./build.sh
# 在 Windows 上构建（PowerShell）：
#   .\build.ps1

set -euo pipefail

cd "$(dirname "$0")"
export CGO_ENABLED=0
export GOFLAGS=-mod=vendor
OUT=../bin
mkdir -p "$OUT"

build() {
  local goos="$1" goarch="$2" name="$3"
  echo "building $goos/$goarch -> $name"
  GOOS="$goos" GOARCH="$goarch" \
    go build -trimpath -ldflags "-s -w" -o "$OUT/$name" .
}

build darwin  arm64 codex-rollout-darwin-arm64
build darwin  amd64 codex-rollout-darwin-amd64
build windows amd64 codex-rollout-windows-amd64.exe
build linux   amd64 codex-rollout-linux-amd64

ls -lh "$OUT"
echo
echo "macOS (Apple Silicon):  $OUT/codex-rollout-darwin-arm64"
echo "macOS (Intel):          $OUT/codex-rollout-darwin-amd64"
echo "Windows:                $OUT/codex-rollout-windows-amd64.exe"
