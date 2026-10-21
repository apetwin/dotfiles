#!/usr/bin/env bash
# check-brewfiles.sh — fail when a Brewfile entry no longer resolves upstream:
# removed, renamed, aliased, deprecated or disabled formulae and casks, formulae
# moved to casks, and third-party tap entries without `trusted: true` (Homebrew 7
# installs those but leaves them out of `brew outdated`/`brew upgrade`).
# CI runs it weekly, so drift shows up before a fresh-machine bootstrap hits it.
# Usage: scripts/check-brewfiles.sh [--taps]
#   --taps  trust and tap third-party taps first so their entries are checked too.
#           Changes local Homebrew state: meant for CI runners.
set -Eeuo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

TAPS=0
if [[ "${1:-}" == "--taps" ]]; then TAPS=1; fi
export HOMEBREW_NO_ANALYTICS=1 HOMEBREW_NO_ENV_HINTS=1

problems=0
problem() { printf '  \033[31m✘\033[0m %s\n' "$*"; problems=$((problems + 1)); }
okay()    { printf '  \033[32m✔\033[0m %s\n' "$*"; }

# jq filters: print "ok" or the reason the entry needs attention.
# shellcheck disable=SC2016  # $n etc. are jq variables, not shell
readonly FORMULA_VERDICT='.formulae[0] |
  if .disabled then "disabled: \(.disable_reason // "no reason given")"
  elif .deprecated then "deprecated: \(.deprecation_reason // "no reason given")"
  elif (.name != $n and .full_name != $n) then "is an alias or old name; use \"\(.full_name)\""
  else "ok" end'
# shellcheck disable=SC2016
readonly CASK_VERDICT='.casks[0] |
  if .disabled then "disabled: \(.disable_reason // "no reason given")"
  elif .deprecated then "deprecated: \(.deprecation_reason // "no reason given")"
  elif (.token != $n and .full_token != $n) then "was renamed; use \"\(.full_token)\""
  else "ok" end'

for f in Brewfile brewfiles/*.Brewfile; do
  printf '%s\n' "$f"

  # Third-party entries (user/tap/name) must carry `trusted: true`.
  while IFS= read -r line; do
    problem "needs trusted: true -> ${line}"
  done < <(grep -E '^(brew|cask) "[^"/]+/[^"/]+/[^"]+"' "$f" | grep -v 'trusted: true' || true)

  if (( TAPS )); then
    while IFS= read -r tap; do
      brew trust --tap "$tap" >/dev/null
      brew tap --quiet "$tap"
    done < <(sed -nE 's/^tap "([^"]+)".*/\1/p' "$f")
  fi

  while read -r kind name; do
    if [[ "$name" == */*/* ]] && (( ! TAPS )); then
      printf '  – %s %s (third-party tap; checked with --taps)\n' "$kind" "$name"
      continue
    fi
    # Look plain names up in the official repos, as a fresh Mac resolves them;
    # a tap on this machine that shadows a core name must not change the answer.
    query="$name"
    if [[ "$kind" == "brew" ]]; then
      [[ "$name" == */* ]] || query="homebrew/core/${name}"
      if ! json="$(brew info --json=v2 --formula "$query" 2>/dev/null)"; then
        # homebrew-core moves some formulae to casks (tap_migrations.json)
        if brew info --cask "homebrew/cask/${name}" >/dev/null 2>&1; then
          problem "formula ${name}: moved to homebrew-cask; use cask \"${name}\""
        else
          problem "formula ${name}: not found"
        fi
        continue
      fi
      verdict="$(jq -r --arg n "$name" "$FORMULA_VERDICT" <<<"$json")"
    else
      [[ "$name" == */* ]] || query="homebrew/cask/${name}"
      json="$(brew info --json=v2 --cask "$query" 2>/dev/null)" || { problem "cask ${name}: not found"; continue; }
      verdict="$(jq -r --arg n "$name" "$CASK_VERDICT" <<<"$json")"
    fi
    if [[ "$verdict" == "ok" ]]; then okay "${kind} ${name}"; else problem "${kind} ${name}: ${verdict}"; fi
  done < <(sed -nE 's/^(brew|cask) "([^"]+)".*/\1 \2/p' "$f")
done

printf '\n%d problem(s)\n' "$problems"
(( problems == 0 ))
