<div align="center">
  <img src="icon.png" width="112" alt="DisplaySteward icon">
  <h1>DisplaySteward</h1>
  <p><b>Put the screens you don't need to sleep — keep only the one you're using.</b></p>
  <p>
    <a href="README.md">简体中文</a> ｜ <b>English</b>
  </p>
  <p>
    macOS 13+ · Apple Silicon · MIT ·
    <a href="https://github.com/29dev-code/DisplaySteward/releases/latest">v1.0.1</a>
  </p>
</div>

## Why

You want to use only the external monitor and keep the built-in display dark. macOS has no switch for that — only dimming, mirroring, or editing private configuration.

DisplaySteward does a **soft disconnect**: a session-level CoreGraphics display configuration makes the system treat that display as temporarily gone — no windows land on it, the backlight goes off, the pointer can't reach it. Bring it back anytime, no reboot, no system changes.

## What's good about it

- **Any display, on or off** — built-in and external alike, one click from the menu bar.
- **Scene presets** — "Only external", "Extend", "Restore all" as three tiles.
- **Automation rules** — disconnect the built-in display when an external one arrives; restore it when every external display is unplugged; re-apply the current scene after wake.
- **Global hot keys** — defaults <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>B</kbd> / <kbd>E</kbd> / <kbd>R</kbd>, re-recordable in Settings, no Accessibility permission needed.
- **Never a black screen** — the last lit display cannot be disconnected; quitting, force-quitting or crashing all restore it.
- **UI only** — lives in both the menu bar and the Dock; everything is done from the panel and Settings; no terminal required.

## Preview

| Menu bar panel (dark) | Settings (light) |
|---|---|
| <img src="docs/screenshot-menu.png" width="330" alt="Menu bar panel"> | <img src="docs/screenshot-settings.png" width="330" alt="Settings window"> |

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

### Menu bar panel

Click the menu bar icon (or the Dock icon, or open the app again) to show the panel — a fresh launch shows it automatically.

- **Scenes** — Only external / Extend / Restore all; the active one is highlighted.
- **Display cards** — top-right switch disconnects / reconnects; the pop-up menu picks resolution and refresh rate; connected non-main displays offer "Set as main".
- **Disconnect others** — keep only the main display lit (the last-display guard still applies).
- **Rescan** — manual refresh (hot-plug is detected automatically).
- **Launch at login** in the footer; gear opens Settings, power button quits.

Disconnected displays stay in the list (dimmed) and can be switched back on at any time.

### Global hot keys

| Action | Default | What it does |
|---|---|---|
| Toggle built-in | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>B</kbd> | Disconnect or reconnect the built-in display while an external one is connected |
| Only external | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>E</kbd> | Apply the "Only external" scene |
| Restore all | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>R</kbd> | Reconnect every disconnected display |

Click a shortcut in Settings → Global Hot Keys and press the new combination; <kbd>Delete</kbd> clears, <kbd>Esc</kbd> cancels. If a combination is taken, the row reports a registration failure.

## Automation

| Toggle (Settings → Automation) | Default | Behaviour |
|---|---|---|
| Disconnect built-in when an external display connects | Off | Disconnects the built-in display when a new external display arrives; turning it on with an external already attached applies immediately |
| Restore built-in when all externals disconnect | On | Lights the built-in display again once every external display is gone |
| Re-apply scene after sleep/wake | On | Re-applies the last scene (e.g. Only external) after wake, with retries |

Manual actions (panel or hot keys) are respected and do not re-trigger "auto disconnect".

## Safety

- **Last lit display is protected** — its switch is disabled with a hint and cannot be toggled off.
- **Restore on quit** — a normal quit (power button in the panel) reconnects everything this app disconnected.
- **Crash / force-quit watchdog** — the app launches a second instance of its own executable with `--watchdog <token>` (no UI) and holds its pipe; however the app disappears (crash, `kill -9`, force quit), the child sees EOF and restores the displays, then clears the state.
- **Blackout self-healing** — if no display is lit at all, it lights the built-in one first (then parked ones, then any other), retrying a few times.
- **State file** — parked displays, active scene and cached names live in `~/Library/Application Support/DisplaySteward/state.json` (override with `DISPLAYSTEWARD_STATE_FILE`), shared by the app and its watchdog child.

## Known limitations

- **Current login session only** — the soft disconnect does not survive a reboot or logout; the login window and early boot still show the built-in display (no pre-login driver-level blanking).
- **Private API** — disconnect/reconnect uses `CGSConfigureDisplayEnabled` resolved at runtime via `dlsym` (with a clear error if missing). Not suitable for the Mac App Store.
- **Don't run competing automation** — if BetterDisplay or similar tools also auto-disconnect the built-in display, they may fight; keep only one.
- **Built and tested on Apple Silicon only** (macOS 13+), no Intel build; building from source needs full Xcode (SwiftUI macros ship with Xcode).
- Resolution choices come from the system; whether a HiDPI mode is available depends on the display.

## Development

- `Sources/DisplayStewardCore` — core: display service, mode catalogue, state store, private API bridge, watchdog logic;
- `Sources/DisplaySteward` — AppKit app (`NSStatusItem` + `NSPopover` hosting the SwiftUI panel, Carbon hot keys, login item). The bundle holds a single executable: a normal launch starts the menu bar / Dock app, `--watchdog <token>` turns it into the crash-recovery child process;
- `Tools/make_icon.swift` — generates `icon.png` and `Resources/AppIcon.icns`;
- `Tests/DisplayStewardCoreTests` — unit tests.

UI inspection: `DISPLAYSTEWARD_PREVIEW=menu|settings` opens the view in a regular window (automation, hot keys and watchdog disabled); pair with `DISPLAYSTEWARD_PREVIEW_SNAPSHOT=/tmp/x.png`, `DISPLAYSTEWARD_PREVIEW_APPEARANCE=dark|light`, `DISPLAYSTEWARD_PREVIEW_EXIT=1` to dump it as PNG.

## License

[MIT](LICENSE).

> The code is generated by an AI coding assistant (WorkBuddy).
