#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
TEMPLATES_DIR="${PROJECT_ROOT}/templates"

# Templates hold `op://` references, so they are rendered with 1Password CLI instead of being symlinked.
# Pairs of "<template path relative to templates/>:<destination>".
templates=(
  "aws-sso/config.yaml.tpl:${HOME}/.config/aws-sso/config.yaml"
  "ghtkn/ghtkn.yaml.tpl:${HOME}/.config/ghtkn/ghtkn.yaml"
  "ghtkn/op-account.tpl:${HOME}/.config/ghtkn/op-account"
)

if [[ "$(uname -s)" != Darwin* ]]; then
  echo "Skipping template rendering: 1Password desktop integration is only set up on macOS."
  exit 0
fi

if [[ -n "${CI:-}" ]]; then
  echo "Skipping template rendering on CI."
  exit 0
fi

# 1Password CLI is installed by mise, whose shims are not on PATH in a fresh install.sh run.
export PATH="${HOME}/.local/share/mise/shims:${PATH}"
if ! command -v op &> /dev/null; then
  echo "Skipping template rendering: 1Password CLI (op) is not installed."
  exit 0
fi

# Fresh machines have no 1Password account to read the references from until the app integration is turned on.
if [[ -z "$(op account list 2> /dev/null)" ]]; then
  echo "Skipping template rendering: no 1Password account is available to op."
  exit 0
fi

umask 077
# The 1Password CLI keeps this terminal authorized for 10 minutes after rendering; end that when the script exits.
trap 'op signout --all > /dev/null 2>&1 || true' EXIT
for entry in "${templates[@]}"; do
  template="${TEMPLATES_DIR}/${entry%%:*}"
  destination="${entry#*:}"
  mkdir -p "$(dirname "${destination}")"
  tmp="$(mktemp "${destination}.XXXXXX")"
  if op inject --in-file "${template}" --out-file "${tmp}" --force > /dev/null; then
    mv "${tmp}" "${destination}"
    echo "Rendered ${destination}"
  else
    rm -f "${tmp}"
    echo "Error: Failed to render ${destination}"
    exit 1
  fi
done
