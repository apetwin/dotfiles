# ~/.zshrc — interactive shells. Everything lives in ~/.config/zsh/conf.d/*.zsh
# (symlinked from the dotfiles repo); files load in lexical order.
[[ -o interactive ]] || return

# Startup profiling: ZPROF=1 zsh -i -c exit
[[ -n "${ZPROF:-}" ]] && zmodload zsh/zprof

for _f in "${XDG_CONFIG_HOME:-$HOME/.config}"/zsh/conf.d/*.zsh(N); do
  source "$_f"
done
unset _f

# Machine-local overrides, never committed.
[[ -f "$HOME/.zshrc.local" ]] && source "$HOME/.zshrc.local"

[[ -n "${ZPROF:-}" ]] && zprof
