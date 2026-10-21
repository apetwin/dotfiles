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

# HashiCorp tools (terraform, packer, ...) skip the version-check call home.
export CHECKPOINT_DISABLE=1

# Keg-only formulae that need PATH (newer curl/openssl than macOS ships, psql)
for _k in curl openssl@3 libpq; do
  [[ -d /opt/homebrew/opt/$_k/bin ]] && path=(/opt/homebrew/opt/$_k/bin $path)
done
unset _k

# History
HISTFILE="${XDG_STATE_HOME:-$HOME/.local/state}/zsh/history"
[[ -d "${HISTFILE:h}" ]] || mkdir -p "${HISTFILE:h}"
HISTSIZE=100000
SAVEHIST=100000
setopt EXTENDED_HISTORY HIST_IGNORE_ALL_DUPS HIST_IGNORE_SPACE HIST_REDUCE_BLANKS
setopt INC_APPEND_HISTORY SHARE_HISTORY
setopt AUTO_CD INTERACTIVE_COMMENTS NO_BEEP
