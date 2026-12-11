#!/usr/bin/env bash
# verify.sh — post-install checks. Read-only; safe to run any time (`dot verify`).
# Usage: scripts/verify.sh [component ...]   (default: the saved selection)
set -Eeuo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ -x /opt/homebrew/bin/brew ]]; then eval "$(/opt/homebrew/bin/brew shellenv)"; fi
export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ENV_HINTS=1  # read-only checks
if (( $# == 0 )); then
  # shellcheck disable=SC2046  # component names never contain whitespace
  set -- $("$REPO/bootstrap.sh" --print-modules)
fi

pass=0; fail=0; attention=0
ok()   { printf '  \033[32m✔\033[0m %-28s %s\n' "$1" "${2:-}"; pass=$((pass+1)); }
bad()  { printf '  \033[31m✘\033[0m %-28s %s\n' "$1" "${2:-missing}"; fail=$((fail+1)); }
note() { printf '  \033[33m!\033[0m %-28s %s\n' "$1" "${2:-}"; attention=$((attention+1)); }  # needs a look, not a failure
skip() { printf '  \033[2m–\033[0m %-28s %s\n' "$1" "${2:-skipped}"; }

# Commands run with a time limit, so verify never hangs: a new binary's first
# launch can sit in macOS's security scan for minutes (claude is ~250 MB), and a
# wedged docker or colima daemon can block forever. Exit status 142 = timed out.
# The command gets its own process group, and the whole group is killed: wrapper
# scripts (az, gcloud) leave children that would otherwise keep the pipe open.
VERIFY_TIMEOUT="${VERIFY_TIMEOUT:-60}"
limited() {
  perl -e '
    my $t = shift; my $pid = fork // die "fork: $!";
    if (!$pid) { setpgrp(0, 0); exec @ARGV or exit 127 }
    $SIG{ALRM} = sub { kill "KILL", -$pid; exit 142 }; alarm $t;
    waitpid($pid, 0); exit($? & 127 ? 128 + ($? & 127) : $? >> 8);
  ' "$VERIFY_TIMEOUT" "$@"
}
slow() { note "$1" "no answer in ${VERIFY_TIMEOUT}s; a first launch can be slow while macOS scans it. Rerun: dot verify"; }

# check <name> [version-command...]
check() {
  local name="$1"; shift
  if command -v "$name" >/dev/null 2>&1; then
    local v="" rc=0
    if (( $# )); then v="$(limited "$@" 2>/dev/null | head -1)" || rc=$?; fi
    if (( rc == 142 )); then slow "$name"; else ok "$name" "$v"; fi
  else
    bad "$name"
  fi
}

# check_mise <tool> <version-args...>: installed by mise, run through mise's own path.
check_mise() {
  local name="$1" bin v rc=0; shift
  if bin="$(mise which "$name" 2>/dev/null)"; then
    v="$(limited "$bin" "$@" 2>&1 | head -1)" || rc=$?
    if (( rc == 142 )); then slow "$name"; else ok "$name" "$v"; fi
  else
    bad "$name" "run: mise install"
  fi
}

check_app() { if [[ -d "/Applications/$1.app" ]]; then ok "$1"; else bad "$1" "/Applications/$1.app missing"; fi; }

# check_agent_file <path>: our shared instructions, or a file the user wrote (fine too).
check_agent_file() {
  local f="$1" shared="$REPO/config/agents/AGENTS.md" label="~${1#"$HOME"}"
  if [[ -L "$f" && "$(readlink "$f")" == "$shared" ]]; then ok "$label" "shared AGENTS.md"
  elif [[ -e "$f" ]]; then note "$label" "your own file (shared one not linked)"
  else bad "$label" "missing: ./bootstrap.sh --only ai"; fi
}

# on <component>: true when it is selected (arguments, or the saved selection).
SELECTED=" $* "
on() { [[ "$SELECTED" == *" $1 "* ]]; }
section() { printf '\n%s\n' "$1"; }

section "Core"
if [[ "$(uname -m)" == "arm64" ]]; then ok "arch" "arm64"; else bad "arch" "$(uname -m)"; fi
check brew brew --version
# /usr/bin/git (Xcode CLT) also exists; make sure Homebrew's git wins on PATH.
if [[ "$(command -v git)" == /opt/homebrew/* ]]; then ok "git" "$(git --version)"; else bad "git" "Homebrew git not first on PATH: $(command -v git)"; fi
check gh gh --version
check delta delta --version
check nvim nvim --version
check starship starship --version
check mise mise --version
check jq jq --version

section "Shell & dotfiles"
login_shell="$(dscl . -read "/Users/${USER}" UserShell 2>/dev/null | awk '{print $2}')"
if [[ "$login_shell" == */zsh ]]; then ok "login shell" "$login_shell"; else bad "login shell" "${login_shell:-unknown}: chsh -s /bin/zsh"; fi
for f in .zshenv .zprofile .zshrc .config/zsh/conf.d .config/starship.toml .config/git/config .config/git/ignore .config/mise/config.toml .ssh/config .local/bin/dot; do
  if [[ -L "$HOME/$f" ]]; then ok "$f" "symlink"; else bad "$f" "not a symlink"; fi
done
# ~/.local/bin comes before Homebrew on PATH (zprofile), so an old copy left
# there by a standalone installer (uv's, say) silently wins over the Homebrew one.
for b in "$HOME"/.local/bin/*; do
  n="${b##*/}"
  if [[ -f "$b" && -x "$b" && -e "/opt/homebrew/bin/$n" ]]; then
    # shellcheck disable=SC2088  # "~" is a display label here
    note "~/.local/bin/$n" "shadows Homebrew's $n; remove it if it's an old copy"
  fi
done
email="$(git config --file "$HOME/.config/git/local" user.email 2>/dev/null || true)"
[[ "$email" == "you@example.com" ]] && email=""
if [[ -n "$email" ]]; then ok "git identity" "$email"; else bad "git identity" "edit ~/.config/git/local"; fi
if [[ -f "$HOME/.ssh/id_ed25519" ]]; then ok "ssh key"; else bad "ssh key" "missing: $HOME/.ssh/id_ed25519"; fi
if [[ -n "$email" && -f "$HOME/.ssh/id_ed25519.pub" ]] \
    && grep -qxF "$email $(cut -d' ' -f1,2 "$HOME/.ssh/id_ed25519.pub")" "$HOME/.config/git/allowed_signers" 2>/dev/null; then
  ok "allowed_signers" "key + $email"
else
  bad "allowed_signers" "no entry for this key and email: ./bootstrap.sh --only ssh"
fi

if on iterm2; then
  section "Terminal"
  check_app iTerm
  if [[ -L "$HOME/Library/Application Support/iTerm2/DynamicProfiles/dotfiles.json" ]]; then ok "iTerm2 profile" "Dotfiles"; else bad "iTerm2 profile" "run: ./bootstrap.sh --only iterm2"; fi
  if [[ "$(defaults read com.googlecode.iterm2 "Default Bookmark Guid" 2>/dev/null || true)" == "62F7D742-CDAC-4EB4-B434-560CEDB38ADB" ]]; then
    ok "iTerm2 default profile" "Dotfiles"
  else
    note "iTerm2 default profile" "not Dotfiles (Settings > Profiles > Other Actions > Set as Default)"
  fi
  if [[ -f "$HOME/Library/Fonts/JetBrainsMonoNerdFontMono-Regular.ttf" ]]; then ok "Nerd Font" "JetBrainsMono NFM"; else bad "Nerd Font" "font-jetbrains-mono-nerd-font missing"; fi
fi

if on code-checks; then
  section "Code checks"
  check pre-commit pre-commit --version
  check gitleaks gitleaks version
  check shellcheck shellcheck --version
  check shfmt shfmt --version
fi

if on aws || on gcp || on azure; then
  section "Cloud"
  if on aws; then
    check aws aws --version
    check session-manager-plugin session-manager-plugin --version
    check granted granted --version
    if command -v assume >/dev/null; then ok "assume"; else bad "assume" "granted install incomplete"; fi
    if [[ -f "$HOME/.aws/credentials" ]]; then bad "aws credentials file" "static keys present; prefer SSO"; else ok "aws credentials file" "absent (SSO only)"; fi
  fi
  if on eks; then check eksctl eksctl version; fi
  if on gcp; then
    check gcloud gcloud --version
    if [[ -x /opt/homebrew/share/google-cloud-sdk/bin/gke-gcloud-auth-plugin ]]; then ok "gke-gcloud-auth-plugin"; else bad "gke-gcloud-auth-plugin" "run: ./bootstrap.sh --only cloud"; fi
  fi
  if on azure; then check az az version --query '"azure-cli"' -o tsv; fi
fi

if on containers; then
  section "Containers"
  check colima colima version
  check docker docker --version
  if docker compose version >/dev/null 2>&1; then ok "docker compose" "$(docker compose version --short 2>/dev/null)"; else bad "docker compose" "plugin not found: ./bootstrap.sh --only docker"; fi
  if docker buildx version >/dev/null 2>&1; then ok "docker buildx"; else bad "docker buildx" "plugin not found: ./bootstrap.sh --only docker"; fi
  check trivy trivy --version
  if limited colima status >/dev/null 2>&1; then
    ok "colima status" "running"
    if limited docker info >/dev/null 2>&1; then ok "docker daemon" "reachable"; else bad "docker daemon" "unreachable (docker context use colima)"; fi
  else
    note "colima status" "stopped: colima start   (autostart: brew services start colima)"
  fi
fi

if on kubernetes; then
  section "Kubernetes"
  for t in kubectl helm k9s kubectx kustomize stern argocd; do check "$t"; done
  if on k8s-local; then check kind; check kubectl-krew; check kubeconform; fi
fi

if on iac || on terraform; then
  section "IaC (terraform, tofu, terragrunt from mise)"
fi
if on terraform; then check_mise terraform version; fi
if on iac; then
  check_mise tofu version
  check_mise terragrunt --version
  check tflint tflint --version
  check terraform-docs terraform-docs --version
  check sops sops --version --disable-version-check  # plain --version checks online for updates
  check age age --version
fi

if on languages || on java; then
  section "Languages"
  if on languages; then
    check_mise python --version
    check_mise node --version
    check_mise go version
    check uv uv --version
  fi
  # /usr/bin/java is a stub that exists without any JDK; ask java_home instead.
  if on java; then
    if v="$(/usr/libexec/java_home -v 21 2>/dev/null)"; then ok "JDK 21" "$v"; else bad "JDK 21" "temurin@21 missing"; fi
  fi
fi

if on ai || on ai-extra; then
  section "AI agents"
fi
if on ai; then
  check claude claude --version
  check codex codex --version
  for t in claude codex; do
    p="$(command -v "$t" 2>/dev/null || true)"
    r="$(readlink "$p" 2>/dev/null || true)"
    if [[ -n "$p" && ( "$p" != /opt/homebrew/* || "$r" == *node_modules* ) ]]; then
      note "$t source" "$p${r:+ -> $r}: not the Homebrew cask, so dot update won't upgrade it"
    fi
  done
  check_agent_file "$HOME/.claude/CLAUDE.md"
  check_agent_file "$HOME/.codex/AGENTS.md"
  # shellcheck disable=SC2088  # "~" is a display label here
  if [[ -f "$HOME/.codex/config.toml" ]]; then ok "~/.codex/config.toml" "present"; else bad "~/.codex/config.toml" "run: ./bootstrap.sh --only ai"; fi
  sync="$(jq -r 'if has("syncClaudeAiPlugins") then .syncClaudeAiPlugins else "unset" end' "$HOME/.claude/settings.json" 2>/dev/null || true)"
  case "$sync" in
    false) ok "claude.ai plugin sync" "off" ;;
    unset|"") bad "claude.ai plugin sync" "on by default: ./bootstrap.sh --only ai" ;;
    *)     ok "claude.ai plugin sync" "on (syncClaudeAiPlugins: ${sync} in ~/.claude/settings.json)" ;;
  esac
fi
if on ai-extra; then check opencode opencode --version; check ollama; fi

if on editors || on toolbox || on db-gui || on net-deep || on raycast; then
  section "Apps & tools"
  if on editors; then check_app "Visual Studio Code"; fi
  if on toolbox; then for t in http yq btop mtr doggo watch tree wget; do check "$t"; done; fi
  if on db-gui; then check pgcli; check_app DBeaver; fi
  if on net-deep; then check nmap; check_app Wireshark; check_app Tailscale; fi
  if on raycast; then check_app Raycast; fi
fi

if on maintenance; then
  section "Update check"
  if launchctl print "gui/$(id -u)/local.dotfiles.check" >/dev/null 2>&1; then
    ok "update check agent" "loaded (Mondays 10:00)"
  else
    bad "update check agent" "not loaded: ./bootstrap.sh --only maintenance"
  fi
fi

section "Homebrew bundle"
installed_formulae="$(brew list --formula -1 2>/dev/null || true)"
for bf in "$REPO/Brewfile" "$@"; do
  [[ "$bf" == /* ]] || bf="$REPO/brewfiles/${bf}.Brewfile"
  [[ -f "$bf" ]] || continue
  if brew bundle check --file="$bf" --no-upgrade >/dev/null 2>&1; then ok "${bf#"$REPO"/}" "satisfied"; else bad "${bf#"$REPO"/}" "missing packages: dot update"; fi
  # bundle check calls this state satisfied, but the old formula's binary wins.
  while IFS= read -r c; do
    if grep -qxF "$c" <<<"$installed_formulae"; then bad "$c" "old formula shadows the cask: dot update"; fi
  done < <(sed -nE 's/^cask "([^"]*\/)?([^"/]+)".*/\2/p' "$bf")
done

printf '\n%d passed, %d failed, %d need attention\n' "$pass" "$fail" "$attention"
(( fail == 0 ))
