#!/bin/sh
# Git credential helper for GitHub: gets a ghtkn token with the agent unlocked (Touch ID) only for this call.
# ghtkn handles only `get`; skip `store` and `erase` so that they don't ask for Touch ID again.
[ "${1:-}" = get ] || exit 0
exec "${HOME}/.local/share/ghtkn-op/ghtkn-op" run -- ghtkn git-credential get
