#!/usr/bin/env bash

set -euo pipefail

if [[ "$(uname -s)" != Darwin* ]]; then
  echo "Skipping secret scan setup: the daily scan is only set up on macOS."
  exit 0
fi

if [[ -n "${CI:-}" ]]; then
  echo "Skipping secret scan setup on CI."
  exit 0
fi

# Schedules a script every day at the given time. The scripts show a notification when they find something.
schedule_daily() {
  local label=$1 script=$2 hour=$3 minute=$4
  local plist="${HOME}/Library/LaunchAgents/${label}.plist"
  local log="${HOME}/Library/Logs/${label#local.}.log"
  mkdir -p "$(dirname "${plist}")"
  cat > "${plist}" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>${label}</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/bash</string>
    <string>${script}</string>
  </array>
  <key>StartCalendarInterval</key>
  <dict>
    <key>Hour</key>
    <integer>${hour}</integer>
    <key>Minute</key>
    <integer>${minute}</integer>
  </dict>
  <key>StandardOutPath</key>
  <string>${log}</string>
  <key>StandardErrorPath</key>
  <string>${log}</string>
</dict>
</plist>
PLIST
  # Reload so that edits to the plist take effect.
  launchctl bootout "gui/$(id -u)/${label}" 2> /dev/null || true
  launchctl bootstrap "gui/$(id -u)" "${plist}"
  printf 'Scheduled %s (daily at %d:%02d).\n' "${label}" "${hour}" "${minute}"
}

schedule_daily local.betterleaks-scan "${HOME}/.config/betterleaks/scan.sh" 12 30
schedule_daily local.tamper-check "${HOME}/.config/tamper-check/check.sh" 12 35

# These scripts write LaunchAgents themselves, so take the current ones as expected.
"${HOME}/.config/tamper-check/check.sh" --accept
