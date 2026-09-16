#!/usr/bin/env bash
# verify.sh — post-install checks. Read-only; safe to run any time.
# Usage: scripts/verify.sh [enabled-module ...]
set -Eeuo pipefail

pass=0; fail=0
ok()   { printf '  \033[32m✔\033[0m %-28s %s\n' "$1" "${2:-}"; pass=$((pass+1)); }
bad()  { printf '  \033[31m✘\033[0m %-28s %s\n' "$1" "${2:-missing}"; fail=$((fail+1)); }
skip() { printf '  \033[2m–\033[0m %-28s %s\n' "$1" "${2:-skipped}"; }

# check <name> [version-command...]
check() {
  local name="$1"; shift
  if command -v "$name" >/dev/null 2>&1; then
    local v=""
    if (( $# )); then v="$("$@" 2>/dev/null | head -1 || true)"; fi
    ok "$name" "$v"
  else
    bad "$name"
  fi
}

printf '\nCore\n'
if [[ "$(uname -m)" == "arm64" ]]; then ok "arch" "arm64"; else bad "arch" "$(uname -m)"; fi
check brew brew --version
check git git --version
check gh gh --version
check starship starship --version
check mise mise --version
check uv uv --version

printf '\nCloud\n'
check aws aws --version
check session-manager-plugin session-manager-plugin --version
check gcloud gcloud --version
check az az version --query '"azure-cli"' -o tsv
check granted granted --version
if command -v assume >/dev/null; then ok "assume"; else bad "assume" "granted install incomplete"; fi

printf '\nContainers\n'
check colima colima version
check docker docker --version
if colima status >/dev/null 2>&1; then ok "colima status" "running"; else bad "colima status" "not running"; fi
if docker info >/dev/null 2>&1; then ok "docker daemon" "reachable"; else bad "docker daemon" "unreachable"; fi

printf '\nKubernetes\n'
for t in kubectl helm k9s kubectx kustomize stern argocd; do check "$t"; done

printf '\nIaC (mise-managed)\n'
for t in terraform tofu terragrunt; do
  if mise which "$t" >/dev/null 2>&1; then ok "$t" "$("$t" version 2>/dev/null | head -1)"; else bad "$t" "run: mise install"; fi
done
check tflint tflint --version
check terraform-docs terraform-docs --version
check trivy trivy --version

printf '\nLanguages (mise-managed)\n'
for t in python node go; do
  if mise which "$t" >/dev/null 2>&1; then ok "$t" "$("$t" --version 2>&1 | head -1)"; else bad "$t" "run: mise install"; fi
done

printf '\nShell & dotfiles\n'
for f in .zshenv .zprofile .zshrc .config/starship.toml .config/git/config .config/mise/config.toml .ssh/config; do
  if [[ -L "$HOME/$f" ]]; then ok "$f" "symlink"; else bad "$f" "not a symlink"; fi
done
if [[ -f "$HOME/.config/git/local" ]]; then ok "git identity file"; else bad "git identity file" "missing: $HOME/.config/git/local"; fi
if grep -q "you@example.com" "$HOME/.config/git/local" 2>/dev/null; then bad "git identity" "still the template"; fi
if [[ -f "$HOME/.ssh/id_ed25519" ]]; then ok "ssh key"; else bad "ssh key" "missing: $HOME/.ssh/id_ed25519"; fi
if [[ -f "$HOME/.config/git/allowed_signers" ]]; then ok "allowed_signers"; else bad "allowed_signers"; fi

printf '\nAI\n'
check claude claude --version

printf '\nSecurity posture\n'
if [[ -f "$HOME/.aws/credentials" ]]; then bad "aws credentials file" "static keys present; prefer SSO"; else ok "aws credentials file" "absent (SSO only)"; fi
check gitleaks gitleaks version

for MODULE in "$@"; do
  printf '\nModule: %s\n' "$MODULE"
  case "$MODULE" in
    eks)        check eksctl eksctl version ;;
    k8s-local)  check kind; check kubectl-krew; check kubeconform ;;
    java)       check java java -version ;;
    ai-extra)   check codex; check opencode; check ollama ;;
    db-gui)     check pgcli ;;
    net-deep)   check tailscale; if [[ -d /Applications/Wireshark.app ]]; then ok "Wireshark"; else bad "Wireshark"; fi ;;
    macos-defaults) skip "macos-defaults" "nothing to verify" ;;
    *)          skip "$MODULE" "unknown module" ;;
  esac
done

printf '\n%d passed, %d failed\n' "$pass" "$fail"
(( fail == 0 ))
