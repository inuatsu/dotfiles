#!/usr/bin/env bash
# Looks for signs that something running as this user changed the files that handle credentials, so that it could
# catch them the next time they are used: the dotfiles and their links, the programs built from them, and the
# LaunchAgents and Git hooks that would run code later. It can't prevent such changes, only notice them.
#
#   check.sh           check, and notify when something changed
#   check.sh --accept  record the current LaunchAgents and Git hooks as expected, after checking the changes yourself

set -euo pipefail

export PATH="${HOME}/.local/share/mise/shims:/usr/bin:/bin:/usr/sbin:/sbin:${PATH}"
repo="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/../.." && pwd)"
state_dir="${HOME}/.local/state/tamper-check"
baseline="${state_dir}/baseline.txt"
summary="${state_dir}/last-check.txt"
mkdir -p "${state_dir}"
chmod 700 "${state_dir}"

# The files that start code later on: LaunchAgents and the dotfiles' Git hooks.
startup_files() {
  local file
  for file in "${HOME}"/Library/LaunchAgents/* "${repo}"/.git/hooks/*; do
    [[ -f "${file}" && "${file}" != *.sample ]] || continue
    printf '%s\t%s\n' "$(shasum -a 256 "${file}" | cut -c1-16)" "${file/#${HOME}/~}"
  done
  printf 'core.hooksPath\t%s\n' "$(git -C "${repo}" config --get core.hooksPath || true)"
}

if [[ "${1:-}" == --accept ]]; then
  startup_files > "${baseline}"
  echo "Recorded $(wc -l < "${baseline}" | tr -d ' ') LaunchAgents and Git hook settings as expected."
  exit 0
fi

findings=()

# 1. The dotfiles have no changes that aren't on GitHub.
if [[ -n "$(git -C "${repo}" status --porcelain)" ]]; then
  findings+=("dotfiles has uncommitted changes (git -C ${repo/#${HOME}/~} status)")
fi
if [[ "$(git -C "${repo}" branch --show-current)" == main ]]; then
  remote_main="$(GIT_TERMINAL_PROMPT=0 git -C "${repo}" ls-remote origin refs/heads/main 2> /dev/null | cut -f1 || true)"
  if [[ -z "${remote_main}" ]]; then
    findings+=("could not read main on GitHub to compare with the local dotfiles")
  elif [[ "$(git -C "${repo}" rev-parse HEAD)" != "${remote_main}" ]]; then
    findings+=("local main of dotfiles differs from main on GitHub")
  fi
fi

# 2. The links that scripts/01_link.sh makes still point into the dotfiles.
check_link() {
  [[ "$(readlink "$1")" == "$2" ]] || findings+=("${1/#${HOME}/~} no longer links to ${2/#${HOME}/~}")
}
for dotfile in "${repo}"/.??*; do
  name="$(basename "${dotfile}")"
  [[ "${name}" =~ ^\.git ]] && continue
  if [[ -d "${dotfile}" ]]; then
    for sub in "${dotfile}"/*; do
      check_link "${HOME}/${name}/$(basename "${sub}")" "${sub}"
    done
  else
    check_link "${HOME}/${name}" "${dotfile}"
  fi
done

# 3. ghtkn-op and gcloud-op are what their sources build to. The build is reproducible only from the same directory
# (cgo keeps it) and without the Git state, so build like the setup scripts do; check 2 covers the link used.
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT
for program in ghtkn-wrapper/ghtkn-op gcloud-wrapper/gcloud-op; do
  name="$(basename "${program}")"
  installed="${HOME}/.local/share/${name}/${name}"
  if ! CGO_ENABLED=1 go -C "${HOME}/.config/${program}" build -trimpath -buildvcs=false -o "${tmp}/${name}" . 2> "${tmp}/build.log"; then
    findings+=("could not build ${name} to compare: $(head -1 "${tmp}/build.log")")
  elif ! cmp -s "${tmp}/${name}" "${installed}"; then
    findings+=("${installed/#${HOME}/~} differs from a build of its source")
  fi
done

# 4. No LaunchAgents or Git hooks were added or changed since they were last accepted.
if [[ ! -f "${baseline}" ]]; then
  startup_files > "${baseline}"
fi
while IFS= read -r change; do
  findings+=("${change}")
done < <(diff <(cat "${baseline}") <(startup_files) | sed -n 's/^< /removed: /p; s/^> /added or changed: /p')

if [[ ${#findings[@]} -eq 0 ]]; then
  : > "${summary}"
  echo "No changes found."
  exit 0
fi
printf '%s\n' "${findings[@]}" | tee "${summary}"
echo "${#findings[@]} possible changes found. If you made them, run: $0 --accept (for LaunchAgents and Git hooks)."
osascript -e 'on run argv' -e 'display notification (item 1 of argv) with title "tamper-check"' -e 'end run' \
  "${#findings[@]} possible changes found. See ${summary/#${HOME}/~}" 2> /dev/null || true
exit 1
