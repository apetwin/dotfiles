# macOS bootstrap — multi-cloud, Kubernetes, IaC, AI agents

Idempotent setup for an Apple Silicon Mac used for AWS/GCP/Azure, EKS,
Terraform/OpenTofu, containers, and AI coding agents. Homebrew is the package
manager, `mise` manages runtimes, Colima runs containers, and no secret ever
touches this repo.

## Quick start

```bash
git clone <your-repo> ~/dotfiles && cd ~/dotfiles
./bootstrap.sh --dry-run          # see what would change
./bootstrap.sh                    # ~15 min on a fresh machine
exec zsh
scripts/verify.sh eks             # re-run any time
```

First run stops after triggering the Xcode Command Line Tools installer;
rerun when it finishes. Every step checks before it acts, so rerunning is
always safe.

## Layout

```
bootstrap.sh              orchestrator: preflight → brew → bundle → dotfiles → ssh → mise → colima → cloud → verify
Brewfile                  core packages (brew bundle)
brewfiles/<module>.Brewfile   optional modules
config/zsh/               zshenv, zprofile, zshrc + conf.d/*.zsh (loaded in order)
config/starship.toml      prompt
config/git/               config, ignore, local.example (identity is copied, never committed)
config/mise/config.toml   global runtime versions
config/ssh/config         no keys; private hosts go in ~/.ssh/config.d/*.conf
scripts/verify.sh         post-install checks
scripts/macos-defaults.sh user-scope preferences (opt-in module)
```

Dotfiles are symlinked into `$HOME`; anything they replace is moved to
`~/.local/state/bootstrap/backup/<timestamp>/`. Logs land in
`~/.local/state/bootstrap/`.

## Options

| Flag | Effect |
|---|---|
| `--dry-run` | Print every command; run `brew bundle check` instead of installing |
| `--yes` | Skip confirmations. Never generates a passphrase-less SSH key |
| `--with a,b` / `--without a,b` | Toggle modules |
| `--only STEP` | Run preflight plus one step (`bundle`, `dotfiles`, `mise`, …) |
| `--list-modules` | Show modules and their defaults |

Modules: `eks` (on by default), `k8s-local`, `java`, `ai-extra`, `db-gui`,
`net-deep`, `macos-defaults`. Details are in each `brewfiles/*.Brewfile` header.

## Privileges and security settings

The script never uses `sudo` itself. Three things prompt for a password:

- **Xcode CLT** — Apple's GUI installer.
- **Homebrew installer** — creates `/opt/homebrew` owned by you. The installer
  is downloaded to a temp file, its SHA-256 printed, and it is shown in your
  pager before you confirm. Set `HOMEBREW_INSTALLER_SHA256=<sha>` to make this
  non-interactive.
- **`net-deep` module** — Wireshark's ChmodBPF helper and Tailscale's network
  extension.

No Gatekeeper, firewall, FileVault, SIP, or Privacy & Security setting is
touched. The `macos-defaults` module writes only Finder/Dock/keyboard
preferences in your user domain and prints each `defaults write` as it runs.

## First login (interactive, never scripted)

Nothing in this repo stores or installs credentials. After bootstrap:

| Service | Command | Where the credential lives |
|---|---|---|
| Git identity | edit `~/.config/git/local` | local file, untracked |
| SSH / commit signing | add `~/.ssh/id_ed25519.pub` to GitHub as **auth** and **signing** key | key in `~/.ssh`, passphrase in Keychain |
| GitHub CLI | `gh auth login` | Keychain (via `gh`) |
| AWS | `aws configure sso` then `granted sso populate --sso-start-url <url> --sso-region <region>` | SSO token cache in `~/.aws/sso/cache`; **no** `~/.aws/credentials` |
| GCP | `gcloud init && gcloud auth application-default login` | `~/.config/gcloud` |
| Azure | `az login` | `~/.azure` |
| Claude Code | `claude` | `~/.claude` |
| Containers registries | `docker login` (stored via `docker-credential-osxkeychain`) | Keychain |

Per-project secrets: put `export FOO=$(security find-generic-password -a "$USER" -s foo -w)`
or SSO exports in a `.envrc`, run `direnv allow`. `.envrc` is globally
git-ignored. Encrypted-at-rest files use `sops` + `age`.

## Design decisions

- **Starship + brew plugins, no Oh My Zsh.** Startup stays well under 100 ms
  (`ZPROF=1 zsh -i -c exit` to measure). Completions are cached daily and
  heavy ones (`kubectl`, `helm`, `eksctl`, …) load on first use. Nothing is
  git-cloned at shell level, so there is nothing to SHA-pin.
- **mise replaces tfswitch/tfenv/pyenv/nvm.** Global defaults in
  `config/mise/config.toml`; per repo, `.mise.toml` or a legacy
  `.terraform-version` wins. `mise use terraform@1.9` in a repo is the new
  `tfswitch`. Terraform and OpenTofu are both installed; `tf` aliases Terraform.
- **Colima, not Docker Desktop or OrbStack.** Free for corporate use, no GUI,
  Virtualization.framework (`--vm-type vz`, virtiofs mounts), no kernel
  extension. Resize with `colima stop && colima start --cpu N --memory N`.
- **granted from the `fwdcloudsec/granted` tap.** The homebrew-core formula
  shipped without `assume`. The tap builds from source (Go comes from mise).
- **SSH commit signing.** One ed25519 key in Keychain serves auth and
  signing; `allowed_signers` lets `git log --show-signature` verify locally.
- **Claude Code via the `claude-code` cask** (stable channel).
  `DISABLE_AUTOUPDATER=1` is exported so Homebrew stays the single owner;
  upgrade with `brew upgrade --cask claude-code`.
- **Trivy** covers container, IaC and SBOM scanning; tfsec/checkov omitted.
- **Not pinned:** Homebrew formulae (Homebrew's model is rolling), runtimes
  (`latest`/`lts` globally, pinned per repo where it matters).

## Verification

```bash
scripts/verify.sh eks            # pass the enabled modules
brew bundle check --file=Brewfile
mise doctor
colima status && docker run --rm hello-world
git log --show-signature -1      # after your first signed commit
```

## Maintenance

```bash
brewup                              # alias: brew update && upgrade && cleanup
brew bundle cleanup --file=Brewfile # list packages not in the Brewfile (--force to remove)
mise upgrade                        # runtimes
brew upgrade --cask claude-code
```

## Rollback / uninstall

- **Dotfiles:** delete the symlinks and restore from
  `~/.local/state/bootstrap/backup/<timestamp>/`.
- **Packages:** `brew bundle cleanup --file=Brewfile --force` removes anything
  not listed; `brew uninstall <pkg>` / `brew uninstall --cask <app>` for
  individual items. Runtimes: `mise uninstall <tool>@<version>` or
  `rm -rf ~/.local/share/mise`.
- **Colima:** `colima delete` removes the VM and all images/volumes.
- **macOS defaults:** `defaults delete <domain> <key>` for any key the
  module printed.
- **SSH key:** `ssh-add -d ~/.ssh/id_ed25519 && rm ~/.ssh/id_ed25519*`, then
  remove it from GitHub.
- **Everything:** Homebrew ships its own uninstaller in the same repo as the
  installer; download and review it the same way before running.
