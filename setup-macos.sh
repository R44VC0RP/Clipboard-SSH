#!/usr/bin/env bash
set -euo pipefail

if [ "$(uname -s)" != "Darwin" ]; then
  printf 'setup-macos.sh only supports macOS for now.\n' >&2
  exit 1
fi

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
INSTALL_DIR="${CLIPBOARD_SSH_INSTALL_DIR:-$HOME/.clipboard-ssh}"
BIN_DIR="${CLIPBOARD_SSH_BIN_DIR:-$HOME/.local/bin}"
HSP_DIR="$HOME/.hammerspoon"
HELPER="$BIN_DIR/clipboard-ssh-image"
CONFIG="$INSTALL_DIR/config"
REMOTE="${CLIPBOARD_SSH_REMOTE:-}"
REMOTE_DIR="${CLIPBOARD_SSH_REMOTE_DIR:-}"
HOTKEY_MODS='{"ctrl", "alt", "cmd"}'
HOTKEY_KEY='V'

prompt() {
  local label="$1"
  local default="$2"
  local value

  if [ -n "$default" ]; then
    read -r -p "$label [$default]: " value
    printf '%s' "${value:-$default}"
  else
    read -r -p "$label: " value
    printf '%s' "$value"
  fi
}

need_brew() {
  if ! command -v brew >/dev/null 2>&1; then
    printf 'Homebrew is required to install macOS dependencies.\n' >&2
    printf 'Install it from https://brew.sh and rerun this script.\n' >&2
    exit 1
  fi
}

install_cmd() {
  local cmd="$1"
  local formula="$2"

  if ! command -v "$cmd" >/dev/null 2>&1; then
    need_brew
    brew install "$formula"
  fi
}

install_hammerspoon() {
  if [ ! -d /Applications/Hammerspoon.app ]; then
    need_brew
    brew install --cask hammerspoon
  fi
}

validate_remote_dir() {
  if [[ "$REMOTE_DIR" != /* ]]; then
    printf 'Remote upload directory must be an absolute path.\n' >&2
    exit 1
  fi
  case "$REMOTE_DIR" in
    *[!A-Za-z0-9_./@%+=:,-]* )
      printf 'Remote upload directory contains unsupported characters.\n' >&2
      printf 'Use a simple absolute path like /home/ubuntu/.clipboard-ssh-uploads.\n' >&2
      exit 1
      ;;
  esac
}

if [ -z "$REMOTE" ]; then
  REMOTE="$(prompt 'SSH target alias or user@host' '')"
fi

if [ -z "$REMOTE" ]; then
  printf 'SSH target is required.\n' >&2
  exit 1
fi

if [ -z "$REMOTE_DIR" ]; then
  printf 'Checking remote home directory on %s...\n' "$REMOTE"
  remote_home=""
  if remote_home="$(ssh -o ConnectTimeout=10 "$REMOTE" 'printf %s "$HOME"' 2>/dev/null)" && [ -n "$remote_home" ]; then
    default_remote_dir="$remote_home/.clipboard-ssh-uploads"
  else
    default_remote_dir="/tmp/clipboard-ssh-uploads"
  fi
  REMOTE_DIR="$(prompt 'Remote upload directory' "$default_remote_dir")"
fi

validate_remote_dir

install_cmd pngpaste pngpaste
install_hammerspoon

mkdir -p "$INSTALL_DIR" "$BIN_DIR" "$HSP_DIR"

install -m 755 "$SCRIPT_DIR/bin/clipboard-ssh-image" "$HELPER"
install -m 644 "$SCRIPT_DIR/hammerspoon/clipboard_ssh.lua" "$HSP_DIR/clipboard_ssh.lua"

{
  printf 'CLIPBOARD_SSH_REMOTE=%q\n' "$REMOTE"
  printf 'CLIPBOARD_SSH_REMOTE_DIR=%q\n' "$REMOTE_DIR"
  printf 'CLIPBOARD_SSH_PREFIX=%q\n' ' @'
} >"$CONFIG"

printf 'Creating remote upload directory...\n'
ssh "$REMOTE" "mkdir -p -- $REMOTE_DIR"

INIT="$HSP_DIR/init.lua"
touch "$INIT"

if ! grep -q 'clipboard-ssh begin' "$INIT"; then
  cat >>"$INIT" <<'LUA'

-- clipboard-ssh begin
local clipboardSshOk, clipboardSsh = pcall(require, "clipboard_ssh")
if clipboardSshOk then
  clipboardSsh.bind({ mods = {"ctrl", "alt", "cmd"}, key = "V" })
else
  hs.alert.show("clipboard-ssh failed to load: " .. tostring(clipboardSsh))
end
-- clipboard-ssh end
LUA
fi

if pgrep -x Hammerspoon >/dev/null 2>&1; then
  osascript -e 'tell application "Hammerspoon" to quit' >/dev/null 2>&1 || true
  sleep 1
fi
open -a Hammerspoon >/dev/null 2>&1 || true

cat <<EOF

clipboard-ssh installed.

Hotkey: Ctrl+Option+Cmd+V
Remote: $REMOTE
Remote directory: $REMOTE_DIR
Helper: $HELPER
Config: $CONFIG
Log: $HOME/Library/Logs/clipboard-ssh.log

If the hotkey fires but paste does not happen, enable Hammerspoon in:
System Settings -> Privacy & Security -> Accessibility

EOF
