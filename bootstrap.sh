#!/usr/bin/env bash
#
# bootstrap.sh — idempotent macOS (Apple Silicon) workstation setup.
# See README.md for design notes, component descriptions, and rollback.
# Runs under macOS /bin/bash 3.2: no mapfile, associative arrays or ${x,,}.
#
# Usage:
#   ./bootstrap.sh [--dry-run] [--yes] [--upgrade] [--with MOD,MOD] [--without MOD,MOD]
#                  [--profile full|light] [--only STEP] [--skip STEP,STEP]
#                  [--list-modules] [--print-modules] [--help]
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
readonly LOCK_FILE="${STATE_DIR}/bootstrap.lock"
# Component choices persist so reruns, `dot update` and `dot verify` see the same set.
readonly MODULES_FILE="${XDG_CONFIG_HOME:-${HOME}/.config}/dotfiles/modules"
readonly ITERM_PROFILE_GUID="62F7D742-CDAC-4EB4-B434-560CEDB38ADB"  # config/iterm2/dotfiles.json
readonly CHECK_AGENT_LABEL="local.dotfiles.check"

# Components, picked in the checklist (--select) or with --with/--without.
# Format: name|tier|license|category|needs|label|description
#   tier:    required (always on), recommended (on by default), optional (off by default)
#   license: open (every tool is under a licence in licenses/allowed.txt) or
#            restricted (at least one tool is proprietary or source-available).
#            The light profile leaves restricted components out; CI checks the
#            open ones with scripts/inventory.sh --check.
#   needs:   components it can't work without; selecting it selects them too.
# Packages: Brewfile (core) or brewfiles/<name>.Brewfile. mise runtimes:
# config/mise/conf.d/<name>.toml. Choices are saved in MODULES_FILE.
readonly COMPONENTS=(
  "core|required|open|Basics||Core shell|zsh plugins, starship, fzf, zoxide, mise, git, gh, delta, neovim, jq, ripgrep, fd, bat, eza"
  "iterm2|recommended|open|Basics||iTerm2 + font|Dotfiles profile, JetBrains Mono Nerd Font"
  "code-checks|recommended|open|Basics||Code checks|pre-commit, gitleaks, shellcheck, shfmt"
  "aws|recommended|open|Cloud||AWS|awscli, Session Manager plugin, granted"
  "eks|recommended|open|Cloud|aws,kubernetes|EKS|eksctl"
  "gcp|recommended|open|Cloud||Google Cloud|gcloud, GKE auth plugin"
  "azure|recommended|open|Cloud||Azure|az"
  "containers|recommended|open|Containers & Kubernetes||Containers|Colima, docker, compose, buildx, trivy"
  "kubernetes|recommended|open|Containers & Kubernetes||Kubernetes|kubectl, helm, k9s, kubectx, kustomize, stern, argocd"
  "k8s-local|optional|open|Containers & Kubernetes|containers,kubernetes|Local clusters|kind, krew, kubeconform"
  "iac|recommended|open|IaC & languages||IaC|tofu, terragrunt (mise), tflint, terraform-docs, sops, age"
  "terraform|recommended|restricted|IaC & languages||Terraform|terraform (mise); BUSL-1.1, source-available"
  "languages|recommended|open|IaC & languages||Languages|python, node, go (mise), uv"
  "java|optional|open|IaC & languages||Java|Temurin 21"
  "ai|recommended|restricted|AI||AI agents|Claude Code (proprietary), Codex"
  "ai-extra|optional|open|AI||More AI|OpenCode, Ollama"
  "editors|recommended|restricted|Apps & system||Editors|VS Code (proprietary build)"
  "toolbox|recommended|open|Apps & system||CLI toolbox|yq, httpie, psql, btop, mtr, doggo, watch, tree, wget"
  "db-gui|optional|open|Apps & system||Databases|pgcli, DBeaver"
  "net-deep|optional|restricted|Apps & system||Network deep|Wireshark, nmap, Tailscale (privileged helper, system extension)"
  "raycast|recommended|restricted|Apps & system||Raycast|launcher (proprietary)"
  "maintenance|recommended|open|Apps & system||Update check|weekly check with a macOS notification"
  "macos-defaults|optional|open|Apps & system||macOS defaults|Finder, Dock, keyboard preferences (user scope)"
)

# Profiles are presets over the components: full starts from every recommended
# component, light from the recommended ones whose licence class is open.
# A release package carries a PROFILE file; the light package also ships without
# the restricted components' Brewfiles, so there they are not offered at all.
PACKAGE_PROFILE=""
if [[ -f "${SCRIPT_DIR}/PROFILE" ]]; then PACKAGE_PROFILE="$(tr -d '[:space:]' <"${SCRIPT_DIR}/PROFILE")"; fi
readonly PACKAGE_PROFILE

# Every step is idempotent; component steps and cleanup skip themselves when unselected.
readonly STEPS=(preflight brew bundle dotfiles ssh mise docker colima cloud iterm2 ai maintenance macos_defaults cleanup verify)

# ---------------------------------------------------------------------------
# Runtime flags
# ---------------------------------------------------------------------------
DRY_RUN=0
ASSUME_YES=0
UPGRADE=0
PRINT_MODULES=0
PRINT_COMPONENTS=0
SHOW_HELP=0
SELECT=0
ONLY_STEP=""
SKIP_STEPS=""
WITH_MODULES=""
WITHOUT_MODULES=""
PROFILE_ARG=""   # --profile
PROFILE=""       # effective: --profile > light package > saved > full
declare -a ENABLED_MODULES=()
# Parsed COMPONENTS, one entry per available component; C_ON is the selection (1/0) and
# C_PREV the selection this run started from (saved choice or default).
declare -a C_NAME=() C_TIER=() C_LIC=() C_CAT=() C_NEEDS=() C_LABEL=() C_DESC=() C_ON=() C_PREV=()

# ---------------------------------------------------------------------------
# Logging and error handling
# ---------------------------------------------------------------------------
USE_COLOR=0; [[ -t 1 ]] && USE_COLOR=1
# Helpers that print "$*" set IFS locally: the global IFS=$'\n\t' would join
# arguments with newlines.
_c() { (( USE_COLOR )) && printf '\033[%sm' "$1" || true; }
log()  { local IFS=' '; printf '%s[%s]%s %s\n' "$(_c '1;36')" "$(date +%H:%M:%S)" "$(_c 0)" "$*"; }
step() { local IFS=' '; printf '\n%s==> %s%s\n' "$(_c '1;32')" "$*" "$(_c 0)"; }
warn() { local IFS=' '; printf '%sWARN:%s %s\n' "$(_c '1;33')" "$(_c 0)" "$*" >&2; }
die()  { local IFS=' '; printf '%sERROR:%s %s\n' "$(_c '1;31')" "$(_c 0)" "$*" >&2; exit 1; }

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
  local IFS=' '
  if (( DRY_RUN )); then
    printf '%s[dry-run]%s %s\n' "$(_c '2')" "$(_c 0)" "$*"
  else
    log "+ $*"
    "$@"
  fi
}

# retry: up to 3 attempts with backoff, for network-bound commands (brew, mise, gcloud).
retry() {
  local IFS=' ' attempt=1
  until "$@"; do
    (( attempt < 3 )) || return 1
    warn "Attempt ${attempt} failed: $*; retrying in $(( attempt * 10 ))s"
    sleep $(( attempt * 10 ))
    attempt=$(( attempt + 1 ))
  done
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
  --select           Pick components in a checklist, then run (`dot select`).
                     The first interactive run shows it too.
  --dry-run          Print what would change; make no changes
  --yes, -y          Assume yes for confirmations (still never creates passphrase-less keys)
  --upgrade          Also upgrade Brewfile packages and mise runtimes, then clean up (`dot update`)
  --profile P        Start from a preset: full (every recommended component) or light
                     (only the open-source ones). Replaces saved choices; remembered
  --with C,C         Select components, and what they need (remembered for later runs)
  --without C,C      Unselect components, and what needs them (remembered)
  --only STEP        Run preflight plus a single step
  --skip STEP,STEP   Leave steps out (e.g. colima where no VM can run)
  --list-modules     Show components: tier, licence class, and whether each is selected
  --print-modules    Print the selected components, one per line, and exit
  --help, -h         This help
EOF
  printf '\nProfile: %s%s\n' "$PROFILE" "$([[ "$PACKAGE_PROFILE" == light ]] && echo ' (light package: restricted components are not included)')"
  printf 'Components ([x] selected; required ones are always on; * not open source, left out of light):\n'
  local i cat=""
  for i in "${!C_NAME[@]}"; do
    if [[ "${C_CAT[$i]}" != "$cat" ]]; then cat="${C_CAT[$i]}"; printf '  %s\n' "$cat"; fi
    printf '    [%s] %-15s %-12s %s%s\n' "$( (( C_ON[i] )) && echo x || echo ' ')" "${C_NAME[$i]}" \
      "${C_TIER[$i]}$(lic_mark "$i")" "${C_DESC[$i]}" "${C_NEEDS[$i]:+ (needs ${C_NEEDS[$i]//,/, })}"
  done
  printf '\nSaved choices: %s\n' "$MODULES_FILE"
  printf 'Steps for --only: %s\n' "$(IFS=' '; echo "${STEPS[*]//_/-}")"
}

# ---------------------------------------------------------------------------
# Argument parsing and components
# ---------------------------------------------------------------------------
need_arg() { [[ $# -ge 2 && -n "$2" && "$2" != --* ]] || die "$1 needs a value (see --help)"; }

parse_args() {
  while (( $# )); do
    case "$1" in
      --dry-run)   DRY_RUN=1 ;;
      --yes|-y)    ASSUME_YES=1 ;;
      --upgrade)   UPGRADE=1 ;;
      --select)    SELECT=1 ;;
      --with)      need_arg "$@"; WITH_MODULES="$2"; shift ;;
      --without)   need_arg "$@"; WITHOUT_MODULES="$2"; shift ;;
      --profile)   need_arg "$@"; PROFILE_ARG="$2"; shift ;;
      --only)      need_arg "$@"; ONLY_STEP="$2"; shift ;;
      --skip)      need_arg "$@"; SKIP_STEPS="$2"; shift ;;
      --list-modules|--help|-h) SHOW_HELP=1 ;;
      --print-modules) PRINT_MODULES=1 ;;
      --print-components) PRINT_COMPONENTS=1 ;;  # name, tier, licence class: for scripts
      *) die "Unknown argument: $1 (see --help)" ;;
    esac
    shift
  done
}

# saved_state MODULE: prints on/off from MODULES_FILE, or nothing if never saved.
saved_state() {
  [[ -f "$MODULES_FILE" ]] || return 0
  awk -F= -v m="$1" '$1 == m && ($2 == "on" || $2 == "off") { v = $2 } END { if (v) print v }' "$MODULES_FILE"
}

# saved_profile: prints the profile from MODULES_FILE, or nothing.
saved_profile() {
  [[ -f "$MODULES_FILE" ]] || return 0
  awk -F= '$1 == "profile" && ($2 == "full" || $2 == "light") { v = $2 } END { if (v) print v }' "$MODULES_FILE"
}

# The light package has no Brewfiles for restricted components: leave them out.
load_components() {
  local spec name tier lic cat needs label desc
  for spec in "${COMPONENTS[@]}"; do
    IFS='|' read -r name tier lic cat needs label desc <<<"$spec"
    if [[ "$PACKAGE_PROFILE" == light && "$lic" == restricted ]]; then continue; fi
    C_NAME+=("$name"); C_TIER+=("$tier"); C_LIC+=("$lic"); C_CAT+=("$cat"); C_NEEDS+=("$needs")
    C_LABEL+=("$label"); C_DESC+=("$desc"); C_ON+=(0)
  done
}

lic_mark() { if [[ "${C_LIC[$1]}" == restricted ]]; then printf '*'; fi; }

# comp_default INDEX PROFILE: is the component on in that profile's preset?
comp_default() {
  case "${C_TIER[$1]}" in
    required) return 0 ;;
    optional) return 1 ;;
  esac
  [[ "$2" != light || "${C_LIC[$1]}" == open ]]
}

# apply_defaults: reset the selection to the current profile's preset.
apply_defaults() {
  local i
  for i in "${!C_NAME[@]}"; do C_ON[i]=0; done
  for i in "${!C_NAME[@]}"; do
    if comp_default "$i" "$PROFILE"; then comp_on "${C_NAME[$i]}"; fi
  done
}

unknown_component() {
  local spec
  for spec in "${COMPONENTS[@]}"; do
    if [[ "${spec%%|*}" == "$1" ]]; then
      die "$1 is not in the light package (it has tools that are not open source). Use the full package."
    fi
  done
  die "Unknown component: $1 (see --list-modules)"
}

comp_idx() {
  local i
  for i in "${!C_NAME[@]}"; do
    if [[ "${C_NAME[$i]}" == "$1" ]]; then echo "$i"; return 0; fi
  done
  return 1
}

# comp_on NAME: select NAME and, first, what it needs.
comp_on() {
  local i n
  i="$(comp_idx "$1")" || unknown_component "$1"
  if (( C_ON[i] )); then return 0; fi
  C_ON[i]=1
  local -a needs=()
  IFS=',' read -r -a needs <<<"${C_NEEDS[$i]}"
  for n in "${needs[@]+"${needs[@]}"}"; do comp_on "$n"; done
}

# comp_off NAME: unselect NAME and whatever needs it. Fails for a required one.
comp_off() {
  local i j
  i="$(comp_idx "$1")" || unknown_component "$1"
  [[ "${C_TIER[$i]}" != required ]] || return 1
  if (( ! C_ON[i] )); then return 0; fi
  C_ON[i]=0
  for j in "${!C_NAME[@]}"; do
    if (( C_ON[j] )) && [[ ",${C_NEEDS[$j]}," == *",$1,"* ]]; then comp_off "${C_NAME[$j]}"; fi
  done
}

collect_enabled() {
  local i
  ENABLED_MODULES=()
  for i in "${!C_NAME[@]}"; do
    if (( C_ON[i] )); then ENABLED_MODULES+=("${C_NAME[$i]}"); fi
  done
}

# Precedence: --with/--without > --profile preset > saved choice > the saved
# profile's default. Required is always on.
resolve_modules() {
  load_components
  local i state m base
  case "$PROFILE_ARG" in
    ""|full|light) ;;
    *) die "Unknown profile: ${PROFILE_ARG} (full or light)" ;;
  esac
  if [[ "$PACKAGE_PROFILE" == light && "$PROFILE_ARG" == full ]]; then
    die "This is the light package: it has no restricted components. Use the full package."
  fi
  base="$(saved_profile)"
  if [[ "$PACKAGE_PROFILE" == light ]]; then base=light; fi
  base="${base:-full}"
  PROFILE="${PROFILE_ARG:-$base}"
  # Where this run starts from: saved choices, else the defaults they were saved under.
  for i in "${!C_NAME[@]}"; do
    state="$(saved_state "${C_NAME[$i]}")"
    if [[ -z "$state" ]]; then
      if comp_default "$i" "$base"; then state=on; else state=off; fi
    fi
    if [[ "$state" == on || "${C_TIER[$i]}" == required ]]; then comp_on "${C_NAME[$i]}"; fi
  done
  C_PREV=("${C_ON[@]}")
  if [[ -n "$PROFILE_ARG" ]]; then apply_defaults; fi
  local -a with=() without=()
  IFS=',' read -r -a with <<<"$WITH_MODULES"
  IFS=',' read -r -a without <<<"$WITHOUT_MODULES"
  for m in "${with[@]+"${with[@]}"}"; do [[ -z "$m" ]] || comp_on "$m"; done
  for m in "${without[@]+"${without[@]}"}"; do
    [[ -z "$m" ]] || comp_off "$m" || die "${m} is required and can't be left out."
  done
  collect_enabled
}

module_enabled() {
  local m
  for m in "${ENABLED_MODULES[@]+"${ENABLED_MODULES[@]}"}"; do [[ "$m" == "$1" ]] && return 0; done
  return 1
}

save_modules() {
  (( DRY_RUN )) && return 0
  local i
  mkdir -p "$(dirname "$MODULES_FILE")"
  {
    printf '# Written by bootstrap.sh. Change with: dot select (or --with/--without), or edit and rerun.\n'
    printf 'profile=%s\n' "$PROFILE"
    for i in "${!C_NAME[@]}"; do
      if (( C_ON[i] )); then printf '%s=on\n' "${C_NAME[$i]}"; else printf '%s=off\n' "${C_NAME[$i]}"; fi
    done
  } >"$MODULES_FILE"
}

# ---------------------------------------------------------------------------
# Component checklist (bash 3.2, no dependencies: it runs before Homebrew exists)
# ---------------------------------------------------------------------------
# pick_components: arrow keys/j/k move, space toggles, enter continues.
# Updates C_ON; returns 1 when the user quits.
pick_components() {
  local -a rows=() was=()  # rows: "c:<category>" headers and "i:<index>" items
  local E=$'\033' i r cat="" cur=0 top=0 crow=0 avail size height width dw
  local key rest msg="" out line box added removed
  for i in "${!C_NAME[@]}"; do
    if [[ "${C_CAT[$i]}" != "$cat" ]]; then cat="${C_CAT[$i]}"; rows+=("c:${cat}"); fi
    rows+=("i:${i}")
  done
  while [[ "${C_TIER[$cur]}" == required ]]; do cur=$(( cur + 1 )); done

  printf '%s' "${E}[?1049h${E}[?25l" >/dev/tty  # alternate screen, hidden cursor
  trap 'printf "\033[?25h\033[?1049l" >/dev/tty; exit 130' INT TERM
  while :; do
    collect_enabled
    size="$(stty size </dev/tty 2>/dev/null || echo '24 80')"
    height="${size% *}"; width="${size#* }"
    avail=$(( height - 6 )); if (( avail < 3 )); then avail=3; fi
    dw=$(( width - 39 )); if (( dw < 0 )); then dw=0; fi
    for r in "${!rows[@]}"; do
      if [[ "${rows[$r]}" == "i:${cur}" ]]; then crow=$r; fi
    done
    # Keep the cursor row, and the category header above it, in view.
    if (( crow - 1 < top )); then top=$(( crow - 1 )); fi
    if (( top < 0 )); then top=0; fi
    if (( crow >= top + avail )); then top=$(( crow - avail + 1 )); fi

    out="${E}[H${E}[2J${E}[1mSelect components${E}[0m  ${E}[2m(${PROFILE} profile; change later with: dot select)${E}[0m"$'\n\n'
    for (( r = top; r < top + avail && r < ${#rows[@]}; r++ )); do
      if [[ "${rows[$r]}" == c:* ]]; then
        out+=" ${E}[1m${rows[$r]#c:}${E}[0m"$'\n'
        continue
      fi
      i="${rows[$r]#i:}"
      if [[ "${C_TIER[$i]}" == required ]]; then box="■"; elif (( C_ON[i] )); then box="x"; else box=" "; fi
      line="${C_DESC[$i]}"
      if (( ${#line} > dw )); then line="${line:0:$(( dw > 3 ? dw - 3 : 0 ))}..."; fi
      line="$(printf '[%s] %-15s %-*s  %s' "$box" "${C_LABEL[$i]}" "$dw" "$line" "${E}[2m${C_TIER[$i]}$(lic_mark "$i")${E}[0m")"
      if (( i == cur )); then out+=" ${E}[7m▸ ${line}${E}[0m"$'\n'; else out+="   ${line}"$'\n'; fi
    done
    out+=$'\n'"${E}[2m${#ENABLED_MODULES[@]} of ${#C_NAME[@]} selected   ↑↓ move  space toggle  a all  n none  d defaults  enter continue  q quit${E}[0m"
    out+=$'\n'"${E}[2m* has tools that are not open source; the light profile leaves it out${E}[0m"
    if [[ -n "$msg" ]]; then out+=$'\n'"${msg}"; fi
    printf '%s' "$out" >/dev/tty

    IFS= read -rsn1 key </dev/tty || key=q
    if [[ "$key" == "$E" ]]; then
      IFS= read -rsn2 -t 1 rest </dev/tty || rest=""
      key+="$rest"
    fi
    msg=""
    was=("${C_ON[@]}")
    case "$key" in
      "${E}[A"|k) if (( cur > 0 )); then cur=$(( cur - 1 )); fi ;;
      "${E}[B"|j) if (( cur < ${#C_NAME[@]} - 1 )); then cur=$(( cur + 1 )); fi ;;
      " ")
        if [[ "${C_TIER[$cur]}" == required ]]; then msg="${C_LABEL[$cur]} is required."
        elif (( C_ON[cur] )); then comp_off "${C_NAME[$cur]}"
        else comp_on "${C_NAME[$cur]}"; fi ;;
      a) for i in "${!C_NAME[@]}"; do comp_on "${C_NAME[$i]}"; done ;;
      n) for i in "${!C_NAME[@]}"; do comp_off "${C_NAME[$i]}" || true; done ;;
      d) apply_defaults ;;
      "") break ;;
      q|"$E") printf '%s' "${E}[?25h${E}[?1049l" >/dev/tty; trap - INT TERM; return 1 ;;
    esac
    # Say so when a toggle pulled in, or dropped, other components.
    if [[ "$key" == " " && -z "$msg" ]]; then
      added=""; removed=""
      for i in "${!C_NAME[@]}"; do
        if (( i == cur )); then continue; fi
        if (( C_ON[i] && ! was[i] )); then added+=", ${C_LABEL[$i]}"; fi
        if (( ! C_ON[i] && was[i] )); then removed+=", ${C_LABEL[$i]}"; fi
      done
      added="${added#, }"; removed="${removed#, }"
      if [[ -n "$added" ]]; then
        msg="${C_LABEL[$cur]} needs ${added}: selected too."
      elif [[ "$removed" == *,* ]]; then
        msg="${removed} need ${C_LABEL[$cur]}: unselected too."
      elif [[ -n "$removed" ]]; then
        msg="${removed} needs ${C_LABEL[$cur]}: unselected too."
      fi
    fi
  done
  printf '%s' "${E}[?25h${E}[?1049l" >/dev/tty
  trap - INT TERM
  collect_enabled
}

# Re-run this script under lockf(1), which holds a kernel lock for the whole run:
# a second bootstrap (say, two `dot update`s) is refused, and a crashed run
# can't leave a stale lock behind.
run_locked() {
  mkdir -p "$STATE_DIR"
  local rc=0
  BOOTSTRAP_LOCKED=1 lockf -s -t 0 "$LOCK_FILE" "${SCRIPT_DIR}/bootstrap.sh" "$@" || rc=$?
  (( rc != 75 )) || die "Another bootstrap.sh is running (lock: ${LOCK_FILE})."
  exit "$rc"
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

  # Later steps need brew on PATH even when run alone (--only) from a bare shell.
  # Auto-update is off: step_brew runs `brew update` once, and dry runs stay read-only.
  export HOMEBREW_NO_AUTO_UPDATE=1
  export HOMEBREW_NO_ANALYTICS=1
  export HOMEBREW_NO_INSECURE_REDIRECT=1
  export HOMEBREW_NO_ENV_HINTS=1
  if [[ -x "${BREW_PREFIX}/bin/brew" ]]; then
    eval "$("${BREW_PREFIX}/bin/brew" shellenv)"
  fi
}

# ---------------------------------------------------------------------------
# Step: Homebrew
# ---------------------------------------------------------------------------
step_brew() {
  step "Homebrew"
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

  retry run brew update --quiet
}

# ---------------------------------------------------------------------------
# Step: Brewfile(s)
# ---------------------------------------------------------------------------
# cask_tokens FILE: the casks a Brewfile lists, tap ones (user/tap/name) included.
cask_tokens() { sed -nE 's/^cask "([^"]+)".*/\1/p' "$1"; }

# tap_installed USER/REPO
tap_installed() { [[ -d "${BREW_PREFIX}/Library/Taps/${1%%/*}/homebrew-${1#*/}" ]]; }

# tap_present TOKEN: a core cask, or a tap cask whose tap is already installed.
tap_present() { [[ "$1" != */*/* ]] || tap_installed "${1%/*}"; }

# Homebrew moves some formulae to casks (azure-cli in 2026-10; tflint, whose
# project tap ships a cask). A machine set up before the move keeps the old
# formula's binaries linked, and they block the cask's, so swap the formula out first.
swap_migrated_formulae() {
  local formulae casks f token name
  formulae="$(brew list --formula -1 2>/dev/null || true)"
  casks="$(brew list --cask -1 2>/dev/null || true)"
  for f in "$@"; do
    while IFS= read -r token; do
      name="${token##*/}"
      grep -qxF "$name" <<<"$formulae" || continue
      warn "${name} is installed as a formula, but ${f##*/} wants the cask; replacing it."
      run brew uninstall --formula "$name"
      # A cask installed while the formula was linked skipped linking its own binary.
      if grep -qxF "$name" <<<"$casks"; then run brew reinstall --cask "$token"; fi
    done < <(cask_tokens "$f")
  done
  return 0
}

# Casks link their binaries into ${BREW_PREFIX}/bin, and the install aborts with
# "It seems there is already a Binary" when something else holds the name:
#  - a link from Homebrew's npm (`npm install -g @anthropic-ai/claude-code`,
#    `@openai/codex`): uninstall the npm package, handing the tool to its cask;
#  - a plain file copied there by hand (a downloaded tflint): Homebrew only
#    ever links into bin, so move the file to the backup dir.
free_cask_binaries() {
  local f tokens token bins metadata bin path link pkg
  for f in "$@"; do
    tokens=""
    bins=""
    while IFS= read -r token; do
      tap_present "$token" || continue
      case "$token" in
        # The tap's cask declares binary "tflint". Homebrew can refuse to
        # load its metadata before the Brewfile grants trust for installation.
        terraform-linters/tap/tflint) bins+=$'tflint\n' ;;
        *) tokens+="${token}"$'\n' ;;
      esac
    done < <(cask_tokens "$f")
    if [[ -n "$tokens" ]]; then
      # shellcheck disable=SC2086  # one cask token per line; IFS is newline
      metadata="$(brew info --json=v2 --cask $tokens)" ||
        die "Could not read Homebrew cask metadata for ${f##*/}"
      bin="$(jq -r '.casks[].artifacts[] | select(has("binary")) | (.target // (.binary[1].target? // .binary[0])) | split("/") | last' <<<"$metadata")" ||
        die "Could not parse Homebrew cask metadata for ${f##*/}"
      bins+="$bin"
    fi
    while IFS= read -r bin; do
      [[ -n "$bin" ]] || continue
      path="${BREW_PREFIX}/bin/${bin}"
      if [[ -L "$path" ]]; then
        link="$(readlink "$path")"
        [[ "$link" == *lib/node_modules/* ]] || continue
        pkg="${link#*lib/node_modules/}"
        if [[ "$pkg" == @* ]]; then pkg="$(cut -d/ -f1-2 <<<"$pkg")"; else pkg="${pkg%%/*}"; fi
        warn "${bin} comes from the npm package ${pkg}, but ${f##*/} installs it as a cask; replacing it."
        if [[ -x "${BREW_PREFIX}/bin/npm" ]]; then
          run "${BREW_PREFIX}/bin/npm" uninstall -g "$pkg"
        else
          run rm -f "$path"  # npm itself is gone; the link is all that is left
        fi
      elif [[ -f "$path" ]]; then
        warn "${path} is a file Homebrew doesn't manage, but ${f##*/} installs ${bin} as a cask; moving it to ${BACKUP_DIR}${path}."
        run mkdir -p "${BACKUP_DIR}${BREW_PREFIX}/bin"
        run mv "$path" "${BACKUP_DIR}${path}"
      fi
    done <<<"$bins"
  done
  return 0
}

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
  # Taps first, so the swaps below can read tap casks too (bundle would tap them anyway).
  local tap
  while IFS= read -r tap; do
    if tap_installed "$tap"; then continue; fi
    if (( DRY_RUN )); then log "[dry-run] would tap ${tap}"; else retry run brew tap "$tap"; fi
  done < <(sed -nE 's/^tap "([^"/]+\/[^"/]+)".*/\1/p' "${files[@]}")
  swap_migrated_formulae "${files[@]}"
  local f
  for f in "${files[@]}"; do
    log "Bundle: ${f#"${SCRIPT_DIR}"/}"
    # The core bundle installs jq on a fresh Mac, before component casks need it.
    if command -v jq >/dev/null; then free_cask_binaries "$f"; fi
    if (( DRY_RUN )); then
      brew bundle check --file="$f" --verbose || true
    elif (( UPGRADE )); then
      retry run brew bundle --file="$f" --upgrade
    else
      retry run brew bundle --file="$f" --no-upgrade
    fi
  done
  report_unselected
}

# Unselecting a component only stops bootstrap managing it (installs, upgrades,
# checks). Its packages stay installed; say how to remove them.
report_unselected() {
  local i f entry name pkgs installed
  pkgs="$(brew list --formula -1 2>/dev/null || true; brew list --cask -1 2>/dev/null || true)"
  for i in "${!C_NAME[@]}"; do
    if (( ! C_PREV[i] || C_ON[i] )); then continue; fi
    installed=""
    f="${SCRIPT_DIR}/brewfiles/${C_NAME[$i]}.Brewfile"
    if [[ -f "$f" ]]; then
      while IFS= read -r entry; do
        name="${entry##*/}"
        if grep -qxF "$name" <<<"$pkgs"; then installed+=" ${name}"; fi
      done < <(sed -nE 's/^(brew|cask) "([^"]+)".*/\2/p' "$f")
    fi
    if [[ -n "$installed" ]]; then
      warn "Unselected ${C_LABEL[$i]}: no longer installed, upgraded or checked, but still on this Mac. To remove: brew uninstall${installed}"
    else
      log "Unselected ${C_LABEL[$i]}"
    fi
    if [[ -f "${SCRIPT_DIR}/config/mise/conf.d/${C_NAME[$i]}.toml" ]]; then
      log "Its mise runtimes stay installed; \`mise prune\` removes the ones nothing uses."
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

# seed_link: like link_file, but a file that is already there is kept, not replaced.
seed_link() {
  local src="$1" dst="$2"
  [[ -e "$src" ]] || die "Missing source file: $src"
  if [[ -L "$dst" && "$(readlink "$dst")" == "$src" ]]; then
    log "ok      ${dst}"
  elif [[ -e "$dst" || -L "$dst" ]]; then
    log "kept    ${dst} (yours; shared version: ${src})"
  else
    run mkdir -p "$(dirname "$dst")"
    run ln -s "$src" "$dst"
  fi
}

# seed_copy: copy a starting config once; the tool owns the file afterwards.
seed_copy() {
  local src="$1" dst="$2"
  [[ -e "$src" ]] || die "Missing source file: $src"
  if [[ -e "$dst" ]]; then
    log "kept    ${dst}"
  else
    run mkdir -p "$(dirname "$dst")"
    run cp "$src" "$dst"
  fi
}

# git_email: the identity email, or nothing while it is unset or still the template.
git_email() {
  local email
  email="$(git config --file "${HOME}/.config/git/local" user.email 2>/dev/null || true)"
  [[ "$email" == "you@example.com" ]] || printf '%s' "$email"
}

# Ask for name/email once, interactively. Never asked for in --yes or non-tty runs.
ensure_git_identity() {
  local file="${HOME}/.config/git/local" name email
  email="$(git_email)"
  if [[ -n "$email" ]]; then
    log "ok      git identity: ${email}"
    return 0
  fi
  if (( DRY_RUN || ASSUME_YES )) || [[ ! -t 0 ]]; then
    warn "Git identity not set: edit ${file} (name, email), then rerun: ./bootstrap.sh --only ssh"
    return 0
  fi
  read -r -p "Git user.name (e.g. Jane Doe): " name
  read -r -p "Git user.email: " email
  if [[ -z "$name" || "$email" != *@* ]]; then
    warn "Skipped; edit ${file} later."
    return 0
  fi
  run git config --file "$file" user.name "$name"
  run git config --file "$file" user.email "$email"
}

# The dotfiles are zsh config. A login shell left on bash (an account migrated
# from an old Mac, or a CI runner) never loads them, in iTerm2 or anywhere else.
ensure_login_shell() {
  local current
  current="$(dscl . -read "/Users/${USER}" UserShell 2>/dev/null | awk '{print $2}')"
  if [[ "$current" == */zsh ]]; then
    log "ok      login shell: ${current}"
  elif (( DRY_RUN )); then
    log "[dry-run] would offer: chsh -s /bin/zsh (login shell is ${current:-unknown})"
  elif [[ -t 0 ]] && confirm "Login shell is ${current:-unknown}; switch to /bin/zsh (asks for your password)?"; then
    run chsh -s /bin/zsh
  else
    warn "Login shell is ${current:-unknown}, so these zsh dotfiles won't load. Switch with: chsh -s /bin/zsh"
  fi
}

# mise reads every ~/.config/mise/conf.d/*.toml. Each component with runtimes
# (iac, terraform, languages) has its own file there, linked only while it is selected.
link_mise_runtimes() {
  local src name dst="${HOME}/.config/mise/conf.d"
  for src in "${SCRIPT_DIR}"/config/mise/conf.d/*.toml; do
    name="$(basename "$src" .toml)"
    if module_enabled "$name"; then
      link_file "$src" "${dst}/${name}.toml"
    elif [[ -L "${dst}/${name}.toml" && "$(readlink "${dst}/${name}.toml")" == "$src" ]]; then
      run rm -f "${dst}/${name}.toml"
    fi
  done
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
  link_mise_runtimes
  link_file "${cfg}/ssh/config"        "${HOME}/.ssh/config"
  link_file "${SCRIPT_DIR}/bin/dot"    "${HOME}/.local/bin/dot"

  # Machine-local git identity lives outside the repo.
  if [[ ! -f "${HOME}/.config/git/local" ]]; then
    run cp "${cfg}/git/local.example" "${HOME}/.config/git/local"
  fi
  ensure_git_identity
  ensure_login_shell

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
    /usr/bin/ssh-add --apple-use-keychain "$key"  # Apple's build: Homebrew's has no Keychain support
  else
    warn "Non-interactive: skipping key generation (a passphrase-less key is not created automatically)."
    return 0
  fi

  # Allowed-signers file lets git verify your own SSH-signed commits. The
  # principal must be your real commit email, so wait until it is set.
  [[ -f "${key}.pub" ]] || return 0
  local signers="${HOME}/.config/git/allowed_signers" email pubkey line
  email="$(git_email)"
  if [[ -z "$email" ]]; then
    warn "Skipping ${signers} until your git email is set (rerun: ./bootstrap.sh --only ssh)."
    return 0
  fi
  pubkey="$(cut -d' ' -f1,2 "${key}.pub")"
  line="${email} ${pubkey}"
  if grep -qxF "$line" "$signers" 2>/dev/null; then
    log "ok      ${signers}"
  elif (( DRY_RUN )); then
    log "[dry-run] would write '${email} <key>' to ${signers}"
  else
    # Replace any older line for this key, e.g. one written with a previous email.
    mkdir -p "$(dirname "$signers")"
    { grep -vF "${pubkey#* }" "$signers" 2>/dev/null || true; printf '%s\n' "$line"; } >"${signers}.tmp"
    mv "${signers}.tmp" "$signers"
    log "Wrote ${signers}"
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
  retry run mise install --yes
  if (( UPGRADE )); then
    retry run mise upgrade --yes
  fi
  (( DRY_RUN )) || mise list --current
}

# ---------------------------------------------------------------------------
# Step: docker CLI
# ---------------------------------------------------------------------------
# Homebrew's docker-buildx/docker-compose are CLI plugins the docker CLI only
# finds through cliPluginsExtraDirs. The file can hold registry auth, so it is
# merged in place, never linked or replaced.
step_docker() {
  module_enabled containers || return 0
  step "docker CLI"
  local cfg="${HOME}/.docker/config.json" dir="${BREW_PREFIX}/lib/docker/cli-plugins"
  if [[ -f "$cfg" ]] && jq -e --arg d "$dir" '(.cliPluginsExtraDirs // []) | index($d) != null' "$cfg" >/dev/null 2>&1; then
    log "ok      ${cfg} (cliPluginsExtraDirs)"
    return 0
  fi
  if (( DRY_RUN )); then
    log "[dry-run] would add ${dir} to cliPluginsExtraDirs in ${cfg}"
    return 0
  fi
  command -v jq >/dev/null || die "jq not found; did the bundle step run?"
  local tmp
  mkdir -p "${cfg%/*}"
  tmp="$(mktemp "${cfg}.XXXXXX")"
  if [[ -f "$cfg" ]]; then
    jq --arg d "$dir" '.cliPluginsExtraDirs = ((.cliPluginsExtraDirs // []) + [$d])' "$cfg" >"$tmp" \
      || { rm -f "$tmp"; die "${cfg} is not valid JSON; fix it and rerun."; }
  else
    jq -n --arg d "$dir" '{cliPluginsExtraDirs: [$d]}' >"$tmp"
  fi
  mv "$tmp" "$cfg"
  log "Added ${dir} to cliPluginsExtraDirs in ${cfg}"
}

# ---------------------------------------------------------------------------
# Step: Colima (the VM behind the docker CLI)
# ---------------------------------------------------------------------------
step_colima() {
  module_enabled containers || return 0
  step "Colima"
  if ! command -v colima >/dev/null; then
    (( DRY_RUN )) && { log "[dry-run] colima not installed yet; skipping"; return 0; }
    die "colima not found; did the bundle step run?"
  fi
  if colima status >/dev/null 2>&1; then
    log "Colima already running"
  elif (( UPGRADE )); then
    log "Colima is stopped; an update doesn't start the VM (colima start)"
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
  module_enabled gcp || return 0
  step "Cloud CLI post-install"

  # gcloud: GKE auth plugin lives in the SDK dir (user-writable via Homebrew).
  if command -v gcloud >/dev/null; then
    if gcloud components list --format='value(id)' --filter='state.name=Installed' 2>/dev/null \
        | grep -qx gke-gcloud-auth-plugin; then
      log "gke-gcloud-auth-plugin present"
    else
      retry run gcloud components install gke-gcloud-auth-plugin --quiet
    fi
  fi

  # Nothing here logs in. See README "First login" for the interactive commands.
}

# ---------------------------------------------------------------------------
# Step: iTerm2 (Dynamic Profile: font, colors, Option-as-Esc+, notifications)
# ---------------------------------------------------------------------------
step_iterm2() {
  module_enabled iterm2 || return 0
  step "iTerm2 profile"
  link_file "${SCRIPT_DIR}/config/iterm2/dotfiles.json" \
    "${HOME}/Library/Application Support/iTerm2/DynamicProfiles/dotfiles.json"

  # Make "Dotfiles" the default profile on a fresh iTerm2 only; never override a choice.
  local current
  current="$(defaults read com.googlecode.iterm2 "Default Bookmark Guid" 2>/dev/null || true)"
  if [[ "$current" == "$ITERM_PROFILE_GUID" ]]; then
    log "ok      default iTerm2 profile: Dotfiles"
  elif [[ -n "$current" ]]; then
    log "iTerm2 has another default profile. To switch: Settings > Profiles > Dotfiles > Other Actions > Set as Default"
  elif pgrep -qx iTerm2; then
    warn "iTerm2 is running, so its default profile can't be set safely. Quit it and rerun: ./bootstrap.sh --only iterm2"
  else
    run defaults write com.googlecode.iterm2 "Default Bookmark Guid" -string "$ITERM_PROFILE_GUID"
  fi
}

# ---------------------------------------------------------------------------
# Step: AI coding agents (Claude Code and Codex come from the core Brewfile)
# ---------------------------------------------------------------------------
step_ai() {
  module_enabled ai || return 0
  step "AI agents (Claude Code, Codex)"
  local cfg="${SCRIPT_DIR}/config" d
  for d in "${HOME}/.claude" "${HOME}/.codex"; do
    [[ -d "$d" ]] || run mkdir -m 700 "$d"
  done
  # One instructions file for both agents; a file you already wrote is kept.
  seed_link "${cfg}/agents/AGENTS.md" "${HOME}/.claude/CLAUDE.md"
  seed_link "${cfg}/agents/AGENTS.md" "${HOME}/.codex/AGENTS.md"
  # Codex writes to config.toml itself (project trust, notices): copy once, never link.
  seed_copy "${cfg}/codex/config.toml" "${HOME}/.codex/config.toml"
  # Plugins enabled on claude.ai (Cowork's engineering, productivity, data, ...)
  # otherwise sync into every Claude Code session, ~27 MCP servers with them.
  # Plugins you install with /plugin are unaffected.
  claude_setting_default syncClaudeAiPlugins false
}

# claude_setting_default KEY JSON-VALUE: add KEY to ~/.claude/settings.json only
# if it's missing. The file is otherwise yours: Claude Code (/config, /model) and
# iTerm2's Claude Code integration write to it, and a value already set is kept.
claude_setting_default() {
  local key="$1" value="$2" file="${HOME}/.claude/settings.json" tmp
  if [[ -f "$file" ]] && jq -e --arg k "$key" 'has($k)' "$file" >/dev/null 2>&1; then
    log "ok      ${file} (${key}: $(jq -c --arg k "$key" '.[$k]' "$file"))"
    return 0
  fi
  if (( DRY_RUN )); then
    log "[dry-run] would set ${key}: ${value} in ${file}"
    return 0
  fi
  command -v jq >/dev/null || die "jq not found; did the bundle step run?"
  tmp="$(mktemp "${file}.XXXXXX")"  # 0600, like the file Claude Code writes
  if [[ -f "$file" ]]; then
    jq --arg k "$key" --argjson v "$value" '.[$k] = $v' "$file" >"$tmp" \
      || { rm -f "$tmp"; die "${file} is not a valid JSON object; fix it and rerun."; }
  else
    jq -n --arg k "$key" --argjson v "$value" '{($k): $v}' >"$tmp"
  fi
  mv "$tmp" "$file"
  log "Set ${key}: ${value} in ${file}"
}

# ---------------------------------------------------------------------------
# Step: maintenance component (weekly update check, user LaunchAgent)
# ---------------------------------------------------------------------------
render_check_agent() {
  cat <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>${CHECK_AGENT_LABEL}</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/bash</string>
    <string>${SCRIPT_DIR}/scripts/check-updates.sh</string>
    <string>--notify</string>
  </array>
  <key>StartCalendarInterval</key>
  <dict>
    <key>Weekday</key>
    <integer>1</integer>
    <key>Hour</key>
    <integer>10</integer>
    <key>Minute</key>
    <integer>0</integer>
  </dict>
  <key>StandardOutPath</key>
  <string>${STATE_DIR}/check.log</string>
  <key>StandardErrorPath</key>
  <string>${STATE_DIR}/check.log</string>
  <key>ProcessType</key>
  <string>Background</string>
  <key>LowPriorityIO</key>
  <true/>
</dict>
</plist>
EOF
}

step_maintenance() {
  local plist="${HOME}/Library/LaunchAgents/${CHECK_AGENT_LABEL}.plist"
  local domain
  domain="gui/$(id -u)"
  if ! module_enabled maintenance; then
    [[ -f "$plist" ]] || return 0
    step "Maintenance check (component unselected: removing)"
    run launchctl bootout "${domain}/${CHECK_AGENT_LABEL}" 2>/dev/null || true
    run rm -f "$plist"
    return 0
  fi
  step "Maintenance check (component: maintenance)"
  local tmp
  tmp="$(mktemp)"
  render_check_agent >"$tmp"
  plutil -lint -s "$tmp" || { rm -f "$tmp"; die "Generated LaunchAgent plist is invalid (path with XML characters?)"; }
  if [[ -f "$plist" ]] && cmp -s "$tmp" "$plist" \
      && launchctl print "${domain}/${CHECK_AGENT_LABEL}" >/dev/null 2>&1; then
    rm -f "$tmp"
    log "ok      ${plist} (loaded; runs Mondays 10:00)"
    return 0
  fi
  if (( DRY_RUN )); then
    rm -f "$tmp"
    log "[dry-run] would install and load ${plist}"
    return 0
  fi
  mkdir -p "${plist%/*}"
  chmod 644 "$tmp"
  mv "$tmp" "$plist"
  launchctl bootout "${domain}/${CHECK_AGENT_LABEL}" 2>/dev/null || true
  run launchctl bootstrap "$domain" "$plist" \
    || warn "Could not load ${plist} (no GUI session?); it loads at next login."
}

# ---------------------------------------------------------------------------
# Step: macos-defaults component (user scope only)
# ---------------------------------------------------------------------------
step_macos_defaults() {
  module_enabled macos-defaults || return 0
  step "macOS user preferences (component: macos-defaults)"
  if (( DRY_RUN )); then
    log "[dry-run] would run scripts/macos-defaults.sh"
  else
    bash "${SCRIPT_DIR}/scripts/macos-defaults.sh"
  fi
}

# ---------------------------------------------------------------------------
# Step: cleanup (--upgrade only)
# ---------------------------------------------------------------------------
step_cleanup() {
  (( UPGRADE )) || return 0
  step "Cleanup"
  run brew cleanup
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
    warn "Some checks failed (marked ✘ above). Rerun \`dot verify\` after the manual steps."
  fi
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
next_steps() {
  local n=0
  todo() { local IFS=' '; n=$(( n + 1 )); printf '  %d. %s\n' "$n" "$*"; }
  printf 'Next (interactive, never scripted):\n'
  if module_enabled iterm2; then
    todo 'Open iTerm2 (profile "Dotfiles"); click Open, then Allow local network access'
  fi
  [[ -n "$(git_email)" ]] || todo 'Edit ~/.config/git/local (name, email), then: ./bootstrap.sh --only ssh'
  todo 'gh auth login   (pick SSH and upload ~/.ssh/id_ed25519.pub as an auth key)'
  todo 'gh auth refresh -s admin:ssh_signing_key && gh ssh-key add ~/.ssh/id_ed25519.pub --type signing'
  if module_enabled aws; then
    todo 'aws configure sso  ->  granted sso populate --sso-start-url <url> --sso-region <region>'
  fi
  if module_enabled gcp; then todo 'gcloud init && gcloud auth application-default login'; fi
  if module_enabled azure; then todo 'az login'; fi
  if module_enabled ai; then todo 'claude, then codex   (each signs in on first run)'; fi
  todo 'dot verify'
  printf 'Change components any time: dot select\n'
  printf 'Stay current with: dot update%s\n' "$(module_enabled maintenance && echo '   (checked weekly, with a notification)')"
  printf 'Backups of replaced files (if any): %s\n' "$BACKUP_DIR"
}

main() {
  parse_args "$@"
  resolve_modules
  if (( SHOW_HELP )); then usage; return 0; fi
  if (( PRINT_COMPONENTS )); then
    local i
    for i in "${!C_NAME[@]}"; do printf '%s\t%s\t%s\n' "${C_NAME[$i]}" "${C_TIER[$i]}" "${C_LIC[$i]}"; done
    return 0
  fi
  if (( PRINT_MODULES )); then
    local m
    for m in "${ENABLED_MODULES[@]+"${ENABLED_MODULES[@]}"}"; do printf '%s\n' "$m"; done
    return 0
  fi
  if [[ -z "${BOOTSTRAP_LOCKED:-}" ]]; then run_locked "$@"; fi

  # The checklist: on request, or on a first interactive run (no saved choices).
  # Before the log redirect, so the screen drawing stays out of the log.
  local interactive=0
  if [[ -t 0 && -t 1 ]] && (( ! ASSUME_YES )); then interactive=1; fi
  if (( SELECT && ! interactive )); then die "--select needs an interactive terminal (and no --yes)."; fi
  if (( SELECT )) || { (( interactive && ! DRY_RUN )) && [[ -z "$ONLY_STEP" && ! -f "$MODULES_FILE" ]]; }; then
    pick_components || { printf 'Cancelled; nothing changed.\n'; return 0; }
  fi

  exec > >(tee -a "$LOG_FILE") 2>&1
  log "Log file: ${LOG_FILE}"
  (( DRY_RUN )) && warn "DRY RUN: no changes will be made."
  (( UPGRADE )) && log "Upgrade mode: Brewfile packages and mise runtimes will be upgraded."
  log "Profile: ${PROFILE}. Components: $(IFS=' '; echo "${ENABLED_MODULES[*]}")"
  save_modules

  local steps=("${STEPS[@]}")
  if [[ -n "$ONLY_STEP" ]]; then
    steps=(preflight)
    [[ "$ONLY_STEP" == "preflight" ]] || steps+=("${ONLY_STEP//-/_}")
  fi
  local s
  for s in "${steps[@]}"; do
    declare -F "step_${s}" >/dev/null || die "Unknown step: ${s}"
    if [[ ",${SKIP_STEPS//-/_}," == *",${s},"* ]]; then
      log "Skipping step ${s} (--skip)"
      continue
    fi
    CURRENT_STEP="$s"
    "step_${s}"
  done

  step "Done"
  if [[ -z "$ONLY_STEP" ]] && (( ! UPGRADE )); then
    next_steps
  fi
}

main "$@"
