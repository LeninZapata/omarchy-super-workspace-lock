# Changelog — Super Workspace Lock

> What changed, by version (newest first; the last 10 are kept).

## 0.4.10 - 2026-12-26 23:02
---
- [fix] Qt 6.12 compatibility: the settings window, its cards and the workspace icons now take the theme colors through `Commons.Color`. Qt 6.12 adds its own `Color` type, which can hide the theme's one when it is used without a prefix and leave those colors black. Reported by the marketplace's Omarchy compatibility check

## 0.4.9 - 2026-12-09 11:15
---
- [fix] A `locked.json` that can't be read at start (no permission, not a file, any read error) is no longer taken for a first start: locked workspaces fail closed and open with the system password only, instead of taking the password type the settings give now. Only a missing or empty file counts as a first start. Reported in the marketplace review

## 0.4.8 - 2026-12-08 19:05
---
- [fix] The saved password type of locked workspaces (`locked.json`) now counts as saved only once the write is confirmed. If saving fails, it is retried every 5 seconds, a critical notification says so, and until it saves the settings refuse any change that would give a locked workspace another password type (also through Default). Reported in the marketplace review
- [fix] If `locked.json` exists but can't be read, locked workspaces fail closed: they open with the system password only until they are unlocked, and a notification and the Password cards in the settings say why

## 0.4.7 - 2026-12-08 16:50
---
- [fix] A locked workspace now keeps the password type it locked with across a reload of the shell or the plugin: the type is saved in `locked.json` and restored at start. Before, a reload rebuilt it from the current settings, so changing the type under Default and reloading could switch a locked workspace to another password without unlocking it first. Reported in the marketplace review

## 0.4.6 - 2026-12-08 08:30
---
- [fix] Changing the password type (own or system) in the settings no longer changes how a locked workspace opens: the type it had when it locked is kept until it is unlocked. Its "Password" selector is greyed out with "Locked — unlock it to change its password type", the service refuses the change too, and changing the type under Default only applies to locked workspaces from their next lock. Reported in the marketplace review

## 0.4.5 - 2026-12-08 00:35
---
- [fix] The password of a locked workspace can no longer be set or removed from the settings: its "Own password" card is greyed out with "Locked — unlock it to change its password", and the service refuses the change too. Before, anyone at the computer could give a locked workspace a new password of their own and open it with it. Reported in the marketplace review

## 0.4.4 - 2026-12-07 22:25
---
- [fix] The keyboard could stay "stuck" (only the allowed shortcuts worked) with no lock screen in sight: when the idle lock and the idle switch fired at the same moment, leaving the locked mode could reach Hyprland before entering it. Entering and leaving now run in order, and if Hyprland is ever left in the locked mode without the lock screen, the plugin leaves it on its own
- [fix] Each lock no longer adds another copy of the allowed shortcuts to Hyprland (they piled up until the next Hyprland reload); a Hyprland reload while locked also leaves the locked mode cleanly before entering it again
- [new] A log of what locked, when and why (idle, leaving, shortcut, session lock…), and of each time the locked mode starts and ends: `journalctl --user -t super-workspace-lock`

## 0.4.3 - 2026-12-07 18:17
---
- [feature] New setting "Switch workspace when idle" (off by default, 5 min, to workspace 1): if you are in a private workspace when the keyboard and mouse sit untouched for that long, Omarchy switches to the workspace you pick, and leaving locks it as usual
- [update] Idle times go up one minute at a time up to 10 min, then in 5-minute steps up to 2 h (before, 4 or 7 min could not be set)

## 0.4.2 - 2026-12-01 15:12
---
- [update] A workspace setting left on "Default" says what the default is under its description (for example "Default: As soon as I leave")

## 0.4.1 - 2026-11-22 12:00
---
- [update] The workspace tab of the settings is split into the same sections as the General tab (Lock, Inactivity, Password), so "Lock when idle" no longer reads as part of "When to lock"
- [update] "Time away" sits in an indented frame under "When to lock", like the idle settings under "Lock when idle"

## 0.4.0 - 2026-11-22 11:48
---
- [feature] Lock when idle: an open private workspace also locks while you are still in it once the keyboard and mouse sit untouched for a while. Off by default; 15 minutes (1 min – 2 h) when turned on. It uses Wayland's idle notification on its own, so it works even with Omarchy's idle lock off
- [feature] "While audio plays" option for the idle lock: lock anyway (default) or wait while any audio output is playing (checked with pactl)
- [new] Inactivity section in the General tab, with the same three settings per workspace (Default inherits); the time and audio settings are grouped and indented under the switch
- [new] SettingGroup.qml, the indented frame for settings that depend on a switch

## 0.3.7 - 2026-11-19 17:21
---
- [fix] The lock shortcut's ownership check now looks at every Hyprland submap, not just the main key map: hl.unbind removes a key from all submaps, so a key that something else uses in any submap is treated as taken (never set, never released). Only the plugin's own lock-layer submap is ignored, since the plugin rebuilds it. Reported in the marketplace review

## 0.3.6 - 2026-11-19 15:06
---
- [fix] Releasing the lock shortcut never removes anything else on that key: if Hyprland's bind list can't be read, nothing is released or set (it retries), and on unload the new binds.py releases a key only when every bind on it is the plugin's. Reported in the marketplace review
- [fix] If the window list can't be read, vis.py leaves the saved opacities alone instead of treating it as "no windows" and forgetting them; the watcher retries, so open windows can no longer stay invisible because of a failed query. Reported in the marketplace review
- [new] binds.py, the ownership-checked release of the lock shortcut

## 0.3.5 - 2026-11-19 13:40
---
- [fix] The lock shortcut never takes over a key that something else already uses: before setting it, the plugin reads Hyprland's binds and only sets or releases its own (recognized by its description). A taken key is left alone and the settings window says so under "Lock shortcut". Reported in the marketplace review
- [fix] A window's saved opacity is only forgotten once Hyprland has actually restored it (checked with getprop, up to 3 tries). If Hyprland rejects it, the value stays in hidden.json and the watcher retries while the plugin runs, so a window can no longer stay invisible after unlocking. Reported in the marketplace review

## 0.3.4 - 2026-11-18 13:45
---
- [fix] A password unlocks only the workspace it was typed for: verification is asynchronous (scrypt or PAM), and switching workspaces while it ran opened whichever workspace was active when the result arrived, even one with a different password. Reported in the marketplace review

## 0.3.3 - 2026-11-17 18:45
---
- [update] A locked workspace now arrives already covered: it carries a cover window of its own (blurred wallpaper and the lock card) that slides in with Hyprland's switch animation, so nothing of it, not even the bare wallpaper, shows while switching
- [new] LockCard.qml, the lock card shared by the lock layer and the covers
- [fix] The lock layer's card appears once the switch animation ends, aligned over the cover's, instead of showing two cards while the workspace slides in
