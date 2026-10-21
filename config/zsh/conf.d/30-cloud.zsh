# Cloud CLIs. Auth is always interactive (aws sso login / gcloud auth / az login);
# nothing here reads or writes credentials.

# AWS
(( $+commands[aws_completer] )) && complete -C aws_completer aws
export AWS_PAGER=""
# granted: `assume` must run in the current shell
(( $+commands[assume] )) && alias assume="source assume"

# GCP (cask installs into the Homebrew share dir)
_gcsdk="/opt/homebrew/share/google-cloud-sdk"
if [[ -d "$_gcsdk" ]]; then
  source "$_gcsdk/path.zsh.inc"
  source "$_gcsdk/completion.zsh.inc"
fi
unset _gcsdk

# Azure: the azure-cli cask ships a native zsh completion (site-functions/_az).
