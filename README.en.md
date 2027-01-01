<div align="center">
  <img src="icon.png" width="112" alt="DisplaySteward icon">
  <h1>DisplaySteward</h1>
  <p><b>Put the screens you don't need to sleep — keep only the one you're using.</b></p>
  <p>
    <a href="README.md">简体中文</a> ｜ <b>English</b>
  </p>
  <p>
    macOS 13+ · Apple Silicon · MIT ·
    <a href="https://github.com/29dev-code/DisplaySteward/releases/latest">v2.3.0</a>
  </p>
</div>

## Why

You want to use only the external monitor and keep the built-in display dark. macOS has no switch for that — only dimming, mirroring, or editing private configuration.

DisplaySteward does a **soft disconnect**: a session-level CoreGraphics display configuration makes the system treat that display as temporarily gone — no windows land on it, the backlight goes off, the pointer can't reach it. Bring it back anytime, no reboot, no system changes.

## What's good about it

- **Opens straight into the controls** — a plain single-window app: double-click and every switch is right there. No menu bar icon, no shortcuts to memorise.
- **Any display, on or off** — built-in and external alike, one switch toggles a soft disconnect; any connected non-main display can be made the main display in one click.
- **Resolution and refresh rate chosen separately** — two first-level pop-up menus; click and every option is right there, no nested submenus.
- **Disappears into the background when you close it** — the window closes and the app keeps running for its built-in rules, with no Dock icon and no menu bar entry; launch it again from Applications, Spotlight or Finder to bring the window back, or press <kbd>⌘</kbd><kbd>Q</kbd> while the window is open to quit for real. Disconnected screens stay off until logout or reboot.
- **The obvious things happen automatically, with nothing to configure** — the built-in display comes back when every external display is unplugged; displays closed earlier are re-disconnected after wake; plugging in an external display never turns the built-in one off behind your back — flip the switch yourself when you want it off.
- **Never a black screen** — the last lit display cannot be disconnected; a crash/force-quit watchdog restores screens; an all-dark state is self-healed.
- **Check for updates** — the footer checks GitHub for a newer release and offers a one-click jump to the release page.

## Preview

<p align="center">
  <img src="docs/screenshot-main-light.png" width="300" alt="Main window · light">
  &nbsp;&nbsp;
  <img src="docs/screenshot-main-dark.png" width="300" alt="Main window · dark">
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

- **Displays** — "Rescan" sits on the right of the section header: it re-reads displays and their mode lists, re-checks the display state right away (e.g. restores the built-in display immediately if the external one is gone) and briefly turns into "✓ Refreshed" as feedback (the button is disabled meanwhile). It is rarely needed — hot-plug is detected automatically. Each display gets a card: name with Main / Built-in / External / Mirrored badges, and the switch on the right disconnects / reconnects.
  - Connected displays: two separate pill pop-up menus pick **resolution** and **refresh rate** (everything in one flat list, no submenus); connected non-main displays also offer "Set as main".
  - Disconnected displays: the card stays in the list, dimmed, marked "Disconnected"; flip the switch on the right to reconnect.
- **Launch at login** — a system login item switch; the app must live in /Applications.
- **Footer** — version number and "Check for Updates" (queries the latest GitHub Release, compares versions and answers in a dialog; if newer, opens the release page).

Errors (a failed action, or no lit display that could not be self-healed) appear in a system alert instead of an inline banner, so the layout never shifts. <kbd>⌘</kbd><kbd>W</kbd> or the close button closes the window (the app drops out of the Dock and menu bar while its safeguards keep running); press <kbd>⌘</kbd><kbd>Q</kbd> with the window open to quit.

### Does it need to keep running in the background?

Yes — but it stays out of your way: once the window closes the app keeps running invisibly in the background, with no Dock icon and no menu bar entry, because the built-in behaviours below need something running to watch over them. The display configuration itself is held by the system for the current login session, so quitting or keeping the app closed never changes the parked screens:

- **Close the window**: the window goes away, the Dock icon and menu bar entry disappear, and the safeguards keep running in the background; launch the app again from Applications, Spotlight or Finder to bring the window back. Disconnected screens stay disconnected.
- **Quit (<kbd>⌘</kbd><kbd>Q</kbd>)**: with the window open, press <kbd>⌘</kbd><kbd>Q</kbd>; the process exits and the watchdog exits quietly with it, without touching the screens; launch the app again to adjust things.

### Built-in behaviour (always on, nothing to configure)

| Behaviour | What it does |
|---|---|
| Restore built-in when every external display is gone | As soon as no external display is online, the built-in display is lit again — no switch needed |
| Restore display setup after sleep/wake | After wake, displays that were closed (parked) are re-disconnected automatically |
| Never a black screen | The last lit display cannot be disconnected; if nothing is lit at all, it lights a display again with retries |
| No automatic disconnect | Plugging in an external display never turns the built-in one off for you — flip the card's switch when you want it off |
| Rescan | Re-reads displays and modes and re-checks the display state immediately |

## Safety

- **Last lit display is protected** — its switch is disabled with a hint and cannot be toggled off.
- **Closing / quitting keeps your setup** — closing the window or quitting never turns parked displays back on; reopen the app and flip the switch on the display's card back on.
- **Crash / force-quit watchdog** — the app launches a second instance of its own executable with `--watchdog <token>` (no UI) and holds its pipe; if the app disappears abnormally (crash, `kill -9`, force quit), the child sees EOF and restores the displays, then clears the state. A normal quit clears the token first, so the helper exits quietly without touching the screens.
- **Blackout self-healing** — if no display is lit at all, it lights the built-in one first (then parked ones, then any other), retrying a few times.
- **State file** — parked displays (including which ones were closed, used to restore after wake) and cached names live in `~/Library/Application Support/DisplaySteward/state.json` (override with `DISPLAYSTEWARD_STATE_FILE`), shared by the app and its watchdog child.
- **Update check** — reads the latest Release tag through the GitHub API and compares it with the running version using semantic versioning. It only queries; it never downloads or installs anything, and sends no local information.

## Known limitations

- **Current login session only** — the soft disconnect does not survive a reboot or logout; the login window and early boot still show the built-in display (no pre-login driver-level blanking).
- **Private API** — disconnect/reconnect uses `CGSConfigureDisplayEnabled` resolved at runtime via `dlsym` (with a clear error if missing). Not suitable for the Mac App Store.
- **Don't run competing auto-disconnect** — if BetterDisplay or similar tools also auto-disconnect the built-in display, they may fight; keep only one.
- **Built and tested on Apple Silicon only** (macOS 13+), no Intel build; building from source needs full Xcode (SwiftUI macros ship with Xcode).
- Resolution choices come from the system; whether a HiDPI mode is available depends on the display.

## Development

- `Sources/DisplayStewardCore` — core: display service (enumeration, park/unpark, main display, modes), mode catalogue, state store, private API bridge, watchdog logic, semantic version comparison;
- `Sources/DisplaySteward` — AppKit single-window app: SwiftUI main window (display cards, resolution / refresh-rate menus, general options, footer update check), `SMAppService` login item, update checker (`UpdateChecker`), crash watchdog. The bundle holds a single executable: a normal launch starts the single-window app (a regular Dock app while its window is open; once the window closes it runs in the background with no Dock icon or menu bar entry), `--watchdog <token>` turns it into the crash-recovery child process;
- `Tools/make_icon.swift` — generates `icon.png` and `Resources/AppIcon.icns`;
- `Tests/DisplayStewardCoreTests` — unit tests.

UI inspection: `DISPLAYSTEWARD_PREVIEW=main` opens the main window content in a regular window (built-in safeguards and watchdog disabled); pair with `DISPLAYSTEWARD_PREVIEW_SNAPSHOT=/tmp/x.png`, `DISPLAYSTEWARD_PREVIEW_APPEARANCE=dark|light`, `DISPLAYSTEWARD_PREVIEW_EXIT=1` to dump it as PNG.

## License

[MIT](LICENSE).

> The code is generated by an AI coding assistant (WorkBuddy).
