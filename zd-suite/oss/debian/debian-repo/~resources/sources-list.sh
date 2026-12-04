#!/usr/bin/env bash
set -e
export PATH="$HOME/.local/bin:$PATH"

echo -e "\n============================================"
\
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

# ==================================================
echo -e "\n============================================"