# macOS bootstrap — multi-cloud, Kubernetes, IaC, AI agents

Idempotent, self-maintaining setup for an Apple Silicon Mac used for
AWS/GCP/Azure, EKS, Terraform/OpenTofu, containers, and AI coding agents
(Claude Code and Codex) in iTerm2. Homebrew is the package manager, `mise`
manages runtimes, Colima runs containers, and no secret ever touches this repo.

## Quick start

```bash
git clone https://github.com/apetwin/dotfiles.git ~/dotfiles && cd ~/dotfiles
./bootstrap.sh --dry-run          # see what would change
./bootstrap.sh                    # a checklist picks components first; ~15 min on a fresh machine
./bootstrap.sh --profile light    # or: open-source tools only (see Profiles)
exec zsh                          # or open iTerm2: the "Dotfiles" profile is the default
dot verify                        # re-run any time
```

The repo is private. On a fresh Mac, `git` asks for a username and password:
use your GitHub username and a fine-grained token with read access to this
repo. The first `git` call also triggers the Xcode Command Line Tools
installer; rerun `bootstrap.sh` when it finishes. Every step checks before it
acts, so rerunning is always safe. Concurrent runs are refused (a `lockf`
lock).

## Layout

```
bootstrap.sh              orchestrator: preflight → brew → bundle → dotfiles → ssh → mise → docker
                          → colima → cloud → iterm2 → ai → maintenance → macos-defaults → cleanup → verify
bin/dot                   entry point, linked to ~/.local/bin/dot (update / check / verify / …)
Brewfile                  the core component (always installed)
brewfiles/<component>.Brewfile  every other component (see Components)
config/zsh/               zshenv, zprofile, zshrc + conf.d/*.zsh (loaded in order)
config/starship.toml      prompt (Tokyo Night)
config/iterm2/            Dynamic Profile: font, colors, Option-as-Esc+, notifications
config/agents/AGENTS.md   global instructions shared by Claude Code and Codex
config/codex/config.toml  Codex starting config (copied once, then Codex owns it)
config/git/               config, ignore, local.example (identity is copied, never committed)
config/mise/config.toml   mise settings; global runtimes in conf.d/<component>.toml (iac, terraform, languages)
config/ssh/config         no keys; private hosts go in ~/.ssh/config.d/*.conf
scripts/verify.sh         post-install checks
scripts/check-updates.sh  pending-update report (weekly LaunchAgent, `dot check`)
scripts/check-brewfiles.sh  upstream drift check for every Brewfile entry (CI)
scripts/macos-defaults.sh user-scope preferences (macos-defaults component)
scripts/inventory.sh      every tool with its upstream version and licence; --check is the licence gate
scripts/package.sh        builds the full and light release packages
install.sh                downloads a release package, checks it, unpacks it, starts bootstrap
licenses/                 allowed.txt (licences the light profile accepts), reviewed.tsv (hand-checked ones)
LICENSE                   MIT, for this repo's own scripts and config (not the tools it installs)
.github/                  CI (lint, licence gate, dry runs), weekly release, e2e install, Dependabot
```

Dotfiles are symlinked into `$HOME`; anything they replace is moved to
`~/.local/state/bootstrap/backup/<timestamp>/`. Logs land in
`~/.local/state/bootstrap/`. A cask can't install over something else in
`/opt/homebrew/bin`, so bootstrap clears the way first: a tool installed there
with Homebrew's npm (`claude`, `codex`) is uninstalled, a file copied there by
hand (a downloaded `tflint`) goes to the same backup directory, and an old
formula of the same name is uninstalled.

## Options

| Flag | Effect |
|---|---|
| `--select` | Show the component checklist, then run (`dot select`). The first interactive run shows it anyway |
| `--dry-run` | Print every command; run `brew bundle check` instead of installing. Read-only |
| `--yes` | Skip confirmations. Never generates a passphrase-less SSH key |
| `--upgrade` | Also upgrade Brewfile packages and mise runtimes, then `brew cleanup` (`dot update` uses this) |
| `--profile full\|light` | Start from a preset (see Profiles). Replaces saved choices; `--with`/`--without` still apply on top. Saved |
| `--with a,b` / `--without a,b` | Select or unselect components without the checklist. Saved to `~/.config/dotfiles/modules` |
| `--only STEP` | Run preflight plus one step (`bundle`, `dotfiles`, `iterm2`, `ai`, …) |
| `--skip STEP,STEP` | Leave steps out, e.g. `--skip colima` where no VM can run |
| `--list-modules` | Show every component: tier, licence class (`*` = not open source), and whether it is selected |
| `--print-modules` | Print the selected components (used by `dot verify` and `dot check`) |

## Components

Everything bootstrap installs belongs to a component. The first interactive
run opens a checklist (`dot select` reopens it): arrow keys or `j`/`k` move,
space toggles, `a` selects all, `n` none, `d` the defaults, Enter continues and
`q` quits without changes. `--yes` and non-interactive runs skip it and use the
saved choices, or the defaults.

| Category | Component | Tier | What |
|---|---|---|---|
| Basics | `core` | required | zsh plugins, starship, fzf, zoxide, direnv, mise, git, gh, delta, neovim, jq, ripgrep, fd, bat, eza, curl, openssl |
| | `iterm2` | recommended | iTerm2, the Dotfiles profile, JetBrains Mono Nerd Font |
| | `code-checks` | recommended | pre-commit, gitleaks, shellcheck, shfmt |
| Cloud | `aws` | recommended | awscli, Session Manager plugin, granted |
| | `eks` | recommended | eksctl (needs `aws`, `kubernetes`) |
| | `gcp` | recommended | gcloud, GKE auth plugin |
| | `azure` | recommended | az |
| Containers & Kubernetes | `containers` | recommended | Colima, docker, compose, buildx, credential helper, trivy |
| | `kubernetes` | recommended | kubectl, helm, k9s, kubectx, kustomize, stern, argocd |
| | `k8s-local` | optional | kind, krew, kubeconform (needs `containers`, `kubernetes`) |
| IaC & languages | `iac` | recommended | opentofu, terragrunt (mise); tflint, terraform-docs, sops, age |
| | `terraform` * | recommended | terraform (mise). BUSL-1.1: source-available, not open source |
| | `languages` | recommended | python, node, go (mise); uv |
| | `java` | optional | Temurin 21 |
| AI | `ai` * | recommended | Claude Code (proprietary), Codex, shared agent instructions |
| | `ai-extra` | optional | OpenCode, Ollama |
| Apps & system | `editors` * | recommended | VS Code (Microsoft's proprietary build) |
| | `toolbox` | recommended | yq, httpie, psql, btop, mtr, doggo, watch, tree, wget |
| | `db-gui` | optional | pgcli, DBeaver |
| | `net-deep` * | optional | Wireshark, nmap, Tailscale (privileged helper, system extension). nmap's NPSL and Tailscale's app are not open source |
| | `raycast` * | recommended | Raycast (proprietary) |
| | `maintenance` | recommended | weekly update check with a macOS notification |
| | `macos-defaults` | optional | Finder, Dock and keyboard preferences (user scope) |

\* has a tool that is not open source: a *restricted* component, left out of
the light profile.

`core` is what the shell, git and bootstrap configs rely on, so it can't be
unselected. Recommended components start selected, optional ones don't.
Selecting a component selects what it needs; unselecting one unselects what
needs it. Each step, `dot verify` check and "next steps" line covers only the
selected components.

Unselecting stops bootstrap from managing a component: it is no longer
installed, upgraded or checked, and its mise runtimes are no longer global
defaults. Nothing is uninstalled; the run prints the `brew uninstall` command
for what is still there. Saved choices beat defaults, and a component added to
the repo later starts at its default.

## Profiles: full and light

A profile is a preset over the components.

| Profile | Starts from | For |
|---|---|---|
| `full` (default) | every recommended component | your own Mac |
| `light` | the recommended components that are open source: everything above without `terraform`, `ai`, `editors` and `raycast` | a Mac where only open-source tools are allowed, or a setup to hand to someone else |

```bash
./bootstrap.sh --profile light              # 13 components, OpenTofu instead of Terraform
./bootstrap.sh --profile light --with ai    # light, plus one restricted component you accept
dot inventory                               # every tool: version upstream, licence
dot inventory --check                       # the licence gate CI runs
```

The profile is saved with the choices, so a component added to the repo later
follows it. In the light profile `tf` runs OpenTofu, and the open agents
(OpenCode, Ollama) are in `ai-extra`.

What "open source" means here is written down in `licenses/allowed.txt`:
OSI-approved licences, permissive and copyleft, plus curl's MIT-style one.
Source-available licences (Terraform's BUSL, nmap's NPSL) and proprietary
ones (Claude Code, VS Code, Raycast, Tailscale's app) are not on it. GPL tools
are allowed because you run them, you don't link or ship them; delete those
lines if your policy says otherwise and `dot inventory --check` shows what has
to move.

Each component is marked `open` or `restricted` in `bootstrap.sh`, and the gate
holds the marking to the list: every tool in an open component must have an
allowed licence. Homebrew supplies the licence for formulae. Casks and mise
runtimes have none in their metadata, so those are recorded by hand in
`licenses/reviewed.tsv`, next to the GitHub repo each comes from. The weekly
run asks GitHub whether the licence it detects there has changed, which is how
a relicensing like Terraform's gets noticed. Limits: the tools Homebrew pulls
in as dependencies are not checked, and this is a licence inventory, not legal
advice.

## Releases

`.github/workflows/release.yml` runs every Monday. It checks that every
Brewfile entry still resolves, runs the licence gate, dry-runs both profiles
and records what a fresh install would get that day. When something changed
since the last release (a commit here, or a new upstream version of any tool)
it publishes a release tagged `vYYYY.MM.DD` with:

| Asset | What |
|---|---|
| `dotfiles-full-<version>.tar.gz` | the whole repo |
| `dotfiles-light-<version>.tar.gz` | the same without the restricted components' Brewfiles and runtimes. Its `bootstrap.sh` does not offer them, so it cannot install a tool that is not open source |
| `versions-full.tsv`, `versions-light.tsv` | component, licence class, kind, tool, version, licence |
| `SHA256SUMS` | checksums of the two packages |
| `install.sh` | the installer below |

### Install from a release

`install.sh` is for a Mac with no checkout of this repo. It finds the newest
release, downloads the package, checks it against `SHA256SUMS`, unpacks it to
`~/dotfiles` and starts `bootstrap.sh`. It needs only what macOS ships.

```bash
# while the repo is private: a fine-grained token with read access to this repo's Contents
export GH_TOKEN=...
curl -fsSL -H "Authorization: Bearer $GH_TOKEN" -H "Accept: application/vnd.github.raw" \
  https://api.github.com/repos/apetwin/dotfiles/contents/install.sh | bash -s -- --profile light

# with gh signed in
gh release download -R apetwin/dotfiles --pattern install.sh --output - | bash -s -- --profile light

# once the repo is public
curl -fsSL https://github.com/apetwin/dotfiles/releases/latest/download/install.sh | bash -s -- --profile light
```

| Option | Effect |
|---|---|
| `--profile full\|light` | which package; default `full` |
| `--version TAG` | a specific release; default the newest |
| `--dir PATH` | where it goes; default `~/dotfiles` |
| `--no-bootstrap` | unpack only |
| `-- ARGS` | passed to `bootstrap.sh`, e.g. `-- --dry-run` |

Run it again to move to a newer release: the previous package is kept beside
the new one as `~/dotfiles.<version>.<timestamp>`, so anything you edited in it
(a `mise use -g` pin, say) is still there to copy over. It refuses to unpack
over a git checkout or a directory that is not a dotfiles package. The script
hands the token to `curl` through a file descriptor, never on a command line. The
checksum catches a broken or swapped download; it is not a signature, since
both files come from the same release.

Versions, and how to get a package:

```bash
git tag -s v1.2.0 -m v1.2.0 && git push origin v1.2.0   # your own version: always published
gh workflow run release.yml -f version=v1.2.0            # the same, the workflow creates the tag
gh workflow run release.yml -f publish=false             # build only; nothing is released
gh release download --pattern 'dotfiles-light-*.tar.gz'  # newest release (add a tag for an older one)
gh run download <run-id>                                 # packages of any run, kept 30 days
```

Weekly releases are named after the date; a version you choose can be any
`v1.2.0`-style tag, with an optional `-rc.1` suffix. The repo is private, so
downloads need `gh` (or a browser) signed in with access to it.

The release notes list the tools whose version changed. Versions are not
pinned: a package installs whatever is current when you run it, and the
manifest says what that was on release day. Unpack one and run
`./bootstrap.sh`; `dot version` prints its version, and `dot update` upgrades
the packages without pulling (there is no git checkout to pull). Build the
packages locally with `scripts/package.sh <version>` (into `dist/`). Run the
workflow by hand from the Actions tab too; there `force` publishes a dated
release even when nothing changed.

## Keeping it current

| What | How |
|---|---|
| Everything, on demand | `dot update`: `git pull --ff-only` (skipped when the repo has local changes), then `bootstrap.sh --upgrade`. New Brewfile entries get installed, listed packages and casks (Claude Code and Codex included) and mise runtimes get upgraded, then `brew cleanup` |
| What's pending | `dot check`: new repo commits, outdated Homebrew packages, unsatisfied Brewfiles, outdated mise runtimes. Installs nothing |
| Weekly reminder | `maintenance` component: a user LaunchAgent (`local.dotfiles.check`) runs `dot check` on Mondays at 10:00 and posts a macOS notification when something is pending. Log: `~/.local/state/bootstrap/check.log`. Remove it with `./bootstrap.sh --without maintenance` |
| Upstream drift | The weekly release run and CI run `scripts/check-brewfiles.sh`. It fails when a formula or cask was removed, renamed, deprecated or disabled, moved from formula to cask (as `azure-cli` did in 2026-10), or when a third-party entry lacks `trusted: true`. Names are resolved against the official repos, as on a fresh Mac |
| Real install | `.github/workflows/e2e.yml` runs `bootstrap.sh --yes --skip colima` on a hosted macOS runner (a Mac these dotfiles never touched): `dot verify` must pass, a second run must change nothing, a signed commit must verify, and an iTerm2 screenshot is attached. Runs when the install changes, monthly, or on demand (~20-30 macOS minutes) |
| Repo tooling | Dependabot bumps the SHA-pinned GitHub Actions; `pre-commit autoupdate` bumps hook revs |

Unattended runs only report; upgrades always happen when you run `dot update`.
That way nothing changes under a running shell or agent session.

## Terminal: iTerm2

`config/iterm2/dotfiles.json` is a Dynamic Profile named **Dotfiles**. It sets
JetBrainsMono Nerd Font Mono 14 (starship symbols), the Tokyo Night colors that
match the prompt, and unlimited scrollback. New tabs open in the current
directory. Left Option sends Esc+, for Claude Code's Option shortcuts, zsh
Alt-word movement and fzf's Alt-C. Right Option still types special
characters. Notification Center alerts are enabled, including escape-sequence
alerts, so Claude Code and Codex can post desktop notifications. It inherits
everything else from iTerm2's built-in "Default" profile. Edits made in the
iTerm2 UI don't stick to a Dynamic Profile; change the JSON instead.

First launch asks twice, once each: macOS confirms opening an app downloaded
from the Internet (click Open), and iTerm2 asks to find devices on local
networks. Click Allow: on macOS 15 and later, without it `ssh`, `ping` and
friends can't reach LAN hosts from iTerm2.

On a fresh iTerm2, bootstrap makes Dotfiles the default profile. If you already
chose a default, it is left alone: switch in Settings > Profiles > Dotfiles >
Other Actions > Set as Default.

Left at iTerm2 defaults on purpose:
- *Applications in terminal may access clipboard* (Settings > General >
  Selection). Claude Code's `/copy` needs it, but any program in the terminal,
  remote ones included, could then write your clipboard. Turn it on if you want
  that.
- iTerm2's own Claude Code integration (session status, workgroups). Its setup
  enables the Python API and merges a hook into `~/.claude/settings.json`.

## AI agents

| | Claude Code | Codex |
|---|---|---|
| Install | `claude-code` cask (stable channel) | `codex` cask |
| Updates | `dot update`. Homebrew installs never self-update | `dot update`. `check_for_update_on_startup = false` |
| Global instructions | `~/.claude/CLAUDE.md` → `config/agents/AGENTS.md` | `~/.codex/AGENTS.md` → same file |
| Settings | `~/.claude/settings.json` is yours: `/config`, `/model` and iTerm2 write to it. Bootstrap only adds `syncClaudeAiPlugins: false` when the key is missing | `~/.codex/config.toml` copied once from `config/codex/`; Codex records trust and notices in it |
| Completions | n/a | zsh, from the cask |
| Sign-in | `claude` | `codex` (ChatGPT account or API key) |

`AGENTS.md` describes this machine (mise, uv, Colima) and the production
guardrails: name the target and ask before anything that mutates infra, prefer
plan/diff/dry-run, never create or print credentials. An existing
`CLAUDE.md`/`AGENTS.md` is never replaced. `dot verify` reports it as yours.

Plugins enabled on claude.ai (Cowork's engineering, productivity, data, …)
normally sync into every Claude Code session and bring ~27 MCP servers with
them (Slack, Asana, Snowflake, Amplitude, …). Bootstrap turns that off with
`syncClaudeAiPlugins: false`. Plugins you install with `/plugin`, and skills
and connectors from claude.ai, still load. To get the synced plugins back, set
`"syncClaudeAiPlugins": true` in `~/.claude/settings.json`; bootstrap keeps a
value that is already there.

Non-interactive login shells (`zsh -lc`, which IDEs and agents use) get mise
shims from `~/.zprofile`, so `terraform`, `python` and `node` resolve there too.
`ai-extra` adds OpenCode and Ollama, both open source.

## Privileges and security settings

The script never uses `sudo` itself. Three things prompt for a password:

- **Xcode CLT** — Apple's GUI installer.
- **Homebrew installer** — creates `/opt/homebrew` owned by you. The installer
  is downloaded to a temp file, its SHA-256 printed, and it is shown in your
  pager before you confirm. Set `HOMEBREW_INSTALLER_SHA256=<sha>` to make this
  non-interactive.
- **`net-deep` component** — Wireshark's ChmodBPF helper and Tailscale's network
  extension.

No Gatekeeper, firewall, FileVault, SIP, or Privacy & Security setting is
touched. The `macos-defaults` component writes only Finder/Dock/keyboard
preferences in your user domain and prints each `defaults write` as it runs.
The maintenance LaunchAgent is per-user (`~/Library/LaunchAgents`) and only
reads.

## First login (interactive, never scripted)

Nothing in this repo stores or installs credentials. After bootstrap:

| Service | Command | Where the credential lives |
|---|---|---|
| Git identity | asked for during bootstrap, or edit `~/.config/git/local` then `./bootstrap.sh --only ssh` | local file, untracked |
| GitHub CLI + SSH auth key | `gh auth login` (choose SSH, upload `~/.ssh/id_ed25519.pub`) | Keychain (via `gh`) |
| Commit signing key | `gh auth refresh -s admin:ssh_signing_key && gh ssh-key add ~/.ssh/id_ed25519.pub --type signing` | key in `~/.ssh`, passphrase in Keychain |
| AWS | `aws configure sso` then `granted sso populate --sso-start-url <url> --sso-region <region>` | SSO token cache in `~/.aws/sso/cache`; **no** `~/.aws/credentials` |
| GCP | `gcloud init && gcloud auth application-default login` | `~/.config/gcloud` |
| Azure | `az login` | `~/.azure` |
| Claude Code | `claude` | Keychain |
| Codex | `codex` | `~/.codex/auth.json` |
| Containers registries | `docker login` (stored via `docker-credential-osxkeychain`) | Keychain |

Per-project secrets: put `export FOO=$(security find-generic-password -a "$USER" -s foo -w)`
or SSO exports in a `.envrc`, run `direnv allow`. `.envrc` is globally
git-ignored. Encrypted-at-rest files use `sops` + `age`.

## Design decisions

- **Starship + brew plugins, no Oh My Zsh.** Startup stays well under 100 ms
  (`ZPROF=1 zsh -i -c exit` to measure). The completion dump is trusted for a
  day, then fully rechecked. Homebrew formulae and casks ship their own
  completions (`kubectl`, `helm`, `az`, `codex`, …), which compinit loads on first
  Tab. Nothing is git-cloned at shell level, so there is nothing to SHA-pin.
- **mise replaces tfswitch/tfenv/pyenv/nvm.** Global defaults in
  `config/mise/conf.d/` (`iac.toml`, `terraform.toml`, `languages.toml`), linked into
  `~/.config/mise/conf.d/` while their component is selected;
  `mise use -g` pins land in `config/mise/config.toml` and win. Per repo, `.mise.toml` or a legacy
  `.terraform-version` wins. `mise use terraform@1.9` in a repo is the new
  `tfswitch`. Terraform and OpenTofu are both installed in the full profile;
  `tf` runs Terraform when it is there and OpenTofu otherwise.
  `CHECKPOINT_DISABLE=1` stops HashiCorp tools from calling home.
- **Colima, not Docker Desktop or OrbStack.** Free for corporate use, no GUI,
  Virtualization.framework (`--vm-type vz`, virtiofs mounts), no kernel
  extension. Resize with `colima stop && colima start --cpu N --memory N`;
  start at login with `brew services start colima`. Homebrew's `docker compose`
  and `docker buildx` are CLI plugins: bootstrap merges `cliPluginsExtraDirs`
  into `~/.docker/config.json` (merged, never replaced, because it can hold
  registry auth).
- **Homebrew 7 tap trust.** An untrusted third-party tap entry still installs
  (`brew bundle` names it explicitly), but `brew outdated` and `brew upgrade`
  silently skip it from then on. `trusted: true` on the
  `terraform-linters/tap/tflint` line keeps it in the update cycle; trust is
  granted per entry, never per tap. Everything else comes from the official
  repos, including `granted`, whose core formula now ships `assume`.
- **SSH commit signing.** One ed25519 key in Keychain serves auth and
  signing; `allowed_signers` lets `git log --show-signature` verify locally.
  It is written only once your real email is set, and rewritten if the email
  changes. `IgnoreUnknown UseKeychain` keeps the SSH config valid if
  Homebrew's OpenSSH is installed too.
- **GitHub HTTPS auth goes only through `gh`.** The git config clears Homebrew
  git's system-wide `osxkeychain` helper for github.com, so a stale copy of the
  token can't win after `gh` rotates it.
- **Trivy** covers container, IaC and SBOM scanning; tfsec/checkov omitted.
- **Not pinned:** Homebrew formulae (Homebrew's model is rolling), runtimes
  (`latest`/`lts` globally, pinned per repo where it matters). CI catches
  upstream renames and removals instead.

## Verification

```bash
dot verify                       # checks for the selected components (✘ fails, ! needs a look)
dot brewfile | brew bundle check --file=-
mise doctor
colima status && docker run --rm hello-world
git log --show-signature -1      # after your first signed commit
```

## Maintenance

```bash
dot update                          # pull + install/upgrade everything this repo manages
dot check                           # what's pending, without changing anything
dot inventory                       # every tool with its upstream version and licence
brewup                              # alias: brew update && upgrade && cleanup (all of Homebrew)
dot brewfile | brew bundle cleanup --file=-   # list packages no selected component installs
pre-commit install                  # once per clone: shellcheck, gitleaks, JSON/TOML/YAML checks
```

## Rollback / uninstall

- **Dotfiles:** delete the symlinks and restore from
  `~/.local/state/bootstrap/backup/<timestamp>/`.
- **Packages:** unselect the component (`dot select`), then remove what the run
  lists with `brew uninstall`. `dot brewfile | brew bundle cleanup --file=- --force`
  removes everything no selected component installs, apps you installed
  yourself included: run it without `--force` first. Runtimes: `mise uninstall <tool>@<version>` or
  `rm -rf ~/.local/share/mise`.
- **Colima:** `colima delete` removes the VM and all images/volumes.
- **Update check:** `./bootstrap.sh --without maintenance` unloads and removes
  the LaunchAgent.
- **iTerm2 profile:** remove
  `~/Library/Application Support/iTerm2/DynamicProfiles/dotfiles.json` and pick
  another default profile.
- **Agent files:** remove the `~/.claude/CLAUDE.md` and `~/.codex/AGENTS.md`
  symlinks; `~/.codex/config.toml` is yours to keep or delete. claude.ai
  plugin sync: set `"syncClaudeAiPlugins": true` in `~/.claude/settings.json`
  (deleting the key just lets the next run add `false` back).
- **macOS defaults:** `defaults delete <domain> <key>` for any key the
  component printed.
- **SSH key:** `ssh-add -d ~/.ssh/id_ed25519 && rm ~/.ssh/id_ed25519*`, then
  remove it from GitHub.
- **Everything:** Homebrew ships its own uninstaller in the same repo as the
  installer; download and review it the same way before running.

## License

The scripts and configuration in this repo are under the [MIT License](LICENSE).
The tools it installs keep their own licences; `dot inventory` lists them.
