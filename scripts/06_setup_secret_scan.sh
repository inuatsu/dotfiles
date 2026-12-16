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

# Run ~/.config/betterleaks/scan.sh every day. It shows a notification when it finds something.
label="local.betterleaks-scan"
plist="${HOME}/Library/LaunchAgents/${label}.plist"
log="${HOME}/Library/Logs/betterleaks-scan.log"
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
    <string>${HOME}/.config/betterleaks/scan.sh</string>
  </array>
  <key>StartCalendarInterval</key>
  <dict>
    <key>Hour</key>
    <integer>12</integer>
    <key>Minute</key>
    <integer>30</integer>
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
echo "Scheduled ${label} (daily at 12:30)."
