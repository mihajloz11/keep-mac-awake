# Keep Mac Awake

Small menu bar app for macOS that stops the Mac from sleeping, with the lid open or
closed, for as long as you want or until a timer runs out.

- menu bar icon (filled bolt while active), turn on/off from its menu
- timer window with a draggable minute scale (1 to 120 min) or a custom duration
- closed-lid mode, so downloads and builds keep running with the lid shut
- normal sleep comes back when you turn it off, when the timer ends, or if the app
  crashes
- opens at login (can be turned off in the menu or in System Settings > Login Items)

## Build

Needs Xcode command line tools, macOS 27, Apple Silicon.

```bash
bash build.sh
```

The app is written to `build/Install/Keep Mac Awake.app`. Copy it wherever you keep
apps and open it.

## Closed-lid mode

With the lid closed, an idle sleep assertion is not enough, so the app switches
`pmset disablesleep` while it is active. To do that without asking for a password every
time, run once:

```bash
bash approve-closed-lid.sh
```

It asks for an admin password one time and adds a sudoers rule that allows only
`pmset -a disablesleep 0` and `pmset -a disablesleep 1` for your user. Without it the
app still works, but only with the lid open.

## URL scheme

- `keepmacawake://toggle` turns it on or off
- `keepmacawake://timer` opens the timer window

Useful for Shortcuts or a Control Center button.

## Check

```bash
"build/Install/Keep Mac Awake.app/Contents/MacOS/KeepMacAwake" --self-test
```

Turns it on and off, runs short timers and checks that macOS returns to normal sleep.
