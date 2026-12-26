#!/usr/bin/env bash

# Remove the daemon, shell plugin, user service and runtime files.
# The configuration in ~/.config/omarchy/theme-swipe.json is kept unless
# --purge is passed.

set -euo pipefail

CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
OMARCHY_CONFIG="$CONFIG_HOME/omarchy"
DAEMON_DIR="$OMARCHY_CONFIG/theme-swipe"
CONFIG_PATH="$OMARCHY_CONFIG/theme-swipe.json"
PLUGIN_ID="batman.theme-swipe"
PLUGIN_DIR="$OMARCHY_CONFIG/plugins/$PLUGIN_ID"
UNIT_PATH="$CONFIG_HOME/systemd/user/omarchy-theme-swipe.service"
RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/omarchy-theme-swipe"
PURGE=0

if [[ ${1:-} == "--purge" ]]; then
  PURGE=1
fi

say() { printf '  %s\n' "$*"; }

for arg in "$@"; do
  if [[ $arg != "--purge" ]]; then
    echo "Usage: $0 [--purge]" >&2
    exit 2
  fi
done

say "stopping and disabling omarchy-theme-swipe.service"
systemctl --user disable --now omarchy-theme-swipe.service >/dev/null 2>&1 || true
rm -f "$UNIT_PATH"
systemctl --user daemon-reload >/dev/null 2>&1 || true

if command -v omarchy >/dev/null 2>&1; then
  say "disabling shell plugin $PLUGIN_ID"
  omarchy plugin disable "$PLUGIN_ID" >/dev/null 2>&1 || true
fi

say "removing daemon, plugin and runtime state"
rm -rf "$PLUGIN_DIR" "$DAEMON_DIR" "$RUNTIME_DIR"

if command -v omarchy-shell >/dev/null 2>&1; then
  omarchy-shell shell rescanPlugins >/dev/null 2>&1 || true
fi

if [[ $PURGE -eq 1 ]]; then
  say "removing config $CONFIG_PATH"
  rm -f "$CONFIG_PATH"
else
  say "keeping config $CONFIG_PATH (pass --purge to delete it)"
fi

say "uninstalled"
