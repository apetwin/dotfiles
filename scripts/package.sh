#!/usr/bin/env bash
# package.sh — build the release packages: dotfiles-full-<version>.tar.gz and
# dotfiles-light-<version>.tar.gz, plus SHA256SUMS. Each unpacks to one directory
# with a VERSION and a PROFILE file; run ./bootstrap.sh in it.
#   full   everything in the repo.
#   light  the same, without the Brewfiles and mise files of restricted
#          components (see COMPONENTS in bootstrap.sh). Its bootstrap.sh does
#          not offer them, so it cannot install a tool that is not open source.
# Only files git tracks are packaged, with their working-tree content: build
# leftovers and anything else untracked stay out.
# Usage: scripts/package.sh VERSION [OUTDIR]     (OUTDIR default: ./dist)
set -Eeuo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="${1:?Usage: scripts/package.sh VERSION [OUTDIR]}"
OUT="${2:-${REPO}/dist}"
mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
STAGE="$(mktemp -d)"; trap 'rm -rf "$STAGE"' EXIT

cd "$REPO"
restricted="$(./bootstrap.sh --print-components | awk -F'\t' '$3 == "restricted" { print $1 }')"
[[ -n "$restricted" ]] || { echo "package: no restricted components found; is this already a light package?" >&2; exit 1; }

for profile in full light; do
  name="dotfiles-${profile}-${VERSION}"
  dir="${STAGE}/${name}"
  mkdir -p "$dir"
  # Repo plumbing (CI, hooks) is not part of an install.
  git ls-files -z -- . ':!.github' ':!.pre-commit-config.yaml' ':!.gitignore' \
    | while IFS= read -r -d '' f; do if [[ -f "$f" ]]; then printf '%s\0' "$f"; fi; done \
    | tar -cf - --null -T - | tar -xf - -C "$dir"
  printf '%s\n' "$VERSION" >"${dir}/VERSION"
  printf '%s\n' "$profile" >"${dir}/PROFILE"
  if [[ "$profile" == light ]]; then
    for c in $restricted; do
      rm -f "${dir}/brewfiles/${c}.Brewfile" "${dir}/config/mise/conf.d/${c}.toml"
    done
    # The package must not be able to offer a restricted component.
    left="$(HOME="$STAGE" XDG_CONFIG_HOME="${STAGE}/config" "${dir}/bootstrap.sh" --print-components | awk -F'\t' '$3 != "open"')"
    [[ -z "$left" ]] || { echo "package: light package still offers: ${left}" >&2; exit 1; }
  fi
  # COPYFILE_DISABLE: no ._* AppleDouble entries from macOS tar.
  COPYFILE_DISABLE=1 tar -czf "${OUT}/${name}.tar.gz" -C "$STAGE" "$name"
  echo "${OUT}/${name}.tar.gz"
done

(cd "$OUT" && shasum -a 256 "dotfiles-full-${VERSION}.tar.gz" "dotfiles-light-${VERSION}.tar.gz" >SHA256SUMS)
echo "${OUT}/SHA256SUMS"
