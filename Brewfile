# Brewfile — core stack. Optional modules live in brewfiles/*.Brewfile.
# Apply: brew bundle --file=Brewfile   (bootstrap.sh does this)
# Audit: brew bundle cleanup --file=Brewfile   (add --force to remove extras)

# ---- Taps ----
tap "fwdcloudsec/granted"    # homebrew-core "granted" is broken (missing `assume`)
tap "terraform-linters/tap"  # tflint left homebrew-core; the tap ships it as a CASK

# ---- Shell / prompt / terminal ----
brew "starship"
brew "zsh-autosuggestions"
brew "zsh-syntax-highlighting"
brew "fzf"
brew "zoxide"
cask "iterm2"
cask "font-jetbrains-mono-nerd-font"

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
brew "azure-cli"
brew "fwdcloudsec/granted/granted"   # builds from source; needs go (installed by mise)

# ---- Secrets / config hygiene (no secrets stored, only tooling) ----
brew "direnv"
brew "sops"
brew "age"

# ---- Containers ----
brew "colima"
brew "docker"
brew "docker-buildx"
brew "docker-compose"
brew "docker-credential-helper"
brew "trivy"

# ---- Kubernetes ----
brew "kubectl"
brew "helm"
brew "k9s"
brew "kubectx"
brew "kustomize"
brew "stern"
brew "argocd"

# ---- IaC helpers (terraform/opentofu/terragrunt come from mise) ----
cask "terraform-linters/tap/tflint"   # yes, cask: prebuilt binary from the project tap
brew "terraform-docs"

# ---- Editors ----
cask "visual-studio-code"
brew "neovim"

# ---- CLI toolbox ----
brew "curl"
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
brew "openssl@3"
brew "watch"
brew "tree"
brew "wget"

# ---- AI ----
cask "claude-code"    # stable channel; auto-updater disabled by bootstrap

# ---- Productivity ----
cask "raycast"
