#!/usr/bin/env bash
set -e
export PATH="$HOME/.local/bin:$PATH"

echo -e "\n============================================"

# ================================================== 
# Spotify ISA <x86-64>
[ -f /etc/apt/sources.list.d/spotify.list ] || {
    curl -sS https://download.spotify.com/debian/pubkey_5384CE82BA52C83A.asc | sudo gpg --dearmor --yes -o /etc/apt/trusted.gpg.d/spotify.gpg
    echo deb https://repository.spotify.com stable non-free | sudo tee /etc/apt/sources.list.d/spotify.list
}

# ==================================================
# Brave ISA <x86-64>
[ -f /etc/apt/sources.list.d/brave-browser-release.sources ] || {
    sudo curl -fsSLo /usr/share/keyrings/brave-browser-archive-keyring.gpg https://brave-browser-apt-release.s3.brave.com/brave-browser-archive-keyring.gpg
    sudo curl -fsSLo /etc/apt/sources.list.d/brave-browser-release.sources https://brave-browser-apt-release.s3.brave.com/brave-browser.sources
}

# ==================================================
# LedgerWallet
[ -f /etc/udev/rules.d/20-hw1.rules ] || wget -q -O - https://raw.githubusercontent.com/LedgerHQ/udev-rules/master/add_udev_rules.sh | sudo bash

# ==================================================
# Claude
[ -f /etc/apt/sources.list.d/claude-desktop.list ] || {
    sudo curl -fsSLo /usr/share/keyrings/claude-desktop-archive-keyring.asc https://downloads.claude.ai/claude-desktop/key.asc
    gpg --show-keys /usr/share/keyrings/claude-desktop-archive-keyring.asc
    echo "deb [arch=amd64,arm64 signed-by=/usr/share/keyrings/claude-desktop-archive-keyring.asc] https://downloads.claude.ai/claude-desktop/apt/stable stable main" | sudo tee /etc/apt/sources.list.d/claude-desktop.list
}

# ==================================================
# Cloudflared
[ -f /etc/apt/sources.list.d/cloudflared.list ] || {
    sudo mkdir -p --mode=0755 /usr/share/keyrings
    curl -fsSL https://pkg.cloudflare.com/cloudflare-public-v2.gpg | sudo tee /usr/share/keyrings/cloudflare-public-v2.gpg >/dev/null
    echo "deb [signed-by=/usr/share/keyrings/cloudflare-public-v2.gpg] https://pkg.cloudflare.com/cloudflared any main" | sudo tee /etc/apt/sources.list.d/cloudflared.list
}

# ==================================================
# GitHub CLI
[ -f /etc/apt/sources.list.d/github-cli.list ] || {
    sudo mkdir -p --mode=0755 /etc/apt/keyrings
    curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg | sudo tee /etc/apt/keyrings/githubcli-archive-keyring.gpg >/dev/null
    sudo chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg
    echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" | sudo tee /etc/apt/sources.list.d/github-cli.list
}

# ==================================================
# Claude Code
command -v claude >/dev/null 2>&1 || curl -fsSL https://claude.ai/install.sh | bash

# ==================================================
# Ollama
command -v ollama >/dev/null 2>&1 || curl -fsSL https://ollama.com/install.sh | sh

# ==================================================
# Cursor
command -v agent >/dev/null 2>&1 || curl https://cursor.com/install -fsS | bash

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

# ==================================================

LOCAL_BIN='export PATH="$HOME/.local/bin:$PATH"'
grep -qxF "$LOCAL_BIN" ~/.zshrc || echo "$LOCAL_BIN" >> ~/.zshrc && source ~/.zshrc

echo -e "\n============================================"