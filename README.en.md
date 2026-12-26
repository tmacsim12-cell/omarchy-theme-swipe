# omarchy-theme-swipe

Swipe Omarchy themes from the left and right screen edges: hold **Shift+Ctrl**, press the left mouse button near an edge and drag inward. An elastic bulge of the next theme's wallpaper and palette stretches out of the edge, like pulling something rubbery. The theme is applied on release.

[Русское описание](README.md) · [Detailed design rationale](docs/DESIGN.md) *(in Russian)*

```
Shift+Ctrl + LMB within 8 px of an edge → drag inward

 left edge  = previous themes      right edge = next themes
 ┌───────────────────────────────┐  ┌───────────────────────────────┐
 │█▌                              │  │                              ▐█│
 │█▌  elastic bulge of the        │  │        next theme's          ▐█│
 │██▌ next theme's wallpaper      │  │        wallpaper + glow      ▐██│
 │█▌  + palette glow              │  │                              ▐█│
 │█▌                              │  │                              ▐█│
 └───────────────────────────────┘  └───────────────────────────────┘
   no HUD, no text, no backdrop dimming
```

## Features

- **Edge gesture**: `Shift+Ctrl` + LMB inside an `8 px` strip at the left or right edge, then drag inward.
- **Direction**: left edge walks backwards through the playlist, right edge forwards; wraps around.
- **Resistance**: the bulge follows the cursor at first and then stretches less and less (exponential elastic reach up to ~190 px).
- **Acceleration**: slow dragging is roughly `100 px` per theme; a fast flick skips several themes (up to ×6 gain).
- **Live preview**: while dragging, the next theme's wallpaper and palette glow bulge out of the edge. The theme itself is **not** switched yet.
- **Apply on release**: releasing the mouse button applies the selected theme and lets the bulge spring back with one or two damped rebounds.
- **Cancel**: releasing Shift or Ctrl before the button cancels the gesture, keeps the current theme and retracts the glow smoothly.
- **No UI chrome**: no HUD, labels, backdrop or sound — just the elastic glow and wallpaper.
- **Monitors and scaling**: uses Hyprland logical coordinates (e.g. 1920×1080 at scale 1.25 → 1536×864). Multi-monitor aware; the overlay appears only on the gesture's monitor.
- **Hot config reload**: playlist and settings apply from the next gesture without restarting the service.

## Requirements

- Omarchy **4.6+** with Quickshell shell-plugin support (tested on Omarchy 4.6.0, Hyprland 0.57.2, Quickshell 0.3.2, Qt 6.12).
- Python 3 and `python-evdev` (`sudo pacman -S python-evdev`).
- The user must be in the `input` group to read `/dev/input/event*`; log out and back in after adding the group.
- `systemctl --user`.
- Optional: `qt6-shadertools` (`/usr/lib/qt6/bin/qsb`) to rebuild the overlay shader for the installed Qt. Otherwise the bundled `swipe.frag.qsb` is used.

## Installation

```bash
git clone https://github.com/tmacsim12-cell/omarchy-theme-swipe.git
cd omarchy-theme-swipe
./install.sh
```

The script installs the daemon into `~/.config/omarchy/theme-swipe/`, the default config into `~/.config/omarchy/theme-swipe.json` (only if missing), the Quickshell plugin into `~/.config/omarchy/plugins/batman.theme-swipe/`, enables and starts the user service, runs the self-test and enables the plugin with `omarchy plugin enable batman.theme-swipe`.

Check the log if anything fails:

```bash
journalctl --user -u omarchy-theme-swipe -n 40 --no-pager -o cat
```

## Usage

1. Move the cursor within **8 px** of the left or right screen edge.
2. Hold **Shift** and **Ctrl**.
3. Press **LMB** and drag toward the screen centre.
4. Release the button to apply the selected theme.
5. To cancel, release Shift or Ctrl before releasing the button.

Clicks within 8 px of an edge without `Shift+Ctrl` behave normally.

## Configuration

`~/.config/omarchy/theme-swipe.json`:

```json
{
  "themes": [
    "everforest", "catppuccin", "tokyo-night", "kanagawa", "nord",
    "gruvbox", "rose-pine", "ristretto", "ethereal", "miasma"
  ],
  "edge_px": 8,
  "step_px": 100,
  "acceleration": true,
  "max_gain": 6,
  "base_reach_px": 14,
  "max_reach_px": 190
}
```

| Key | Default | Meaning |
|---|---|---|
| `themes` | 10 dark Omarchy themes | Playlist (cycles). Use slugs — folder names under `/usr/share/omarchy/themes` or `~/.config/omarchy/themes`; display names such as `Tokyo Night` also work. |
| `edge_px` | `8` | Edge activation strip in logical pixels. |
| `step_px` | `100` | Logical pixels of accumulated tension per theme. |
| `acceleration` | `true` | Enable fast-flick acceleration. |
| `max_gain` | `6` | Maximum gain multiplier. |
| `accel_start_px_s` | `600` | Speed in logical px/s below which there is no acceleration. |
| `accel_per_gain_px_s` | `500` | Gain added per px/s above the threshold. |
| `base_reach_px` | `14` | Size of the initial tongue right after pressing at the edge. |
| `max_reach_px` | `190` | Maximum bulge reach. |

Playlist semantics:

- If the current theme is in the list, steps count from it.
- If the current theme is not in the list, a right-edge gesture selects the **first** theme and a left-edge gesture selects the **last** one.
- Applying a theme runs `omarchy theme set <slug>`.

Malformed JSON or invalid values never break a gesture: the daemon falls back to defaults/previous values and logs a warning.

## How it works

Two components talk through small JSON files in the private runtime directory `$XDG_RUNTIME_DIR/omarchy-theme-swipe/`:

```
keyboard/mouse (/dev/input/event*)
        │  evdev: Shift, Ctrl, BTN_LEFT
        ▼
omarchy-theme-swipe.service  (Python daemon)
  ├─ reads cursor and monitors over Hyprland IPC
  ├─ tracks tension, steps, acceleration, cancellation
  ├─ writes state.json   (active/phase, side, y, reach, preview theme)
  ├─ writes themes.json  (colors.toml palette + wallpaper per playlist theme)
  └─ on release: omarchy theme set <theme> (in a worker thread)
        │
        ▼
batman.theme-swipe  (Quickshell plugin, kind: service)
  ├─ Swipe.qml        — watches JSON files, spring physics
  ├─ MonitorSwipe.qml — transparent click-through PanelWindow per screen
  └─ swipe.frag(.qsb) — shader: wallpaper bulge + palette glow
```

Key design choices:

- **evdev instead of Hyprland binds**: the gesture needs continuous dragging from an edge, modifier-release cancellation mid-drag and independence from the focused window. evdev provides raw events from any keyboard/mouse.
- **Quickshell plugin instead of a separate layer-shell client**: the overlay lives inside the running `omarchy-shell`; an empty input `mask: Region {}` makes it click-through, `WlrLayer.Overlay` draws above windows, and keyboard focus is never taken.
- **Shader + spring**: per-pixel bulge/glow is rendered by a compiled Qt shader (`swipe.frag.qsb`); a 60 Hz spring follows the tension target while dragging and provides the damped rebound on release.
- **Apply only on release**: the live preview already gives feedback, and a real theme switch in Omarchy is heavy (retints apps, regenerates configs, restarts OpenCode). Intermediate steps during a fast flick should not trigger it.

The full rationale (formulas, accelerations, resistance curve, failure modes, alternatives) is in [docs/DESIGN.md](docs/DESIGN.md) (Russian).

## Repository layout

```
daemon/omarchy-theme-swipe              Python daemon (evdev + Hyprland IPC)
plugin/batman.theme-swipe/
  manifest.json                         Quickshell plugin manifest (kind: service)
  Swipe.qml                             gesture state, JSON readers, spring
  MonitorSwipe.qml                      click-through overlay + ShaderEffect
  swipe.frag                            GLSL 440 shader source
  swipe.frag.qsb                        compiled Qt shader pack
systemd/omarchy-theme-swipe.service     user service
config/theme-swipe.json                 default config
install.sh                              installer
uninstall.sh                            uninstaller (--purge also deletes config)
tests/real_swipe_test.py                e2e test via uinput (changes the theme!)
docs/DESIGN.md                          detailed design rationale (Russian)
README.md / README.en.md                Russian / English docs
```

## Testing

Built-in self-test (no real input, no theme changes):

```bash
python3 daemon/omarchy-theme-swipe --selftest
```

Safe dry run without switching themes (stop the service, run in a terminal, then restart it):

```bash
systemctl --user stop omarchy-theme-swipe
~/.config/omarchy/theme-swipe/omarchy-theme-swipe --dry-run
# perform gestures in another window; the log prints "dry-run: omarchy theme set ..."
# Ctrl+C, then:
systemctl --user start omarchy-theme-swipe
```

Real end-to-end test with a virtual mouse (run from a terminal, not from inside OpenCode — a theme switch restarts OpenCode):

```bash
python3 tests/real_swipe_test.py
```

The script swipes forward from the right edge, waits for the theme to change, swipes back from the left edge and checks that the original theme is restored.

## Troubleshooting

| Symptom | Check |
|---|---|
| Gesture does nothing | Is the user in the `input` group, and did you log out/in afterwards? `systemctl --user status omarchy-theme-swipe`; `journalctl --user -u omarchy-theme-swipe -f`. |
| Theme changes but no glow | Is the plugin enabled? `omarchy plugin list \| grep theme-swipe`. Rescan and enable: `omarchy-shell shell rescanPlugins && omarchy plugin enable batman.theme-swipe`. Check the shell log for QML/shader errors. |
| Glow disappeared after a Qt update | Rebuild the shader: `/usr/lib/qt6/bin/qsb --qt6 -o ~/.config/omarchy/plugins/batman.theme-swipe/swipe.frag.qsb ~/.config/omarchy/plugins/batman.theme-swipe/swipe.frag`, then `omarchy-shell shell reloadPlugins`. |
| Theme does not switch | Verify manually: `omarchy theme set catppuccin`. |
| OpenCode blinks/restarts on swipe | Expected Omarchy behaviour: `omarchy theme set` calls `omarchy-restart-opencode` when OpenCode is running. |
| Wrong/old wallpaper in preview | The daemon resolves wallpapers from `~/.local/state/omarchy/theme-backgrounds/<theme>` and the theme's own folders; make sure the file exists. |

## Security and privacy

The daemon needs access to input devices (the `input` group) because it reads raw keyboard/mouse events through evdev. It handles **only**:

- Shift and Ctrl press/release (to start/cancel the gesture);
- left mouse button press/release.

No other keys or pointer motion are logged or stored. The journal only records gesture events (side, position, step, preview theme). State files live in `$XDG_RUNTIME_DIR/omarchy-theme-swipe/` (created with mode `0700`; the parent `/run/user/<uid>` is private too).

Installation needs no root: everything goes under `~/.config` and runs as a user service.

## Limitations

- Requires the physical left mouse button (`BTN_LEFT`); not designed for touchscreens.
- A gesture starts only if Shift and Ctrl are already held when LMB is pressed near an edge. Modifiers may come from a different device than the mouse.
- Releasing Shift or Ctrl, removing the input device or stopping the service cancels the gesture without changing the theme.
- Theme application is asynchronous; `ThemeSwitcher` coalesces requests and always converges to the latest one.
- Tested on Omarchy 4.6.0 / Hyprland 0.57.2. Other versions may differ in plugin APIs or IPC syntax.
- `omarchy theme set` may restart OpenCode; that is Omarchy behaviour, not a daemon bug.

## Uninstall

```bash
./uninstall.sh          # remove service, plugin, daemon and runtime files; keep config
./uninstall.sh --purge  # also delete ~/.config/omarchy/theme-swipe.json
```

## License

MIT — see [LICENSE](LICENSE).
