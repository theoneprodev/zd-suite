#!/usr/bin/env bash

# ==================================================
# Homebrew
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"

# ==================================================
# Claude Code
command -v claude >/dev/null 2>&1 || curl -fsSL https://claude.ai/install.sh | bash

# ==================================================
# Ollama
command -v ollama >/dev/null 2>&1 || curl -fsSL https://ollama.com/install.sh | sh

# ==================================================
# Cursor
command -v agent >/dev/null 2>&1 || curl -fsSL https://cursor.com/install | bash

# ==================================================
# Grok
command -v grok >/dev/null 2>&1 || curl -fsSL https://x.ai/cli/install.sh | bash
curl -fsSL  https://downloads.cursor.com/origin/install.sh | bash

# ==================================================
# Codex
curl -fsSL https://chatgpt.com/codex/install.sh | sh

# ==================================================
# Hermes Agent
command -v hermes >/dev/null 2>&1 || curl -fsSL https://hermes-agent.nousresearch.com/install.sh | bash




# Detect Homebrew
BREW_BIN=/opt/homebrew/bin/brew
[[ -x "$BREW_BIN" ]] || BREW_BIN=/usr/local/bin/brew
[[ -x "$BREW_BIN" ]] || exit 1

# Persistent configuration
touch ~/.zprofile ~/.zshrc || exit 1

BREW_FLAGS=(
    "eval \"\$($BREW_BIN shellenv zsh)\""
    'export HOMEBREW_NO_INSECURE_REDIRECT=1'
    'export HOMEBREW_CASK_OPTS=--require-sha'
    'export HOMEBREW_NO_ANALYTICS=1'
)

for LINE in "${BREW_FLAGS[@]}"; do
    grep -qxF "$LINE" ~/.zprofile || echo "$LINE" >> ~/.zprofile
done

LOCAL_BIN='export PATH="$HOME/.local/bin:$PATH"'
grep -qxF "$LOCAL_BIN" ~/.zshrc || echo "$LOCAL_BIN" >> ~/.zshrc && source ~/.zshrc