#!/usr/bin/env bash
set -Eeuo pipefail

KEEP=0
[[ ${1:-} == --keep ]] && KEEP=1
SCRIPT_PATH="$(cd -- "$(dirname -- "$0")" && pwd)/$(basename -- "$0")"
TMP_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/claude-desktop-bootstrap.XXXXXX")"
trap 'rm -rf "$TMP_ROOT"' EXIT INT TERM
say(){ printf '%s\n' "$*"; }
fatal(){ say "失败：$*" >&2; exit 1; }
command -v curl >/dev/null || fatal "没有找到 curl。"
command -v zstd >/dev/null || fatal "没有找到 zstd。请先安装 zstd。"
command -v sha256sum >/dev/null || fatal "没有找到 sha256sum。"
command -v python3 >/dev/null || fatal "没有找到 python3。"

ARCH=$(uname -m)
case "$ARCH" in x86_64) PLATFORM=linux-x64;; aarch64|arm64) PLATFORM=linux-arm64;; *) fatal "不支持的 CPU 架构：$ARCH";; esac
BASE_URL=https://downloads.claude.ai
# Linux Desktop builds use the same app-data layout as Electron's userData.
CONFIG_ROOT="${XDG_CONFIG_HOME:-$HOME/.config}/Claude"
APP_VERSION="${CLAUDE_DESKTOP_VERSION:-}"
if [[ -z "$APP_VERSION" ]]; then
  for candidate in /opt/Claude/resources/app/package.json /usr/lib/claude-desktop/resources/app/package.json; do
    if [[ -f "$candidate" ]]; then APP_VERSION=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("version", ""))' "$candidate"); break; fi
  done
fi
[[ -n "$APP_VERSION" ]] || fatal "无法自动读取 Claude Desktop 版本。可先设置 CLAUDE_DESKTOP_VERSION，例如：CLAUDE_DESKTOP_VERSION=19.39161.4 $0"
VERSION=$(curl -fsSL --retry 5 --retry-delay 2 "$BASE_URL/releases/darwin/universal/$APP_VERSION/claude_code_version" | tr -d '[:space:]')
[[ -n "$VERSION" ]] || fatal "官方更新源没有返回 Claude Code 版本。"
MANIFEST=$(curl -fsSL --retry 5 --retry-delay 2 "$BASE_URL/claude-code-releases/$VERSION/manifest.json")
read -r SHA SIZE < <(python3 -c 'import json,sys; p=json.load(sys.stdin)["platforms"][sys.argv[1]]; print(p["checksum"], p["size"])' "$PLATFORM" <<<"$MANIFEST")
CACHE="$CONFIG_ROOT/claude-code/$VERSION/$(${PYTHON:-python3} -c "print('$SHA'[:12])")"
BIN="$CACHE/claude"
mkdir -p "$(dirname "$CACHE")"
if [[ -x "$BIN" && -f "$CACHE/.verified" && $(<"$CACHE/.verified") == "$SHA" ]]; then
  say "组件已经安装，跳过下载。"
else
  ARCHIVE="$TMP_ROOT/claude.zst"
  URL="$BASE_URL/claude-code-releases/$VERSION/$PLATFORM/claude.zst"
  curl -fL --retry 8 --retry-delay 2 --speed-limit 20000 --speed-time 30 -C - -o "$ARCHIVE" "$URL"
  ACTUAL=$(stat -c '%s' "$ARCHIVE"); [[ "$ACTUAL" == "$SIZE" ]] || fatal "归档大小不匹配。"
  STAGE="$CACHE.installing"; rm -rf "$STAGE"; mkdir -p "$STAGE"
  zstd -d -c "$ARCHIVE" > "$STAGE/claude"
  chmod 755 "$STAGE/claude"
  PAYLOAD_SHA=$(sha256sum "$STAGE/claude" | awk '{print $1}')
  [[ "$PAYLOAD_SHA" == "$SHA" ]] || fatal "组件 SHA-256 校验失败。"
  printf '%s' "$SHA" > "$STAGE/.verified"
  rm -rf "$CACHE"; mv "$STAGE" "$CACHE"
fi
[[ "$("$BIN" --version 2>/dev/null | head -n1)" == "$VERSION"* ]] || fatal "组件启动验证失败。"
say "初始化完成。"
if ((KEEP)); then say "已保留工具文件，因为使用了 --keep。"; else (sleep 1; rm -f -- "$SCRIPT_PATH") &>/dev/null & fi
