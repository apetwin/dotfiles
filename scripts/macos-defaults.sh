#!/usr/bin/env bash
# macos-defaults.sh — user-scope Finder/Dock/keyboard preferences (component: macos-defaults).
# Deliberately excludes anything under Privacy & Security, Gatekeeper, firewall,
# FileVault, or SIP. Every command writes to the current user's domain; no sudo.
set -Eeuo pipefail

d() { printf '  defaults write %s\n' "$*"; defaults write "$@"; }

echo "Finder"
d com.apple.finder AppleShowAllExtensions -bool true
d com.apple.finder ShowPathbar -bool true
d com.apple.finder ShowStatusBar -bool true
d com.apple.finder FXDefaultSearchScope -string "SCcf"      # search current folder
d com.apple.finder FXEnableExtensionChangeWarning -bool false
d com.apple.desktopservices DSDontWriteNetworkStores -bool true

echo "Dock"
d com.apple.dock autohide -bool true
d com.apple.dock show-recents -bool false
d com.apple.dock tilesize -int 40

echo "Keyboard"
d NSGlobalDomain KeyRepeat -int 2
d NSGlobalDomain InitialKeyRepeat -int 15
d NSGlobalDomain ApplePressAndHoldEnabled -bool false        # key repeat instead of accent popup
d NSGlobalDomain NSAutomaticCapitalizationEnabled -bool false
d NSGlobalDomain NSAutomaticQuoteSubstitutionEnabled -bool false

echo "Screenshots"
mkdir -p "$HOME/Screenshots"
d com.apple.screencapture location -string "$HOME/Screenshots"

killall Finder Dock 2>/dev/null || true
echo "Done. Revert any key with: defaults delete <domain> <key>"
