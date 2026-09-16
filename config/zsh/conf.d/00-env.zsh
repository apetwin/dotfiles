# Core environment. No secrets here — use direnv + Keychain/SSO for those.
export EDITOR="nvim"
export VISUAL="$EDITOR"
export PAGER="less"
export LESS="-R -F -X"
export LANG="${LANG:-en_US.UTF-8}"

# Homebrew hygiene
export HOMEBREW_NO_ANALYTICS=1
export HOMEBREW_NO_INSECURE_REDIRECT=1
export HOMEBREW_NO_ENV_HINTS=1

# Claude Code is managed by Homebrew; stop the in-app updater writing to ~/.local/bin
export DISABLE_AUTOUPDATER=1

# Keg-only formulae that need PATH
[[ -d /opt/homebrew/opt/libpq/bin ]] && path=(/opt/homebrew/opt/libpq/bin $path)

# History
HISTFILE="${XDG_STATE_HOME:-$HOME/.local/state}/zsh/history"
[[ -d "${HISTFILE:h}" ]] || mkdir -p "${HISTFILE:h}"
HISTSIZE=100000
SAVEHIST=100000
setopt EXTENDED_HISTORY HIST_IGNORE_ALL_DUPS HIST_IGNORE_SPACE HIST_REDUCE_BLANKS
setopt INC_APPEND_HISTORY SHARE_HISTORY
setopt AUTO_CD INTERACTIVE_COMMENTS NO_BEEP
