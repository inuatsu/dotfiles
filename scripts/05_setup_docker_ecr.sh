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

docker_config="${HOME}/.docker/config.json"
mkdir -p "$(dirname "${docker_config}")"
[[ -f "${docker_config}" ]] || echo "{}" > "${docker_config}"

# credHelpers wins over credsStore, so ECR gets short-lived tokens from the AWS credentials of the calling process
# (e.g. aws-sso exec) instead of tokens stored in the keychain. ECR entries are replaced so removed accounts drop out.
tmp="$(mktemp "${docker_config}.XXXXXX")"
jq --args '
  .credHelpers = (
    ((.credHelpers // {}) | with_entries(select((.key | test("\\.dkr\\.ecr\\.[a-z0-9-]+\\.amazonaws\\.com$")) | not)))
    + (reduce $ARGS.positional[] as $r ({}; .[$r] = "ecr-login"))
  )' "${registries[@]}" < "${docker_config}" > "${tmp}"
mv "${tmp}" "${docker_config}"
echo "Set ecr-login as the credential helper for ${#registries[@]} ECR registries in ${docker_config}."
