# Completion system. compinit is the slowest part of zsh startup; cache the
# dump and only rebuild it once a day.
fpath=(/opt/homebrew/share/zsh/site-functions $fpath)
autoload -Uz compinit bashcompinit
_zcd="${XDG_CACHE_HOME:-$HOME/.cache}/zsh/zcompdump-${ZSH_VERSION}"
[[ -d "${_zcd:h}" ]] || mkdir -p "${_zcd:h}"
if [[ -n "${_zcd}"(#qN.mh-24) ]]; then
  compinit -C -d "$_zcd"
else
  compinit -d "$_zcd"
fi
bashcompinit
unset _zcd

zstyle ":completion:*" menu select
zstyle ":completion:*" matcher-list "m:{a-zA-Z}={A-Za-z}"
zstyle ":completion:*" use-cache on
zstyle ":completion:*" cache-path "${XDG_CACHE_HOME:-$HOME/.cache}/zsh/compcache"

# Lazy-load heavy completions on first use instead of at startup.
_lazy_completion() {
  local cmd="$1"; shift
  eval "${cmd}() { unfunction ${cmd}; source <(command ${cmd} completion zsh); ${cmd} \"\$@\"; }"
}
for _c in kubectl helm eksctl kind argocd stern; do
  (( $+commands[$_c] )) && _lazy_completion "$_c"
done
unset _c
