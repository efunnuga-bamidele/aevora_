# Aevora Agent

Aevora Agent lets Claude (Claude Desktop and Claude Code) see and use this computer's screen. It is
a local MCP server that speaks over stdio: `/usr/bin/aevora-agent-mcp`. Owner's decision 4.

It can see and act on everything on screen, so it is **off by default** and the owner switches it
on for one session at a time.

## What it does

| Tool | What it does | How |
|---|---|---|
| `screenshot` | A picture of the whole screen | Desktop portal (`org.freedesktop.portal.Screenshot`), which shows KDE's own consent prompt |
| `list_windows` | Open windows: id, title, app, position, size | KWin over D-Bus (`/WindowsRunner` `org.kde.krunner1.Match`, `/KWin` `getWindowInfo`) |
| `focus_window` | Brings a window to the front | KWin (`org.kde.krunner1.Run`) |
| `click` | Moves the pointer to x,y and clicks (left, right, middle; double) | ydotool |
| `type_text` | Types text into the focused window (US layout) | ydotool, text on stdin |
| `press_keys` | Key combinations such as `ctrl+s` or `alt+tab enter` | ydotool, Linux key codes |

## Safety model

1. **Off by default, on per session.** The on-state is one file, `$XDG_RUNTIME_DIR/aevora-agent/on`.
   `$XDG_RUNTIME_DIR` is a private (0700) memory folder that systemd removes when the owner's last
   session ends, so Aevora Agent is off again after logout or restart. (If lingering is enabled
   for the account, the folder survives logout; switch off by hand then.)
2. **Switched on by the owner** from the Control Centre: the *Aevora Agent* tile runs
   `aevora-agent on` / `aevora-agent off`.
3. **Visible while on.** `aevora-agent on` starts a system tray entry (a StatusNotifierItem, red
   record icon, "Aevora Agent is on"). If the tray entry cannot be shown, `on` fails and Aevora
   Agent stays off. Clicking the tray entry switches it off.
4. **Checked on every call.** Every `tools/call` checks the on-state first, and that the
   recorded tray entry is still running (if it was killed, Aevora Agent counts as off, and
   `status` says so; when the tray entry ends it removes the on-state). When off the call is
   refused and nothing runs (no KWin call, no portal, no ydotool). A screenshot waiting on the consent
   prompt is also abandoned (and the portal request closed) when Aevora Agent is switched off. `initialize` and `tools/list` still
   answer, so clients do not mark the server broken.
5. **Off stops everything.** Each server records its pid in `$XDG_RUNTIME_DIR/aevora-agent/servers/`,
   its ydotoold in `helpers/`, the tray entry in `indicator/`. `aevora-agent off` removes the
   on-state, then stops each recorded pid after checking its command line is still ours.
6. **Screenshots need the owner's consent** through KDE's portal prompt. Only the portal's own
   answer is accepted (the signal's sender must be the portal). The portal's file is deleted once
   read.
7. **No shell.** Every program is started with an argument list, never through a shell. Typed text
   goes to `ydotool type --file -` on stdin, so it cannot be read as an option. Window ids, key
   names, coordinates and buttons are checked against fixed patterns and ranges before use.
8. **Input waits for the owner's decision** to add ydotool (next section).

What it does not protect against: any program running as the owner can write the on-state file
or drive `ydotool` itself. The switch records the owner's intent for Claude's tools; it is not a
boundary against other software running as the same user.

## Input: installing ydotool is the owner's decision

The input tools need two things:

- **ydotool** (`/usr/bin/ydotool`, `/usr/bin/ydotoold`). It is **not** in the image
  (`rpm -q ydotool`: not installed) and Aevora does not install it. Fedora has it
  (`ydotool-1.0.4`, repository `fedora`). If the owner decides to add it, build.sh would add,
  next to the other packages:

  ```bash
  dnf -y install --setopt=install_weak_deps=False ydotool
  ```

  (Its `ydotool.service` system unit runs ydotoold as root for everyone; it is not enabled and
  should stay disabled. Aevora Agent starts its own ydotoold as the owner, with its socket in
  `$XDG_RUNTIME_DIR/aevora-agent/`, and stops it on exit or off.) The server runs ydotool only from
  those two fixed paths and never looks it up on `PATH` (which holds `~/.local/bin` and
  Homebrew's folders), so a program the owner installed elsewhere is never used for input.
- **Write access to `/dev/uinput`**, the kernel device that creates a virtual keyboard and mouse.
  **The parent image already grants this** to the person signed in at the seat: four installed
  udev rules tag the device `uaccess` (`40-kdeconnect-uinput.rules`, `60-sunshine.rules`,
  `42-logitech-unify-permissions.rules`, `71-uinput-dev-early-creation.rules`), and on this
  laptop `getfacl /dev/uinput` shows the owner with `rw-`. Aevora adds no rule of its own (build.sh
  checks that none is installed).

So on Aevora today the only thing keeping input off is that ydotool is not installed, and the
decision is whether to add it. What that allows: any program the owner runs can then create
virtual input devices through ydotool, that is type and click anywhere in the owner's session,
including into password fields (the `/dev/uinput` access itself already exists, through the
rules above). It does not grant reading the real keyboard or mouse (`/dev/input/event*` stay as
they are).

Until then the input tools return: *Input control is not installed: ydotool is not part of this
system (see docs/AEVORA-AGENT.md).* and run nothing. On a machine where `/dev/uinput` is not
writable they say so instead.

Only where no `uaccess` rule exists (or to limit access to a group rather than whoever sits at the
seat) would a rule of Aevora's be needed, for example
`/usr/lib/udev/rules.d/70-aevora-agent-uinput.rules` with
`KERNEL=="uinput", SUBSYSTEM=="misc", GROUP="aevora-agent", MODE="0660", OPTIONS+="static_node=uinput"`
and a system group `aevora-agent` (`/usr/lib/sysusers.d/aevora-agent.conf`: `g aevora-agent -`).
It is not installed and not proposed for Aevora as it is.

Known limits: `click` uses `ydotool mousemove --absolute`, which pointer acceleration can make
inexact; coordinates are logical screen pixels, and `type_text` assumes the US keyboard layout.
`list_windows` asks KWin's window runner for the KRunner keyword `window`; KWin translates that
keyword, so on a non-English locale the query may need the translated word (to verify on a
device with another language).

## Client setup

**Claude Code on the host:**

```bash
claude mcp add aevora-agent -- /usr/bin/aevora-agent-mcp
```

**Claude Desktop** runs inside an Ubuntu Distrobox (container `claude-desktop`) that shares the
home folder. The server must run on the host, where KWin, the portal and the tray are, so the
container reaches it through `distrobox-host-exec`. Its configuration is
`~/.config/Claude/claude_desktop_config.json` (the same file inside and outside the container,
as the home is shared). The entry:

```json
{
  "mcpServers": {
    "aevora-agent": {
      "command": "distrobox-host-exec",
      "args": ["/usr/bin/aevora-agent-mcp"]
    }
  }
}
```

`aevora-agent claude-desktop-config` prints it; `aevora-agent claude-desktop-config --apply` adds
it to that file, keeping everything else (it refuses to touch a file it cannot read as JSON).
Restart Claude Desktop afterwards. If the container is ever made with its own home
(`distrobox create --home`), apply it inside the container instead.

## Files

- `desktop/shell/runtime/bin/aevora-agent-mcp`: the MCP server (Python, standard library plus
  python3-dbus and python3-gobject, both already in the image).
- `desktop/shell/runtime/bin/aevora-agent`: `on`, `off`, `status`, the tray indicator, and the
  Claude Desktop entry.
- Control Centre tile: `desktop/shell/runtime/plasmoids/org.aevora.controlcentre/contents/ui/main.qml`.
- Tests: `tools/tests/test-aevora-agent.sh` (private D-Bus with stand-ins for KWin, the portal and
  the tray; stand-ins for ydotool, given to the server through `AEVORA_AGENT_YDOTOOL_DIR` and
  `AEVORA_AGENT_UINPUT`, which exist for the tests only).
