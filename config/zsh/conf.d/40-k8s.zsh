# Kubernetes
export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/config}"
export KUBE_EDITOR="$EDITOR"
alias k="kubectl"
alias kx="kubectx"
alias kn="kubens"
alias kgp="kubectl get pods"
alias kga="kubectl get all"
# krew plugins (module k8s-local)
[[ -d "$HOME/.krew/bin" ]] && path=("$HOME/.krew/bin" $path)
