#!/usr/bin/env bash
# Replace pinned Dock apps with the installed apps below, in order.
set -euo pipefail

dry_run=false
for arg in "$@"; do
  case "$arg" in
    --dry-run) dry_run=true ;;
    --dock) ;;
    -h|--help) printf 'Usage: %s [--dry-run]\n' "${0##*/}"; exit 0 ;;
    *) printf 'Unknown argument: %s\n' "$arg" >&2; exit 1 ;;
  esac
done

run() {
  if "$dry_run"; then
    printf '%q ' "$@"
    printf '\n'
  else
    "$@"
  fi
}

# nexus-agent: Follow the saved persistent-apps order.
DOCK_APPS=(
  "/System/Applications/Apps.app"
  "/System/Applications/System Settings.app"
  "/System/Applications/Photos.app"
  "/System/Applications/Passwords.app"
  "/Applications/1Password.app"
  "/Applications/Yubico Authenticator.app"
  "/Applications/Safari.app"
  "/Applications/Tor Browser.app"
  "/Applications/Brave Browser.app"
  "/Applications/Dia.app"
  "/Applications/Telegram.app"
  "/Applications/WhatsApp.app"
  "/System/Applications/Notes.app"
  "/Applications/Notion.app"
  "/Applications/Obsidian.app"
  "/Applications/Raindrop.io.app"
  "/Applications/Visual Studio Code.app"
  "/Applications/Sublime Text.app"
  "/Applications/ChatGPT.app"
  "/Applications/Claude.app"
  "/Applications/Grok Build.app"
  "/Applications/Grok Bot.app"
  "/Applications/Parallels Desktop.app"
  "/Applications/Docker.app/Contents/MacOS/Docker Desktop.app"
  "/Applications/Google Docs.app"
  "/Applications/Google Sheets.app"
  "/Applications/Warp.app"
  "/System/Applications/Utilities/Terminal.app"
  "/Applications/TradingView.app"
  "/Applications/Delta by eToro.app"
  "/Applications/Spotify.app"
)

installed=()
for app in "${DOCK_APPS[@]}"; do
  if [[ -d "$app" ]]; then
    installed+=("$app")
  else
    printf 'Skipping missing app: %s\n' "$app" >&2
  fi
done
if (( ${#installed[@]} == 0 )); then
  exit 0
fi

if ! command -v dockutil >/dev/null; then
  if ! "$dry_run" && ! command -v brew >/dev/null; then
    printf 'Install dockutil or Homebrew first.\n' >&2
    exit 1
  fi
  run brew install dockutil
fi

run defaults write com.apple.dock persistent-apps -array
for app in "${installed[@]}"; do
  run dockutil --add "$app" --no-restart
done
run killall Dock
