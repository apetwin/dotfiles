#!/usr/bin/env bash
#
# bootstrap.sh — idempotent macOS (Apple Silicon) workstation setup.
# See README.md for design notes, module descriptions, and rollback.
#
# Usage:
#   ./bootstrap.sh [--dry-run] [--yes] [--with MOD,MOD] [--without MOD,MOD]
#                  [--only STEP] [--list-modules] [--help]
#
set -Eeuo pipefail
IFS=$'\n\t'

# ---------------------------------------------------------------------------
# Constants
# ---------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; readonly SCRIPT_DIR
RUN_TS="$(date +%Y%m%d-%H%M%S)"; readonly RUN_TS
readonly MIN_MACOS_MAJOR=14
readonly BREW_PREFIX="/opt/homebrew"
readonly BREW_INSTALLER_URL="https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh"
readonly STATE_DIR="${HOME}/.local/state/bootstrap"
readonly BACKUP_DIR="${STATE_DIR}/backup/${RUN_TS}"
readonly LOG_FILE="${STATE_DIR}/bootstrap-${RUN_TS}.log"

# Optional modules. Format: name|default(on/off)|description
readonly MODULES_SPEC=(
  "eks|on|EKS tooling (eksctl)"
  "k8s-local|off|Local clusters and validation (kind, krew, kubeconform)"
  "java|off|Java runtime via mise (Temurin 21)"
  "ai-extra|off|Additional agents and local models (Codex, OpenCode, Ollama)"
  "db-gui|off|Database clients (pgcli, DBeaver)"
  "net-deep|off|Wireshark, Tailscale (privileged helpers / system extension)"
  "macos-defaults|off|User-scope Finder/Dock/keyboard preferences (no security settings)"
)

# ---------------------------------------------------------------------------
# Runtime flags
# ---------------------------------------------------------------------------
DRY_RUN=0
ASSUME_YES=0
ONLY_STEP=""
WITH_MODULES=""
WITHOUT_MODULES=""
declare -a ENABLED_MODULES=()

# ---------------------------------------------------------------------------
# Logging and error handling
# ---------------------------------------------------------------------------
USE_COLOR=0; [[ -t 1 ]] && USE_COLOR=1
_c() { (( USE_COLOR )) && printf '\033[%sm' "$1" || true; }
log()  { printf '%s[%s]%s %s\n' "$(_c '1;36')" "$(date +%H:%M:%S)" "$(_c 0)" "$*"; }
step() { printf '\n%s==> %s%s\n' "$(_c '1;32')" "$*" "$(_c 0)"; }
warn() { printf '%sWARN:%s %s\n' "$(_c '1;33')" "$(_c 0)" "$*" >&2; }
die()  { printf '%sERROR:%s %s\n' "$(_c '1;31')" "$(_c 0)" "$*" >&2; exit 1; }

CURRENT_STEP=""
on_error() {
  local line="$1" cmd="$2"
  printf '%sFAILED%s in step %s (line %s): %s\n' "$(_c '1;31')" "$(_c 0)" "${CURRENT_STEP:-?}" "$line" "$cmd" >&2
  printf 'Log: %s\n' "$LOG_FILE" >&2
  printf 'Fix the cause and rerun; every step is idempotent.\n' >&2
}
trap 'on_error "$LINENO" "$BASH_COMMAND"' ERR

# run: execute a command, or print it in dry-run mode.
run() {
  if (( DRY_RUN )); then
    printf '%s[dry-run]%s %s\n' "$(_c '2')" "$(_c 0)" "$*"
  else
    log "+ $*"
    "$@"
  fi
}

confirm() {
  local prompt="$1"
  if (( ASSUME_YES )); then return 0; fi
  if [[ ! -t 0 ]]; then
    warn "Non-interactive and --yes not given; skipping: $prompt"
    return 1
  fi
  read -r -p "$prompt [y/N] " reply
  [[ "$reply" =~ ^[Yy]$ ]]
}

usage() {
  cat <<'EOF'
Usage: ./bootstrap.sh [options]
  --dry-run          Print what would change; make no changes
  --yes, -y          Assume yes for confirmations (still never creates passphrase-less keys)
  --with MOD,MOD     Enable optional modules
  --without MOD,MOD  Disable modules (including default-on ones)
  --only STEP        Run preflight plus a single step
  --list-modules     Show modules and defaults
  --help, -h         This help
EOF
  printf '\nModules (default state):\n'
  local spec
  for spec in "${MODULES_SPEC[@]}"; do
    IFS='|' read -r name def desc <<<"$spec"
    printf '  %-16s %-4s %s\n' "$name" "($def)" "$desc"
  done
  printf '\nSteps for --only: preflight brew bundle dotfiles ssh mise colima cloud verify\n'
}

# ---------------------------------------------------------------------------
# Argument parsing
# ---------------------------------------------------------------------------
parse_args() {
  while (( $# )); do
    case "$1" in
      --dry-run)   DRY_RUN=1 ;;
      --yes|-y)    ASSUME_YES=1 ;;
      --with)      WITH_MODULES="$2"; shift ;;
      --without)   WITHOUT_MODULES="$2"; shift ;;
      --only)      ONLY_STEP="$2"; shift ;;
      --list-modules) usage; exit 0 ;;
      --help|-h)   usage; exit 0 ;;
      *) die "Unknown argument: $1 (see --help)" ;;
    esac
    shift
  done
}

resolve_modules() {
  local spec name def desc
  for spec in "${MODULES_SPEC[@]}"; do
    IFS='|' read -r name def desc <<<"$spec"
    local enabled=0
    [[ "$def" == "on" ]] && enabled=1
    [[ ",${WITH_MODULES}," == *",${name},"* ]] && enabled=1
    [[ ",${WITHOUT_MODULES}," == *",${name},"* ]] && enabled=0
    (( enabled )) && ENABLED_MODULES+=("$name")
  done
  local -a requested=()
  IFS=',' read -r -a requested <<<"${WITH_MODULES},${WITHOUT_MODULES}"
  local m
  for m in "${requested[@]+"${requested[@]}"}"; do
    [[ -z "$m" ]] && continue
    printf '%s\n' "${MODULES_SPEC[@]}" | grep -q "^${m}|" || die "Unknown module: $m"
  done
}

module_enabled() {
  local m
  for m in "${ENABLED_MODULES[@]+"${ENABLED_MODULES[@]}"}"; do [[ "$m" == "$1" ]] && return 0; done
  return 1
}

# ---------------------------------------------------------------------------
# Step: preflight
# ---------------------------------------------------------------------------
step_preflight() {
  step "Preflight checks"

  [[ "$(uname -s)" == "Darwin" ]] || die "This script is for macOS only."
  [[ "$(uname -m)" == "arm64" ]] || die "Apple Silicon (arm64) required; found $(uname -m)."
  [[ "$(id -u)" -ne 0 ]] || die "Do not run as root. Homebrew and dotfiles are user-scoped."

  local macos_version macos_major
  macos_version="$(sw_vers -productVersion)"
  macos_major="${macos_version%%.*}"
  (( macos_major >= MIN_MACOS_MAJOR )) || die "macOS ${MIN_MACOS_MAJOR}+ required; found ${macos_version}."
  log "macOS ${macos_version} on arm64"

  if ! xcode-select -p >/dev/null 2>&1; then
    warn "Xcode Command Line Tools missing. Triggering the Apple installer (GUI prompt)."
    run xcode-select --install
    die "Rerun this script after the Command Line Tools installation finishes."
  fi
  log "Xcode CLT: $(xcode-select -p)"

  if [[ -d /usr/local/Homebrew ]]; then
    warn "Intel Homebrew found at /usr/local. Leaving it alone; this script uses ${BREW_PREFIX}."
  fi

  mkdir -p "$STATE_DIR"
  log "Enabled modules: ${ENABLED_MODULES[*]:-none}"
}

# ---------------------------------------------------------------------------
# Step: Homebrew
# ---------------------------------------------------------------------------
step_brew() {
  step "Homebrew"
  export HOMEBREW_NO_ANALYTICS=1
  export HOMEBREW_NO_INSECURE_REDIRECT=1
  export HOMEBREW_NO_ENV_HINTS=1

  if [[ -x "${BREW_PREFIX}/bin/brew" ]]; then
    eval "$("${BREW_PREFIX}/bin/brew" shellenv)"
    log "Homebrew present: $(brew --version | head -1)"
  else
    # The installer is downloaded to disk, checksummed, and shown before it runs.
    # It asks for sudo once to create ${BREW_PREFIX} owned by the current user.
    local tmp
    tmp="$(mktemp -d)"
    log "Downloading Homebrew installer to ${tmp}/install.sh"
    run curl -fsSL --proto '=https' --tlsv1.2 -o "${tmp}/install.sh" "$BREW_INSTALLER_URL"
    if (( DRY_RUN )); then
      log "[dry-run] would verify and run the Homebrew installer"
      return 0
    fi
    head -1 "${tmp}/install.sh" | grep -q '^#!/bin/bash' || die "Installer does not look like a bash script."
    local sha
    sha="$(shasum -a 256 "${tmp}/install.sh" | cut -d' ' -f1)"
    log "Installer sha256: ${sha}"
    if [[ -n "${HOMEBREW_INSTALLER_SHA256:-}" ]]; then
      [[ "$sha" == "$HOMEBREW_INSTALLER_SHA256" ]] || die "Installer checksum mismatch."
      log "Checksum matches HOMEBREW_INSTALLER_SHA256"
    else
      warn "HOMEBREW_INSTALLER_SHA256 not set. Review the script before it runs."
      if [[ -t 0 && -w /dev/tty ]]; then
        log "Opening the installer in ${PAGER:-less}; quit the pager to continue."
        ${PAGER:-less} "${tmp}/install.sh" </dev/tty >/dev/tty 2>&1
      fi
      confirm "Run the Homebrew installer (requires sudo for ${BREW_PREFIX})?" \
        || die "Homebrew installation declined."
    fi
    if (( ASSUME_YES )); then
      # NONINTERACTIVE mode uses `sudo -n`, so credentials must already be cached.
      log "Caching sudo credentials: the installer creates ${BREW_PREFIX} owned by ${USER}."
      sudo -v
      NONINTERACTIVE=1 /bin/bash "${tmp}/install.sh"
    else
      # Interactive: the installer prompts for RETURN and for your password itself.
      /bin/bash "${tmp}/install.sh" </dev/tty
    fi
    rm -rf "$tmp"
    eval "$("${BREW_PREFIX}/bin/brew" shellenv)"
  fi

  run brew update --quiet
}

# ---------------------------------------------------------------------------
# Step: Brewfile(s)
# ---------------------------------------------------------------------------
step_bundle() {
  step "Homebrew bundle"
  if ! command -v brew >/dev/null; then
    (( DRY_RUN )) && { log "[dry-run] Homebrew not installed yet; skipping bundle preview"; return 0; }
    die "brew not on PATH"
  fi
  local files=("${SCRIPT_DIR}/Brewfile")
  local m
  for m in "${ENABLED_MODULES[@]+"${ENABLED_MODULES[@]}"}"; do
    local f="${SCRIPT_DIR}/brewfiles/${m}.Brewfile"
    [[ -f "$f" ]] && files+=("$f")
  done

  local f
  for f in "${files[@]}"; do
    log "Bundle: ${f#"${SCRIPT_DIR}"/}"
    if (( DRY_RUN )); then
      brew bundle check --file="$f" --verbose || true
    else
      brew bundle --file="$f" --no-upgrade
    fi
  done
}

# ---------------------------------------------------------------------------
# Step: dotfiles (symlink with backup)
# ---------------------------------------------------------------------------
link_file() {
  local src="$1" dst="$2"
  [[ -e "$src" ]] || die "Missing source file: $src"
  if [[ -L "$dst" && "$(readlink "$dst")" == "$src" ]]; then
    log "ok      ${dst}"
    return 0
  fi
  if [[ -e "$dst" || -L "$dst" ]]; then
    local rel="${dst#"${HOME}"/}"
    log "backup  ${dst} -> ${BACKUP_DIR}/${rel}"
    run mkdir -p "${BACKUP_DIR}/$(dirname "$rel")"
    run mv "$dst" "${BACKUP_DIR}/${rel}"
  fi
  run mkdir -p "$(dirname "$dst")"
  run ln -s "$src" "$dst"
}

step_dotfiles() {
  step "Dotfiles"
  local cfg="${SCRIPT_DIR}/config"
  link_file "${cfg}/zsh/zshenv"        "${HOME}/.zshenv"
  link_file "${cfg}/zsh/zprofile"      "${HOME}/.zprofile"
  link_file "${cfg}/zsh/zshrc"         "${HOME}/.zshrc"
  link_file "${cfg}/zsh/conf.d"        "${HOME}/.config/zsh/conf.d"
  link_file "${cfg}/starship.toml"     "${HOME}/.config/starship.toml"
  link_file "${cfg}/git/config"        "${HOME}/.config/git/config"
  link_file "${cfg}/git/ignore"        "${HOME}/.config/git/ignore"
  link_file "${cfg}/mise/config.toml"  "${HOME}/.config/mise/config.toml"
  link_file "${cfg}/ssh/config"        "${HOME}/.ssh/config"

  # Machine-local git identity lives outside the repo.
  if [[ ! -f "${HOME}/.config/git/local" ]]; then
    run cp "${cfg}/git/local.example" "${HOME}/.config/git/local"
    warn "Edit ~/.config/git/local with your name/email (template copied)."
  fi

  run mkdir -p "${HOME}/.ssh/sockets" "${HOME}/.ssh/config.d"
  run chmod 700 "${HOME}/.ssh" "${HOME}/.ssh/sockets"
  run chmod 600 "${HOME}/.ssh/config" 2>/dev/null || true
}

# ---------------------------------------------------------------------------
# Step: SSH key (generated locally, never copied from anywhere)
# ---------------------------------------------------------------------------
step_ssh() {
  step "SSH key"
  local key="${HOME}/.ssh/id_ed25519"
  if [[ -f "$key" ]]; then
    log "Key exists: ${key}"
  elif (( DRY_RUN )); then
    log "[dry-run] would generate ${key} (interactive passphrase prompt)"
  elif [[ -t 0 ]]; then
    log "Generating ed25519 key. Choose a passphrase; it is stored in Keychain."
    ssh-keygen -t ed25519 -a 100 -C "${USER}@$(hostname -s)" -f "$key"
    ssh-add --apple-use-keychain "$key"
  else
    warn "Non-interactive: skipping key generation (a passphrase-less key is not created automatically)."
    return 0
  fi

  # Allowed-signers file lets git verify your own SSH-signed commits.
  local signers="${HOME}/.config/git/allowed_signers"
  if [[ -f "${key}.pub" ]] && ! grep -qsF "$(cut -d' ' -f2 "${key}.pub")" "$signers" 2>/dev/null; then
    local email
    email="$(git config --file "${HOME}/.config/git/local" user.email 2>/dev/null || echo "${USER}@$(hostname -s)")"
    run mkdir -p "$(dirname "$signers")"
    if (( DRY_RUN )); then
      log "[dry-run] would append public key to ${signers}"
    else
      printf '%s %s\n' "$email" "$(cut -d' ' -f1,2 "${key}.pub")" >>"$signers"
      log "Added key to ${signers}"
    fi
  fi
}

# ---------------------------------------------------------------------------
# Step: mise runtimes
# ---------------------------------------------------------------------------
step_mise() {
  step "mise runtimes"
  if ! command -v mise >/dev/null; then
    (( DRY_RUN )) && { log "[dry-run] mise not installed yet; skipping"; return 0; }
    die "mise not found; did the bundle step run?"
  fi
  run mise trust "${HOME}/.config/mise/config.toml"
  run mise install --yes
  (( DRY_RUN )) || mise list --current
}

# ---------------------------------------------------------------------------
# Step: Colima
# ---------------------------------------------------------------------------
step_colima() {
  step "Colima"
  if ! command -v colima >/dev/null; then
    (( DRY_RUN )) && { log "[dry-run] colima not installed yet; skipping"; return 0; }
    die "colima not found; did the bundle step run?"
  fi
  if colima status >/dev/null 2>&1; then
    log "Colima already running"
  else
    # vz + virtiofs: Apple Virtualization.framework, no kernel extension.
    run colima start --vm-type vz --vz-rosetta=false --mount-type virtiofs \
      --cpu 4 --memory 8 --disk 60
  fi
  if docker context ls --format '{{.Name}}' 2>/dev/null | grep -qx colima; then
    run docker context use colima
  fi
}

# ---------------------------------------------------------------------------
# Step: cloud CLI post-install (no credentials, no logins)
# ---------------------------------------------------------------------------
step_cloud() {
  step "Cloud CLI post-install"

  # gcloud: GKE auth plugin lives in the SDK dir (user-writable via Homebrew).
  if command -v gcloud >/dev/null; then
    if gcloud components list --format='value(id)' --filter='state.name=Installed' 2>/dev/null \
        | grep -qx gke-gcloud-auth-plugin; then
      log "gke-gcloud-auth-plugin present"
    else
      run gcloud components install gke-gcloud-auth-plugin --quiet
    fi
  fi

  # Claude Code: Homebrew owns updates; turn off the in-app updater.
  if command -v claude >/dev/null && ! (( DRY_RUN )); then
    claude config set -g autoUpdates false >/dev/null 2>&1 || warn "Could not set Claude autoUpdates=false (set DISABLE_AUTOUPDATER=1 instead; already exported in zsh)."
  fi

  # Nothing here logs in. See README "First login" for the interactive commands.
}

# ---------------------------------------------------------------------------
# Step: macos-defaults module (user scope only)
# ---------------------------------------------------------------------------
step_macos_defaults() {
  module_enabled macos-defaults || return 0
  step "macOS user preferences (module: macos-defaults)"
  if (( DRY_RUN )); then
    log "[dry-run] would run scripts/macos-defaults.sh"
  else
    bash "${SCRIPT_DIR}/scripts/macos-defaults.sh"
  fi
}

# ---------------------------------------------------------------------------
# Step: verification
# ---------------------------------------------------------------------------
step_verify() {
  step "Verification"
  if (( DRY_RUN )); then
    log "[dry-run] would run scripts/verify.sh"
    return 0
  fi
  # Verification reports; it never aborts the run. Failures are expected on a
  # first pass until the manual login steps below are done.
  if ! bash "${SCRIPT_DIR}/scripts/verify.sh" "${ENABLED_MODULES[@]+"${ENABLED_MODULES[@]}"}"; then
    warn "Some checks failed (marked ✘ above). Rerun scripts/verify.sh after the manual steps."
  fi
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
main() {
  parse_args "$@"
  resolve_modules
  mkdir -p "$STATE_DIR"
  exec > >(tee -a "$LOG_FILE") 2>&1
  log "Log file: ${LOG_FILE}"
  (( DRY_RUN )) && warn "DRY RUN: no changes will be made."

  local steps=(preflight brew bundle dotfiles ssh mise colima cloud macos_defaults verify)
  if [[ -n "$ONLY_STEP" ]]; then
    steps=(preflight "${ONLY_STEP//-/_}")
  fi
  local s
  for s in "${steps[@]}"; do
    declare -F "step_${s}" >/dev/null || die "Unknown step: ${s}"
    CURRENT_STEP="$s"
    "step_${s}"
  done

  step "Done"
  cat <<EOF
Next (interactive, never scripted):
  1. Open a new iTerm2 window (or: exec zsh).
  2. Edit ~/.config/git/local (name, email).
  3. Add ~/.ssh/id_ed25519.pub to GitHub as both an auth key and a signing key.
  4. gh auth login
  5. aws configure sso  ->  granted sso populate --sso-start-url <url> --sso-region <region>
  6. gcloud init && gcloud auth application-default login
  7. az login
  8. claude   (first run authenticates)
Backups of replaced files (if any): ${BACKUP_DIR}
EOF
}

main "$@"
