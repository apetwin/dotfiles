# Completion system. compinit is the slowest part of zsh startup; trust the
# cached dump (-C) and run the full check/rebuild at most once a day.
# Homebrew formulae and casks (kubectl, helm, eksctl, codex, ...) install their
# completions into site-functions, and compinit autoloads them on first Tab.
fpath=(/opt/homebrew/share/zsh/site-functions $fpath)
autoload -Uz compinit bashcompinit
() {
  # (#q...) glob qualifiers need extended_glob; keep it local so `HEAD^` still works.
  setopt local_options extended_glob
  local zcd="${XDG_CACHE_HOME:-$HOME/.cache}/zsh/zcompdump-${ZSH_VERSION}"
  [[ -d "${zcd:h}" ]] || mkdir -p "${zcd:h}"
  if [[ -n ${zcd}(#qN.mh-24) ]]; then
    compinit -C -d "$zcd"
  else
    compinit -d "$zcd"
    touch "$zcd"  # compinit rewrites the dump only when something changed
  fi
}
bashcompinit

zstyle ":completion:*" menu select
zstyle ":completion:*" matcher-list "m:{a-zA-Z}={A-Za-z}"
zstyle ":completion:*" use-cache on
zstyle ":completion:*" cache-path "${XDG_CACHE_HOME:-$HOME/.cache}/zsh/compcache"
