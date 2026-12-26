#!/usr/bin/env python3
"""End-to-end test for an installed omarchy-theme-swipe service.

WARNING: this test performs real theme switches. Omarchy's `omarchy theme set`
restarts the OpenCode server if it is running, and running it from inside an
OpenCode tool call will interrupt that call. Run it from a terminal instead.

It creates a virtual evdev keyboard/mouse, swipes next from the right edge,
waits for the theme to change, then swipes previous from the left edge and
verifies the original theme is restored.

Requirements:
  * the daemon service is running and the user is in the `input` group;
  * python-evdev (`sudo pacman -S python-evdev`);
  * Hyprland 0.57+/Omarchy 4.6 cursor dispatcher syntax
    (`hl.dsp.cursor.move({x=...,y=...})`). On older Hyprland replace
    cursor() with `hyprctl dispatch movecursor x y`.
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import time

try:
    from evdev import UInput, ecodes as e
except ImportError:
    sys.exit("python-evdev is required (sudo pacman -S python-evdev)")

THEME_NAME_PATH = os.path.join(
    os.path.expanduser("~"), ".local", "state", "omarchy", "current", "theme.name"
)


def cursor(x: float, y: float) -> None:
    subprocess.run(
        ["hyprctl", "dispatch", f"hl.dsp.cursor.move({{x={x:.0f},y={y:.0f}}})"],
        check=True,
        stdout=subprocess.DEVNULL,
    )


def current_theme() -> str:
    try:
        with open(THEME_NAME_PATH, encoding="utf-8") as handle:
            return handle.read().strip()
    except OSError:
        return ""


def monitor_geometry() -> tuple[int, int, int, int]:
    """Return (x, y, logical_w, logical_h) of the monitor under the cursor."""
    cx, cy = map(float, subprocess.check_output(["hyprctl", "cursorpos"], text=True).split(","))
    monitors = json.loads(subprocess.check_output(["hyprctl", "-j", "monitors"], text=True))
    chosen = None
    for mon in monitors:
        scale = float(mon.get("scale") or 1.0) or 1.0
        raw_w, raw_h = mon.get("width", 0), mon.get("height", 0)
        if mon.get("transform", 0) in (1, 3):
            raw_w, raw_h = raw_h, raw_w
        mw, mh = round(raw_w / scale), round(raw_h / scale)
        mx, my = mon.get("x", 0), mon.get("y", 0)
        if chosen is None:
            chosen = (mx, my, mw, mh)
        if mx <= cx < mx + mw and my <= cy < my + mh:
            chosen = (mx, my, mw, mh)
            break
    if chosen is None:
        sys.exit("no monitor reported by hyprctl")
    return chosen


def smooth_move(x0: float, x1: float, y: float, duration: float) -> None:
    steps = max(1, int(duration / 0.01))
    started = time.monotonic()
    for i in range(1, steps + 1):
        cursor(x0 + (x1 - x0) * i / steps, y)
        delay = started + i * 0.01 - time.monotonic()
        if delay > 0:
            time.sleep(delay)


def key(ui: UInput, code: int, value: int) -> None:
    ui.write(e.EV_KEY, code, value)
    ui.syn()
    time.sleep(0.03)


def swipe(ui: UInput, x0: float, x1: float, y: float, duration: float) -> None:
    cursor(x0, y)
    key(ui, e.KEY_LEFTSHIFT, 1)
    key(ui, e.KEY_RIGHTCTRL, 1)
    key(ui, e.BTN_LEFT, 1)
    time.sleep(0.08)
    smooth_move(x0, x1, y, duration)
    time.sleep(0.06)
    key(ui, e.BTN_LEFT, 0)
    time.sleep(0.04)
    key(ui, e.KEY_RIGHTCTRL, 0)
    key(ui, e.KEY_LEFTSHIFT, 0)


def wait_for_theme_difference(before: str, timeout: float = 8.0) -> str:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        value = current_theme()
        if value and value != before:
            return value
        time.sleep(0.1)
    return current_theme()


def wait_for_theme(expected: str, timeout: float = 8.0) -> str:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        value = current_theme()
        if value == expected:
            return value
        time.sleep(0.1)
    return current_theme()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--distance", type=float, default=150.0, help="drag distance in logical px")
    parser.add_argument("--duration", type=float, default=0.3, help="drag duration in seconds")
    parser.add_argument("--y-fraction", type=float, default=0.46, help="vertical cursor position 0..1")
    parser.add_argument("--no-restore", action="store_true", help="do not swipe back after the first change")
    args = parser.parse_args()

    original_cursor = subprocess.check_output(["hyprctl", "cursorpos"], text=True).strip()
    mx, my, mw, mh = monitor_geometry()
    y = my + round(mh * args.y_fraction)
    left_x = mx + 2.0
    right_x = mx + mw - 2.0
    distance = min(args.distance, mw / 2.0)

    ui = UInput(
        {e.EV_KEY: [e.KEY_LEFTSHIFT, e.KEY_RIGHTCTRL, e.BTN_LEFT]},
        name="omarchy-theme-swipe-test",
    )
    try:
        before = current_theme()
        print(f"theme before: {before}")
        print(f"monitor: x={mx} y={my} logical={mw}x{mh}, swipe y={y}, distance={distance:g}px")
        # Give the daemon's 0.5 s device scan time to open the virtual device.
        time.sleep(2.5)

        print("swiping next from the right edge...")
        swipe(ui, right_x, right_x - distance, y, args.duration)
        changed = wait_for_theme_difference(before)
        if changed == before:
            raise SystemExit(f"FAIL: theme did not change (still {before})")
        print(f"theme after next: {changed}")

        if args.no_restore:
            print("--no-restore set; leaving the new theme active")
            return 0

        print("swiping previous from the left edge...")
        time.sleep(0.5)
        swipe(ui, left_x, left_x + distance, y, args.duration)
        restored = wait_for_theme(before)
        if restored != before:
            raise SystemExit(f"FAIL: expected theme {before}, got {restored}")
        print(f"theme restored: {restored}")
        print("PASS")
        return 0
    finally:
        ui.close()
        if "," in original_cursor:
            ox, oy = original_cursor.split(",")
            cursor(float(ox), float(oy))


if __name__ == "__main__":
    raise SystemExit(main())
