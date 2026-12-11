# Component: iac — opentofu and terragrunt come from mise (config/mise/conf.d/iac.toml),
# terraform from the terraform component; these are the helpers around them.

# Homebrew 7 only loads untrusted third-party tap entries when named on the
# command line: they install, but `brew outdated`/`brew upgrade` silently skip
# them. `trusted: true` keeps one entry in the update cycle (never a whole tap).
tap "terraform-linters/tap"  # tflint left homebrew-core; the tap ships it as a CASK
cask "terraform-linters/tap/tflint", trusted: true  # yes, cask: prebuilt binary from the project tap
brew "terraform-docs"
brew "sops"              # encrypted config files (with age keys)
brew "age"
