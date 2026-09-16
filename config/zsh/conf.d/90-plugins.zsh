# Shell plugins from Homebrew. syntax-highlighting must be sourced last.
_zp="/opt/homebrew/share"
[[ -f "$_zp/zsh-autosuggestions/zsh-autosuggestions.zsh" ]] && source "$_zp/zsh-autosuggestions/zsh-autosuggestions.zsh"
[[ -f "$_zp/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh" ]] && source "$_zp/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"
unset _zp
ZSH_AUTOSUGGEST_STRATEGY=(history completion)
ZSH_AUTOSUGGEST_BUFFER_MAX_SIZE=20
