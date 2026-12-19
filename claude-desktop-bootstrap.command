#!/bin/sh
set -eu

# One-time Claude Desktop workspace bootstrapper for macOS.
# It installs the official Claude Code bundle, verifies its contents, then removes this launcher.

KEEP=0
if [ "${1:-}" = "--keep" ]; then
  KEEP=1
elif [ "${1:-}" != "" ]; then
  printf '%s\n' "用法：双击运行，或在终端运行 $0 [--keep]"
  exit 2
fi

SCRIPT_PATH=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)/$(basename -- "$0")
TEMP_ROOT=$(mktemp -d "${TMPDIR:-/tmp}/claude-desktop-bootstrap.XXXXXX")
cleanup() { rm -rf "$TEMP_ROOT"; }
trap cleanup EXIT INT TERM

say() { printf '%s\n' "$*"; }
fatal() { say "失败：$*" >&2; exit 1; }
file_size() { wc -c < "$1" | tr -d ' '; }
run_curl() { curl "$@" || curl --noproxy '*' "$@"; }

[ "$(uname -s)" = "Darwin" ] || fatal "这个工具只支持 macOS。"
ARCH=$(uname -m)
case "$ARCH" in
  x86_64) PLATFORM=darwin-x64 ;;
  arm64) PLATFORM=darwin-arm64 ;;
  *) fatal "不支持的 CPU 架构：$ARCH" ;;
esac

CLAUDE_APP=/Applications/Claude.app
[ -d "$CLAUDE_APP" ] || fatal "没有找到 /Applications/Claude.app。请先安装 Claude Desktop。"
command -v curl >/dev/null 2>&1 || fatal "没有找到 curl。"
command -v shasum >/dev/null 2>&1 || fatal "没有找到 shasum。"
command -v plutil >/dev/null 2>&1 || fatal "没有找到 plutil。"

if ! command -v zstd >/dev/null 2>&1; then
  BREW=$(command -v brew || true)
  if [ -n "$BREW" ]; then
    say "没有找到 zstd，尝试通过 Homebrew 安装。"
    "$BREW" install zstd || fatal "zstd 安装失败。"
  fi
fi
command -v zstd >/dev/null 2>&1 || fatal "没有找到 zstd。请先安装 Homebrew zstd，再运行本工具。"

APP_VERSION=$(/usr/bin/plutil -extract CFBundleShortVersionString raw "$CLAUDE_APP/Contents/Info.plist" 2>/dev/null || true)
[ -n "$APP_VERSION" ] || fatal "无法读取 Claude Desktop 版本。"
BASE_URL=https://downloads.claude.ai
VERSION_URL="$BASE_URL/releases/darwin/universal/$APP_VERSION/claude_code_version"

say "Claude Desktop 本地组件初始化"
say "Claude Desktop：$APP_VERSION"
say "CPU：$ARCH"
say "查询官方 Claude Code 版本。"
CODE_VERSION=$(run_curl --fail --show-error --location --retry 5 --retry-delay 2 --connect-timeout 15 --max-time 60 "$VERSION_URL" | tr -d '[:space:]')
[ -n "$CODE_VERSION" ] || fatal "官方更新源没有返回 Claude Code 版本。"

MANIFEST_URL="$BASE_URL/claude-code-releases/$CODE_VERSION/manifest.json"
MANIFEST=$(run_curl --fail --show-error --location --retry 5 --retry-delay 2 --connect-timeout 15 --max-time 60 "$MANIFEST_URL")
PLATFORM_BLOCK=$(printf '%s\n' "$MANIFEST" | awk -v platform="\"$PLATFORM\"" '
  index($0, platform) { found=1 }
  found { print }
  found && /^    }/ { exit }
')
BINARY_SHA=$(printf '%s\n' "$PLATFORM_BLOCK" | awk -F'"' '/"checksum"[[:space:]]*:/ {print $4; exit}')
BINARY_SIZE=$(printf '%s\n' "$PLATFORM_BLOCK" | awk -F'[:, ]+' '/"size"[[:space:]]*:/ {gsub(/,/, "", $NF); print $NF; exit}')
[ "${#BINARY_SHA}" -eq 64 ] || fatal "官方清单缺少 $PLATFORM 的 SHA-256。"
[ -n "$BINARY_SIZE" ] || fatal "官方清单缺少 $PLATFORM 的文件大小。"
URL="$BASE_URL/claude-code-releases/$CODE_VERSION/$PLATFORM/claude.app.tar.zst"
BASE="$HOME/Library/Application Support/Claude/claude-code/$CODE_VERSION"
mkdir -p "$BASE"

# Reuse a verified component already installed for this Claude Code version.
EXISTING_TARGET=
for marker in "$BASE"/*/.verified; do
  [ -f "$marker" ] || continue
  candidate=$(dirname "$marker")
  candidate_bin="$candidate/claude.app/Contents/MacOS/claude"
  [ -x "$candidate_bin" ] || continue
  candidate_version=$("$candidate_bin" --version 2>/dev/null | head -n 1 || true)
  case "$candidate_version" in
    "$CODE_VERSION"*) EXISTING_TARGET="$candidate"; break ;;
  esac
done
if [ -n "$EXISTING_TARGET" ]; then
  say "组件已经安装，跳过下载。"
  BIN="$EXISTING_TARGET/claude.app/Contents/MacOS/claude"
else
  ARCHIVE="$TEMP_ROOT/claude.app.tar.zst"
  EXPECTED_SIZE=$(run_curl --fail --show-error --location --head --retry 3 --retry-delay 2 --connect-timeout 15 --max-time 60 "$URL" \
    | awk 'tolower($1)=="content-length:" {size=$2} END {gsub(/\r/, "", size); print size}')
  [ -n "$EXPECTED_SIZE" ] || fatal "无法读取官方归档大小。"
  say "下载官方组件 $CODE_VERSION。支持断点续传，请稍候。"
  ATTEMPT=0
  while :; do
    CURRENT_SIZE=0
    [ -f "$ARCHIVE" ] && CURRENT_SIZE=$(file_size "$ARCHIVE")
    [ "$CURRENT_SIZE" -eq "$EXPECTED_SIZE" ] && break
    ATTEMPT=$((ATTEMPT + 1))
    [ "$ATTEMPT" -le 20 ] || fatal "下载多次中断，仍未完成。"
    if [ "$CURRENT_SIZE" -gt 0 ]; then
      run_curl --fail --show-error --location --retry 5 --retry-delay 2 --connect-timeout 15 --max-time 300 \
        --speed-limit 20000 --speed-time 30 -C - --output "$ARCHIVE" "$URL" || true
    else
      run_curl --fail --show-error --location --retry 5 --retry-delay 2 --connect-timeout 15 --max-time 300 \
        --speed-limit 20000 --speed-time 30 --output "$ARCHIVE" "$URL" || true
    fi
  done
  [ "$(file_size "$ARCHIVE")" = "$EXPECTED_SIZE" ] || fatal "下载文件大小不匹配。"

  STAGING="$BASE/.installing-$RANDOM"
  rm -rf "$STAGING"
  mkdir -p "$STAGING"
  zstd -d -c "$ARCHIVE" | tar -xf - -C "$STAGING"
  BIN="$STAGING/claude.app/Contents/MacOS/claude"
  [ -x "$BIN" ] || fatal "归档内容不完整。"
  ACTUAL_BINARY_SIZE=$(file_size "$BIN")
  [ "$ACTUAL_BINARY_SIZE" = "$BINARY_SIZE" ] || fatal "组件大小校验失败。"
  ACTUAL_BINARY_SHA=$(shasum -a 256 "$BIN" | awk '{print $1}')
  [ "$ACTUAL_BINARY_SHA" = "$BINARY_SHA" ] || fatal "组件 SHA-256 校验失败。"
  ARCHIVE_SHA=$(shasum -a 256 "$ARCHIVE" | awk '{print $1}')
  TARGET="$BASE/$(printf '%s' "$ARCHIVE_SHA" | cut -c1-12)"
  printf '%s' "$ARCHIVE_SHA" > "$STAGING/.verified"
  chmod 600 "$STAGING/.verified"
  rm -rf "$TARGET"
  mv "$STAGING" "$TARGET"
  BIN="$TARGET/claude.app/Contents/MacOS/claude"
  say "组件安装完成。"
fi

CLI_VERSION=$("$BIN" --version 2>/dev/null | head -n 1 || true)
case "$CLI_VERSION" in
  "$CODE_VERSION"*) say "本机验证：$CLI_VERSION" ;;
  *) fatal "组件启动验证失败。" ;;
esac

say "初始化完成。Claude Desktop 下次打开 Code 工作区时无需重新下载组件。"
if [ "$KEEP" -eq 1 ]; then
  say "已保留工具文件，因为使用了 --keep。"
else
  say "这个一次性工具将在退出时删除自身。"
  SELF="$SCRIPT_PATH"
  ( sleep 1; rm -f -- "$SELF" ) >/dev/null 2>&1 &
fi
