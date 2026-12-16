#!/bin/sh
# Locks the ghtkn agent when the screen is locked or the Mac has just woken from sleep, so that other processes
# can't get GitHub tokens from the agent while nobody is at the Mac. Run every 30 seconds by launchd.
set -eu

ghtkn="${HOME}/.local/share/mise/installs/ghtkn/latest/ghtkn"
state_dir="${HOME}/.local/state/ghtkn"
last_run="${state_dir}/lock-when-away.last-run"
mkdir -p "${state_dir}"

now=$(date +%s)
previous=$(cat "${last_run}" 2> /dev/null || echo "${now}")
echo "${now}" > "${last_run}"

reason=""
if ioreg -n Root -d1 | grep -q '"IOConsoleLocked" = Yes'; then
  reason="screen is locked"
# launchd runs the job missed during sleep right after waking, so a long gap since the last run means a wake.
elif [ $((now - previous)) -gt 90 ]; then
  reason="woke from sleep"
fi
[ -n "${reason}" ] || exit 0

"${ghtkn}" agent status 2>&1 | grep -q 'running and unlocked' || exit 0
"${ghtkn}" agent lock
echo "$(date '+%Y-%m-%d %H:%M:%S') locked the ghtkn agent: ${reason}"
