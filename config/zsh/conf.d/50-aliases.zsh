# Aliases. ripgrep is NOT aliased as grep (scripts and muscle memory both break).
# Replacements for core commands are guarded so a missing tool never breaks ls/cat.
if (( $+commands[eza] )); then
  alias ls="eza --group-directories-first"
  alias ll="eza -l --git --group-directories-first"
  alias la="eza -la --git --group-directories-first"
  alias lt="eza --tree --level=2"
fi
(( $+commands[bat] )) && alias cat="bat --paging=never"
alias rg="rg --smart-case"
# tf is Terraform where it is installed, OpenTofu otherwise (the light profile).
function tf { if (( $+commands[terraform] )); then terraform "$@"; else tofu "$@"; fi }
alias tg="terragrunt"
alias tofu-plan="tofu plan -out=tfplan"
alias dc="docker compose"
alias gs="git status -sb"
alias gpf="git push --force-with-lease"
alias reload="exec zsh"
alias brewup="brew update && brew upgrade && brew cleanup"
