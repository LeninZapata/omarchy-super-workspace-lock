<p align="center"><img src="docs/hero.jpg" alt="Three workspaces side by side: the private one in the middle is covered with a blur and asks for its password, the two on either side stay open" width="900"></p>

# Super Workspace Lock

Private workspaces for the Omarchy shell. Mark a workspace as private and, as soon as you
leave it, it locks: the next time you come back it is covered with a heavy blur and asks for
your password before it shows anything. Your system password always works, and each
workspace can also have a password of its own.

**Status: v0.4.1.** Lock right away or after some time away, the system password or a
per-workspace one, a lock icon in the bar, a settings window you can drive with the keyboard,
a shortcut to lock the workspace you are on, and a lock that comes back when the whole session
is locked.

## See it

**Make a workspace private from the bar.** Turn its switch on in the bar panel and nothing
changes while you are on it. Leave it, come back, and it is already covered and asking for the
password; the password opens it again.

![Four open workspaces; workspace 2 is made private from the bar, locks when you come back to it, and its password opens it](docs/demo/hero.gif)

**Only a few shortcuts get past the lock.** While a workspace is locked, the keyboard belongs to
the password card: Super+Q does not close the window behind the blur and Alt+Tab does not move the
focus, but Super+3 still takes you to another workspace.

![A locked workspace only lets a few shortcuts through: Super+Q and Alt+Tab do nothing, Super+3 takes you away](docs/demo/shortcuts.gif)

**Everything is set in one window, from the keyboard.** Open it from the lock icon in the bar:
every workspace is a small monitor with its options beside it; Enter goes into them, left and right
change a value (here, locking after some time away), Esc goes back, and the General tab holds the
defaults every workspace inherits.

![The settings window: every workspace as a small monitor, its options beside it, all from the keyboard](docs/demo/settings.gif)

**A workspace can have a password of its own.** Type it twice in the settings and it is kept only
as a scrypt hash. Then Super+Ctrl+Shift+L locks the workspace you are on, and that password opens
it (your system password would too). While the workspace is locked its password, and whether it
uses its own or the system one, can't be changed: unlock it first.

![A password of its own for workspace 4, then Super+Ctrl+Shift+L locks it and that password opens it](docs/demo/own-password.gif)

## What it does

- **Private workspaces.** Turn the switch on for a workspace (in the bar panel or in the
  settings). Nothing happens while you are on it; it locks when you leave it, so the next visit
  asks for the password first.
- **Lock right away, or after a while.** By default a private workspace locks the moment you
  leave it. You can give it some time away instead (5 seconds to 1 hour): come back sooner and it
  is still open.
- **Lock when idle (optional).** Turn it on and an open private workspace also locks while you
  are still in it, once the keyboard and mouse sit untouched for a while (15 minutes by default,
  1 minute to 2 hours). It can lock anyway or wait while audio is playing. It works on its own,
  even with Omarchy's idle lock turned off.
- **Switch workspace when idle (optional).** Sitting in a private workspace and the keyboard and
  mouse go untouched for a while (5 minutes by default)? It moves you to another workspace you pick
  (1 by default), so the private one is out of sight; leaving it locks it as usual.
- **A heavy blur, not a black screen.** The locked workspace stays exactly as it was (no window
  is moved or closed); it is shown behind a strong blur with a password card on top. The blur is
  Hyprland's own, turned on only while a workspace is locked and put back to your settings when
  it opens.
- **It arrives already locked.** A locked workspace holds a cover of its own (your wallpaper,
  blurred, with the lock card) and its windows are made fully transparent, so it slides in already
  covered: not even Hyprland's switch animation gives a glimpse of what is on it. Opening it removes
  the cover and gives every window back its exact opacity.
- **Your password, or one of its own.** The system password (through PAM, the same check as
  Omarchy's lock screen) always opens a workspace. A workspace can also have its own password,
  kept only as a scrypt hash. The plugin never stores, logs or keeps your system password.
- **The keyboard stays out of the locked workspace.** What you type goes to the password card,
  and only a short list of shortcuts works while the blur is up: switching workspaces
  (Super+1…0, Super+Tab), the Omarchy menu (Super+Space) and the session lock (Super+Ctrl+L).
  Closing windows, Alt+Tab and every other shortcut wait until it is open. The list is yours to
  change in the settings.
- **Lock the workspace you are on.** Super+Ctrl+Shift+L locks it right now. On a public workspace
  that is a one-off lock: after you open it, it is public again. The shortcut can be changed in
  the settings by pressing the new one.
- **Locks again with the session.** When the whole session is locked (Omarchy's lock screen,
  LockSigil, or the idle lock), every private workspace you had opened locks again.
- **A lock icon in the bar.** It sits in the tray drawer, next to Bluetooth and Wi-Fi. Its panel
  lists your workspaces with their state, a private switch for each one, a lock-now button for the
  open private ones, and the way into the settings.
- **A settings window you can drive with the keyboard.** Two tabs: *Workspaces* (each one as a
  small monitor, its options beside it) and *General* (the defaults every workspace inherits).
  Arrows move, Enter goes into the options, left and right change a value, Esc goes back.
- **Too many wrong passwords** wait the same 120 seconds as Omarchy's lock screen (it is the same
  `faillock` rule), and the card tells you how long.
- **Never traps you.** If the shell stops while a workspace is locked, the plugin gives Hyprland
  back its shortcuts and blur on its own.
- English and Spanish, following Omarchy's language.

## Install

```bash
omarchy plugin add https://github.com/LeninZapata/omarchy-super-workspace-lock.git --enable
omarchy bar move leninzapata.super-workspace-lock --section tray
```

The second line puts the lock icon in the tray drawer (any other bar section works too). Then
open the panel, turn on **private** for a workspace, and leave it.

### Uninstall

```bash
omarchy plugin remove leninzapata.super-workspace-lock
```

Your settings and per-workspace passwords are kept, so a reinstall picks them up. To erase them:

```bash
rm -rf ~/.config/omarchy/super-workspace-lock
```

### Requirements

Omarchy 4.5 or newer with Hyprland 0.56 (Lua config), and `python3` for the per-workspace
password hashes. Everything else ships with Omarchy.

## Settings

Everything can be changed in the settings window (lock icon → **Settings**). The defaults in the
*General* tab apply to every workspace left on **Default**:

| Setting | Default | |
|---|---|---|
| When to lock | As soon as I leave | or after some time away (5 s – 1 h) |
| Switch workspace when idle | Off | on: after 5 min without keyboard or mouse (1 min – 2 h) in that private workspace, go to workspace 1 (or the one you pick, 1 – 10) |
| Lock when idle | Off | on: after 15 min without keyboard or mouse (1 min – 2 h), locking anyway or waiting while audio plays |
| Password | System password | or the workspace's own password (the system one still works) |
| Lock shortcut | `Super+Ctrl+Shift+L` | press a new one to change it |
| Shortcuts on a locked workspace | `Super+1…0`, `Super+Tab`, `Super+Space`, `Super+Ctrl+L` | add or remove any; red ones are not in Omarchy's keybindings |

## Data

| Path | What |
|---|---|
| `~/.config/omarchy/super-workspace-lock/settings.json` | settings and which workspaces are private |
| `~/.config/omarchy/super-workspace-lock/passwords.json` | per-workspace passwords, as scrypt hashes |
| `~/.config/omarchy/super-workspace-lock/locked.json` | the password type each locked workspace locked with, kept until it is unlocked |
| `~/.local/state/omarchy/super-workspace-lock/hidden.json` | the original opacity of windows hidden while their workspace is locked |

The folders are owner-only (`700`, files `600`), enforced at every shell start. Whether a workspace
is locked is never saved: after a restart every private workspace starts locked.
If `locked.json` can't be saved you get a notification, and password type changes for locked
workspaces wait until it saves; if it can't be read at start (unreadable or invalid, but not
missing), locked workspaces open with the system password only until they are unlocked.

What locked, when and why (idle, leaving the workspace, the shortcut, the session lock…) goes to
the journal, without passwords or window titles: `journalctl --user -t super-workspace-lock`.

## Known limits

This is visual, personal privacy: it keeps what is on a workspace away from someone looking at
your screen. It does not hide the windows from tools running on your own account:

- the dock, window switchers (omahop and others), screenshots, screen sharing and
  `hyprctl clients` can still show or list the windows of a locked workspace;
- one monitor is supported; on a second monitor a locked workspace is not covered;
- each locked workspace holds one window of the plugin (its cover, titled
  "Super Workspace Lock · cover N"), which window switchers may list;
- no fingerprint unlock yet.

## Scripting

```bash
omarchy-shell leninzapata.super-workspace-lock state                # JSON: private, locked, …
omarchy-shell leninzapata.super-workspace-lock setPrivate 2 true    # make workspace 2 private
omarchy-shell leninzapata.super-workspace-lock lockCurrent          # lock the workspace you are on
omarchy-shell leninzapata.super-workspace-lock openSettings
```

If the keyboard ever seems stuck on a locked workspace's allowed shortcuts with no lock screen
showing, `hyprctl dispatch 'hl.dsp.submap("reset")'` gives it back (the plugin also does this on
its own when it notices).

## Changelog

What changed in each version is in [changelog.md](changelog.md).

## Development

```
├── manifest.json        # plugin manifest: a service and a bar widget
├── Service.qml          # settings, lock state, Hyprland events, session lock, IPC
├── Core.js              # pure lock state machine
├── Settings.js          # defaults and validation of settings.json
├── Gate.js              # the Lua sent to Hyprland: blur, allowed-shortcut submap, recovery
├── LockLayer.qml        # the lock layer: takes the keyboard and holds the password card
├── LockCard.qml         # the lock card, shared by the layer and the covers
├── CoverWindow.qml      # the cover a locked workspace carries, so it arrives already covered
├── PasswordField.qml    # the plugin's own password field (no native Qt input)
├── Auth.qml             # PAM, per-workspace passwords and faillock
├── BarWidget.qml        # the lock icon and its panel
├── SettingsWindow.qml   # the settings window
├── SettingCard.qml      # one setting row
├── WorkspaceIcon.qml    # the small monitor
├── hash.py              # per-workspace password hashes (scrypt, password read from stdin)
├── vis.py               # windows of a locked workspace go transparent, and back
├── i18n/                # en.json, es.json
└── tests/               # QML syntax, node and python tests
```

- Run the tests: `tests/run.sh`
- Validate the manifest: `omarchy plugin validate .`
- After editing, reload the shell: `omarchy restart shell`

## License

[MIT](LICENSE)
