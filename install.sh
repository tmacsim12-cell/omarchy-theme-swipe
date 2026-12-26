#!/usr/bin/env bash

# Install the theme-swipe daemon, the Quickshell overlay plugin, the user
# service and the default configuration into the current user's Omarchy setup.

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
OMARCHY_CONFIG="$CONFIG_HOME/omarchy"
DAEMON_DIR="$OMARCHY_CONFIG/theme-swipe"
DAEMON_DEST="$DAEMON_DIR/omarchy-theme-swipe"
CONFIG_DEST="$OMARCHY_CONFIG/theme-swipe.json"
PLUGIN_ID="batman.theme-swipe"
PLUGIN_DEST="$OMARCHY_CONFIG/plugins/$PLUGIN_ID"
UNIT_DIR="$CONFIG_HOME/systemd/user"
UNIT_DEST="$UNIT_DIR/omarchy-theme-swipe.service"
QSB="${QSB:-/usr/lib/qt6/bin/qsb}"

say() { printf '  %s\n' "$*"; }
warn() { printf 'WARNING: %s\n' "$*" >&2; }
die() {
  printf 'ERROR: %s\n' "$*" >&2
  exit 1
}

[[ -f "$REPO_DIR/daemon/omarchy-theme-swipe" ]] || die "run this script from a checkout of the repository"

# ---------------------------------------------------------------- checks
command -v python3 >/dev/null 2>&1 || die "python3 is required"
command -v systemctl >/dev/null 2>&1 || die "systemctl is required"
python3 -c 'import evdev' >/dev/null 2>&1 ||
  die "python-evdev is required (Arch: sudo pacman -S python-evdev)"
if ! command -v omarchy >/dev/null 2>&1; then
  die "Omarchy is required (omarchy command not found in PATH)"
fi

if ! id -nG "$USER" 2>/dev/null | tr ' ' '\n' | grep -qx input; then
  warn "user '$USER' is not in the 'input' group; the daemon will not see the mouse/keyboard."
  warn "Run: sudo usermod -aG input $USER   then log out and back in."
fi

# ---------------------------------------------------------------- files
say "installing daemon -> $DAEMON_DEST"
install -Dm755 "$REPO_DIR/daemon/omarchy-theme-swipe" "$DAEMON_DEST"

say "installing config -> $CONFIG_DEST"
if [[ -f "$CONFIG_DEST" ]]; then
  say "keeping existing config (delete it to restore the defaults)"
else
  install -Dm644 "$REPO_DIR/config/theme-swipe.json" "$CONFIG_DEST"
fi

say "installing shell plugin -> $PLUGIN_DEST"
mkdir -p "$PLUGIN_DEST"
install -m644 \
  "$REPO_DIR/plugin/$PLUGIN_ID/manifest.json" \
  "$REPO_DIR/plugin/$PLUGIN_ID/Swipe.qml" \
  "$REPO_DIR/plugin/$PLUGIN_ID/MonitorSwipe.qml" \
  "$REPO_DIR/plugin/$PLUGIN_ID/swipe.frag" \
  "$PLUGIN_DEST/"
install -m644 "$REPO_DIR/plugin/$PLUGIN_ID/swipe.frag.qsb" "$PLUGIN_DEST/swipe.frag.qsb"

# Rebuild the shader for the installed Qt when possible; fall back to the
# prebuilt .qsb shipped in the repository.
if [[ -x "$QSB" ]]; then
  if "$QSB" --qt6 -o "$PLUGIN_DEST/swipe.frag.qsb.new" "$PLUGIN_DEST/swipe.frag" >/dev/null 2>&1; then
    mv "$PLUGIN_DEST/swipe.frag.qsb.new" "$PLUGIN_DEST/swipe.frag.qsb"
    say "recompiled swipe.frag.qsb with $QSB"
  else
    rm -f "$PLUGIN_DEST/swipe.frag.qsb.new"
    warn "qsb failed to compile the shader; keeping the bundled swipe.frag.qsb"
  fi
else
  say "qsb not found; using the bundled swipe.frag.qsb (install qt6-shadertools to rebuild)"
fi

say "installing user service -> $UNIT_DEST"
install -Dm644 "$REPO_DIR/systemd/omarchy-theme-swipe.service" "$UNIT_DEST"

# ---------------------------------------------------------------- enable
say "starting omarchy-theme-swipe.service"
systemctl --user daemon-reload
systemctl --user enable omarchy-theme-swipe.service >/dev/null
systemctl --user restart omarchy-theme-swipe.service
sleep 0.4
if ! systemctl --user is-active --quiet omarchy-theme-swipe.service; then
  journalctl --user -u omarchy-theme-swipe.service -n 20 --no-pager -o cat >&2 || true
  die "omarchy-theme-swipe.service failed to start"
fi
say "daemon is active"

say "running daemon self-test"
python3 "$DAEMON_DEST" --selftest

say "enabling shell plugin $PLUGIN_ID"
if command -v omarchy-shell >/dev/null 2>&1; then
  omarchy-shell shell rescanPlugins >/dev/null 2>&1 || true
fi
if omarchy plugin validate "$PLUGIN_DEST" >/dev/null 2>&1; then
  say "plugin manifest is valid"
else
  warn "omarchy plugin validate rejected $PLUGIN_DEST"
fi
if omarchy plugin list 2>/dev/null | grep -Eq "^${PLUGIN_ID}[[:space:]]+enabled"; then
  say "plugin already enabled"
elif omarchy plugin enable "$PLUGIN_ID" >/dev/null 2>&1; then
  say "plugin enabled"
else
  warn "could not enable the plugin now (is the Omarchy shell running?)."
  warn "After logging in to the desktop run:"
  warn "  omarchy-shell shell rescanPlugins && omarchy plugin enable $PLUGIN_ID"
fi

cat <<EOF

Installed.

  Gesture: hold Shift+Ctrl, press the left mouse button within 8 px of the
  left or right screen edge, and drag inward. Left edge = previous themes,
  right edge = next themes; the theme is applied on release.

  Config:  $CONFIG_DEST
  Logs:    journalctl --user -u omarchy-theme-swipe -f
  Remove:  $REPO_DIR/uninstall.sh

If this is the first time the user was added to the 'input' group, log out
and back in (or reboot) before using the gesture.
EOF
