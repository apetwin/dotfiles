#!/usr/bin/env bash
# check-updates.sh — report pending updates for this repo, Homebrew and mise
# without installing anything. The maintenance LaunchAgent runs it weekly with
# --notify; `dot check` runs it by hand. Apply updates with `dot update`.
# Usage: scripts/check-updates.sh [--notify]
set -Eeuo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NOTIFY=0
if [[ "${1:-}" == "--notify" ]]; then NOTIFY=1; fi

# launchd starts jobs with a minimal PATH.
if [[ -x /opt/homebrew/bin/brew ]]; then eval "$(/opt/homebrew/bin/brew shellenv)"; fi
# Auto-update off: the explicit `brew update` below refreshes metadata once.
export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ANALYTICS=1 HOMEBREW_NO_INSECURE_REDIRECT=1 HOMEBREW_NO_ENV_HINTS=1

pending=()
printf '[%s] dotfiles update check\n' "$(date '+%F %T')"

# 1. This repo
if [[ ! -e "$REPO/.git" ]]; then
  echo "  dotfiles: release package $(cat "$REPO/VERSION" 2>/dev/null || echo '?'); newer ones are on the releases page"
elif git -C "$REPO" fetch --quiet 2>/dev/null; then
  behind="$(git -C "$REPO" rev-list --count 'HEAD..@{upstream}' 2>/dev/null || echo 0)"
  (( behind == 0 )) || pending+=("dotfiles: ${behind} new commit(s)")
else
  echo "  dotfiles: git fetch failed (offline, or no upstream)"
fi

# 2. Homebrew: refresh metadata only; nothing is upgraded.
if command -v brew >/dev/null; then
  brew update --quiet >/dev/null 2>&1 || echo "  Homebrew: brew update failed"
  outdated="$(brew outdated --quiet 2>/dev/null | wc -l | tr -d ' ' || true)"
  (( ${outdated:-0} == 0 )) || pending+=("Homebrew: ${outdated} outdated")

  # Brewfile entries not installed yet, e.g. added by a pull on another machine.
  files=("$REPO/Brewfile")
  while IFS= read -r m; do
    if [[ -f "$REPO/brewfiles/${m}.Brewfile" ]]; then files+=("$REPO/brewfiles/${m}.Brewfile"); fi
  done < <("$REPO/bootstrap.sh" --print-modules)
  unsatisfied=0
  for f in "${files[@]}"; do
    brew bundle check --file="$f" --no-upgrade >/dev/null 2>&1 || unsatisfied=$((unsatisfied + 1))
  done
  (( unsatisfied == 0 )) || pending+=("Brewfile: ${unsatisfied} bundle(s) missing packages")
fi

# 3. mise runtimes (global defaults; per-repo pins are left alone)
if command -v mise >/dev/null; then
  stale="$(mise outdated --json 2>/dev/null | jq 'length' 2>/dev/null || true)"
  (( ${stale:-0} == 0 )) || pending+=("mise: ${stale} runtime(s) outdated")
fi

if (( ${#pending[@]} == 0 )); then
  echo "  everything is up to date"
  exit 0
fi
printf '  %s\n' "${pending[@]}"
echo "  apply with: dot update"
if (( NOTIFY )); then
  summary="$(printf '%s; ' "${pending[@]}")"
  osascript -e "display notification \"${summary%; }\" with title \"dotfiles\" subtitle \"Run: dot update\"" \
    >/dev/null 2>&1 || true
fi
