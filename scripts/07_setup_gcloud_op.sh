#!/usr/bin/env bash

set -euo pipefail

if [[ "$(uname -s)" != Darwin* ]]; then
  echo "Skipping gcloud-op setup: 1Password desktop integration is only set up on macOS."
  exit 0
fi

if [[ -n "${CI:-}" ]]; then
  echo "Skipping gcloud-op setup on CI."
  exit 0
fi

export PATH="${HOME}/.local/share/mise/shims:${PATH}"

# Build gcloud-op, which reads the gcloud credentials from 1Password (Touch ID) only while gcloud runs.
# Desktop app integration of the 1Password SDK needs cgo. go is installed by mise.
# go build leaves an existing file whose build ID matches, even if its content was changed, so remove it first.
rm -f "${HOME}/.local/share/gcloud-op/gcloud-op"
CGO_ENABLED=1 go -C "${HOME}/.config/gcloud-wrapper/gcloud-op" build -trimpath -buildvcs=false \
  -o "${HOME}/.local/share/gcloud-op/gcloud-op" .
echo "gcloud-op is built."

# The SDK takes an account name or UUID, not a sign-in address, so look up the personal account's UUID.
account="${GCLOUD_OP_SIGN_IN_ADDRESS:-my.1password.com}"
if command -v op &> /dev/null; then
  uuid=$(op account list --format json | jq -r --arg url "${account}" '.[] | select(.url == $url) | .account_uuid')
  if [[ -n "${uuid}" ]]; then
    mkdir -p "${HOME}/.config/gcloud-op"
    printf '%s\n' "${uuid}" > "${HOME}/.config/gcloud-op/account"
    echo "gcloud-op uses the 1Password account ${account}."
  else
    echo "Warning: 1Password account ${account} is not signed in; gcloud-op needs GCLOUD_OP_ACCOUNT."
  fi
fi
