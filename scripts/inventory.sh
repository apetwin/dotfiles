#!/usr/bin/env bash
# inventory.sh — every tool this repo installs, with its current upstream
# version and its licence. Read-only.
#   default   print a table: component, licence class, kind, name, version, licence
#   --check   licence gate: every tool in an "open" component (see COMPONENTS in
#             bootstrap.sh) must have a licence listed in licenses/allowed.txt
#   --remote  with --check: also ask GitHub whether a reviewed project changed
#             its licence (licenses/reviewed.tsv). Needs gh and network.
#   --profile full|light   full: all components (default). light: the open ones,
#             which is what the light package can install.
#   --tsv     tab-separated output, for the release manifest
# Versions are upstream's latest (Homebrew metadata, `mise latest`), not what is
# installed here. Run `brew update` first for current answers. Dependencies that
# Homebrew pulls in are not listed.
# Usage: scripts/inventory.sh [--profile full|light] [--check [--remote]] [--tsv]
set -Eeuo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

PROFILE=full; CHECK=0; REMOTE=0; TSV=0
while (( $# )); do
  case "$1" in
    --profile) PROFILE="${2:?--profile needs full or light}"; shift ;;
    --check)   CHECK=1 ;;
    --remote)  REMOTE=1 ;;
    --tsv)     TSV=1 ;;
    *) echo "Usage: scripts/inventory.sh [--profile full|light] [--check [--remote]] [--tsv]" >&2; exit 2 ;;
  esac
  shift
done
[[ "$PROFILE" == full || "$PROFILE" == light ]] || { echo "Unknown profile: $PROFILE" >&2; exit 2; }
if [[ -x /opt/homebrew/bin/brew ]]; then eval "$(/opt/homebrew/bin/brew shellenv)"; fi
export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ANALYTICS=1 HOMEBREW_NO_ENV_HINTS=1

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
readonly TAB=$'\t'
reviewed() { grep -v '^#' licenses/reviewed.tsv || true; }

# 1. Entries: component, class, kind, name, version spec (mise only).
: >"$TMP/entries"
while IFS="$TAB" read -r comp _tier class; do
  if [[ "$PROFILE" == light && "$class" != open ]]; then continue; fi
  bf="brewfiles/${comp}.Brewfile"; [[ "$comp" == core ]] && bf=Brewfile
  if [[ -f "$bf" ]]; then
    sed -nE 's/^(brew|cask) "([^"]+)".*/\1 \2/p' "$bf" | while read -r kind name; do
      printf '%s\t%s\t%s\t%s\t-\n' "$comp" "$class" "$kind" "$name"
    done >>"$TMP/entries"
  fi
  if [[ -f "config/mise/conf.d/${comp}.toml" ]]; then
    sed -nE 's/^([a-z0-9_-]+) *= *"([^"]+)".*/\1 \2/p' "config/mise/conf.d/${comp}.toml" | while read -r name spec; do
      printf '%s\t%s\tmise\t%s\t%s\n' "$comp" "$class" "$name" "$spec"
    done >>"$TMP/entries"
  fi
done < <(./bootstrap.sh --print-components)

# 2. Homebrew metadata: kind, name, version, licence. Plain names are looked up
# in the official repos, as a fresh Mac resolves them. A batch fails as a whole
# when one name is unknown, so fall back to one call per entry.
: >"$TMP/brew"
brew_meta() {  # kind, names...
  local kind="$1" flag filter n q; shift
  local -a queries=()
  if [[ "$kind" == brew ]]; then
    flag=--formula
    filter='.formulae[] | [.name, .full_name, (.versions.stable // "unknown"), (.license // "unknown")] | @tsv'
  else
    flag=--cask
    filter='.casks[] | [.token, .full_token, (.version // "unknown"), "unknown"] | @tsv'
  fi
  for n in "$@"; do
    q="$n"
    if [[ "$n" != */* ]]; then q="homebrew/$([[ "$kind" == brew ]] && echo core || echo cask)/${n}"; fi
    queries+=("$q")
  done
  if ! brew info --json=v2 "$flag" "${queries[@]}" 2>/dev/null | jq -r "$filter" >"$TMP/batch"; then
    : >"$TMP/batch"
    for q in "${queries[@]}"; do
      brew info --json=v2 "$flag" "$q" 2>/dev/null | jq -r "$filter" >>"$TMP/batch" || true
    done
  fi
  # Two rows per entry, keyed by short and by full name: Brewfiles use either.
  awk -F'\t' -v k="$kind" 'BEGIN { OFS = FS } { print k, $1, $3, $4; if ($2 != $1) print k, $2, $3, $4 }' "$TMP/batch" >>"$TMP/brew"
}
if command -v brew >/dev/null; then
  for kind in brew cask; do
    names=()
    while IFS= read -r n; do names+=("$n"); done < <(awk -F'\t' -v k="$kind" '$3 == k { print $4 }' "$TMP/entries" | sort -u)
    if (( ${#names[@]} )); then brew_meta "$kind" "${names[@]}"; fi
  done
else
  echo "inventory: brew not found; Homebrew versions and licences will be unknown" >&2
fi

# 3. One row per entry. Homebrew's licence wins for formulae; the reviewed file
# covers what Homebrew cannot tell (casks, mise runtimes, non-SPDX licences).
: >"$TMP/rows"
unknown=0
while IFS="$TAB" read -r comp class kind name spec; do
  version=unknown; license=unknown
  if [[ "$kind" == mise ]]; then
    if (( ! CHECK )) && command -v mise >/dev/null; then
      query="$name"; [[ "$spec" == latest ]] || query="${name}@${spec}"
      version="$(mise latest "$query" 2>/dev/null | head -1 || true)"; version="${version:-unknown}"
    elif (( CHECK )); then
      version="$spec"
    fi
  else
    meta="$(awk -F'\t' -v k="$kind" -v n="$name" '$1 == k && $2 == n { print $3 "\t" $4; exit }' "$TMP/brew")"
    if [[ -n "$meta" ]]; then version="${meta%%"$TAB"*}"; license="${meta#*"$TAB"}"; fi
  fi
  if [[ "$license" == unknown || "$license" == LicenseRef-Homebrew-* ]]; then
    r="$(reviewed | awk -F'\t' -v k="$kind" -v n="$name" '$1 == k && $2 == n { print $3; exit }')"
    license="${r:-UNREVIEWED}"
  fi
  if [[ "$version" == unknown ]]; then unknown=$((unknown + 1)); fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$comp" "$class" "$kind" "$name" "$version" "$license" >>"$TMP/rows"
done <"$TMP/entries"

if (( ! CHECK )); then
  if (( TSV )); then
    cat "$TMP/rows"
  else
    { printf 'COMPONENT\tCLASS\tKIND\tNAME\tVERSION\tLICENCE\n'; cat "$TMP/rows"; } | column -t -s "$TAB"
  fi
  if (( unknown )); then
    echo "inventory: ${unknown} version(s) unknown (missing tap, mise, or network)" >&2
    exit 1
  fi
  exit 0
fi

# 4. The gate. An expression passes when every licence in it is allowed, or,
# for a plain "A OR B" choice, when one is. "WITH <exception>" is ignored.
problems=0
problem() { printf '  \033[31m✘\033[0m %s\n' "$*"; problems=$((problems + 1)); }
okay()    { printf '  \033[32m✔\033[0m %s\n' "$*"; }
allowed() {
  awk -v expr="$1" '
    FNR == NR { sub(/#.*/, ""); gsub(/[ \t]/, ""); if ($0 != "") ok[$0] = 1; next }
    END {
      any = (expr ~ / OR / && expr !~ / AND /)
      gsub(/[()]/, " ", expr); gsub(/ WITH [^ ]+/, "", expr)
      n = split(expr, t, / +/); good = 0; bad = 0
      for (i = 1; i <= n; i++) {
        if (t[i] == "" || t[i] == "AND" || t[i] == "OR") continue
        if (t[i] in ok) good++; else bad++
      }
      exit !((any && good > 0) || (!any && good > 0 && bad == 0))
    }' licenses/allowed.txt /dev/null
}

printf 'Licence gate (%s profile; allowed: licenses/allowed.txt)\n' "$PROFILE"
while IFS="$TAB" read -r comp class kind name _version license; do
  if [[ "$class" != open ]]; then
    printf '  – %-14s %s %s: %s (restricted component, not gated)\n' "$comp" "$kind" "$name" "$license"
  elif [[ "$license" == UNREVIEWED ]]; then
    problem "${comp}: ${kind} ${name}: no licence on record; add it to licenses/reviewed.tsv"
  elif allowed "$license"; then
    okay "$(printf '%-14s %s %s: %s' "$comp" "$kind" "$name" "$license")"
  else
    problem "${comp}: ${kind} ${name}: ${license} is not in licenses/allowed.txt; move it to a restricted component"
  fi
done <"$TMP/rows"

if (( REMOTE )); then
  printf 'Licences GitHub detects for reviewed projects\n'
  while IFS="$TAB" read -r kind name license repo expected _note; do
    if [[ "$repo" == "-" || -z "$repo" ]]; then continue; fi
    if ! got="$(gh api "repos/${repo}/license" --jq '.license.spdx_id' 2>/dev/null)"; then
      problem "${kind} ${name}: could not read the licence of github.com/${repo}"
    elif [[ "$got" == "$expected" ]]; then
      okay "${kind} ${name}: ${repo} is still ${got} (recorded: ${license})"
    else
      problem "${kind} ${name}: ${repo} is now ${got}, was ${expected}; review it and update licenses/reviewed.tsv"
    fi
  done < <(reviewed)
fi

printf '\n%d problem(s)\n' "$problems"
(( problems == 0 ))
