#!/bin/bash
#
# install.sh — download a release package, check it, unpack it and start bootstrap.
# For a Mac with no git checkout of this repo. Needs only what macOS ships
# (curl, tar, shasum, plutil); gh is used when it is there and signed in.
#
#   curl -fsSL https://github.com/apetwin/dotfiles/releases/latest/download/install.sh | bash
#   curl -fsSL .../install.sh | bash -s -- --profile light
#
# No credential is needed. One is used when it is there, which helps past
# GitHub's limit on anonymous API calls and makes a private fork work:
#   - GH_TOKEN or GITHUB_TOKEN: a token that can read the repo's Contents.
#     It is passed to curl in a config file descriptor, never on a command
#     line, and never printed.
#   - else gh, when it is signed in (gh auth login).
#
# Options (or the environment variable in brackets):
#   --profile full|light   which package [DOTFILES_PROFILE]; default full
#   --version TAG          a release tag, e.g. v2026.12.11.2 [DOTFILES_VERSION]; default latest
#   --dir PATH             where it goes [DOTFILES_DIR]; default ~/dotfiles
#   --no-bootstrap         unpack only; don't run ./bootstrap.sh
#   -- ARGS                everything after -- goes to bootstrap.sh (e.g. -- --dry-run)
#
# The package is checked against the release's SHA256SUMS. That catches a broken
# or swapped download; both files come from the same release, so it is not a signature.
# Runs under macOS /bin/bash 3.2.
set -Eeuo pipefail

REPO="${DOTFILES_REPO:-apetwin/dotfiles}"
PROFILE="${DOTFILES_PROFILE:-full}"
VERSION="${DOTFILES_VERSION:-latest}"
DIR="${DOTFILES_DIR:-${HOME}/dotfiles}"
RUN_BOOTSTRAP=1
BOOTSTRAP_ARGS=()

say() { printf '==> %s\n' "$*"; }
die() { printf 'install: %s\n' "$*" >&2; exit 1; }

while (( $# )); do
  case "$1" in
    --profile) PROFILE="${2:?--profile needs full or light}"; shift ;;
    --version) VERSION="${2:?--version needs a release tag}"; shift ;;
    --dir)     DIR="${2:?--dir needs a path}"; shift ;;
    --no-bootstrap) RUN_BOOTSTRAP=0 ;;
    --) shift; BOOTSTRAP_ARGS=("$@"); break ;;
    -h|--help)
      if [[ -f "${BASH_SOURCE[0]:-}" ]]; then sed -n '3,27p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
      else echo "Options: --profile full|light  --version TAG  --dir PATH  --no-bootstrap  -- BOOTSTRAP_ARGS"; fi
      exit 0 ;;
    *) die "unknown option: $1 (see --help)" ;;
  esac
  shift
done
[[ "$PROFILE" == full || "$PROFILE" == light ]] || die "unknown profile: ${PROFILE} (full or light)"
[[ "$VERSION" == latest || "$VERSION" =~ ^v[0-9]+(\.[0-9]+)*(-[0-9A-Za-z.]+)?$ ]] || die "not a release tag: ${VERSION}"
[[ "$(uname -s)" == Darwin ]] || die "these dotfiles are for macOS."
[[ "$(uname -m)" == arm64 ]] || die "Apple Silicon (arm64) required; found $(uname -m)."

# A git checkout updates itself with `dot update`; never unpack over one.
if [[ -e "${DIR}/.git" ]]; then
  die "${DIR} is a git checkout. Update it with: dot update   (or pick another place with --dir)"
fi
if [[ -e "$DIR" && ! ( -f "${DIR}/VERSION" && -f "${DIR}/bootstrap.sh" ) ]]; then
  die "${DIR} exists and is not a dotfiles package; move it away or use --dir"
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

TOKEN="${GH_TOKEN:-${GITHUB_TOKEN:-}}"
MODE=anonymous
if [[ -n "$TOKEN" ]]; then
  MODE=token
elif command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
  MODE=gh
fi

# api PATH ACCEPT OUTFILE: GET from api.github.com. The token goes to curl
# through a file descriptor, so it never shows up in the process list.
api() {
  local url="https://api.github.com/$1"
  if [[ "$MODE" == token ]]; then
    curl -fsSL --proto '=https' --tlsv1.2 -H "Accept: $2" -o "$3" \
      --config <(printf 'header = "Authorization: Bearer %s"\n' "$TOKEN") "$url"
  else
    curl -fsSL --proto '=https' --tlsv1.2 -H "Accept: $2" -o "$3" "$url"
  fi
}

no_access() {
  die "can't read the releases of ${REPO} ($1). GitHub limits anonymous API calls, and a private fork needs a credential: sign in with 'gh auth login', or set GH_TOKEN to a token that can read it."
}

# 1. Which release, and where its files are.
say "Looking up the ${VERSION} release of ${REPO}"
if [[ "$MODE" == gh ]]; then
  if [[ "$VERSION" == latest ]]; then
    VERSION="$(gh release view -R "$REPO" --json tagName --jq .tagName 2>/dev/null)" || no_access "gh"
  fi
else
  path="repos/${REPO}/releases/latest"
  [[ "$VERSION" == latest ]] || path="repos/${REPO}/releases/tags/${VERSION}"
  api "$path" application/vnd.github+json "${TMP}/release.json" 2>/dev/null \
    || no_access "$([[ "$MODE" == token ]] && echo 'with the token' || echo 'no credential')"
  # plutil reads JSON and ships with macOS; jq may not be there yet.
  VERSION="$(plutil -extract tag_name raw -o - "${TMP}/release.json")"
fi
PACKAGE="dotfiles-${PROFILE}-${VERSION}.tar.gz"

# asset_id NAME: the id of a release asset, from release.json.
asset_id() {
  local i=0 name
  while name="$(plutil -extract "assets.${i}.name" raw -o - "${TMP}/release.json" 2>/dev/null)"; do
    if [[ "$name" == "$1" ]]; then plutil -extract "assets.${i}.id" raw -o - "${TMP}/release.json"; return 0; fi
    i=$(( i + 1 ))
  done
  return 1
}

# 2. Download the package and the checksums.
say "Downloading ${PACKAGE}"
if [[ "$MODE" == gh ]]; then
  gh release download "$VERSION" -R "$REPO" --dir "$TMP" --pattern "$PACKAGE" --pattern SHA256SUMS \
    || die "release ${VERSION} has no ${PACKAGE}"
else
  for f in "$PACKAGE" SHA256SUMS; do
    id="$(asset_id "$f")" || die "release ${VERSION} has no ${f}"
    api "repos/${REPO}/releases/assets/${id}" application/octet-stream "${TMP}/${f}" \
      || die "download of ${f} failed"
  done
fi

# 3. Check it, before anything from it is unpacked or run.
want="$(awk -v f="$PACKAGE" '$2 == f { print $1 }' "${TMP}/SHA256SUMS")"
[[ -n "$want" ]] || die "SHA256SUMS of ${VERSION} does not list ${PACKAGE}"
got="$(shasum -a 256 "${TMP}/${PACKAGE}" | awk '{ print $1 }')"
[[ "$got" == "$want" ]] || die "checksum mismatch for ${PACKAGE}: expected ${want}, got ${got}. Nothing was installed."
say "Checksum OK (${got})"

# 4. Unpack next to the target, then swap it in. Dotfiles are symlinked from
# this directory, so it has to stay at one path across upgrades.
mkdir -p "$(dirname "$DIR")"
STAGE="$(mktemp -d "$(dirname "$DIR")/.dotfiles-install.XXXXXX")"
trap 'rm -rf "$TMP" "$STAGE"' EXIT
tar -xzf "${TMP}/${PACKAGE}" -C "$STAGE"
[[ -x "${STAGE}/dotfiles-${PROFILE}-${VERSION}/bootstrap.sh" ]] || die "${PACKAGE} does not look like a dotfiles package"
if [[ -e "$DIR" ]]; then
  old="${DIR}.$(cat "${DIR}/VERSION").$(date +%Y%m%d-%H%M%S)"
  say "Keeping the previous package ($(cat "${DIR}/VERSION")) as ${old}"
  mv "$DIR" "$old"
fi
mv "${STAGE}/dotfiles-${PROFILE}-${VERSION}" "$DIR"
say "Installed ${VERSION} (${PROFILE}) in ${DIR}"

# 5. Bootstrap. Under `curl | bash` stdin is the script, so give bootstrap the
# terminal: its component checklist and confirmations need one.
if (( ! RUN_BOOTSTRAP )); then
  say "Next: cd ${DIR} && ./bootstrap.sh --dry-run && ./bootstrap.sh"
  exit 0
fi
say "Starting bootstrap"
rm -rf "$TMP" "$STAGE"  # exec replaces this shell, so the EXIT trap won't run
trap - EXIT
cd "$DIR"
if [[ ! -t 0 ]] && { : </dev/tty; } 2>/dev/null; then
  exec ./bootstrap.sh "${BOOTSTRAP_ARGS[@]+"${BOOTSTRAP_ARGS[@]}"}" </dev/tty
fi
exec ./bootstrap.sh "${BOOTSTRAP_ARGS[@]+"${BOOTSTRAP_ARGS[@]}"}"
