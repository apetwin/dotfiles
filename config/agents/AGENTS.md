# Global instructions for coding agents

Shared by Claude Code (`~/.claude/CLAUDE.md`) and Codex (`~/.codex/AGENTS.md`);
both are symlinks to `config/agents/AGENTS.md` in the dotfiles repo. A project's
own `AGENTS.md` / `CLAUDE.md` is more specific and wins.

## This machine

- macOS on Apple Silicon. Packages come from Homebrew (`/opt/homebrew`).
- Language runtimes and Terraform/OpenTofu/Terragrunt come from mise. Pin
  versions per repo with `mise use <tool>@<version>`. Don't install runtimes
  with brew, pyenv, nvm or tfenv.
- Python: use `uv` (`uv run`, `uv add`, `uvx`). Never `pip install` into a
  global interpreter.
- Containers: the Docker CLI talks to Colima. If the daemon is unreachable, run
  `colima start`. There is no Docker Desktop.
- Installed and preferred: `rg`, `fd`, `jq`, `yq`, `gh`, `shellcheck`,
  `tflint`, `trivy`, `kubeconform` (when the k8s-local module is on).

## Production safety

Cloud and cluster credentials on this machine can reach real environments.

- Before any command that changes remote state, state the target and ask
  first. The target is the AWS profile and region, the kube context and
  namespace, the gcloud project, the Azure subscription, or the Terraform
  workspace. Commands that change remote state include
  `terraform|tofu apply|destroy|import|state rm`,
  `kubectl apply|delete|edit|scale|drain|rollout restart`,
  `helm install|upgrade|rollback|uninstall`, mutating `aws`/`gcloud`/`az`
  calls, and `git push --force-with-lease`.
- Prefer read-only checks: `terraform plan`, `kubectl get|describe|diff`,
  `kubectl apply --dry-run=server`, `helm template`.
- Credentials are short-lived SSO sessions (granted `assume`, `gcloud auth`,
  `az login`). Never create static access keys or tokens. Never write secrets
  to files and never print them in output.
- Never edit Terraform state by hand. Never commit `*.tfstate`, plan files,
  `.env` files or kubeconfigs.

## Git

- Commits are SSH-signed. Don't pass `--no-gpg-sign` or `--no-verify`.
- Don't rewrite pushed history unless asked; when asked, use
  `--force-with-lease`, never `--force`.
