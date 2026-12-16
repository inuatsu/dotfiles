#!/usr/bin/env bash

set -euo pipefail

if [[ "$(uname -s)" != Darwin* ]]; then
  echo "Skipping ghtkn setup: the ghtkn agent is only set up on macOS."
  exit 0
fi

if [[ -n "${CI:-}" ]]; then
  echo "Skipping ghtkn setup on CI."
  exit 0
fi

# Start the ghtkn agent at login. It starts locked; run `ghtkn agent unlock` after each login.
label="com.github.suzuki-shunsuke.ghtkn-agent"
plist="${HOME}/Library/LaunchAgents/${label}.plist"
log="${HOME}/Library/Logs/ghtkn-agent.log"
mkdir -p "$(dirname "${plist}")"
cat > "${plist}" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>${label}</string>
  <key>ProgramArguments</key>
  <array>
    <string>${HOME}/.local/share/mise/installs/ghtkn/latest/ghtkn</string>
    <string>agent</string>
    <string>start</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>StandardOutPath</key>
  <string>${log}</string>
  <key>StandardErrorPath</key>
  <string>${log}</string>
</dict>
</plist>
EOF
if ! launchctl print "gui/$(id -u)/${label}" &> /dev/null; then
  launchctl bootstrap "gui/$(id -u)" "${plist}"
fi
echo "ghtkn agent is registered with launchd."

# Use only ghtkn for GitHub over HTTPS. Homebrew's gitconfig enables osxkeychain, which would store tokens in the keychain.
# An empty helper resets the helpers collected so far, so the empty global helper must come before the github.com ones.
git config --global --unset-all credential.helper || true
git config --global --unset-all credential.https://github.com.helper || true
git config --global --unset-all credential.https://github.com.useHttpPath || true
git config --global --add credential.helper ''
git config --global --add credential.https://github.com.helper ''
git config --global --add credential.https://github.com.helper '!ghtkn git-credential'
git config --global credential.https://github.com.useHttpPath true
echo "Git uses ghtkn for GitHub credentials."
