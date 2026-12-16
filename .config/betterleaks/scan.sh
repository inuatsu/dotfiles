#!/usr/bin/env bash
# Scans the places where tools and shells tend to leave credentials behind on this machine.
# Only rule IDs, file locations and a SHA-256 prefix of each value are written out, never the values.

set -euo pipefail

export PATH="${HOME}/.local/share/mise/shims:/usr/bin:/bin:/usr/sbin:/sbin:${PATH}"
config_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
state_dir="${HOME}/.local/state/betterleaks"
summary="${state_dir}/last-scan.txt"
mkdir -p "${state_dir}"
chmod 700 "${state_dir}"

candidates=(
  .zshrc .zprofile .zshenv .zlogin .bashrc .bash_profile .profile
  .zsh_history .bash_history .python_history .node_repl_history .psql_history .mysql_history .irb_history
  .sqlite_history .lesshst .viminfo .local/state/nvim
  .netrc .git-credentials .npmrc .yarnrc .pypirc .gem/credentials .cargo/credentials.toml
  .ssh .docker .ecr .kube .aws/credentials .aws/config .aws/sso/cache .aws/cli/cache
  .claude.json .claude/settings.json .claude/settings.local.json .claude/profiles
  .colima/_lima/_config .local/state Library/LaunchAgents
)
targets=()
for path in "${candidates[@]}"; do
  [[ -e "${HOME}/${path}" ]] && targets+=("${HOME}/${path}")
done
# ~/.config, except gcloud's bundled Python (gcloud's own credential files are still scanned).
for path in "${HOME}"/.config/*; do
  [[ "${path}" == "${HOME}/.config/gcloud" ]] && continue
  targets+=("${path}")
done
for path in "${HOME}"/.config/gcloud/*; do
  [[ "${path}" == */virtenv ]] && continue
  targets+=("${path}")
done

# The raw report holds the values, so it lives in a private directory and is removed on exit.
# Only a SHA-256 of each value leaves it, so a finding can be ignored by its value wherever it moves in a file.
work_dir="$(mktemp -d -t betterleaks-scan)"
chmod 700 "${work_dir}"
trap 'rm -rf "${work_dir}"' EXIT
report="${work_dir}/report.json"
betterleaks dir --no-banner --follow-symlinks --max-target-megabytes 10 --exit-code 0 -l fatal \
  -f json -r "${report}" "${targets[@]}" > /dev/null 2>&1

# Each line: <rule id><TAB><path regex>[<TAB><sha256 of the value>]. ignore.local.tsv stays out of this public
# repository, for entries that should not be published.
local_ignore="${state_dir}/ignore.local.tsv"
[[ -f "${local_ignore}" ]] || local_ignore=/dev/null
ignore_rules=()
while IFS=$'\t' read -r rule path hash; do
  ignore_rules+=("${rule}"$'\t'"${path}"$'\t'"${hash:-}")
done < <({ cat "${config_dir}/ignore.tsv" "${local_ignore}" | grep -v -e '^#' -e '^$' || true; })

: > "${summary}"
while IFS=$'\t' read -r rule file line secret; do
  hash="$(printf '%s' "${secret}" | shasum -a 256 | cut -c1-64)"
  ignored=false
  for ((i = 0; i < ${#ignore_rules[@]}; i++)); do
    IFS=$'\t' read -r ignore_rule ignore_path ignore_hash <<< "${ignore_rules[i]}"
    if [[ "${ignore_rule}" == "${rule}" && "${file}" =~ ${ignore_path} ]] \
      && [[ -z "${ignore_hash}" || "${hash}" == "${ignore_hash}"* ]]; then
      ignored=true
      break
    fi
  done
  "${ignored}" || printf '%s\t%s:%s\tsha256:%s\n' "${rule}" "${file/#${HOME}/~}" "${line}" "${hash:0:16}" >> "${summary}"
done < <(jq -r '.[] | [.RuleID, .File, .StartLine, .Secret] | @tsv' "${report}")

count="$(wc -l < "${summary}" | tr -d ' ')"
if [[ "${count}" -eq 0 ]]; then
  echo "No credentials found."
  exit 0
fi
cat "${summary}"
echo "${count} possible credentials found. The list is in ${summary}."
osascript -e "display notification \"${count} possible credentials found. See ${summary/#${HOME}/~}\" with title \"betterleaks\"" 2> /dev/null || true
exit 1
