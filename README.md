# Notification Center

A bar widget for the [Omarchy](https://omarchy.org) shell that keeps your notification history in a panel: browse, search, dismiss, focus the sending app, copy detected codes, and toggle Do Not Disturb.

It reads the shell's own `history.json` and stores nothing of its own.

## Features

- Bell in the bar with an unread badge
- Panel with the last 24h of notifications, newest first
- Search across app, summary and body
- Click a row to focus its app window or open its link
- Copy verified codes the shell detected
- Per-row dismiss and clear-all (session only)
- Do Not Disturb toggle wired to the shell's notification service
- Themed with `qs.Commons` / `qs.Ui`, no extra dependencies

## Install

Via Omarchy:

```bash
omarchy plugin add <this-repo-url>
omarchy bar put async.notification-center --section right
```

Or by hand:

```bash
git clone <this-repo-url> ~/.config/omarchy/plugins/async.notification-center
omarchy bar put async.notification-center --section right
```

## Usage

- Left click the bell: open the panel
- Right click the bell: toggle Do Not Disturb
- Keybind, if you want one: `omarchy-shell notification-center toggle`

## Settings

Configured in the widget's `shell.json` entry (also exposed by the bar settings UI):

| Key          | Type    | Default | Meaning                      |
|--------------|---------|---------|------------------------------|
| `maxEntries` | integer | `500`   | Maximum notifications listed |
| `showBadge`  | boolean | `true`  | Show the unread badge        |

## How it works

The notification daemon is part of the Omarchy shell and writes `~/.local/state/omarchy/notifications/history.json` atomically (write + rename). That rename silently kills ordinary file watches, so a single long-lived process re-reads the file every couple of seconds and the widget only rebuilds its list when the contents actually changed.

Unread state and dismissed rows live in memory for the session; nothing is written to disk.

## License

MIT
