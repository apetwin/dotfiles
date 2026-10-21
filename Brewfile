# Brewfile — the core component: always installed, because the shell, git and
# bootstrap configs rely on it. Every other component is brewfiles/<name>.Brewfile,
# picked in bootstrap's checklist (`dot select`) or with --with/--without.
# Apply: brew bundle --file=Brewfile   (bootstrap.sh does this; `dot update` upgrades)
# Audit: dot brewfile | brew bundle cleanup --file=-   (all selected components;
#        cleanup against this file alone would list every other component as extra)
# Upstream drift (renames, removals): scripts/check-brewfiles.sh, run weekly in CI.

# ---- Shell / prompt ----
brew "starship"
brew "zsh-autosuggestions"
brew "zsh-syntax-highlighting"
brew "fzf"
brew "zoxide"
brew "direnv"

# ---- Version / runtime management (runtimes come with the iac and languages components) ----
brew "mise"

# ---- Git (config/git/config uses delta as pager, gh as GitHub credential helper, nvim as editor) ----
brew "git"
brew "gh"
brew "git-delta"
brew "neovim"         # $EDITOR too

# ---- Essentials ----
brew "jq"             # bootstrap.sh and the check scripts use it
brew "ripgrep"
brew "fd"             # fzf's file and directory finder (conf.d/20-tools.zsh)
brew "bat"
brew "eza"
brew "curl"           # keg-only; PATH handled in zsh conf.d (newer than /usr/bin/curl)
brew "openssl@3"      # keg-only; PATH handled in zsh conf.d (macOS ships LibreSSL)
