<div align="center">
  <img src="icon.png" width="112" alt="DisplaySteward icon">
  <h1>DisplaySteward</h1>
  <p><b>Put the screens you don't need to sleep — keep only the one you're using.</b></p>
  <p>
    <a href="README.md">简体中文</a> ｜ <b>English</b>
  </p>
  <p>
    macOS 13+ · Apple Silicon · MIT ·
    <a href="https://github.com/29dev-code/DisplaySteward/releases/latest">v2.1.0</a>
  </p>
</div>

## Why

You want to use only the external monitor and keep the built-in display dark. macOS has no switch for that — only dimming, mirroring, or editing private configuration.

DisplaySteward does a **soft disconnect**: a session-level CoreGraphics display configuration makes the system treat that display as temporarily gone — no windows land on it, the backlight goes off, the pointer can't reach it. Bring it back anytime, no reboot, no system changes.

## What's good about it

- **Opens straight into the controls** — a plain single-window app: double-click and every switch is right there. No menu bar icon, no shortcuts to memorise.
- **Any display, on or off** — built-in and external alike, one switch toggles a soft disconnect; any connected non-main display can be made the main display in one click.
- **Resolution and refresh rate chosen separately** — two first-level pop-up menus; click and every option is right there, no nested submenus.
- **Use it and leave** — close the window and the app quits; it does not need to run in the background. Disconnected screens stay off until logout or reboot.
- **Automation rules (optional)** — disconnect the built-in display when an external one arrives; restore it when every external display is unplugged; re-disconnect previously closed displays after wake. Only when at least one rule is on does the app stay resident after its window closes.
- **Never a black screen** — the last lit display cannot be disconnected; a crash/force-quit watchdog restores screens; an all-dark state is self-healed.
- **Check for updates & reset** — the footer checks GitHub for a newer release, and resets everything (reconnect all displays, turn off every rule and launch at login) when you need a clean slate.

## Preview

<p align="center">
  <img src="docs/screenshot-main.png" width="330" alt="Main window">
</p>

## Install

One line (published builds, installs into /Applications):

```bash
curl -fsSL https://cdn.jsdelivr.net/gh/29dev-code/DisplaySteward@main/scripts/install.sh | bash
```

Or build from source (needs full Xcode; `build.sh` points at `/Applications/Xcode.app` automatically):

```bash
./build.sh
open ~/Library/Caches/DisplaySteward/DisplaySteward.app
```

Build output is `~/Library/Caches/DisplaySteward/DisplaySteward.app` (not indexed by Spotlight, so there are never two copies); the app bundle holds a single executable.

Move the app to `/Applications` to use "Launch at login" (macOS registers login items for installed apps). Run tests:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --disable-sandbox
```

## Usage

### Main window

Launching the app opens the main window (single window, scrollable and resizable):

- **Displays** — "Rescan" sits on the right of the section header (manual refresh; hot-plug is detected automatically). Each display gets a card: name with Main / Built-in / External / Mirrored badges, and the switch on the right disconnects / reconnects.
  - Connected displays: two separate pill pop-up menus pick **resolution** and **refresh rate** (everything in one flat list, no submenus); connected non-main displays also offer "Set as main".
  - Disconnected displays: the card stays in the list, dimmed, marked "Disconnected · flip the switch on the right to reconnect".
- **Automation** — three optional rules, all off by default, each explained in one line.
- **General** — Launch at login (a system login item; the app must live in /Applications).
- **Footer** — version number, "Check for Updates" (queries the latest GitHub Release, compares versions and answers in a dialog; if newer, opens the release page) and "Reset Configuration" (after confirmation, reconnects every display and turns off all rules and launch at login).

Errors (a failed action, or no lit display that could not be self-healed) appear in a system alert instead of an inline banner, so the layout never shifts. Close the window with <kbd>⌘</kbd><kbd>W</kbd> or the close button.

### Does it need to keep running in the background?

No. The display configuration is held by the system for the current login session:

- **With every automation rule off** (default): closing the window quits the app. Disconnected displays stay disconnected — nothing is restored. Reopen the app to adjust things, flip the display's switch back on, or use "Reset Configuration" in the footer.
- **With any automation rule on**: rules need a process to run them, so after the window closes the app stays in the Dock and keeps running in the background; click the Dock icon to reopen the window. Turn every rule off and closing the window quits again.

### Automation

| Toggle | Default | Behaviour |
|---|---|---|
| Disconnect built-in when an external display connects | Off | Disconnects the built-in display when a new external display arrives; turning it on with an external already attached applies immediately |
| Restore built-in when all externals disconnect | Off | Lights the built-in display again once every external display is gone |
| Restore display setup after sleep/wake | Off | After wake, re-disconnects the displays that were closed (parked) before, with retries |

Manual actions in the main window (e.g. switching the built-in display back on) are respected and do not re-trigger "auto disconnect".

## Safety

- **Last lit display is protected** — its switch is disabled with a hint and cannot be toggled off.
- **Closing / quitting keeps your setup** — closing the window or quitting never turns parked displays back on; reopen the app and flip the display's switch back on, or use "Reset Configuration" in the footer.
- **Crash / force-quit watchdog** — the app launches a second instance of its own executable with `--watchdog <token>` (no UI) and holds its pipe; if the app disappears abnormally (crash, `kill -9`, force quit), the child sees EOF and restores the displays, then clears the state. A normal quit clears the token first, so the helper exits quietly without touching the screens.
- **Blackout self-healing** — if no display is lit at all, it lights the built-in one first (then parked ones, then any other), retrying a few times.
- **State file** — parked displays (including which ones were closed, used to restore after wake) and cached names live in `~/Library/Application Support/DisplaySteward/state.json` (override with `DISPLAYSTEWARD_STATE_FILE`), shared by the app and its watchdog child.
- **Update check** — reads the latest Release tag through the GitHub API and compares it with the running version using semantic versioning. It only queries; it never downloads or installs anything, and sends no local information.

## Known limitations

- **Current login session only** — the soft disconnect does not survive a reboot or logout; the login window and early boot still show the built-in display (no pre-login driver-level blanking).
- **Private API** — disconnect/reconnect uses `CGSConfigureDisplayEnabled` resolved at runtime via `dlsym` (with a clear error if missing). Not suitable for the Mac App Store.
- **Don't run competing automation** — if BetterDisplay or similar tools also auto-disconnect the built-in display, they may fight; keep only one.
- **Built and tested on Apple Silicon only** (macOS 13+), no Intel build; building from source needs full Xcode (SwiftUI macros ship with Xcode).
- Resolution choices come from the system; whether a HiDPI mode is available depends on the display.

## Development

- `Sources/DisplayStewardCore` — core: display service (enumeration, park/unpark, main display, modes), mode catalogue, state store, private API bridge, watchdog logic, semantic version comparison;
- `Sources/DisplaySteward` — AppKit single-window app: SwiftUI main window (display cards, resolution / refresh-rate menus, automation and general options, footer update check / reset), `SMAppService` login item, update checker (`UpdateChecker`), crash watchdog. The bundle holds a single executable: a normal launch starts the Dock/window app, `--watchdog <token>` turns it into the crash-recovery child process;
- `Tools/make_icon.swift` — generates `icon.png` and `Resources/AppIcon.icns`;
- `Tests/DisplayStewardCoreTests` — unit tests.

UI inspection: `DISPLAYSTEWARD_PREVIEW=main` opens the main window content in a regular window (automation and watchdog disabled); pair with `DISPLAYSTEWARD_PREVIEW_SNAPSHOT=/tmp/x.png`, `DISPLAYSTEWARD_PREVIEW_APPEARANCE=dark|light`, `DISPLAYSTEWARD_PREVIEW_EXIT=1` to dump it as PNG.

## License

[MIT](LICENSE).

> The code is generated by an AI coding assistant (WorkBuddy).
