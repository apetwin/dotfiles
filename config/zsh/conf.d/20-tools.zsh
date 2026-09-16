# Tool integrations. Each is guarded so a missing tool never breaks startup.
(( $+commands[mise] ))     && eval "$(mise activate zsh)"
(( $+commands[direnv] ))   && eval "$(direnv hook zsh)"
(( $+commands[zoxide] ))   && eval "$(zoxide init zsh)"
(( $+commands[fzf] ))      && source <(fzf --zsh)
(( $+commands[starship] )) && eval "$(starship init zsh)"

export FZF_DEFAULT_COMMAND="fd --type f --hidden --strip-cwd-prefix --exclude .git"
export FZF_CTRL_T_COMMAND="$FZF_DEFAULT_COMMAND"
export FZF_ALT_C_COMMAND="fd --type d --hidden --strip-cwd-prefix --exclude .git"
export BAT_THEME="ansi"
