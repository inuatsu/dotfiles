#!/bin/sh
# Git credential helper for GitHub: gets a ghtkn token with the agent unlocked (Touch ID) only for this call.
# ghtkn handles only `get`; skip `store` and `erase` so that they don't ask for Touch ID again.
[ "${1:-}" = get ] || exit 0
if ! "${HOME}/.local/share/ghtkn-op/ghtkn-op" run -- ghtkn git-credential get; then
  # Without a token, git would fall back to asking for a user name. Stop it and say what to do instead.
  echo "No GitHub token: it may have expired (8 hours). Run \`ghtkn auth\` (add the app name for personal repositories)." >&2
  echo quit=1
fi
