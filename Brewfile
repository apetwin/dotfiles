# Brewfile — core stack. Optional modules live in brewfiles/*.Brewfile.
# Apply: brew bundle --file=Brewfile   (bootstrap.sh does this; `dot update` upgrades)
# Audit: brew bundle cleanup --file=Brewfile   (add --force to remove extras)
# Upstream drift (renames, removals): scripts/check-brewfiles.sh, run weekly in CI.

# ---- Taps ----
# Homebrew 7 only loads untrusted third-party tap entries when named on the
# command line: they install, but `brew outdated`/`brew upgrade` silently skip
# them. `trusted: true` keeps one entry in the update cycle (never a whole tap).
tap "terraform-linters/tap"  # tflint left homebrew-core; the tap ships it as a CASK

# ---- Shell / prompt / terminal ----
brew "starship"
brew "zsh-autosuggestions"
brew "zsh-syntax-highlighting"
brew "fzf"
brew "zoxide"
cask "iterm2"                         # self-updates (Sparkle); profile in config/iterm2
cask "font-jetbrains-mono-nerd-font"  # used by the iTerm2 profile and starship symbols

# ---- Version / runtime management (languages, terraform, tofu, terragrunt) ----
brew "mise"
brew "uv"

# ---- Git ----
brew "git"
brew "gh"
brew "git-delta"
brew "pre-commit"
brew "gitleaks"

# ---- Cloud CLIs ----
brew "awscli"
cask "session-manager-plugin"
cask "gcloud-cli"        # renamed from google-cloud-sdk; still installs to share/google-cloud-sdk
cask "azure-cli"         # moved from homebrew-core to a cask in 2026-10; ships zsh completion
brew "granted"           # homebrew-core now ships the `assume` wrapper too

# ---- Secrets / config hygiene (no secrets stored, only tooling) ----
brew "direnv"
brew "sops"
brew "age"

# ---- Containers ----
brew "colima"
brew "docker"
brew "docker-buildx"     # CLI plugins: bootstrap adds cliPluginsExtraDirs to ~/.docker/config.json
brew "docker-compose"
brew "docker-credential-helper"
brew "trivy"

# ---- Kubernetes ----
brew "kubernetes-cli"    # kubectl
brew "helm"
brew "k9s"
brew "kubectx"
brew "kustomize"
brew "stern"
brew "argocd"

# ---- IaC helpers (terraform/opentofu/terragrunt come from mise) ----
cask "terraform-linters/tap/tflint", trusted: true  # yes, cask: prebuilt binary from the project tap
brew "terraform-docs"

# ---- Editors ----
cask "visual-studio-code"
brew "neovim"

# ---- CLI toolbox ----
brew "curl"           # keg-only; PATH handled in zsh conf.d (newer than /usr/bin/curl)
brew "httpie"
brew "libpq"          # psql; keg-only, PATH handled in zsh conf.d
brew "jq"
brew "yq"
brew "ripgrep"
brew "fd"
brew "bat"
brew "eza"
brew "shellcheck"
brew "shfmt"
brew "btop"
brew "mtr"
brew "nmap"
brew "doggo"
brew "openssl@3"      # keg-only; PATH handled in zsh conf.d (macOS ships LibreSSL)
brew "watch"
brew "tree"
brew "wget"

# ---- AI coding agents ----
# Casks don't self-update; `dot update` upgrades them. Both ship zsh completions.
cask "claude-code"    # stable channel (claude-code@latest tracks every release)
cask "codex"          # OpenAI Codex CLI

# ---- Productivity ----
cask "raycast"
