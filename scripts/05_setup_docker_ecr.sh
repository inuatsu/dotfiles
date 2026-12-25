#!/usr/bin/env bash

set -euo pipefail

if [[ "$(uname -s)" != Darwin* ]]; then
  echo "Skipping Docker ECR setup: aws-sso with 1Password is only set up on macOS."
  exit 0
fi

if [[ -n "${CI:-}" ]]; then
  echo "Skipping Docker ECR setup on CI."
  exit 0
fi

export PATH="${HOME}/.local/share/mise/shims:${PATH}"

if ! command -v aws-sso &> /dev/null; then
  echo "Skipping Docker ECR setup: aws-sso is not installed."
  exit 0
fi

# One registry per AWS account in aws-sso, in the account's default region. The account IDs stay out of this public repository.
registries=()
while IFS= read -r registry; do
  registries+=("${registry}")
done < <(
  aws-sso list --csv AccountIdPad DefaultRegion \
    | awk -F, '$1 ~ /^[0-9]{12}$/ { print $1 ".dkr.ecr." ($2 == "" ? "ap-northeast-1" : $2) ".amazonaws.com" }' \
    | sort -u
)
if [[ ${#registries[@]} -eq 0 ]]; then
  echo "Skipping Docker ECR setup: aws-sso lists no accounts. Run \`aws-sso login\` first."
  exit 0
fi

# Without AWS credentials in the environment, ecr-login falls back to the default chain and would silently use a
# long-lived key in ~/.aws/credentials. This wrapper refuses outside aws-sso exec.
helper="${HOME}/.local/bin/docker-credential-ecr-login-sso"
mkdir -p "$(dirname "${helper}")"
cat > "${helper}" <<'EOF'
#!/bin/sh
# Placed by dotfiles scripts/05_setup_docker_ecr.sh. Hands ECR auth to ecr-login only inside aws-sso exec.
# The SDK ignores the environment unless both the key ID and the secret are set, and falls back to ~/.aws/credentials.
if [ -z "${AWS_ACCESS_KEY_ID:-}" ] || [ -z "${AWS_SECRET_ACCESS_KEY:-}" ] || [ -z "${AWS_SESSION_TOKEN:-}" ]; then
  echo "ECR は aws-sso exec --profile <アカウント>:<ロール> -- docker ... の中で使ってください" >&2
  exit 1
fi
# Resolve the global tool from HOME so that a mise.toml or .tool-versions in the caller's directory does not get in the way.
cd "${HOME}" || exit 1
# ecr-login caches tokens in ~/.ecr by default. Stop it here instead of relying on the shell's environment.
export AWS_ECR_DISABLE_CACHE=true
exec mise x amazon-ecr-credential-helper -- docker-credential-ecr-login "$@"
EOF
chmod +x "${helper}"

docker_config="${HOME}/.docker/config.json"
mkdir -p "$(dirname "${docker_config}")"
# jq prints nothing for an empty file and would leave the config empty.
[[ -s "${docker_config}" ]] || echo "{}" > "${docker_config}"

# A credsStore of ecr-login uses ~/.aws/credentials outside aws-sso exec, and one whose helper is gone (Docker Desktop's
# desktop) makes even public pulls fail. Drop those; keep a working one such as osxkeychain for other registries.
store="$(jq -r '.credsStore // empty' "${docker_config}" 2>/dev/null || true)"
drop_store=false
if [[ "${store}" == ecr-login ]] || { [[ -n "${store}" ]] && ! command -v "docker-credential-${store}" &> /dev/null; }; then
  drop_store=true
fi

# credHelpers wins over credsStore, so ECR gets short-lived tokens from the AWS credentials of the calling process
# (aws-sso exec) instead of tokens stored in the keychain. ECR entries are replaced so removed accounts drop out.
tmp="$(mktemp "${docker_config}.XXXXXX")"
if ! jq --argjson drop "${drop_store}" --args '
  .credHelpers = (
    ((.credHelpers // {}) | with_entries(select((.key | test("\\.dkr\\.ecr\\.[a-z0-9-]+\\.amazonaws\\.com$")) | not)))
    + (reduce $ARGS.positional[] as $r ({}; .[$r] = "ecr-login-sso"))
  )
  | if $drop then del(.credsStore) else . end' "${registries[@]}" < "${docker_config}" > "${tmp}" || [[ ! -s "${tmp}" ]]; then
  rm -f "${tmp}"
  echo "Failed to update ${docker_config}: fix its JSON and re-run." >&2
  exit 1
fi
if [[ -L "${docker_config}" ]]; then
  # Write through a symlink (e.g. into a dotfiles checkout) instead of replacing it.
  cat "${tmp}" > "${docker_config}"
  rm -f "${tmp}"
else
  chmod 600 "${tmp}"
  mv "${tmp}" "${docker_config}"
fi
[[ "${drop_store}" == false ]] || echo "Removed credsStore (${store}) from ${docker_config}."
echo "Set ecr-login-sso as the credential helper for ${#registries[@]} ECR registries in ${docker_config}."
